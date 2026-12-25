import 'package:flutter/material.dart';
import 'package:flutter_hbb/models/peer_model.dart';

import 'active_remote_sessions.dart';
import 'apple_theme.dart';
import 'desktop_thumbnail_store.dart';
import 'device_workbench_view.dart';
import 'smart_device_store.dart';

/// Overview grid of all saved smart devices + search & group filter bar +
/// zero-friction import strip for discovered/recent peers.
class AllDevicesView extends StatefulWidget {
  const AllDevicesView({
    super.key,
    required this.devices,
    required this.store,
    required this.connectingDeviceUid,
    required this.importCandidates,
    required this.systemError,
    required this.onSelectDevice,
    required this.onConnectDevice,
    this.activeSessionForDevice,
    this.onFocusDevice,
    this.onDisconnectDevice,
    required this.onFileTransferDevice,
    required this.onTerminalDevice,
    this.onWakeOnLanDevice,
    required this.onConnectRoute,
    required this.onTogglePin,
    required this.onEditDevice,
    required this.onDeleteDevice,
    required this.onAddDevice,
    required this.onImportPeer,
    required this.onGoAssist,
    this.onRefreshAll,
    this.showHeader = true,
  });

  final List<SmartDevice> devices;
  final SmartDeviceStore store;
  final String? connectingDeviceUid;
  final List<Peer> importCandidates;
  final String systemError;
  final ValueChanged<SmartDevice> onSelectDevice;
  final ValueChanged<SmartDevice> onConnectDevice;
  final ActiveRemoteSession? Function(SmartDevice)? activeSessionForDevice;
  final ValueChanged<SmartDevice>? onFocusDevice;
  final ValueChanged<SmartDevice>? onDisconnectDevice;
  final ValueChanged<SmartDevice> onFileTransferDevice;
  final ValueChanged<SmartDevice> onTerminalDevice;
  final ValueChanged<SmartDevice>? onWakeOnLanDevice;
  final void Function(SmartDevice, SmartRouteKind) onConnectRoute;
  final ValueChanged<SmartDevice> onTogglePin;
  final ValueChanged<SmartDevice> onEditDevice;
  final ValueChanged<SmartDevice> onDeleteDevice;
  final VoidCallback onAddDevice;
  final ValueChanged<Peer> onImportPeer;
  final VoidCallback onGoAssist;
  final VoidCallback? onRefreshAll;
  final bool showHeader;

  @override
  State<AllDevicesView> createState() => _AllDevicesViewState();
}

class _AllDevicesViewState extends State<AllDevicesView> {
  final TextEditingController _searchCtrl = TextEditingController();
  String _selectedGroup = '';

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  List<String> _availableGroups() {
    final seen = <String>{};
    final result = <String>[];
    for (final preset in SmartDeviceGroups.presets) {
      if (widget.devices.any((d) => d.group.trim() == preset)) {
        seen.add(preset);
        result.add(preset);
      }
    }
    final extras = <String>[];
    for (final d in widget.devices) {
      final g = d.group.trim();
      if (g.isNotEmpty && seen.add(g)) {
        extras.add(g);
      }
    }
    extras.sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    result.addAll(extras);
    return result;
  }

  List<SmartDevice> _filteredDevices(List<String> groups) {
    final activeGroup = groups.contains(_selectedGroup) ? _selectedGroup : '';
    final q = _searchCtrl.text.trim().toLowerCase();
    final compactQ =
        SmartRouteClassifier.normalizeInput(_searchCtrl.text).toLowerCase();
    return widget.devices.where((d) {
      if (activeGroup.isNotEmpty && d.group.trim() != activeGroup) return false;
      if (q.isEmpty) return true;
      if (d.name.toLowerCase().contains(q)) return true;
      if (d.note.toLowerCase().contains(q)) return true;
      if (d.group.toLowerCase().contains(q)) return true;
      if (compactQ.isNotEmpty) {
        if (SmartRouteClassifier.normalizeInput(d.lanAddress)
            .toLowerCase()
            .contains(compactQ)) {
          return true;
        }
        if (SmartRouteClassifier.normalizeInput(d.tailscaleAddress)
            .toLowerCase()
            .contains(compactQ)) {
          return true;
        }
        if (SmartRouteClassifier.normalizeInput(d.rustdeskId)
            .toLowerCase()
            .contains(compactQ)) {
          return true;
        }
      }
      return false;
    }).toList(growable: false);
  }

