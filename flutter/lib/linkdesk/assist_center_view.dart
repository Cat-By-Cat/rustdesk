import 'dart:async';

import 'package:flutter/cupertino.dart';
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
import 'package:get/get.dart';
import 'package:provider/provider.dart';

import 'active_remote_sessions.dart';
import 'apple_theme.dart';
import 'smart_device_store.dart';

/// UU-inspired, Apple HIG dual-card Remote Assist center:
/// 1) "本设备": Direct IP switch, large tabular ID, verification method dropdown,
///    password reveal/refresh, one-click Copy & Share, and local LAN/Tailscale IPs.
/// 2) "远控伙伴设备": Smart-classified ID/IP input + compact recent connection chips
///    with star-to-favorite and one-click removal.
class AssistCenterView extends StatefulWidget {
  const AssistCenterView({
    super.key,
    required this.store,
    required this.svcStopped,
    required this.quickInput,
    required this.quickFocus,
    required this.connectingQuick,
    required this.isIncomingOnly,
    required this.onConnectRaw,
    required this.onCopyText,
    required this.onSaveAddressAsDevice,
    required this.onToggleFavoritePeer,
    required this.onRemoveRecentPeer,
    required this.onClearRecentPeers,
    this.activeSessions = const <ActiveRemoteSession>[],
    this.onFocusActiveSession,
    this.onDisconnectActiveSession,
    this.showHeader = true,
  });

  final SmartDeviceStore store;
  final RxBool svcStopped;
  final TextEditingController quickInput;
  final FocusNode quickFocus;
  final bool connectingQuick;
  final bool isIncomingOnly;
  final Future<void> Function(
    String target, {
    bool isFileTransfer,
    bool isTerminal,
    String loginMethod,
    String? password,
  }) onConnectRaw;
  final void Function(String value, String label) onCopyText;
  final ValueChanged<String> onSaveAddressAsDevice;
  final Future<void> Function(String peerId, bool currentlyFav)
      onToggleFavoritePeer;
  final Future<void> Function(String peerId) onRemoveRecentPeer;
  final Future<void> Function() onClearRecentPeers;
  final List<ActiveRemoteSession> activeSessions;
  final ValueChanged<ActiveRemoteSession>? onFocusActiveSession;
  final ValueChanged<ActiveRemoteSession>? onDisconnectActiveSession;
  final bool showHeader;

  @override
  State<AssistCenterView> createState() => _AssistCenterViewState();
}

class _AssistCenterViewState extends State<AssistCenterView> {
  bool _passwordVisible = false;
  String? _detectedPassword;
  String _detectedTarget = '';
  bool _applyingSmartPaste = false;

  @override
  void initState() {
    super.initState();
    widget.quickInput.addListener(_onQuickInputChanged);
  }

  @override
  void dispose() {
    widget.quickInput.removeListener(_onQuickInputChanged);
    super.dispose();
  }

  void _onQuickInputChanged() {
    if (_applyingSmartPaste) return;
    final raw = widget.quickInput.text;
    final parsed = SmartRouteClassifier.parseShareCredentials(raw);
    if (parsed != null) {
      _applyParsedCredentials(parsed);
      return;
    }
    if (_detectedPassword != null &&
        SmartRouteClassifier.normalizeInput(raw) != _detectedTarget) {
      setState(() {
        _detectedPassword = null;
        _detectedTarget = '';
      });
    }
  }

  void _applyParsedCredentials(ParsedShareCredentials parsed) {
    _applyingSmartPaste = true;
    widget.quickInput.value = TextEditingValue(
      text: parsed.target,
      selection: TextSelection.collapsed(offset: parsed.target.length),
    );
    _applyingSmartPaste = false;
    setState(() {
      _detectedPassword = parsed.password;
      _detectedTarget = SmartRouteClassifier.normalizeInput(parsed.target);
    });
    if (parsed.password != null) {
      showToast('已智能识别地址与密码，可直接点击连接');
    } else {
      showToast('已提取设备地址：${parsed.target}');
    }
  }

