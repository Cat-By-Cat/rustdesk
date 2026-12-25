import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hbb/common.dart' hide Dialog;
import 'package:flutter_hbb/common/formatter/id_formatter.dart';
import 'package:flutter_hbb/consts.dart';
import 'package:flutter_hbb/desktop/pages/desktop_setting_page.dart';
import 'package:flutter_hbb/models/peer_model.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:flutter_hbb/models/server_model.dart';
import 'package:flutter_hbb/models/state_model.dart';
import 'package:flutter_hbb/utils/multi_window_manager.dart';
import 'package:get/get.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:window_manager/window_manager.dart';

import 'active_remote_sessions.dart';
import 'apple_theme.dart';
import 'assist_center_view.dart';
import 'desktop_thumbnail_store.dart';
import 'device_dialogs.dart';
import 'device_wallpaper_store.dart';
import 'device_workbench_view.dart';
import 'records_list_view.dart';
import 'session_safety_dialogs.dart';
import 'smart_device_store.dart';

enum _HomeDest { deviceDetail, allDevices, assist, records, settings }

/// Apple HIG inspired two-pane desktop workbench uniting UU Remote's clarity
/// (sidebar device tree + single-device workbench + dual-card remote assist)
/// with minimalist Apple visual discipline and RustDesk's native FFI engine.
class LinkDeskHomeShell extends StatefulWidget {
  const LinkDeskHomeShell({
    super.key,
    required this.svcStopped,
    required this.systemError,
    this.helpCards,
  });

  final RxBool svcStopped;
  final String systemError;
  final Widget? helpCards;

  @override
  State<LinkDeskHomeShell> createState() => _LinkDeskHomeShellState();
}