  @override
  Widget build(BuildContext context) {
    final p = ApplePalette.of(context);
    final groups = _availableGroups();
    final activeGroup = groups.contains(_selectedGroup) ? _selectedGroup : '';
    final visibleDevices = _filteredDevices(groups);
    final showFilterBar = widget.devices.length >= 2 ||
        groups.isNotEmpty ||
        _searchCtrl.text.trim().isNotEmpty;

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
                  Text('全部设备', style: AppleText.title(p, size: 20)),
                  if (widget.devices.isNotEmpty) ...[
                    const SizedBox(width: GdeskSpace.sm),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 2),
                      decoration: BoxDecoration(
                        color: p.controlFill,
                        borderRadius: BorderRadius.circular(AppleRadius.pill),
                      ),
                      child: Text(
                        '${widget.devices.length}',
                        style: AppleText.mono(p, size: 11, color: p.inkSecondary),
                      ),
                    ),
                  ],
                  const Spacer(),
                  if (widget.devices.isNotEmpty) ...[
                    AppleButton(
                      label: '刷新状态',
                      icon: Icons.refresh_rounded,
                      style: AppleButtonStyle.subtle,
                      compact: true,
                      onPressed: widget.onRefreshAll ?? () => widget.store.probeAll(),
                    ),
                    const SizedBox(width: GdeskSpace.sm),
                  ],
                  AppleButton(
                    label: '添加设备',
                    icon: Icons.add_rounded,
                    style: AppleButtonStyle.primary,
                    compact: true,
                    onPressed: widget.onAddDevice,
                  ),
                ],
              ),
              const SizedBox(height: GdeskSpace.lg),
            ],
            if (showFilterBar) ...[
              _buildFilterBar(p, groups, activeGroup),
              const SizedBox(height: 14),
            ],
            if (widget.importCandidates.isNotEmpty) ...[
              _buildImportBanner(p),
              const SizedBox(height: 18),
            ],
            if (widget.devices.isEmpty)
              _buildEmptyState(p)
            else if (visibleDevices.isEmpty)
              _buildFilteredEmptyState(p)
            else ...[
              LayoutBuilder(
                builder: (context, constraints) {
                  final cols = constraints.maxWidth >= 860
                      ? 3
                      : (constraints.maxWidth >= 540 ? 2 : 1);
                  const gap = 16.0;
                  final itemWidth =
                      (constraints.maxWidth - gap * (cols - 1)) / cols;
                  return Wrap(
                    spacing: gap,
                    runSpacing: gap,
                    children: visibleDevices.map((device) {
                      final activeSession =
                          widget.activeSessionForDevice?.call(device);
                      return SizedBox(
                        width: itemWidth,
                        child: SmartDeviceCard(
                          device: device,
                          probe: widget.store.probeFor(device.uid),
                          probing: widget.store.isProbing(device.uid),
                          connecting: widget.connectingDeviceUid == device.uid,
                          activeSession: activeSession,
                          thumbnail:
                              DesktopThumbnailStore.resolveCoverForDevice(
                                  device),
                          onSelect: () => widget.onSelectDevice(device),
                          onConnect: () => widget.onConnectDevice(device),
                          onFocusActive: widget.onFocusDevice == null
                              ? null
                              : () => widget.onFocusDevice!(device),
                          onDisconnectActive: widget.onDisconnectDevice == null
                              ? null
                              : () => widget.onDisconnectDevice!(device),
                          onFileTransfer: () =>
                              widget.onFileTransferDevice(device),
                          onTerminal: () => widget.onTerminalDevice(device),
                          onWakeOnLan: widget.onWakeOnLanDevice == null
                              ? null
                              : () => widget.onWakeOnLanDevice!(device),
                          onConnectRoute: (route) =>
                              widget.onConnectRoute(device, route),
                          onTogglePin: () => widget.onTogglePin(device),
                          onEdit: () => widget.onEditDevice(device),
                          onDelete: () => widget.onDeleteDevice(device),
                        ),
                      );
                    }).toList(),
                  );
                },
              ),
            ],
            if (widget.systemError.isNotEmpty) ...[
              const SizedBox(height: 20),
              AppleSurfaceCard(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                child: Row(
                  children: [
                    Icon(Icons.error_outline_rounded, size: 18, color: p.red),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(widget.systemError,
                          style: AppleText.body(p, size: 13)),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildFilterBar(
    ApplePalette p,
    List<String> groups,
    String activeGroup,
  ) {
    final hasQuery = _searchCtrl.text.trim().isNotEmpty;
    return Row(
      children: [
        Expanded(
          child: SizedBox(
            height: 34,
            child: TextField(
              key: const Key('gdesk_device_search_field'),
              controller: _searchCtrl,
              onChanged: (_) => setState(() {}),
              style: AppleText.body(p, size: 13),
              decoration: InputDecoration(
                hintText: '搜索设备名称、设备号或备注…',
                hintStyle: AppleText.caption(p, size: 12.5),
                prefixIcon: Icon(Icons.search_rounded,
                    size: 16, color: p.inkTertiary),
                prefixIconConstraints: const BoxConstraints(minWidth: 34),
                suffixIcon: hasQuery
                    ? IconButton(
                        tooltip: '清空搜索',
                        padding: EdgeInsets.zero,
                        constraints:
                            const BoxConstraints(minWidth: 28, minHeight: 28),
                        icon: Icon(Icons.close_rounded,
                            size: 14.5, color: p.inkTertiary),
                        onPressed: () {
                          _searchCtrl.clear();
                          setState(() {});
                        },
                      )
                    : null,
                filled: true,
                fillColor: p.card,
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 0),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(AppleRadius.sm),
                  borderSide: BorderSide(color: p.hairline),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(AppleRadius.sm),
                  borderSide: BorderSide(color: p.hairline),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(AppleRadius.sm),
                  borderSide: BorderSide(color: p.accent, width: 1.2),
                ),
              ),
            ),
          ),
        ),
        if (groups.isNotEmpty) ...[
          const SizedBox(width: 10),
          Flexible(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _GroupFilterPill(
                    label: '全部',
                    selected: activeGroup.isEmpty,
                    onTap: () => setState(() => _selectedGroup = ''),
                  ),
                  for (final g in groups) ...[
                    const SizedBox(width: 5),
                    _GroupFilterPill(
                      label: g,
                      selected: activeGroup == g,
                      onTap: () => setState(() => _selectedGroup = g),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildFilteredEmptyState(ApplePalette p) {
    return AppleSurfaceCard(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 30),
      child: Column(
        children: [
          Icon(Icons.search_off_rounded, size: 28, color: p.inkTertiary),
          const SizedBox(height: 10),
          Text(
            '没有找到匹配的设备',
            style: AppleText.body(p, size: 14.5, weight: FontWeight.w600),
          ),
          const SizedBox(height: 12),
          AppleButton(
            label: '清除筛选',
            style: AppleButtonStyle.secondary,
            compact: true,
            onPressed: () {
              _searchCtrl.clear();
              setState(() => _selectedGroup = '');
            },
          ),
        ],
      ),
    );
  }

  Widget _buildImportBanner(ApplePalette p) {
    final visible = widget.importCandidates.take(4).toList();
    return AppleSurfaceCard(
      padding: const EdgeInsets.fromLTRB(16, 13, 16, 13),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.auto_awesome_outlined, size: 15, color: p.accent),
              const SizedBox(width: 7),
              Text(
                '发现最近连过的设备，点一下收入「我的设备」',
                style: AppleText.body(p, size: 13, weight: FontWeight.w500),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: visible.map((peer) {
              final title = peer.alias.trim().isNotEmpty
                  ? peer.alias.trim()
                  : (peer.hostname.trim().isNotEmpty
                      ? peer.hostname.trim()
                      : peer.id);
              final label = title == peer.id ? title : '$title · ${peer.id}';
              return AppleButton(
                label: label,
                icon: Icons.add_rounded,
                style: AppleButtonStyle.secondary,
                compact: true,
                onPressed: () => widget.onImportPeer(peer),
              );
            }).toList(),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyState(ApplePalette p) {
    return AppleSurfaceCard(
      padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 38),
      child: Column(
        children: [
          Container(
            width: 50,
            height: 50,
            decoration: BoxDecoration(
              color: p.accentSoft,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Icon(Icons.laptop_mac_rounded, color: p.accent, size: 25),
          ),
          const SizedBox(height: 14),
          Text(
            '把常用电脑收进「我的设备」',
            style: AppleText.body(p, size: 15.5, weight: FontWeight.w600),
          ),
          const SizedBox(height: 6),
          Text(
            '只需填写对方设备号，即可一键连接、传文件并实时查看在线状态。\n支持分组整理与一键备份换机。',
            textAlign: TextAlign.center,
            style: AppleText.caption(p, size: 13),
          ),
          const SizedBox(height: 20),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              AppleButton(
                label: '添加设备',
                icon: Icons.add_rounded,
                style: AppleButtonStyle.primary,
                onPressed: widget.onAddDevice,
              ),
              const SizedBox(width: 10),
              AppleButton(
                label: '前往远程协助',
                style: AppleButtonStyle.secondary,
                onPressed: widget.onGoAssist,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _GroupFilterPill extends StatelessWidget {
  const _GroupFilterPill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = ApplePalette.of(context);
    return InkWell(
      borderRadius: BorderRadius.circular(AppleRadius.pill),
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 120),
        height: 28,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected ? p.accentSoft : p.card,
          borderRadius: BorderRadius.circular(AppleRadius.pill),
          border: Border.all(
            color: selected ? p.accent.withOpacity(0.42) : p.hairline,
            width: 0.8,
          ),
        ),
        child: Text(
          label,
          style: AppleText.caption(p, size: 11.5).copyWith(
            color: selected ? p.accent : p.inkSecondary,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
          ),
        ),
      ),
    );
  }
}

/// Clean Apple-style device card inside the "全部设备" grid with a 16:9
/// pure OS wallpaper cover stage (Screens 5 / UU Remote pattern).
class SmartDeviceCard extends StatefulWidget {
  const SmartDeviceCard({
    super.key,
    required this.device,
    required this.probe,
    required this.probing,
    required this.connecting,
    this.activeSession,
    this.thumbnail,
    required this.onSelect,
    required this.onConnect,
    this.onFocusActive,
    this.onDisconnectActive,
    required this.onFileTransfer,
    required this.onTerminal,
    this.onWakeOnLan,
    required this.onConnectRoute,
    required this.onTogglePin,
    required this.onEdit,
    required this.onDelete,
  });

  final SmartDevice device;
  final DeviceProbeSummary? probe;
  final bool probing;
  final bool connecting;
  final ActiveRemoteSession? activeSession;
  final DesktopThumbnailEntry? thumbnail;
  final VoidCallback onSelect;
  final VoidCallback onConnect;
  final VoidCallback? onFocusActive;
  final VoidCallback? onDisconnectActive;
  final VoidCallback onFileTransfer;
  final VoidCallback onTerminal;
  final VoidCallback? onWakeOnLan;
  final ValueChanged<SmartRouteKind> onConnectRoute;
  final VoidCallback onTogglePin;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  State<SmartDeviceCard> createState() => _SmartDeviceCardState();
}

class _SmartDeviceCardState extends State<SmartDeviceCard> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final p = ApplePalette.of(context);
    final device = widget.device;
    final routes = device.configuredRoutes;
    final activeSession = widget.activeSession;
    final isControlling = activeSession != null;
    final activeTarget = isControlling
        ? '本机正在控制 · ${activeSession.peerId}'
        : (widget.probe?.bestRoute?.target ?? device.primarySubtitle);

    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: AppleSurfaceCard(
        interactive: true,
        padding: EdgeInsets.zero,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            DesktopPreviewSurface(
              platform: device.platform,
              thumbnail: widget.thumbnail,
              resolveThumbnail: widget.thumbnail == null
                  ? () => DesktopThumbnailStore.resolveCoverForDevice(device)
                  : null,
              activeSession: isControlling,
              hoverLabel: isControlling ? '显示远控窗口' : '进入桌面',
              hoverIcon: isControlling
                  ? Icons.open_in_new_rounded
                  : Icons.play_arrow_rounded,
              compact: true,
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(AppleRadius.lg - 1),
              ),
              statusOverlay: isControlling
                  ? buildActiveSessionOverlayPill(activeSession)
                  : buildOverlayStatusPill(p, widget.probe, widget.probing),
              onTap: isControlling
                  ? (widget.onFocusActive ?? widget.onConnect)
                  : (widget.connecting ? null : widget.onConnect),
            ),
            MouseRegion(
              cursor: SystemMouseCursors.click,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: widget.onSelect,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 11, 10, 11),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                if (device.pinned) ...[
                                  Icon(Icons.push_pin_rounded,
                                      size: 11.5, color: p.accent),
                                  const SizedBox(width: 4),
                                ],
                                Expanded(
                                  child: Text(
                                    device.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: AppleText.body(p,
                                        size: 14, weight: FontWeight.w600),
                                  ),
                                ),
                                if (device.group.trim().isNotEmpty) ...[
                                  const SizedBox(width: 6),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 6, vertical: 1.5),
                                    decoration: BoxDecoration(
                                      color: p.controlFill,
                                      borderRadius: BorderRadius.circular(
                                          AppleRadius.pill),
                                    ),
                                    child: Text(
                                      device.group.trim(),
                                      style: AppleText.caption(p, size: 10.5)
                                          .copyWith(color: p.inkSecondary),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                            const SizedBox(height: 2),
                            Text(
                              activeTarget,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: isControlling
                                  ? AppleText.caption(p, size: 11.5).copyWith(
                                      color: p.accent,
                                      fontWeight: FontWeight.w500,
                                    )
                                  : AppleText.mono(p,
                                      size: 11.5, color: p.inkTertiary),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 6),
                      if (isControlling && widget.onDisconnectActive != null)
                        Tooltip(
                          message: '断开连接',
                          child: IconButton(
                            onPressed: widget.onDisconnectActive,
                            iconSize: 16,
                            splashRadius: 15,
                            constraints: const BoxConstraints(
                                minWidth: 28, minHeight: 28),
                            padding: EdgeInsets.zero,
                            icon: Icon(Icons.power_settings_new_rounded,
                                color: p.red),
                          ),
                        )
                      else
                        AnimatedOpacity(
                          duration: const Duration(milliseconds: 140),
                          opacity: _hovered ? 1.0 : 0.0,
                          child: IgnorePointer(
                            ignoring: !_hovered,
                            child: Tooltip(
                              message: '文件传输',
                              child: IconButton(
                                onPressed: widget.onFileTransfer,
                                iconSize: 15.5,
                                splashRadius: 15,
                                constraints: const BoxConstraints(
                                    minWidth: 28, minHeight: 28),
                                padding: EdgeInsets.zero,
                                icon: Icon(Icons.folder_outlined,
                                    color: p.inkSecondary),
                              ),
                            ),
                          ),
                        ),
                      const SizedBox(width: 2),
                      AppleButton(
                        label: isControlling ? '切回' : '连接',
                        style: isControlling
                            ? AppleButtonStyle.accent
                            : (_hovered || widget.connecting
                                ? AppleButtonStyle.primary
                                : AppleButtonStyle.secondary),
                        compact: true,
                        loading: !isControlling && widget.connecting,
                        onPressed: isControlling
                            ? (widget.onFocusActive ?? widget.onConnect)
                            : widget.onConnect,
                      ),
                      PopupMenuButton<String>(
                        tooltip: '更多操作',
                        padding: EdgeInsets.zero,
                        constraints:
                            const BoxConstraints(minWidth: 28, minHeight: 28),
                        icon: Icon(Icons.more_horiz_rounded,
                            size: 16.5, color: p.inkTertiary),
                        onSelected: (value) {
                          if (value == 'focus') {
                            (widget.onFocusActive ?? widget.onConnect).call();
                          } else if (value == 'disconnect') {
                            widget.onDisconnectActive?.call();
                          } else if (value == 'detail') {
                            widget.onSelect();
                          } else if (value == 'terminal') {
                            widget.onTerminal();
                          } else if (value == 'wol') {
                            widget.onWakeOnLan?.call();
                          } else if (value == 'pin') {
                            widget.onTogglePin();
                          } else if (value == 'edit') {
                            widget.onEdit();
                          } else if (value == 'delete') {
                            widget.onDelete();
                          } else if (value == 'route_lan') {
                            widget.onConnectRoute(SmartRouteKind.lan);
                          } else if (value == 'route_ts') {
                            widget.onConnectRoute(SmartRouteKind.tailscale);
                          } else if (value == 'route_id') {
                            widget.onConnectRoute(SmartRouteKind.rustdeskId);
                          }
                        },
                        itemBuilder: (_) => [
                          if (isControlling) ...[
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
                            appleMenuDivider(),
                          ],
                          appleMenuItem(
                            value: 'detail',
                            label: '打开设备详情',
                            icon: Icons.open_in_new_rounded,
                          ),
                          appleMenuItem(
                            value: 'terminal',
                            label: '打开远程终端',
                            icon: Icons.terminal_rounded,
                          ),
                          if (widget.onWakeOnLan != null)
                            appleMenuItem(
                              value: 'wol',
                              label: '唤醒设备 (WoL)',
                              icon: Icons.power_settings_new_rounded,
                            ),
                          if (routes.length > 1) appleMenuDivider(),
                          if (routes.length > 1 &&
                              device.lanAddress.trim().isNotEmpty)
                            appleMenuItem(
                              value: 'route_lan',
                              label: '走局域网连接',
                              icon: Icons.lan_outlined,
                            ),
                          if (routes.length > 1 &&
                              device.tailscaleAddress.trim().isNotEmpty)
                            appleMenuItem(
                              value: 'route_ts',
                              label: '走 Tailscale 连接',
                              icon: Icons.hub_outlined,
                            ),
                          if (routes.length > 1 &&
                              device.rustdeskId.trim().isNotEmpty)
                            appleMenuItem(
                              value: 'route_id',
                              label: '走设备 ID 连接',
                              icon: Icons.tag_rounded,
                            ),
                          appleMenuDivider(),
                          appleMenuItem(
                            value: 'pin',
                            label: device.pinned ? '取消置顶' : '置顶设备',
                            icon: Icons.push_pin_outlined,
                          ),
                          appleMenuItem(
                            value: 'edit',
                            label: '编辑设备',
                            icon: Icons.edit_outlined,
                          ),
                          appleMenuItem(
                            value: 'delete',
                            label: '移除设备',
                            icon: Icons.delete_outline_rounded,
                            danger: true,
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