  Future<void> _pasteFromClipboard() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final raw = data?.text?.trim() ?? '';
    if (raw.isEmpty) {
      showToast('剪贴板为空');
      return;
    }
    final parsed = SmartRouteClassifier.parseShareCredentials(raw);
    if (parsed != null) {
      _applyParsedCredentials(parsed);
      return;
    }
    final cleaned = SmartRouteClassifier.normalizeInput(raw);
    widget.quickInput.value = TextEditingValue(
      text: cleaned,
      selection: TextSelection.collapsed(offset: cleaned.length),
    );
    widget.quickFocus.requestFocus();
  }

  Future<void> _submitQuickConnect({
    bool isFileTransfer = false,
    bool isTerminal = false,
  }) async {
    final raw = widget.quickInput.text;
    final parsed = SmartRouteClassifier.parseShareCredentials(raw);
    if (parsed != null) {
      _applyParsedCredentials(parsed);
    }
    final target = widget.quickInput.text;
    final normalized = SmartRouteClassifier.normalizeInput(target);
    final pwd = (_detectedPassword != null && normalized == _detectedTarget)
        ? _detectedPassword
        : null;
    await widget.onConnectRaw(
      target,
      isFileTransfer: isFileTransfer,
      isTerminal: isTerminal,
      password: pwd,
    );
  }

  String _verificationLabel(String method) {
    switch (method) {
      case kUseTemporaryPassword:
        return '仅使用临时密码';
      case kUsePermanentPassword:
        return '仅使用固定密码';
      default:
        return '临时与固定密码';
    }
  }

  String? _classifyInputBadge(String raw) {
    final cleaned = SmartRouteClassifier.normalizeInput(raw);
    if (cleaned.isEmpty) return null;
    if (SmartRouteClassifier.isIpv4Target(cleaned)) {
      final kind = SmartRouteClassifier.classifyAddress(cleaned);
      return kind == SmartRouteKind.tailscale ? 'Tailscale' : '局域网直连';
    }
    if (SmartRouteClassifier.isRustDeskId(cleaned)) {
      return 'RustDesk ID';
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final p = ApplePalette.of(context);
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 744),
        child: ListView(
          padding: EdgeInsets.fromLTRB(
            GdeskSpace.gutter,
            widget.showHeader ? GdeskSpace.xxl : GdeskSpace.lg,
            GdeskSpace.gutter,
            GdeskSpace.xxl,
          ),
          children: [
            if (widget.showHeader) ...[
              Row(
                children: [
                  Text('远程协助', style: AppleText.title(p, size: 20)),
                  const Spacer(),
                  AppleButton(
                    label: widget.store.diagnosing ? '检测中…' : '刷新网络',
                    icon: Icons.refresh_rounded,
                    style: AppleButtonStyle.subtle,
                    compact: true,
                    loading: widget.store.diagnosing,
                    onPressed: () =>
                        unawaited(widget.store.diagnoseLocalNetwork()),
                  ),
                ],
              ),
              const SizedBox(height: GdeskSpace.lg),
            ],

            // Active outgoing sessions banner (shown only while controlling)
            if (widget.activeSessions.isNotEmpty) ...[
              _buildActiveSessionsCard(p),
              const SizedBox(height: GdeskSpace.lg),
            ],

            // Card 1: This Device (Host credentials + verification + local direct IPs)
            if (!bind.isOutgoingOnly()) ...[
              _buildThisDeviceCard(context, p),
              const SizedBox(height: GdeskSpace.lg),
            ],

            // Card 2: Connect to Partner Device + Recent Connection Chips
            if (!widget.isIncomingOnly) _buildPartnerConnectCard(context, p),
          ],
        ),
      ),
    );
  }

  Widget _buildActiveSessionsCard(ApplePalette p) {
    final sessions = widget.activeSessions;
    return AppleSurfaceCard(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 13, 18, 11),
            child: Row(
              children: [
                Icon(Icons.cast_connected_rounded, size: 16, color: p.accent),
                const SizedBox(width: 8),
                Text(
                  '正在进行的远控',
                  style: AppleText.body(p, size: 14.5, weight: FontWeight.w600),
                ),
                const SizedBox(width: 8),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 7, vertical: 1.5),
                  decoration: BoxDecoration(
                    color: p.accentSoft,
                    borderRadius: BorderRadius.circular(AppleRadius.pill),
                  ),
                  child: Text(
                    '${sessions.length}',
                    style: AppleText.mono(p, size: 11.5, color: p.accent),
                  ),
                ),
              ],
            ),
          ),
          for (var i = 0; i < sessions.length; i++) ...[
            Divider(height: 1, color: p.hairline),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
              child: Row(
                children: [
                  Container(
                    width: 7,
                    height: 7,
                    decoration: BoxDecoration(
                      color: p.green,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Row(
                      children: [
                        Flexible(
                          child: Text(
                            sessions[i].peerId,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppleText.mono(
                              p,
                              size: 13,
                              weight: FontWeight.w600,
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Text(
                          '远控中 · ${sessions[i].formatElapsed()}',
                          style: AppleText.caption(p, size: 12).copyWith(
                            color: p.accent,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (widget.onFocusActiveSession != null)
                    AppleButton(
                      label: '显示远控窗口',
                      icon: Icons.open_in_new_rounded,
                      style: AppleButtonStyle.primary,
                      compact: true,
                      onPressed: () =>
                          widget.onFocusActiveSession!(sessions[i]),
                    ),
                  if (widget.onDisconnectActiveSession != null) ...[
                    const SizedBox(width: 8),
                    AppleButton(
                      label: '断开连接',
                      icon: Icons.power_settings_new_rounded,
                      style: AppleButtonStyle.danger,
                      compact: true,
                      onPressed: () =>
                          widget.onDisconnectActiveSession!(sessions[i]),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildThisDeviceCard(BuildContext context, ApplePalette p) {
    return ChangeNotifierProvider.value(
      value: gFFI.serverModel,
      child: Consumer<ServerModel>(
        builder: (context, model, _) {
          final directOn = option2bool(kOptionDirectServer,
              bind.mainGetOptionSync(key: kOptionDirectServer));
          final directPortRaw =
              bind.mainGetOptionSync(key: kOptionDirectAccessPort).trim();
          final directPort = directPortRaw.isEmpty ? '21118' : directPortRaw;
          final diag = widget.store.diagnosis;
          final showOneTime = model.approveMode != 'click' &&
              model.verificationMethod != kUsePermanentPassword;
          final rawId = model.serverId.text.trim();
          final displayId = rawId.isEmpty ? '—' : formatID(rawId);
          final passwdText = model.serverPasswd.text.trim();
          final shareText = SmartRouteClassifier.formatShareCredentials(
            id: displayId == '—' ? '' : displayId,
            password: showOneTime ? passwdText : '',
            lanIps: diag?.lanIps ?? const [],
            tailscaleIps: diag?.tailscaleIps ?? const [],
            directEnabled: directOn,
          );

          return AppleSurfaceCard(
            padding: EdgeInsets.zero,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Header: "本设备" + Service status + "允许 IP 直连" switch
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 16, 18, 14),
                  child: Obx(() {
                    final stopped = widget.svcStopped.value;
                    final svcStatus = stateGlobal.svcStatus.value;
                    final incomingCount = stateGlobal.videoConnCount.value;
                    final ready = !stopped &&
                        (svcStatus == SvcStatus.ready || directOn);
                    return Row(
                      children: [
                        Text(
                          '本设备',
                          style: AppleText.body(p,
                              size: 15.5, weight: FontWeight.w600),
                        ),
                        const SizedBox(width: 10),
                        if (incomingCount > 0)
                          AppleStatusBadge(
                            label: '本机被控中 ($incomingCount)',
                            color: p.accent,
                            background: p.accentSoft,
                          )
                        else
                          AppleStatusBadge(
                            label: stopped
                                ? '服务未启动'
                                : (ready ? '可被连接' : '仅局域网待命'),
                            color: stopped
                                ? p.orange
                                : (ready ? p.green : p.inkSecondary),
                            background: stopped
                                ? p.orangeSoft
                                : (ready ? p.greenSoft : p.controlFill),
                          ),
                        if (stopped) ...[
                          const SizedBox(width: 8),
                          AppleButton(
                            label: '启动服务',
                            style: AppleButtonStyle.primary,
                            compact: true,
                            onPressed: () => start_service(true),
                          ),
                        ],
                        const Spacer(),
                        Text(
                          '允许 IP 直连',
                          style: AppleText.caption(p, size: 12.5)
                              .copyWith(color: p.ink),
                        ),
                        const SizedBox(width: 6),
                        Transform.scale(
                          scale: 0.82,
                          child: CupertinoSwitch(
                            value: directOn,
                            activeColor: p.accent,
                            onChanged: (v) async {
                              await bind.mainSetOption(
                                key: kOptionDirectServer,
                                value: bool2option(kOptionDirectServer, v),
                              );
                              if (mounted) setState(() {});
                            },
                          ),
                        ),
                      ],
                    );
                  }),
                ),
                Divider(height: 1, color: p.hairline),

                // Main credential row (ID left, verification & password right)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final wide = constraints.maxWidth >= 560;
                      final idColumn = Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('本设备 ID',
                              style: AppleText.caption(p, size: 12.5)),
                          const SizedBox(height: 8),
                          MouseRegion(
                            cursor: rawId.isNotEmpty
                                ? SystemMouseCursors.click
                                : SystemMouseCursors.basic,
                            child: GestureDetector(
                              onTap: rawId.isNotEmpty
                                  ? () => widget.onCopyText(displayId, '本机 ID')
                                  : null,
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  SelectableText(
                                    displayId,
                                    style: AppleText.mono(
                                      p,
                                      size: 24,
                                      weight: FontWeight.w700,
                                    ).copyWith(letterSpacing: 0.8),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '直连端口 $directPort',
                            style: AppleText.caption(p, size: 11.5),
                          ),
                        ],
                      );

                      final pwdColumn = Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text('验证方式：',
                                  style: AppleText.caption(p, size: 12.5)),
                              PopupMenuButton<String>(
                                tooltip: '切换密码验证方式',
                                initialValue: model.verificationMethod,
                                onSelected: (method) async {
                                  await model.setVerificationMethod(method);
                                  if (mounted) setState(() {});
                                },
                                itemBuilder: (_) => [
                                  appleMenuItem(
                                    value: kUseTemporaryPassword,
                                    label: '仅使用临时密码',
                                    selected: model.verificationMethod ==
                                        kUseTemporaryPassword,
                                  ),
                                  appleMenuItem(
                                    value: kUsePermanentPassword,
                                    label: '仅使用固定密码',
                                    selected: model.verificationMethod ==
                                        kUsePermanentPassword,
                                  ),
                                  appleMenuItem(
                                    value: kUseBothPasswords,
                                    label: '临时与固定密码均可',
                                    selected: model.verificationMethod ==
                                        kUseBothPasswords,
                                  ),
                                ],
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 4, vertical: 2),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(
                                        _verificationLabel(
                                            model.verificationMethod),
                                        style: AppleText.body(
                                          p,
                                          size: 12.5,
                                          weight: FontWeight.w500,
                                        ).copyWith(color: p.ink),
                                      ),
                                      const SizedBox(width: 2),
                                      Icon(Icons.keyboard_arrow_down_rounded,
                                          size: 16, color: p.inkSecondary),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  showOneTime
                                      ? (_passwordVisible
                                          ? (passwdText.isEmpty
                                              ? '生成中…'
                                              : passwdText)
                                          : '•' *
                                              (passwdText.isEmpty
                                                  ? 6
                                                  : passwdText.length
                                                      .clamp(6, 10)))
                                      : (model.approveMode == 'click'
                                          ? '由本机手动确认'
                                          : '使用固定密码验证'),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: AppleText.mono(
                                    p,
                                    size: showOneTime ? 20 : 14,
                                    weight: FontWeight.w600,
                                    color: showOneTime ? p.ink : p.inkSecondary,
                                  ),
                                ),
                              ),
                              if (showOneTime) ...[
                                Tooltip(
                                  message: _passwordVisible ? '隐藏密码' : '显示密码',
                                  child: IconButton(
                                    iconSize: 17,
                                    splashRadius: 16,
                                    padding: const EdgeInsets.all(4),
                                    constraints: const BoxConstraints(
                                        minWidth: 30, minHeight: 30),
                                    onPressed: () => setState(() =>
                                        _passwordVisible = !_passwordVisible),
                                    icon: Icon(
                                      _passwordVisible
                                          ? Icons.visibility_off_outlined
                                          : Icons.visibility_outlined,
                                      color: p.inkSecondary,
                                    ),
                                  ),
                                ),
                                Tooltip(
                                  message: '刷新临时密码',
                                  child: IconButton(
                                    iconSize: 17,
                                    splashRadius: 16,
                                    padding: const EdgeInsets.all(4),
                                    constraints: const BoxConstraints(
                                        minWidth: 30, minHeight: 30),
                                    onPressed: () {
                                      bind.mainUpdateTemporaryPassword();
                                      showToast('已刷新临时密码');
                                    },
                                    icon: Icon(Icons.refresh_rounded,
                                        color: p.inkSecondary),
                                  ),
                                ),
                              ],
                              if (!bind.isDisableSettings())
                                Tooltip(
                                  message: '安全与密码设置',
                                  child: IconButton(
                                    iconSize: 17,
                                    splashRadius: 16,
                                    padding: const EdgeInsets.all(4),
                                    constraints: const BoxConstraints(
                                        minWidth: 30, minHeight: 30),
                                    onPressed: () => DesktopSettingPage
                                        .switch2page(SettingsTabKey.safety),
                                    icon: Icon(Icons.settings_outlined,
                                        color: p.inkSecondary),
                                  ),
                                ),
                              const SizedBox(width: 6),
                              AppleButton(
                                label: '复制并分享',
                                icon: Icons.copy_rounded,
                                style: AppleButtonStyle.secondary,
                                compact: true,
                                onPressed: shareText.isEmpty
                                    ? null
                                    : () => widget.onCopyText(
                                        shareText, '本机连接信息'),
                              ),
                            ],
                          ),
                        ],
                      );

                      if (wide) {
                        return Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(flex: 4, child: idColumn),
                            Container(
                              width: 1,
                              height: 70,
                              margin:
                                  const EdgeInsets.symmetric(horizontal: 20),
                              color: p.hairline,
                            ),
                            Expanded(flex: 6, child: pwdColumn),
                          ],
                        );
                      }
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          idColumn,
                          const SizedBox(height: 16),
                          Divider(height: 1, color: p.hairline),
                          const SizedBox(height: 14),
                          pwdColumn,
                        ],
                      );
                    },
                  ),
                ),

                // Compact local direct-IP & Fake-IP health strip
                Divider(height: 1, color: p.hairline),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 14,
                        runSpacing: 8,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          _buildAddressGroup(
                            p,
                            label: '局域网',
                            ips: diag?.lanIps ?? const [],
                            emptyText: '未检测到',
                            copyLabel: '局域网 IP',
                          ),
                          _buildAddressGroup(
                            p,
                            label: 'Tailscale',
                            ips: diag?.tailscaleIps ?? const [],
                            emptyText: '未启用',
                            copyLabel: 'Tailscale IP',
                          ),
                        ],
                      ),
                      if (diag?.fakeIpDetected == true) ...[
                        const SizedBox(height: 10),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 11, vertical: 8),
                          decoration: BoxDecoration(
                            color: p.orangeSoft,
                            borderRadius: BorderRadius.circular(AppleRadius.sm),
                          ),
                          child: Row(
                            children: [
                              Icon(Icons.info_outline_rounded,
                                  size: 15, color: p.orange),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  '检测到代理虚拟 IP（${diag?.rendezvousResolvedIp}），公共 ID 中继可能受影响，建议优先使用局域网或 Tailscale 直连。',
                                  style: AppleText.caption(p, size: 12)
                                      .copyWith(color: p.ink),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildAddressGroup(
    ApplePalette p, {
    required String label,
    required List<String> ips,
    required String emptyText,
    required String copyLabel,
  }) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text('$label：', style: AppleText.caption(p, size: 12)),
        if (ips.isEmpty)
          Text(emptyText,
              style: AppleText.caption(p, size: 12)
                  .copyWith(color: p.inkTertiary))
        else
          Wrap(
            spacing: 6,
            children: ips.take(2).map((ip) {
              return InkWell(
                borderRadius: BorderRadius.circular(AppleRadius.pill),
                onTap: () => widget.onCopyText(ip, copyLabel),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 9, vertical: 3.5),
                  decoration: BoxDecoration(
                    color: p.controlFill,
                    borderRadius: BorderRadius.circular(AppleRadius.pill),
                    border: Border.all(color: p.hairline),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(ip, style: AppleText.mono(p, size: 11.5)),
                      const SizedBox(width: 5),
                      Icon(Icons.copy_rounded, size: 11, color: p.inkTertiary),
                    ],
                  ),
                ),
              );
            }).toList(),
          ),
      ],
    );
  }

  Widget _buildPartnerConnectCard(BuildContext context, ApplePalette p) {
    return AppleSurfaceCard(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 14),
            child: Text(
              '远控伙伴设备',
              style: AppleText.body(p, size: 15.5, weight: FontWeight.w600),
            ),
          ),
          Divider(height: 1, color: p.hairline),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('伙伴的设备地址或 ID',
                    style: AppleText.caption(p, size: 12.5)),
                const SizedBox(height: 8),
                ValueListenableBuilder<TextEditingValue>(
                  valueListenable: widget.quickInput,
                  builder: (context, value, _) {
                    final badge = _classifyInputBadge(value.text);
                    return Row(
                      children: [
                        Expanded(
                          child: Container(
                            height: 40,
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            decoration: BoxDecoration(
                              color: p.controlFill,
                              borderRadius:
                                  BorderRadius.circular(AppleRadius.sm + 1),
                              border: Border.all(color: p.hairline),
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: TextField(
                                    controller: widget.quickInput,
                                    focusNode: widget.quickFocus,
                                    style: AppleText.mono(p, size: 14.5),
                                    decoration: InputDecoration(
                                      isDense: true,
                                      filled: false,
                                      border: InputBorder.none,
                                      enabledBorder: InputBorder.none,
                                      focusedBorder: InputBorder.none,
                                      contentPadding:
                                          const EdgeInsets.symmetric(
                                              vertical: 8),
                                      hintText:
                                          '例如 192.168.1.20 / 100.64.0.20 / 102345678',
                                      hintStyle:
                                          AppleText.caption(p, size: 13),
                                    ),
                                    onSubmitted: (_) =>
                                        unawaited(_submitQuickConnect()),
                                  ),
                                ),
                                Tooltip(
                                  message: '从剪贴板智能粘贴（支持整段 ID + 密码）',
                                  child: IconButton(
                                    iconSize: 16,
                                    splashRadius: 15,
                                    padding: EdgeInsets.zero,
                                    constraints: const BoxConstraints(
                                        minWidth: 28, minHeight: 28),
                                    onPressed: () =>
                                        unawaited(_pasteFromClipboard()),
                                    icon: Icon(Icons.content_paste_go_rounded,
                                        color: p.inkSecondary),
                                  ),
                                ),
                                if (badge != null) ...[
                                  const SizedBox(width: 4),
                                  AppleStatusBadge(
                                    label: badge,
                                    color: badge == '局域网直连'
                                        ? p.green
                                        : (badge == 'Tailscale'
                                            ? p.accent
                                            : p.inkSecondary),
                                    showDot: false,
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        AppleButton(
                          label: '连接',
                          icon: Icons.arrow_forward_rounded,
                          style: AppleButtonStyle.primary,
                          loading: widget.connectingQuick,
                          onPressed: () => unawaited(_submitQuickConnect()),
                        ),
                        const SizedBox(width: 8),
                        Tooltip(
                          message: '文件传输',
                          child: AppleButton(
                            label: '',
                            icon: Icons.folder_outlined,
                            style: AppleButtonStyle.secondary,
                            onPressed: () => unawaited(
                                _submitQuickConnect(isFileTransfer: true)),
                          ),
                        ),
                        const SizedBox(width: 4),
                        PopupMenuButton<String>(
                          tooltip: '更多连接方式',
                          padding: EdgeInsets.zero,
                          icon: Icon(Icons.more_horiz_rounded,
                              size: 18, color: p.inkSecondary),
                          onSelected: (v) {
                            if (v == 'save') {
                              widget.onSaveAddressAsDevice(
                                  widget.quickInput.text);
                            } else if (v == 'approval') {
                              widget.onConnectRaw(
                                widget.quickInput.text,
                                loginMethod: 'request-approval',
                              );
                            } else if (v == 'terminal') {
                              unawaited(_submitQuickConnect(isTerminal: true));
                            }
                          },
                          itemBuilder: (_) => [
                            appleMenuItem(
                              value: 'save',
                              label: '保存到我的设备',
                              icon: Icons.bookmark_add_outlined,
                            ),
                            appleMenuItem(
                              value: 'approval',
                              label: '请求对方手动确认',
                              icon: Icons.verified_user_outlined,
                            ),
                            appleMenuItem(
                              value: 'terminal',
                              label: '打开远程终端',
                              icon: Icons.terminal_rounded,
                            ),
                          ],
                        ),
                      ],
                    );
                  },
                ),
                if (_detectedPassword != null) ...[
                  const SizedBox(height: 10),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
                    decoration: BoxDecoration(
                      color: p.accentSoft,
                      borderRadius: BorderRadius.circular(AppleRadius.sm),
                      border: Border.all(
                        color: p.accent.withOpacity(0.26),
                        width: 0.75,
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(Icons.verified_user_outlined,
                            size: 15, color: p.accent),
                        const SizedBox(width: 7),
                        Expanded(
                          child: Text(
                            '已识别口令密码（${'•' * _detectedPassword!.length.clamp(4, 8)}），点击「连接」将自动填密直连',
                            style: AppleText.caption(p, size: 12)
                                .copyWith(color: p.ink),
                          ),
                        ),
                        InkWell(
                          borderRadius: BorderRadius.circular(AppleRadius.pill),
                          onTap: () => setState(() {
                            _detectedPassword = null;
                            _detectedTarget = '';
                          }),
                          child: Padding(
                            padding: const EdgeInsets.all(2),
                            child: Icon(Icons.close_rounded,
                                size: 15, color: p.inkSecondary),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 18),
                Divider(height: 1, color: p.hairline),
                const SizedBox(height: 14),
                _buildRecentChipsSection(context, p),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRecentChipsSection(BuildContext context, ApplePalette p) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: gFFI.recentPeersModel),
        ChangeNotifierProvider.value(value: gFFI.favoritePeersModel),
      ],
      child: Consumer2<Peers, Peers>(
        builder: (context, _, __, ___) {
          final recents = gFFI.recentPeersModel.peers.take(10).toList();
          final favIds =
              gFFI.favoritePeersModel.peers.map((e) => e.id).toSet();

          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text('最近连接', style: AppleText.caption(p, size: 12.5)),
                  const Spacer(),
                  if (recents.isNotEmpty)
                    MouseRegion(
                      cursor: SystemMouseCursors.click,
                      child: GestureDetector(
                        onTap: () => unawaited(widget.onClearRecentPeers()),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.delete_outline_rounded,
                                size: 14, color: p.inkTertiary),
                            const SizedBox(width: 4),
                            Text('清除记录',
                                style: AppleText.caption(p, size: 12)),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              if (recents.isEmpty)
                Text(
                  '暂无历史记录，发起一次连接后会出现在这里方便快速重连',
                  style: AppleText.caption(p, size: 12)
                      .copyWith(color: p.inkTertiary),
                )
              else
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: recents.map((peer) {
                    final isFav = favIds.contains(peer.id);
                    final label = peer.alias.trim().isNotEmpty
                        ? '${peer.alias.trim()} · ${peer.id}'
                        : (peer.hostname.trim().isNotEmpty
                            ? '${peer.hostname.trim()} · ${peer.id}'
                            : formatID(peer.id));
                    return _RecentPeerChip(
                      label: label,
                      isFavorite: isFav,
                      onTap: () {
                        widget.quickInput.text = formatID(peer.id);
                        widget.quickFocus.requestFocus();
                      },
                      onDoubleTap: () => widget.onConnectRaw(peer.id),
                      onToggleFav: () => unawaited(
                          widget.onToggleFavoritePeer(peer.id, isFav)),
                      onRemove: () =>
                          unawaited(widget.onRemoveRecentPeer(peer.id)),
                    );
                  }).toList(),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _RecentPeerChip extends StatefulWidget {
  const _RecentPeerChip({
    required this.label,
    required this.isFavorite,
    required this.onTap,
    required this.onDoubleTap,
    required this.onToggleFav,
    required this.onRemove,
  });

  final String label;
  final bool isFavorite;
  final VoidCallback onTap;
  final VoidCallback onDoubleTap;
  final VoidCallback onToggleFav;
  final VoidCallback onRemove;

  @override
  State<_RecentPeerChip> createState() => _RecentPeerChipState();
}

class _RecentPeerChipState extends State<_RecentPeerChip> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final p = ApplePalette.of(context);
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        onTap: widget.onTap,
        onDoubleTap: widget.onDoubleTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: _hovered ? p.controlFillHover : p.controlFill,
            borderRadius: BorderRadius.circular(AppleRadius.sm),
            border: Border.all(
                color: _hovered ? p.hairlineStrong : p.hairline, width: 0.9),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Tooltip(
                message: widget.isFavorite ? '取消收藏' : '加入收藏',
                child: GestureDetector(
                  onTap: widget.onToggleFav,
                  child: Icon(
                    widget.isFavorite
                        ? Icons.star_rounded
                        : Icons.star_outline_rounded,
                    size: 15,
                    color: widget.isFavorite ? p.orange : p.inkTertiary,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 220),
                child: Text(
                  widget.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppleText.mono(p, size: 12.5),
                ),
              ),
              const SizedBox(width: 6),
              Tooltip(
                message: '移除记录',
                child: GestureDetector(
                  onTap: widget.onRemove,
                  child: Icon(Icons.close_rounded,
                      size: 13.5, color: p.inkTertiary),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