class _LinkDeskHomeShellState extends State<LinkDeskHomeShell>
    with WindowListener {
  final SmartDeviceStore _store = SmartDeviceStore.instance;
  final ActiveRemoteSessionStore _activeSessions =
      ActiveRemoteSessionStore.instance;
  final IDTextEditingController _idController = IDTextEditingController();
  final TextEditingController _quickInput = TextEditingController();
  final FocusNode _quickFocus = FocusNode();

  _HomeDest _dest = _HomeDest.allDevices;
  SettingsTabKey _settingsTab = SettingsTabKey.general;
  String? _selectedDeviceUid;
  GdeskRecordsTab _recordsTab = GdeskRecordsTab.recent;
  bool _devicesExpanded = true;
  bool _assistExpanded = true;
  bool _connectingQuick = false;
  bool _isWindowMinimized = false;
  String? _connectingDeviceUid;
  Timer? _statusTimer;
  Timer? _activeElapsedTimer;
  bool _macCanScreenRecording = true;
  bool _macProcessTrusted = true;
  bool _macCanInputMonitoring = true;

  static const String _onlineQueryHandlerName = 'gdesk_smart_devices_onlines';

  @override
  void initState() {
    super.initState();
    windowManager.addListener(this);
    DesktopSettingPage.embeddedSettingsOpener = _openEmbeddedSettings;
    _store.addListener(_onStoreUpdated);
    _activeSessions.addListener(_onActiveSessionsUpdated);
    rustDeskWinManager.registerActiveWindowListener(_onActiveWindowsChanged);
    gFFI.recentPeersModel.addListener(_onPeersUpdated);
    gFFI.lanPeersModel.addListener(_onPeersUpdated);
    gFFI.favoritePeersModel.addListener(_onPeersUpdated);
    platformFFI.registerEventHandler(
      'callback_query_onlines',
      _onlineQueryHandlerName,
      (evt) async {
        final onlinesRaw = (evt['onlines'] ?? '').toString();
        final offlinesRaw = (evt['offlines'] ?? '').toString();
        _store.applyOnlineStatusUpdate(
          onlines: onlinesRaw.split(',').where((e) => e.trim().isNotEmpty),
          offlines: offlinesRaw.split(',').where((e) => e.trim().isNotEmpty),
        );
      },
    );
    _syncElapsedTimer();
    unawaited(rustDeskWinManager.syncActiveRemoteSessions());

    if (!_store.loaded) {
      unawaited(_store.load().then((_) {
        if (!mounted) return;
        _pickInitialDestination();
        _querySmartDevicesOnline();
      }));
    } else {
      _pickInitialDestination();
      _querySmartDevicesOnline();
    }
    if (_store.diagnosis == null) {
      unawaited(_store.diagnoseLocalNetwork());
    }

    _refreshMacPermissions(notify: false);
    _statusTimer = periodic_immediate(const Duration(seconds: 2), () async {
      await _syncConnectStatus();
      _refreshMacPermissions();
    });

    // Preserve RustDesk's global controller registrations for compatibility.
    if (!Get.isRegistered<IDTextEditingController>()) {
      Get.put<IDTextEditingController>(_idController);
    }
    if (!Get.isRegistered<TextEditingController>()) {
      Get.put<TextEditingController>(_quickInput);
    }

    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await _ensureSensibleViewDefaults();
      // Preload recent/fav/LAN peers so zero-friction import & recent chips
      // appear immediately without waiting for the user to open Records.
      try {
        unawaited(bind.mainLoadRecentPeers());
        unawaited(bind.mainLoadFavPeers());
        unawaited(bind.mainLoadLanPeers());
        _triggerLanDiscoverDebounced();
        unawaited(_refreshWallpapersIfNeeded());
      } catch (e) {
        debugPrint('[LinkDesk] preload peers failed: $e');
      }

      final last = await bind.mainGetLastRemoteId();
      if (!mounted) return;
      if (_quickInput.text.isEmpty && last.trim().isNotEmpty) {
        _quickInput.text = formatID(last);
        _idController.id = last;
      }
    });
  }

  void _pickInitialDestination() {
    final devices = _store.devices;
    if (devices.isNotEmpty) {
      setState(() {
        _selectedDeviceUid = devices.first.uid;
        _dest = _HomeDest.deviceDetail;
      });
    }
  }

  /// Prefer "Scale adaptive" + standard scrollbars as RustDesk's global
  /// UserDefaultConfig (once per installation), because RustDesk's built-in
  /// getters return `"original"` / `"scrollauto"` instead of empty strings.
  Future<void> _ensureSensibleViewDefaults() async {
    try {
      final applied =
          bind.mainGetLocalOption(key: 'linkdesk_view_defaults_v2');
      if (applied == 'Y') return;
      await bind.mainSetUserDefaultOption(
        key: kOptionViewStyle,
        value: kRemoteViewStyleAdaptive,
      );
      await bind.mainSetUserDefaultOption(
        key: kOptionScrollStyle,
        value: kRemoteScrollStyleBar,
      );
      await bind.mainSetLocalOption(
        key: 'linkdesk_view_defaults_v2',
        value: 'Y',
      );
    } catch (e) {
      debugPrint('[LinkDesk] apply default view options failed: $e');
    }
  }

  static DateTime? _lastLanDiscoverAt;
  static DateTime? _lastWallpaperRefreshAt;

  Future<void> _refreshWallpapersIfNeeded({bool force = false}) async {
    final now = DateTime.now();
    if (!force &&
        _lastWallpaperRefreshAt != null &&
        now.difference(_lastWallpaperRefreshAt!) < const Duration(seconds: 30)) {
      return;
    }
    _lastWallpaperRefreshAt = now;
    try {
      await DeviceWallpaperStore.refreshLocalSelfWallpaper();
      final serverUrl = DeviceWallpaperStore.syncServerUrl;
      if (serverUrl.isEmpty) return;
      final selfId = gFFI.serverModel.serverId.text.trim();
      if (selfId.isNotEmpty) {
        unawaited(DeviceWallpaperStore.uploadLocalWallpaper(
          selfDeviceId: selfId,
          serverUrl: serverUrl,
        ));
      }
      for (final d in _store.devices) {
        final remoteId = d.rustdeskId.isNotEmpty
            ? d.rustdeskId
            : (d.lanAddress.isNotEmpty ? d.lanAddress : d.uid);
        if (remoteId.isEmpty) continue;
        unawaited(DeviceWallpaperStore.fetchRemoteWallpaper(
          localDeviceKey: d.uid,
          remoteDeviceId: remoteId,
          serverUrl: serverUrl,
        ));
      }
    } catch (e) {
      debugPrint('[LinkDesk] refresh wallpapers failed: $e');
    }
  }

  void _triggerLanDiscoverDebounced() {
    final now = DateTime.now();
    if (_lastLanDiscoverAt != null &&
        now.difference(_lastLanDiscoverAt!) < const Duration(seconds: 15)) {
      return;
    }
    _lastLanDiscoverAt = now;
    unawaited(bind.mainDiscover());
  }

  Future<void> _syncConnectStatus() async {
    try {
      final raw = await bind.mainGetConnectStatus();
      final status = jsonDecode(raw) as Map<String, dynamic>;
      final statusNum = status['status_num'] as int;
      if (statusNum == 0) {
        stateGlobal.svcStatus.value = SvcStatus.connecting;
      } else if (statusNum == 1) {
        stateGlobal.svcStatus.value = SvcStatus.ready;
      } else {
        stateGlobal.svcStatus.value = SvcStatus.notReady;
      }
      if (status['video_conn_count'] is int) {
        stateGlobal.videoConnCount.value = status['video_conn_count'] as int;
      }
    } catch (e) {
      debugPrint('[LinkDesk] sync connect status failed: $e');
    }
  }

  @override
  void onWindowEvent(String eventName) {
    super.onWindowEvent(eventName);
    if (eventName == 'minimize') {
      _isWindowMinimized = true;
    } else if (eventName == 'maximize' || eventName == 'restore') {
      if (_isWindowMinimized && isWindows) {
        Get.forceAppUpdate();
      }
      _isWindowMinimized = false;
    }
  }

  @override
  void onWindowEnterFullScreen() {
    stateGlobal.resizeEdgeSize.value = 0;
  }

  @override
  void onWindowLeaveFullScreen() {
    stateGlobal.resizeEdgeSize.value = stateGlobal.isMaximized.isTrue
        ? kMaximizeEdgeSize
        : windowResizeEdgeSize;
  }

  void _querySmartDevicesOnline() {
    final ids = _store.rustdeskIdsForOnlineQuery;
    if (ids.isEmpty) return;
    try {
      unawaited(bind.queryOnlines(ids: ids));
    } catch (e) {
      debugPrint('[Gdesk] queryOnlines failed: $e');
    }
  }

  Future<void> _refreshAllDevicesStatus() async {
    _querySmartDevicesOnline();
    await _store.probeAll();
  }

  Future<void> _exportDevicesBackup() async {
    try {
      final outPath = await exportSmartDevicesBackupFile(_store);
      if (outPath != null) {
        showToast('已导出 ${_store.devices.length} 台设备备份');
      }
    } catch (e) {
      showToast('导出备份失败：$e');
    }
  }

  Future<void> _importDevicesBackup(BuildContext context) async {
    try {
      final result = await importSmartDevicesBackupFile(context, _store);
      if (result == null) return;
      _querySmartDevicesOnline();
      final parts = <String>[];
      if (result.imported > 0) parts.add('新增 ${result.imported} 台');
      if (result.updated > 0) parts.add('更新 ${result.updated} 台');
      if (result.skipped > 0) parts.add('跳过重复 ${result.skipped} 台');
      showToast(parts.isEmpty ? '备份文件中没有可导入的设备' : '导入完成：${parts.join('，')}');
    } catch (e) {
      showToast('导入备份失败：$e');
    }
  }

  @override
  void onWindowFocus() {
    super.onWindowFocus();
    // Notify preview surfaces locally instead of rebuilding the entire shell.
    DesktopThumbnailStore.notifyChanged();
    unawaited(_refreshWallpapersIfNeeded());
    unawaited(rustDeskWinManager.syncActiveRemoteSessions());
    _querySmartDevicesOnline();
    _refreshMacPermissions();
  }

  void _refreshMacPermissions({bool notify = true}) {
    if (!isMacOS || bind.isOutgoingOnly()) return;
    try {
      final sr = bind.mainIsCanScreenRecording(prompt: false);
      final ax = bind.mainIsProcessTrusted(prompt: false);
      final im = bind.mainIsCanInputMonitoring(prompt: false);
      if (sr != _macCanScreenRecording ||
          ax != _macProcessTrusted ||
          im != _macCanInputMonitoring) {
        _macCanScreenRecording = sr;
        _macProcessTrusted = ax;
        _macCanInputMonitoring = im;
        if (notify && mounted) {
          setState(() {});
        }
      }
    } catch (_) {}
  }

  List<String> _routeTargetsForDevice(SmartDevice device) {
    final targets = <String>[];
    for (final raw in [
      device.lanAddress,
      device.tailscaleAddress,
      device.rustdeskId,
    ]) {
      final cleaned = SmartRouteClassifier.normalizeInput(raw);
      if (cleaned.isNotEmpty && !targets.contains(cleaned)) {
        targets.add(cleaned);
      }
    }
    return targets;
  }

  ({String password, bool autoUnlock}) _readDeviceOsPasswordState(
      SmartDevice device) {
    for (final target in _routeTargetsForDevice(device)) {
      final pwd = bind.mainGetPeerOptionSync(id: target, key: 'os-password');
      if (pwd.isNotEmpty) {
        final auto =
            bind.mainGetPeerOptionSync(id: target, key: 'auto-login') == 'Y';
        return (password: pwd, autoUnlock: auto);
      }
    }
    return (password: '', autoUnlock: true);
  }

  String _osPasswordSummaryForDevice(SmartDevice device) {
    final st = _readDeviceOsPasswordState(device);
    if (st.password.isEmpty) return '未设置';
    return st.autoUnlock ? '已设置 · 自动解锁' : '已设置 · 手动解锁';
  }

  Future<void> _openOsPasswordEditor(
      BuildContext context, SmartDevice device) async {
    final targets = _routeTargetsForDevice(device);
    if (targets.isEmpty) {
      showToast('请先为该设备配置连接地址或 ID');
      return;
    }
    final current = _readDeviceOsPasswordState(device);
    final res = await showLinkDeskOsPasswordDialog(
      context,
      deviceName: device.name,
      initialPassword: current.password,
      initialAutoUnlock: current.password.isEmpty ? true : current.autoUnlock,
    );
    if (res == null) return;
    for (final target in targets) {
      await bind.mainSetPeerOption(
        id: target,
        key: 'os-password',
        value: res.clear ? '' : res.password,
      );
      await bind.mainSetPeerOption(
        id: target,
        key: 'auto-login',
        value: (!res.clear && res.autoUnlock) ? 'Y' : '',
      );
    }
    if (mounted) setState(() {});
    if (res.clear) {
      showToast('已清除「${device.name}」的锁屏密码');
    } else {
      showToast(res.autoUnlock
          ? '已保存锁屏密码，连接后将自动解锁'
          : '已保存锁屏密码（可在远控工具栏一键解锁）');
    }
  }

  @override
  void onWindowClose() {
    super.onWindowClose();
    bind.mainOnMainWindowClose();
  }

  @override
  void dispose() {
    if (DesktopSettingPage.embeddedSettingsOpener == _openEmbeddedSettings) {
      DesktopSettingPage.embeddedSettingsOpener = null;
    }
    _statusTimer?.cancel();
    _activeElapsedTimer?.cancel();
    platformFFI.unregisterEventHandler(
      'callback_query_onlines',
      _onlineQueryHandlerName,
    );
    windowManager.removeListener(this);
    _store.removeListener(_onStoreUpdated);
    _activeSessions.removeListener(_onActiveSessionsUpdated);
    rustDeskWinManager.unregisterActiveWindowListener(_onActiveWindowsChanged);
    gFFI.recentPeersModel.removeListener(_onPeersUpdated);
    gFFI.lanPeersModel.removeListener(_onPeersUpdated);
    gFFI.favoritePeersModel.removeListener(_onPeersUpdated);
    _idController.dispose();
    _quickInput.dispose();
    _quickFocus.dispose();
    if (Get.isRegistered<IDTextEditingController>()) {
      Get.delete<IDTextEditingController>();
    }
    if (Get.isRegistered<TextEditingController>()) {
      Get.delete<TextEditingController>();
    }
    super.dispose();
  }

  void _onStoreUpdated() {
    if (!mounted) return;
    if (_dest == _HomeDest.deviceDetail &&
        (_selectedDeviceUid == null ||
            _store.findByUid(_selectedDeviceUid!) == null)) {
      _selectedDeviceUid =
          _store.devices.isNotEmpty ? _store.devices.first.uid : null;
      if (_selectedDeviceUid == null) {
        _dest = _HomeDest.allDevices;
      }
    }
    setState(() {});
  }

  void _onPeersUpdated() {
    if (mounted) setState(() {});
  }

  void _onActiveSessionsUpdated() {
    _syncElapsedTimer();
    if (mounted) setState(() {});
  }

  Future<void> _onActiveWindowsChanged() async {
    await rustDeskWinManager.syncActiveRemoteSessions();
  }

  void _syncElapsedTimer() {
    if (_activeSessions.hasAny) {
      _activeElapsedTimer ??= Timer.periodic(
        const Duration(seconds: 1),
        (_) {
          if (!mounted || !_activeSessions.hasAny) {
            _activeElapsedTimer?.cancel();
            _activeElapsedTimer = null;
            return;
          }
          setState(() {});
        },
      );
    } else {
      _activeElapsedTimer?.cancel();
      _activeElapsedTimer = null;
    }
  }

  Future<void> _focusActiveSession(ActiveRemoteSession session) async {
    final ok = await rustDeskWinManager.focusRemoteSession(session.peerId);
    if (!ok) {
      await rustDeskWinManager.syncActiveRemoteSessions();
      showToast('远控窗口已关闭');
    }
  }

  Future<void> _disconnectActiveSession(
    ActiveRemoteSession session, {
    String? deviceLabel,
  }) async {
    final label = (deviceLabel?.trim().isNotEmpty ?? false)
        ? deviceLabel!.trim()
        : session.peerId;
    final confirmed = await showLinkDeskDisconnectConfirmDialog(
      context,
      deviceLabel: label,
      adaptToTheme: true,
    );
    if (!confirmed || !mounted) return;
    final closed = await rustDeskWinManager.closeRemoteSession(session.peerId);
    if (closed) {
      showToast('已断开与「$label」的远控连接');
    } else {
      await rustDeskWinManager.syncActiveRemoteSessions();
    }
  }

  List<Peer> _collectImportCandidates() {
    final selfId = SmartRouteClassifier.normalizeInput(
            gFFI.serverModel.serverId.text)
        .toLowerCase();
    final selfIps = <String>{
      ...?_store.diagnosis?.lanIps.map((e) => e.toLowerCase()),
      ...?_store.diagnosis?.tailscaleIps.map((e) => e.toLowerCase()),
    };
    final seen = <String>{};
    final list = <Peer>[];
    for (final source in [
      gFFI.recentPeersModel.peers,
      gFFI.lanPeersModel.peers,
    ]) {
      for (final peer in source) {
        final key = SmartRouteClassifier.normalizeInput(peer.id).toLowerCase();
        if (key.isEmpty || key == '...' || seen.contains(key)) continue;
        if (selfId.isNotEmpty && key == selfId) continue;
        if (selfIps.contains(key)) continue;
        if (_store.findByAnyAddress(peer.id) != null) continue;
        seen.add(key);
        list.add(peer);
      }
    }
    return list;
  }

  Future<void> _connectRaw(
    String rawTarget, {
    bool isFileTransfer = false,
    bool isTerminal = false,
    String loginMethod = '',
    String? password,
  }) async {
    final cleaned = SmartRouteClassifier.normalizeInput(rawTarget);
    if (cleaned.isEmpty) {
      showToast('请输入局域网 IP、Tailscale IP 或 RustDesk ID');
      _quickFocus.requestFocus();
      return;
    }
    _idController.id = cleaned;
    setState(() => _connectingQuick = true);
    try {
      await connect(
        context,
        cleaned,
        isFileTransfer: isFileTransfer,
        isTerminal: isTerminal,
        loginMethod: loginMethod,
        password: password,
      );
    } finally {
      if (mounted) setState(() => _connectingQuick = false);
    }
  }

  Future<void> _wakeSmartDevice(SmartDevice device) async {
    final target = device.rustdeskId.trim().isNotEmpty
        ? SmartRouteClassifier.normalizeInput(device.rustdeskId)
        : SmartRouteClassifier.normalizeInput(device.lanAddress);
    if (target.isEmpty) {
      showToast('请先为「${device.name}」配置设备 ID 或局域网地址');
      return;
    }
    try {
      await bind.mainWol(id: target);
      showToast('已发送局域网唤醒包 (WoL) 至「${device.name}」');
      Future.delayed(const Duration(seconds: 5), () {
        if (mounted) unawaited(_store.probeDevice(device));
      });
    } catch (e) {
      debugPrint('[LinkDesk] WoL failed for $target: $e');
      showToast('发送唤醒包失败，请检查设备是否支持 WoL');
    }
  }

  Future<void> _connectSmartDevice(
    SmartDevice device, {
    SmartRouteKind? forcedRoute,
    bool isFileTransfer = false,
    bool isTerminal = false,
  }) async {
    if (!isFileTransfer && !isTerminal && forcedRoute == null) {
      final active = _activeSessions.matchDevice(device);
      if (active != null) {
        await _focusActiveSession(active);
        return;
      }
    }
    setState(() => _connectingDeviceUid = device.uid);
    try {
      String? target;
      SmartRouteKind? chosenKind;
      SmartRouteKind? failedOverFrom;

      if (forcedRoute != null) {
        chosenKind = forcedRoute;
        switch (forcedRoute) {
          case SmartRouteKind.lan:
            target = SmartRouteClassifier.normalizeInput(device.lanAddress);
            break;
          case SmartRouteKind.tailscale:
            target =
                SmartRouteClassifier.normalizeInput(device.tailscaleAddress);
            break;
          case SmartRouteKind.rustdeskId:
            target = SmartRouteClassifier.normalizeInput(device.rustdeskId);
            break;
        }
      } else {
        final resolved = await _store.resolveBestRouteWithFailover(device);
        if (resolved != null) {
          target = resolved.target;
          chosenKind = resolved.kind;
          failedOverFrom = resolved.failedOverFrom;
        }
      }

      if (target == null || target.isEmpty || chosenKind == null) {
        showToast('请先为「${device.name}」配置至少一个连接地址');
        return;
      }

      final actionLabel = isFileTransfer
          ? '文件传输'
          : (isTerminal ? '远程终端' : '正在进入');
      if (failedOverFrom != null) {
        showToast(
            '${failedOverFrom.shortLabel} 不可达，已切换 ${chosenKind.shortLabel} ($target)');
      } else {
        showToast('$actionLabel · ${chosenKind.shortLabel} ($target)');
      }
      await _store.markConnected(device.uid, chosenKind);
      if (!mounted) return;
      await connect(
        context,
        target,
        isFileTransfer: isFileTransfer,
        isTerminal: isTerminal,
      );
    } finally {
      if (mounted) setState(() => _connectingDeviceUid = null);
    }
  }

  Future<void> _toggleFavoritePeer(String peerId, bool currentlyFav) async {
    try {
      final favs = List<String>.from(await bind.mainGetFav());
      if (currentlyFav) {
        favs.remove(peerId);
      } else if (!favs.contains(peerId)) {
        favs.add(peerId);
      }
      await bind.mainStoreFav(favs: favs);
      await bind.mainLoadFavPeers();
      showToast(currentlyFav ? '已取消收藏' : '已加入收藏');
    } catch (e) {
      debugPrint('[LinkDesk] toggle favorite peer failed: $e');
    }
  }

  Future<void> _removeRecentPeer(String peerId) async {
    try {
      await bind.mainRemovePeer(id: peerId);
      await bind.mainLoadRecentPeers();
      showToast('已移除记录');
    } catch (e) {
      debugPrint('[LinkDesk] remove recent peer failed: $e');
    }
  }

  Future<void> _clearRecentPeers() async {
    final peers = List<Peer>.from(gFFI.recentPeersModel.peers);
    if (peers.isEmpty) return;
    final p = ApplePalette.of(context);
    final ok = await showDialog<bool>(
      context: context,
      barrierColor: Colors.black.withOpacity(0.35),
      builder: (ctx) => Dialog(
        backgroundColor: p.card,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppleRadius.lg),
          side: BorderSide(color: p.hairlineStrong),
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 360),
          child: Padding(
            padding: const EdgeInsets.all(22),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('清除最近连接', style: AppleText.title(p, size: 18)),
                const SizedBox(height: 8),
                Text(
                  '将清空 ${peers.length} 条最近连接记录（不会删除「我的设备」与收藏）。',
                  style: AppleText.caption(p, size: 13.5),
                ),
                const SizedBox(height: 20),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    AppleButton(
                      label: '取消',
                      style: AppleButtonStyle.subtle,
                      onPressed: () => Navigator.of(ctx).pop(false),
                    ),
                    const SizedBox(width: 8),
                    AppleButton(
                      label: '清除',
                      style: AppleButtonStyle.danger,
                      onPressed: () => Navigator.of(ctx).pop(true),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (ok != true) return;
    for (final peer in peers) {
      try {
        await bind.mainRemovePeer(id: peer.id);
      } catch (e) {
        debugPrint('[LinkDesk] clear recent peer ${peer.id} failed: $e');
      }
    }
    await bind.mainLoadRecentPeers();
    showToast('已清除最近连接记录');
  }

  Future<void> _importPeerToSmartDevices(Peer peer) async {
    final created = SmartDevice.fromPeer(
      addressOrId: peer.id,
      alias: peer.alias,
      hostname: peer.hostname,
      platform: peer.platform,
    );
    await _store.upsert(created);
    if (!mounted) return;
    setState(() {
      _selectedDeviceUid = created.uid;
      _dest = _HomeDest.deviceDetail;
    });
    showToast('已将「${created.name}」加入我的设备');
  }

  void _openEmbeddedSettings(SettingsTabKey tab) {
    if (!mounted) return;
    setState(() {
      _settingsTab = tab;
      _dest = _HomeDest.settings;
    });
  }

  void _toggleTheme() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    MyTheme.changeDarkMode(isDark ? ThemeMode.light : ThemeMode.dark);
  }

  Future<void> _openCoverPicker(
      BuildContext context, SmartDevice device) async {
    await showLinkDeskCoverPickerDialog(
      context,
      device: device,
      onSelected: (updated) async {
        await _store.upsert(updated);
        if (updated.coverMode == SmartDeviceCoverMode.customImage) {
          showToast('已更新设备封面');
        }
      },
    );
  }

  void _copyText(String value, String label) {
    if (value.trim().isEmpty) return;
    Clipboard.setData(ClipboardData(text: value.trim()));
    showToast('已复制$label');
  }

  @override
  Widget build(BuildContext context) {
    final p = ApplePalette.of(context);
    final isIncomingOnly = bind.isIncomingOnly();

    if (isIncomingOnly) {
      return GdeskDiffuseStage(
        child: AssistCenterView(
          store: _store,
          svcStopped: widget.svcStopped,
          quickInput: _quickInput,
          quickFocus: _quickFocus,
          connectingQuick: _connectingQuick,
          isIncomingOnly: true,
          onConnectRaw: _connectRaw,
          onCopyText: _copyText,
          onSaveAddressAsDevice: (addr) =>
              _openDeviceEditor(context, prefillAddress: addr),
          onToggleFavoritePeer: _toggleFavoritePeer,
          onRemoveRecentPeer: _removeRecentPeer,
          onClearRecentPeers: _clearRecentPeers,
        ),
      );
    }

    return ColoredBox(
      color: p.canvas,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildSidebar(context, p),
          Container(width: 1, color: p.hairline),
          Expanded(
            child: GdeskDiffuseStage(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _buildUnifiedTopbar(context, p),
                  _buildMacPermissionBanner(context, p),
                  Expanded(
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 140),
                      switchInCurve: Curves.easeOutCubic,
                      switchOutCurve: Curves.easeInCubic,
                      child: KeyedSubtree(
                        key: ValueKey('$_dest:${_selectedDeviceUid ?? ""}'),
                        child: _buildContent(context, p),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMacPermissionBanner(BuildContext context, ApplePalette p) {
    if (!isMacOS || bind.isOutgoingOnly()) {
      return const SizedBox.shrink();
    }
    final missingScreen = !_macCanScreenRecording;
    final missingAcc = !_macProcessTrusted;
    final missingInput = !_macCanInputMonitoring;
    if (!missingScreen && !missingAcc && !missingInput) {
      return const SizedBox.shrink();
    }

    Widget permButton({
      required String label,
      required IconData icon,
      required VoidCallback onPressed,
    }) {
      return InkWell(
        borderRadius: BorderRadius.circular(AppleRadius.sm),
        onTap: onPressed,
        child: Container(
          height: 26,
          padding: const EdgeInsets.symmetric(horizontal: 9),
          decoration: BoxDecoration(
            color: p.cardSolid,
            borderRadius: BorderRadius.circular(AppleRadius.sm),
            border: Border.all(color: p.orange.withOpacity(0.42)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 13, color: p.orange),
              const SizedBox(width: 5),
              Text(
                label,
                style: AppleText.control(
                  p,
                  size: 11.5,
                  weight: FontWeight.w600,
                  color: p.ink,
                ),
              ),
              const SizedBox(width: 2),
              Icon(Icons.open_in_new_rounded, size: 11, color: p.inkTertiary),
            ],
          ),
        ),
      );
    }

    return Container(
      margin: const EdgeInsets.fromLTRB(GdeskSpace.gutter, 2, GdeskSpace.gutter, 6),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: p.orangeSoft,
        borderRadius: BorderRadius.circular(AppleRadius.md),
        border: Border.all(color: p.orange.withOpacity(0.32)),
      ),
      child: Row(
        children: [
          Icon(Icons.privacy_tip_outlined, size: 16, color: p.orange),
          const SizedBox(width: 8),
          Expanded(
            child: Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 6,
              children: [
                Text(
                  '本机缺少被控授权：',
                  style: AppleText.control(
                    p,
                    size: 12,
                    weight: FontWeight.w600,
                    color: p.orange,
                  ),
                ),
                if (missingScreen)
                  permButton(
                    label: '开启录屏权限',
                    icon: Icons.screen_share_outlined,
                    onPressed: () {
                      bind.mainIsCanScreenRecording(prompt: true);
                      unawaited(launchUrl(Uri.parse(
                          'x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture')));
                    },
                  ),
                if (missingAcc)
                  permButton(
                    label: '开启辅助功能',
                    icon: Icons.accessibility_new_rounded,
                    onPressed: () {
                      bind.mainIsProcessTrusted(prompt: true);
                      unawaited(launchUrl(Uri.parse(
                          'x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility')));
                    },
                  ),
                if (missingInput)
                  permButton(
                    label: '开启输入监控',
                    icon: Icons.keyboard_outlined,
                    onPressed: () {
                      bind.mainIsCanInputMonitoring(prompt: true);
                      unawaited(launchUrl(Uri.parse(
                          'x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent')));
                    },
                  ),
              ],
            ),
          ),
          Tooltip(
            message: '重新检测授权状态',
            child: InkWell(
              borderRadius: BorderRadius.circular(AppleRadius.xs),
              onTap: () => _refreshMacPermissions(),
              child: Padding(
                padding: const EdgeInsets.all(4),
                child: Icon(Icons.refresh_rounded,
                    size: 15, color: p.orange),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Unified 44px Draggable Topbar (UTM × Apple HIG — eliminates empty title strip)
  // ---------------------------------------------------------------------------
  Widget _buildUnifiedTopbar(BuildContext context, ApplePalette p) {
    final devices = _store.devices;
    final selectedDevice = _selectedDeviceUid == null
        ? null
        : _store.findByUid(_selectedDeviceUid!);
    final activeSession = selectedDevice == null
        ? null
        : _activeSessions.matchDevice(selectedDevice);

    Widget leading;
    final actions = <Widget>[];

    switch (_dest) {
      case _HomeDest.deviceDetail:
        if (selectedDevice != null) {
          final probe = _store.probeFor(selectedDevice.uid);
          final probing = _store.isProbing(selectedDevice.uid);
          leading = Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Text(
                  selectedDevice.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppleText.heading(p),
                ),
              ),
              const SizedBox(width: GdeskSpace.sm),
              if (activeSession != null)
                buildLinkDeskActiveStatusBadge(p, session: activeSession)
              else
                buildLinkDeskStatusBadge(p, probe, probing),
            ],
          );
          actions.addAll([
            _TopbarIconButton(
              icon: selectedDevice.pinned
                  ? Icons.push_pin_rounded
                  : Icons.push_pin_outlined,
              tooltip: selectedDevice.pinned ? '取消置顶' : '置顶设备',
              color: selectedDevice.pinned ? p.warmAccent : p.inkSecondary,
              onTap: () => unawaited(_store.togglePin(selectedDevice.uid)),
            ),
            _TopbarIconButton(
              icon: Icons.edit_outlined,
              tooltip: '编辑设备信息',
              onTap: () => _openDeviceEditor(context, existing: selectedDevice),
            ),
            _TopbarIconButton(
              icon: Icons.delete_outline_rounded,
              tooltip: '移除设备',
              onTap: () => _confirmDeleteDevice(context, selectedDevice),
            ),
          ]);
        } else {
          leading = Text('全部设备', style: AppleText.heading(p));
        }
        break;
      case _HomeDest.allDevices:
        leading = Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('全部设备', style: AppleText.heading(p)),
            if (devices.isNotEmpty) ...[
              const SizedBox(width: GdeskSpace.sm),
              Container(
                height: 20,
                padding: const EdgeInsets.symmetric(horizontal: 7),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: p.controlFill,
                  borderRadius: BorderRadius.circular(AppleRadius.pill),
                ),
                child: Text(
                  '${devices.length}',
                  style: AppleText.mono(p, size: 11, color: p.inkSecondary),
                ),
              ),
            ],
          ],
        );
        if (devices.isNotEmpty) {
          actions.add(
            _TopbarIconButton(
              icon: Icons.refresh_rounded,
              tooltip: '刷新设备在线状态与测速',
              onTap: () => unawaited(_refreshAllDevicesStatus()),
            ),
          );
        }
        actions.add(
          PopupMenuButton<String>(
            tooltip: '备份与导入设备列表',
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
            icon: Icon(Icons.more_horiz_rounded,
                size: 16, color: p.inkSecondary),
            onSelected: (value) {
              if (value == 'export') {
                unawaited(_exportDevicesBackup());
              } else if (value == 'import') {
                unawaited(_importDevicesBackup(context));
              }
            },
            itemBuilder: (_) => [
              if (devices.isNotEmpty)
                appleMenuItem(
                  value: 'export',
                  label: '导出设备备份 (.json)',
                  icon: Icons.file_upload_outlined,
                ),
              appleMenuItem(
                value: 'import',
                label: '从备份导入设备…',
                icon: Icons.file_download_outlined,
              ),
            ],
          ),
        );
        actions.add(
          Padding(
            padding: const EdgeInsets.only(left: 4),
            child: AppleButton(
              label: '添加设备',
              icon: Icons.add_rounded,
              style: AppleButtonStyle.primary,
              compact: true,
              onPressed: () => _openDeviceEditor(context),
            ),
          ),
        );
        break;
      case _HomeDest.assist:
        leading = Text('远程协助', style: AppleText.heading(p));
        actions.add(
          _TopbarIconButton(
            icon: Icons.refresh_rounded,
            tooltip: _store.diagnosing ? '检测中…' : '刷新网络状态',
            onTap: () => unawaited(_store.diagnoseLocalNetwork()),
          ),
        );
        break;
      case _HomeDest.records:
        leading = Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('收藏与记录', style: AppleText.heading(p)),
            const SizedBox(width: GdeskSpace.md),
            AppleSegmentedControl<GdeskRecordsTab>(
              compact: true,
              selected: _recordsTab,
              onChanged: (v) => setState(() => _recordsTab = v),
              items: const [
                (value: GdeskRecordsTab.favorite, label: '收藏'),
                (value: GdeskRecordsTab.recent, label: '最近'),
                (value: GdeskRecordsTab.lan, label: '局域网'),
              ],
            ),
          ],
        );
        if (_recordsTab == GdeskRecordsTab.lan) {
          actions.add(
            _TopbarIconButton(
              icon: Icons.refresh_rounded,
              tooltip: '重新扫描局域网',
              onTap: () {
                bind.mainLoadLanPeers();
                bind.mainDiscover();
                showToast('正在扫描局域网在线设备…');
              },
            ),
          );
        } else if (_recordsTab == GdeskRecordsTab.recent) {
          actions.add(
            _TopbarIconButton(
              icon: Icons.delete_sweep_outlined,
              tooltip: '清除最近记录',
              onTap: () => unawaited(_clearRecentPeers()),
            ),
          );
        }
        break;
      case _HomeDest.settings:
        leading = Text('设置', style: AppleText.heading(p));
        break;
    }

    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onPanStart: (_) {
        if (isDesktop) windowManager.startDragging();
      },
      child: SizedBox(
        height: GdeskWindowGeometry.topbarHeight,
        child: Padding(
          padding: const EdgeInsets.only(left: GdeskSpace.gutter, right: 12),
          child: Row(
            children: [
              Expanded(child: leading),
              if (actions.isNotEmpty) ...[
                const SizedBox(width: GdeskSpace.sm),
                ...actions,
              ],
              if (!isMacOS) ...[
                Container(
                  width: 1,
                  height: 14,
                  margin: const EdgeInsets.symmetric(horizontal: 8),
                  color: p.hairline,
                ),
                _TopbarWindowControl(
                  icon: Icons.remove_rounded,
                  tooltip: '最小化',
                  onTap: () => windowManager.minimize(),
                ),
                const SizedBox(width: 2),
                _TopbarWindowControl(
                  icon: Icons.close_rounded,
                  tooltip: '关闭到托盘',
                  danger: true,
                  onTap: () => windowManager.close(),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Sidebar (216px Dimmed-Chrome Gdesk Device Tree — Zero Nested Card Clutter)
  // ---------------------------------------------------------------------------
  Widget _buildSidebar(BuildContext context, ApplePalette p) {
    final devices = _store.devices;
    final isOutgoingOnly = bind.isOutgoingOnly();
    final unmatched = _activeSessions.unmatchedSessions(devices);

    return Container(
      width: GdeskWindowGeometry.sidebarWidth,
      color: p.sidebar,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Unified draggable brand anchor (reserves 28px top clearance on macOS
          // so native traffic-light window controls never collide with Gdesk mark).
          GestureDetector(
            behavior: HitTestBehavior.translucent,
            onPanStart: (_) {
              if (isDesktop) windowManager.startDragging();
            },
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (isMacOS) const SizedBox(height: 28),
                SizedBox(
                  height: isMacOS ? 36 : GdeskWindowGeometry.topbarHeight,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    child: Row(
                      children: [
                        const AppleBrandMark(size: 22),
                        const SizedBox(width: GdeskSpace.sm),
                        Text(
                          'RustDesk',
                          style: AppleText.control(
                            p,
                            size: 14,
                            weight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),

          // Scrollable navigation tree
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(10, 4, 10, 8),
              children: [
                AppleSidebarGroupHeader(
                  label: '我的设备',
                  expanded: _devicesExpanded,
                  onToggle: () =>
                      setState(() => _devicesExpanded = !_devicesExpanded),
                  trailingAction: Tooltip(
                    message: '添加设备',
                    child: InkWell(
                      borderRadius: BorderRadius.circular(AppleRadius.xs),
                      onTap: () => _openDeviceEditor(context),
                      child: Padding(
                        padding: const EdgeInsets.all(4),
                        child: Icon(Icons.add_rounded,
                            size: 15, color: p.inkSecondary),
                      ),
                    ),
                  ),
                ),
                if (_devicesExpanded) ...[
                  for (final device in devices)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 2),
                      child: Builder(builder: (context) {
                        final activeSession =
                            _activeSessions.matchDevice(device);
                        return _SidebarDeviceRow(
                          device: device,
                          probe: _store.probeFor(device.uid),
                          activeSession: activeSession,
                          selected: _dest == _HomeDest.deviceDetail &&
                              _selectedDeviceUid == device.uid,
                          onTap: () => setState(() {
                            _selectedDeviceUid = device.uid;
                            _dest = _HomeDest.deviceDetail;
                          }),
                          onDoubleTap: () => activeSession != null
                              ? unawaited(_focusActiveSession(activeSession))
                              : _connectSmartDevice(device),
                          onFocusActive: activeSession == null
                              ? null
                              : () => unawaited(
                                  _focusActiveSession(activeSession)),
                          onDisconnectActive: activeSession == null
                              ? null
                              : () => unawaited(_disconnectActiveSession(
                                    activeSession,
                                    deviceLabel: device.name,
                                  )),
                        );
                      }),
                    ),
                  _SidebarNavItem(
                    icon: Icons.grid_view_rounded,
                    label: '全部设备',
                    count: devices.isEmpty ? null : devices.length,
                    selected: _dest == _HomeDest.allDevices,
                    onTap: () => setState(() => _dest = _HomeDest.allDevices),
                  ),
                ],
                const SizedBox(height: GdeskSpace.md),

                AppleSidebarGroupHeader(
                  label: '远程协助',
                  expanded: _assistExpanded,
                  onToggle: () =>
                      setState(() => _assistExpanded = !_assistExpanded),
                ),
                if (_assistExpanded) ...[
                  _SidebarNavItem(
                    icon: Icons.hub_outlined,
                    label: '开始协助',
                    selected: _dest == _HomeDest.assist,
                    onTap: () {
                      setState(() => _dest = _HomeDest.assist);
                      unawaited(_store.diagnoseLocalNetwork());
                    },
                  ),
                  const SizedBox(height: 2),
                  _SidebarNavItem(
                    icon: Icons.bookmarks_outlined,
                    label: '收藏与记录',
                    selected: _dest == _HomeDest.records,
                    onTap: () => setState(() => _dest = _HomeDest.records),
                  ),
                ],
              ],
            ),
          ),

          if (unmatched.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 0, 10, 8),
              child: _buildSidebarAdhocActiveCard(p, unmatched),
            ),

          // Clean borderless bottom utility strip (host ID + theme + settings)
          _buildSidebarBottomStrip(context, p, isOutgoingOnly: isOutgoingOnly),
        ],
      ),
    );
  }

  Widget _buildSidebarAdhocActiveCard(
    ApplePalette p,
    List<ActiveRemoteSession> sessions,
  ) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: p.accentSoft,
        borderRadius: BorderRadius.circular(AppleRadius.md),
        border: Border.all(color: p.accent.withOpacity(0.24)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.cast_connected_rounded, size: 12.5, color: p.accent),
              const SizedBox(width: 5),
              Text(
                '正在远控',
                style: AppleText.caption(p, size: 11).copyWith(
                  color: p.accent,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          const SizedBox(height: 5),
          for (final session in sessions.take(2))
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Row(
                children: [
                  Expanded(
                    child: InkWell(
                      onTap: () => unawaited(_focusActiveSession(session)),
                      borderRadius: BorderRadius.circular(4),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 2),
                        child: Text(
                          '${session.peerId} · ${session.formatElapsed()}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppleText.mono(
                            p,
                            size: 11.5,
                            weight: FontWeight.w500,
                            color: p.ink,
                          ),
                        ),
                      ),
                    ),
                  ),
                  Tooltip(
                    message: '显示远控窗口',
                    child: InkWell(
                      onTap: () => unawaited(_focusActiveSession(session)),
                      borderRadius: BorderRadius.circular(4),
                      child: Padding(
                        padding: const EdgeInsets.all(3),
                        child: Icon(Icons.open_in_new_rounded,
                            size: 13.5, color: p.accent),
                      ),
                    ),
                  ),
                  Tooltip(
                    message: '断开连接',
                    child: InkWell(
                      onTap: () =>
                          unawaited(_disconnectActiveSession(session)),
                      borderRadius: BorderRadius.circular(4),
                      child: Padding(
                        padding: const EdgeInsets.all(3),
                        child: Icon(Icons.power_settings_new_rounded,
                            size: 13.5, color: p.red),
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildSidebarBottomStrip(
    BuildContext context,
    ApplePalette p, {
    required bool isOutgoingOnly,
  }) {
    return Container(
      height: 44,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: p.hairline)),
      ),
      child: Row(
        children: [
          if (!isOutgoingOnly)
            Expanded(
              child: ChangeNotifierProvider.value(
                value: gFFI.serverModel,
                child: Consumer<ServerModel>(
                  builder: (context, model, _) {
                    return Obx(() {
                      final stopped = widget.svcStopped.value;
                      final svcStatus = stateGlobal.svcStatus.value;
                      final incomingCount = stateGlobal.videoConnCount.value;
                      final directOn = option2bool(kOptionDirectServer,
                          bind.mainGetOptionSync(key: kOptionDirectServer));
                      final dotColor = incomingCount > 0
                          ? p.accent
                          : (stopped
                              ? p.orange
                              : (svcStatus == SvcStatus.ready || directOn
                                  ? p.green
                                  : p.orange));
                      final idText = model.serverId.text.trim();
                      final statusLabel = incomingCount > 0
                          ? '本机被控中 ($incomingCount)'
                          : (stopped
                              ? '服务未启动'
                              : (directOn
                                  ? '直连就绪'
                                  : (svcStatus == SvcStatus.ready
                                      ? '已就绪'
                                      : '待连接')));

                      return Tooltip(
                        message: idText.isEmpty
                            ? '$statusLabel · 打开本机协助信息'
                            : '$statusLabel · 点击复制本机 ID',
                        child: MouseRegion(
                          cursor: SystemMouseCursors.click,
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () {
                              if (idText.isNotEmpty) {
                                _copyText(formatID(idText), '本机 ID');
                              } else {
                                setState(() => _dest = _HomeDest.assist);
                              }
                            },
                            child: Row(
                              children: [
                                Container(
                                  width: 6,
                                  height: 6,
                                  decoration: BoxDecoration(
                                    color: dotColor,
                                    shape: BoxShape.circle,
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(
                                    incomingCount > 0
                                        ? '被控中 ($incomingCount)'
                                        : (idText.isEmpty
                                            ? statusLabel
                                            : formatID(idText)),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: AppleText.mono(
                                      p,
                                      size: 11,
                                      color: incomingCount > 0
                                          ? p.accent
                                          : p.inkSecondary,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    });
                  },
                ),
              ),
            )
          else
            const Spacer(),
          const SizedBox(width: 4),
          _TopbarIconButton(
            icon: p.isDark
                ? Icons.light_mode_outlined
                : Icons.dark_mode_outlined,
            tooltip: p.isDark ? '切换到浅色模式' : '切换到深色模式',
            size: 26,
            iconSize: 14,
            onTap: _toggleTheme,
          ),
          if (!bind.isDisableSettings()) ...[
            const SizedBox(width: 2),
            _TopbarIconButton(
              icon: Icons.settings_outlined,
              tooltip: '设置',
              size: 26,
              iconSize: 14,
              active: _dest == _HomeDest.settings,
              onTap: () => _openEmbeddedSettings(SettingsTabKey.general),
            ),
          ],
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Main Content Router
  // ---------------------------------------------------------------------------
  Widget _buildContent(BuildContext context, ApplePalette p) {
    switch (_dest) {
      case _HomeDest.deviceDetail:
        final device = _selectedDeviceUid == null
            ? null
            : _store.findByUid(_selectedDeviceUid!);
        if (device != null) {
          final activeSession = _activeSessions.matchDevice(device);
          final activeRouteKind =
              _activeSessions.matchedRouteKind(device, activeSession);
          return DeviceWorkbenchView(
            device: device,
            probe: _store.probeFor(device.uid),
            probing: _store.isProbing(device.uid),
            connecting: _connectingDeviceUid == device.uid,
            isLocalMacOS: isMacOS,
            thumbnail: DesktopThumbnailStore.resolveCoverForDevice(device),
            activeSession: activeSession,
            activeRouteKind: activeRouteKind,
            onFocusActive: activeSession == null
                ? null
                : () => unawaited(_focusActiveSession(activeSession)),
            onDisconnectActive: activeSession == null
                ? null
                : () => unawaited(_disconnectActiveSession(
                      activeSession,
                      deviceLabel: device.name,
                    )),
            onChangeCover: () => _openCoverPicker(context, device),
            onWakeOnLan: () => unawaited(_wakeSmartDevice(device)),
            osPasswordLabel: _osPasswordSummaryForDevice(device),
            onConfigureOsPassword: () =>
                unawaited(_openOsPasswordEditor(context, device)),
            onConnect: () => _connectSmartDevice(device),
            onFileTransfer: () =>
                _connectSmartDevice(device, isFileTransfer: true),
            onTerminal: () => _connectSmartDevice(device, isTerminal: true),
            onConnectRoute: (route) =>
                _connectSmartDevice(device, forcedRoute: route),
            onRefreshProbe: () {
              _querySmartDevicesOnline();
              unawaited(_store.probeDevice(device));
            },
            onCopyTarget: _copyText,
            onUpdateDevice: (updated) => unawaited(_store.upsert(updated)),
            onTogglePin: () => unawaited(_store.togglePin(device.uid)),
            onEdit: () => _openDeviceEditor(context, existing: device),
            onDelete: () => _confirmDeleteDevice(context, device),
          );
        }
        return _buildAllDevices(context);
      case _HomeDest.allDevices:
        return _buildAllDevices(context);
      case _HomeDest.assist:
        return AssistCenterView(
          store: _store,
          svcStopped: widget.svcStopped,
          quickInput: _quickInput,
          quickFocus: _quickFocus,
          connectingQuick: _connectingQuick,
          isIncomingOnly: false,
          showHeader: false,
          activeSessions: _activeSessions.sessions,
          onFocusActiveSession: (s) => unawaited(_focusActiveSession(s)),
          onDisconnectActiveSession: (s) {
            final matched = _store.findByAnyAddress(s.peerId);
            unawaited(_disconnectActiveSession(
              s,
              deviceLabel: matched?.name ?? s.peerId,
            ));
          },
          onConnectRaw: _connectRaw,
          onCopyText: _copyText,
          onSaveAddressAsDevice: (addr) =>
              _openDeviceEditor(context, prefillAddress: addr),
          onToggleFavoritePeer: _toggleFavoritePeer,
          onRemoveRecentPeer: _removeRecentPeer,
          onClearRecentPeers: _clearRecentPeers,
        );
      case _HomeDest.records:
        return _buildRecordsView(context, p);
      case _HomeDest.settings:
        return DesktopSettingPage(
          initialTabkey: _settingsTab,
          embedded: true,
        );
    }
  }

  Widget _buildAllDevices(BuildContext context) {
    return AllDevicesView(
      devices: _store.devices,
      store: _store,
      connectingDeviceUid: _connectingDeviceUid,
      importCandidates: _collectImportCandidates(),
      systemError: widget.systemError,
      showHeader: false,
      onSelectDevice: (d) => setState(() {
        _selectedDeviceUid = d.uid;
        _dest = _HomeDest.deviceDetail;
      }),
      activeSessionForDevice: (d) => _activeSessions.matchDevice(d),
      onFocusDevice: (d) {
        final active = _activeSessions.matchDevice(d);
        if (active != null) {
          unawaited(_focusActiveSession(active));
        } else {
          unawaited(_connectSmartDevice(d));
        }
      },
      onDisconnectDevice: (d) {
        final active = _activeSessions.matchDevice(d);
        if (active != null) {
          unawaited(_disconnectActiveSession(active, deviceLabel: d.name));
        }
      },
      onConnectDevice: (d) => _connectSmartDevice(d),
      onFileTransferDevice: (d) =>
          _connectSmartDevice(d, isFileTransfer: true),
      onTerminalDevice: (d) => _connectSmartDevice(d, isTerminal: true),
      onWakeOnLanDevice: (d) => unawaited(_wakeSmartDevice(d)),
      onConnectRoute: (d, r) => _connectSmartDevice(d, forcedRoute: r),
      onTogglePin: (d) => unawaited(_store.togglePin(d.uid)),
      onEditDevice: (d) => _openDeviceEditor(context, existing: d),
      onDeleteDevice: (d) => _confirmDeleteDevice(context, d),
      onAddDevice: () => _openDeviceEditor(context),
      onImportPeer: (peer) => unawaited(_importPeerToSmartDevices(peer)),
      onGoAssist: () {
        setState(() => _dest = _HomeDest.assist);
        unawaited(_store.diagnoseLocalNetwork());
      },
      onRefreshAll: () => unawaited(_refreshAllDevicesStatus()),
    );
  }

  // ---------------------------------------------------------------------------
  // Favorites & Records (Native Gdesk Warm Champagne List View)
  // ---------------------------------------------------------------------------
  Widget _buildRecordsView(BuildContext context, ApplePalette p) {
    return GdeskRecordsListView(
      tab: _recordsTab,
      isSavedDevice: (peerId) => _store.findByAnyAddress(peerId) != null,
      activeSessionForPeer: (peerId) => _activeSessions.matchPeerId(peerId),
      onConnectPeer: (peer) => _connectRaw(peer.id),
      onFocusActiveSession: (s) => unawaited(_focusActiveSession(s)),
      onToggleFavorite: _toggleFavoritePeer,
      onImportPeer: (peer) => unawaited(_importPeerToSmartDevices(peer)),
      onRemoveRecent: _removeRecentPeer,
      onGoAssist: () {
        setState(() => _dest = _HomeDest.assist);
        unawaited(_store.diagnoseLocalNetwork());
      },
      onRefreshLan: () {
        bind.mainLoadLanPeers();
        bind.mainDiscover();
        showToast('正在扫描局域网在线设备…');
      },
    );
  }

  // ---------------------------------------------------------------------------
  // Add / Edit Device Sheet
  // ---------------------------------------------------------------------------
  Future<void> _openDeviceEditor(
    BuildContext context, {
    SmartDevice? existing,
    String? prefillAddress,
  }) async {
    final device = await showLinkDeskDeviceEditorDialog(
      context,
      existing: existing,
      prefillAddress: prefillAddress,
    );
    if (device == null) return;
    unawaited(_store.upsert(device));
    _querySmartDevicesOnline();
    if (mounted) {
      setState(() {
        _selectedDeviceUid = device.uid;
        _dest = _HomeDest.deviceDetail;
      });
    }
    showToast(existing == null ? '已添加「${device.name}」' : '已更新「${device.name}」');
  }

  Future<void> _confirmDeleteDevice(
      BuildContext context, SmartDevice device) async {
    final ok = await showLinkDeskDeleteDeviceDialog(context, device);
    if (ok) {
      await _store.remove(device.uid);
      showToast('已移除「${device.name}」');
    }
  }
}

class _SidebarDeviceRow extends StatefulWidget {
  const _SidebarDeviceRow({
    required this.device,
    required this.probe,
    required this.selected,
    required this.onTap,
    required this.onDoubleTap,
    this.activeSession,
    this.onFocusActive,
    this.onDisconnectActive,
  });

  final SmartDevice device;
  final DeviceProbeSummary? probe;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback onDoubleTap;
  final ActiveRemoteSession? activeSession;
  final VoidCallback? onFocusActive;
  final VoidCallback? onDisconnectActive;

  @override
  State<_SidebarDeviceRow> createState() => _SidebarDeviceRowState();
}

class _SidebarDeviceRowState extends State<_SidebarDeviceRow> {
  bool _hovered = false;

  Future<void> _showActiveContextMenu(Offset globalPosition) async {
    if (widget.activeSession == null) return;
    final overlay =
        Overlay.of(context).context.findRenderObject() as RenderBox?;
    if (overlay == null) return;
    final choice = await showMenu<String>(
      context: context,
      position: RelativeRect.fromRect(
        globalPosition & const Size(1, 1),
        Offset.zero & overlay.size,
      ),
      items: [
        appleMenuItem(
          value: 'focus',
          label: '显示远控窗口',
          icon: Icons.open_in_new_rounded,
        ),
        if (widget.onDisconnectActive != null)
          appleMenuItem(
            value: 'disconnect',
            label: '断开连接',
            icon: Icons.power_settings_new_rounded,
            danger: true,
          ),
      ],
    );
    if (choice == 'focus') {
      widget.onFocusActive?.call();
    } else if (choice == 'disconnect') {
      widget.onDisconnectActive?.call();
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = ApplePalette.of(context);
    final isControlling = widget.activeSession != null;
    final bg = widget.selected
        ? p.selectedFill
        : (_hovered ? p.controlFill : Colors.transparent);
    final fg = widget.selected ? p.ink : p.inkSecondary;
    final dotColor = isControlling
        ? p.accent
        : linkDeskDeviceDotColor(p, widget.probe);
    final best = widget.probe?.bestRoute;
    final msText = (best != null && best.reachable && best.latencyMs != null)
        ? '${best.latencyMs}ms'
        : null;

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        onTap: widget.onTap,
        onDoubleTap: widget.onDoubleTap,
        onSecondaryTapDown: isControlling
            ? (details) => unawaited(
                _showActiveContextMenu(details.globalPosition))
            : null,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          height: 32,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(AppleRadius.sm),
          ),
          child: Row(
            children: [
              Container(
                width: 6,
                height: 6,
                decoration: BoxDecoration(
                  color: dotColor,
                  shape: BoxShape.circle,
                  boxShadow: isControlling
                      ? [
                          BoxShadow(
                            color: p.accent.withOpacity(0.45),
                            blurRadius: 4,
                          ),
                        ]
                      : null,
                ),
              ),
              const SizedBox(width: 8),
              Icon(
                linkDeskPlatformIcon(widget.device.platform),
                size: 15,
                color: widget.selected ? p.ink : p.inkSecondary,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  widget.device.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppleText.control(
                    p,
                    size: 13,
                    weight: (widget.selected || isControlling)
                        ? FontWeight.w600
                        : FontWeight.w400,
                    color: fg,
                  ),
                ),
              ),
              if (isControlling) ...[
                const SizedBox(width: 4),
                Tooltip(
                  message: '正在远控（右键可断开，双击切回画面）',
                  child: Container(
                    height: 18,
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: p.accentSoft,
                      borderRadius: BorderRadius.circular(5),
                    ),
                    child: Text(
                      '远控中',
                      style: AppleText.control(
                        p,
                        size: 10,
                        weight: FontWeight.w600,
                        color: p.accent,
                      ),
                    ),
                  ),
                ),
              ] else if (msText != null) ...[
                const SizedBox(width: 4),
                Text(
                  msText,
                  style: AppleText.mono(
                    p,
                    size: 11,
                    color: p.inkTertiary,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _SidebarNavItem extends StatefulWidget {
  const _SidebarNavItem({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
    this.count,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final int? count;

  @override
  State<_SidebarNavItem> createState() => _SidebarNavItemState();
}

class _SidebarNavItemState extends State<_SidebarNavItem> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final p = ApplePalette.of(context);
    final bg = widget.selected
        ? p.selectedFill
        : (_hovered ? p.controlFill : Colors.transparent);
    final fg = widget.selected ? p.ink : p.inkSecondary;

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          height: 32,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(AppleRadius.sm),
          ),
          child: Row(
            children: [
              Icon(widget.icon,
                  size: 15, color: widget.selected ? p.ink : p.inkSecondary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  widget.label,
                  style: AppleText.control(
                    p,
                    size: 13,
                    weight:
                        widget.selected ? FontWeight.w600 : FontWeight.w400,
                    color: fg,
                  ),
                ),
              ),
              if (widget.count != null)
                Text(
                  '${widget.count}',
                  style: AppleText.mono(
                    p,
                    size: 11,
                    color: p.inkTertiary,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TopbarIconButton extends StatefulWidget {
  const _TopbarIconButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.color,
    this.active = false,
    this.size = 28,
    this.iconSize = 15,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final Color? color;
  final bool active;
  final double size;
  final double iconSize;

  @override
  State<_TopbarIconButton> createState() => _TopbarIconButtonState();
}

class _TopbarIconButtonState extends State<_TopbarIconButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final p = ApplePalette.of(context);
    final bg = widget.active
        ? p.selectedFill
        : (_hovered ? p.controlFill : Colors.transparent);
    final fg = widget.color ??
        (widget.active || _hovered ? p.ink : p.inkSecondary);
    return Tooltip(
      message: widget.tooltip,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 120),
            width: widget.size,
            height: widget.size,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(AppleRadius.xs),
            ),
            child: Icon(widget.icon, size: widget.iconSize, color: fg),
          ),
        ),
      ),
    );
  }
}

class _TopbarWindowControl extends StatefulWidget {
  const _TopbarWindowControl({
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.danger = false,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final bool danger;

  @override
  State<_TopbarWindowControl> createState() => _TopbarWindowControlState();
}

class _TopbarWindowControlState extends State<_TopbarWindowControl> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final p = ApplePalette.of(context);
    final bg = _hovered
        ? (widget.danger ? p.red : p.controlFill)
        : Colors.transparent;
    final fg = _hovered
        ? (widget.danger ? Colors.white : p.ink)
        : p.inkSecondary;
    return Tooltip(
      message: widget.tooltip,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 110),
            width: 28,
            height: 28,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(AppleRadius.xs),
            ),
            child: Icon(widget.icon, size: 15, color: fg),
          ),
        ),
      ),
    );
  }
}
