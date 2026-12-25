import 'package:flutter/material.dart';
import 'package:flutter_hbb/common.dart' hide Dialog;
import 'package:flutter_hbb/common/formatter/id_formatter.dart';
import 'package:flutter_hbb/models/peer_model.dart';
import 'package:flutter_hbb/models/platform_model.dart';

import 'active_remote_sessions.dart';
import 'apple_theme.dart';
import 'device_workbench_view.dart';
import 'smart_device_store.dart';

enum GdeskRecordsTab { favorite, recent, lan }

/// Native Gdesk Warm Champagne list view for Favorites, Recent Connections, and
/// LAN Discovered peers — replacing legacy white-box RustDesk peer cards while
/// preserving every underlying RustDesk FFI peer model & action.
class GdeskRecordsListView extends StatefulWidget {
  const GdeskRecordsListView({
    super.key,
    required this.tab,
    required this.isSavedDevice,
    required this.activeSessionForPeer,
    required this.onConnectPeer,
    required this.onFocusActiveSession,
    required this.onToggleFavorite,
    required this.onImportPeer,
    required this.onRemoveRecent,
    required this.onGoAssist,
    this.onRefreshLan,
  });

  final GdeskRecordsTab tab;
  final bool Function(String peerId) isSavedDevice;
  final ActiveRemoteSession? Function(String peerId) activeSessionForPeer;
  final ValueChanged<Peer> onConnectPeer;
  final ValueChanged<ActiveRemoteSession> onFocusActiveSession;
  final void Function(String peerId, bool currentlyFavorite) onToggleFavorite;
  final ValueChanged<Peer> onImportPeer;
  final ValueChanged<String> onRemoveRecent;
  final VoidCallback onGoAssist;
  final VoidCallback? onRefreshLan;

  @override
  State<GdeskRecordsListView> createState() => _GdeskRecordsListViewState();
}

class _GdeskRecordsListViewState extends State<GdeskRecordsListView> {
  @override
  void initState() {
    super.initState();
    _triggerLoad(widget.tab);
  }

  @override
  void didUpdateWidget(covariant GdeskRecordsListView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.tab != widget.tab) {
      _triggerLoad(widget.tab);
    }
  }

  void _triggerLoad(GdeskRecordsTab tab) {
    switch (tab) {
      case GdeskRecordsTab.favorite:
        bind.mainLoadFavPeers();
        break;
      case GdeskRecordsTab.recent:
        bind.mainLoadRecentPeers();
        break;
      case GdeskRecordsTab.lan:
        bind.mainLoadLanPeers();
        bind.mainDiscover();
        break;
    }
  }

  Peers _peersForTab(GdeskRecordsTab tab) {
    switch (tab) {
      case GdeskRecordsTab.favorite:
        return gFFI.favoritePeersModel;
      case GdeskRecordsTab.recent:
        return gFFI.recentPeersModel;
      case GdeskRecordsTab.lan:
        return gFFI.lanPeersModel;
    }
  }

  @override
  Widget build(BuildContext context) {
    final model = _peersForTab(widget.tab);
    final listenable = identical(model, gFFI.favoritePeersModel)
        ? model
        : Listenable.merge([model, gFFI.favoritePeersModel]);
    return ListenableBuilder(
      listenable: listenable,
      builder: (context, _) {
        final favIds = gFFI.favoritePeersModel.peers
            .map((e) => e.id.trim())
            .toSet();
        return GdeskRecordsBody(
          tab: widget.tab,
          peers: model.peers,
          favoriteIds: favIds,
          isSavedDevice: widget.isSavedDevice,
          activeSessionForPeer: widget.activeSessionForPeer,
          onConnectPeer: widget.onConnectPeer,
          onFocusActiveSession: widget.onFocusActiveSession,
          onToggleFavorite: widget.onToggleFavorite,
          onImportPeer: widget.onImportPeer,
          onRemoveRecent: widget.onRemoveRecent,
          onGoAssist: widget.onGoAssist,
          onRefreshLan: widget.onRefreshLan ??
              () {
                bind.mainLoadLanPeers();
                bind.mainDiscover();
              },
        );
      },
    );
  }
}

/// Pure, testable presentation body for `GdeskRecordsListView` (no FFI access).
class GdeskRecordsBody extends StatelessWidget {
  const GdeskRecordsBody({
    super.key,
    required this.tab,
    required this.peers,
    required this.favoriteIds,
    required this.isSavedDevice,
    required this.activeSessionForPeer,
    required this.onConnectPeer,
    required this.onFocusActiveSession,
    required this.onToggleFavorite,
    required this.onImportPeer,
    required this.onRemoveRecent,
    required this.onGoAssist,
    this.onRefreshLan,
  });

  final GdeskRecordsTab tab;
  final List<Peer> peers;
  final Set<String> favoriteIds;
  final bool Function(String peerId) isSavedDevice;
  final ActiveRemoteSession? Function(String peerId) activeSessionForPeer;
  final ValueChanged<Peer> onConnectPeer;
  final ValueChanged<ActiveRemoteSession> onFocusActiveSession;
  final void Function(String peerId, bool currentlyFavorite) onToggleFavorite;
  final ValueChanged<Peer> onImportPeer;
  final ValueChanged<String> onRemoveRecent;
  final VoidCallback onGoAssist;
  final VoidCallback? onRefreshLan;

  @override
  Widget build(BuildContext context) {
    final p = ApplePalette.of(context);
    if (peers.isEmpty) {
      return _buildEmpty(p);
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        GdeskSpace.gutter,
        GdeskSpace.lg,
        GdeskSpace.gutter,
        GdeskSpace.xxl,
      ),
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            maxWidth: GdeskWindowGeometry.stageContentWidth,
          ),
          child: AppleSurfaceCard(
            padding: const EdgeInsets.symmetric(vertical: GdeskSpace.xs),
            child: ListView.separated(
              shrinkWrap: true,
              itemCount: peers.length,
              separatorBuilder: (_, __) => Divider(
                height: 1,
                indent: 60,
                endIndent: 16,
                color: p.hairline,
              ),
              itemBuilder: (context, index) {
                final peer = peers[index];
                final id = peer.id.trim();
                final isFav = tab == GdeskRecordsTab.favorite ||
                    favoriteIds.contains(id);
                return _GdeskRecordRow(
                  peer: peer,
                  tab: tab,
                  isFavorite: isFav,
                  isSaved: isSavedDevice(id),
                  activeSession: activeSessionForPeer(id),
                  onConnect: () => onConnectPeer(peer),
                  onFocusActive: (s) => onFocusActiveSession(s),
                  onToggleFavorite: () => onToggleFavorite(id, isFav),
                  onImport: () => onImportPeer(peer),
                  onRemove: tab == GdeskRecordsTab.recent
                      ? () => onRemoveRecent(id)
                      : null,
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildEmpty(ApplePalette p) {
    final IconData icon;
    final String title;
    final String subtitle;
    final String actionLabel;
    final VoidCallback actionTap;

    switch (tab) {
      case GdeskRecordsTab.favorite:
        icon = Icons.star_outline_rounded;
        title = '还没有收藏设备';
        subtitle = '在最近连接或局域网发现中点击星标，即可快速归档到这里';
        actionLabel = '前往远程协助';
        actionTap = onGoAssist;
        break;
      case GdeskRecordsTab.recent:
        icon = Icons.history_rounded;
        title = '暂无最近连接记录';
        subtitle = '发起一次远程控制或文件传输后，历史设备会自动出现在这里';
        actionLabel = '前往远程协助';
        actionTap = onGoAssist;
        break;
      case GdeskRecordsTab.lan:
        icon = Icons.wifi_tethering_rounded;
        title = '未发现同网段在线设备';
        subtitle = '请确认对端设备与本机在同一局域网，且已启动 Gdesk / RustDesk';
        actionLabel = '重新扫描';
        actionTap = onRefreshLan ?? onGoAssist;
        break;
    }

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(GdeskSpace.gutter),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 380),
          child: AppleSurfaceCard(
            padding: const EdgeInsets.symmetric(
              horizontal: GdeskSpace.xxl,
              vertical: GdeskSpace.gutter,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: p.controlFill,
                    borderRadius: BorderRadius.circular(AppleRadius.md),
                  ),
                  child: Icon(icon, size: 22, color: p.inkSecondary),
                ),
                const SizedBox(height: GdeskSpace.md),
                Text(title, style: AppleText.section(p)),
                const SizedBox(height: GdeskSpace.xs),
                Text(
                  subtitle,
                  textAlign: TextAlign.center,
                  style: AppleText.caption(p, size: 12),
                ),
                const SizedBox(height: GdeskSpace.lg),
                AppleButton(
                  label: actionLabel,
                  style: AppleButtonStyle.secondary,
                  compact: true,
                  onPressed: actionTap,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _GdeskRecordRow extends StatefulWidget {
  const _GdeskRecordRow({
    required this.peer,
    required this.tab,
    required this.isFavorite,
    required this.isSaved,
    required this.activeSession,
    required this.onConnect,
    required this.onFocusActive,
    required this.onToggleFavorite,
    required this.onImport,
    this.onRemove,
  });

  final Peer peer;
  final GdeskRecordsTab tab;
  final bool isFavorite;
  final bool isSaved;
  final ActiveRemoteSession? activeSession;
  final VoidCallback onConnect;
  final ValueChanged<ActiveRemoteSession> onFocusActive;
  final VoidCallback onToggleFavorite;
  final VoidCallback onImport;
  final VoidCallback? onRemove;

  @override
  State<_GdeskRecordRow> createState() => _GdeskRecordRowState();
}

class _GdeskRecordRowState extends State<_GdeskRecordRow> {
  bool _hovered = false;

  String _displayTitle() {
    if (widget.peer.alias.trim().isNotEmpty) return widget.peer.alias.trim();
    if (widget.peer.hostname.trim().isNotEmpty) {
      return widget.peer.hostname.trim();
    }
    final id = widget.peer.id.trim();
    return SmartRouteClassifier.isIpv4Target(id) ? id : formatID(id);
  }

  String _displayTarget() {
    final id = widget.peer.id.trim();
    return SmartRouteClassifier.isIpv4Target(id) ? id : formatID(id);
  }

  @override
  Widget build(BuildContext context) {
    final p = ApplePalette.of(context);
    final peer = widget.peer;
    final active = widget.activeSession;
    final isControlling = active != null;
    final routeKind = SmartRouteClassifier.classifyAddress(peer.id);
    final targetText = _displayTarget();
    final title = _displayTitle();
    final platformText = linkDeskPlatformLabel(peer.platform);
    final subtitleParts = <String>[
      platformText,
      if (targetText.isNotEmpty && targetText != title) targetText,
      if (peer.username.trim().isNotEmpty) peer.username.trim(),
    ];

    final dotColor = isControlling
        ? p.accent
        : (peer.online
            ? p.green
            : (routeKind == SmartRouteKind.lan ? p.inkTertiary : p.inkTertiary));

    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 120),
        color: _hovered ? p.controlFill.withOpacity(0.55) : Colors.transparent,
        padding: const EdgeInsets.symmetric(
          horizontal: GdeskSpace.lg,
          vertical: 10,
        ),
        child: Row(
          children: [
            // Platform badge with subtle live status dot
            Stack(
              clipBehavior: Clip.none,
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: isControlling ? p.accentSoft : p.controlFill,
                    borderRadius: BorderRadius.circular(AppleRadius.sm),
                    border: Border.all(
                      color: isControlling
                          ? p.accent.withOpacity(0.28)
                          : p.hairline,
                    ),
                  ),
                  child: Icon(
                    linkDeskPlatformIcon(peer.platform),
                    size: 18,
                    color: isControlling ? p.accent : p.inkSecondary,
                  ),
                ),
                Positioned(
                  right: -2,
                  bottom: -2,
                  child: Container(
                    width: 10,
                    height: 10,
                    decoration: BoxDecoration(
                      color: dotColor,
                      shape: BoxShape.circle,
                      border: Border.all(color: p.cardSolid, width: 1.5),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(width: GdeskSpace.md),

            // Title + meta
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppleText.control(
                            p,
                            size: 13,
                            weight: FontWeight.w600,
                          ),
                        ),
                      ),
                      if (isControlling) ...[
                        const SizedBox(width: GdeskSpace.sm),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: p.accentSoft,
                            borderRadius:
                                BorderRadius.circular(AppleRadius.pill),
                          ),
                          child: Text(
                            '远控中',
                            style: AppleText.control(
                              p,
                              size: 11,
                              weight: FontWeight.w600,
                              color: p.accent,
                            ),
                          ),
                        ),
                      ] else if (widget.isSaved) ...[
                        const SizedBox(width: GdeskSpace.sm),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: p.controlFill,
                            borderRadius:
                                BorderRadius.circular(AppleRadius.pill),
                          ),
                          child: Text(
                            '已在设备列表',
                            style: AppleText.control(
                              p,
                              size: 11,
                              color: p.inkTertiary,
                            ),
                          ),
                        ),
                      ] else if (routeKind == SmartRouteKind.lan) ...[
                        const SizedBox(width: GdeskSpace.sm),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: p.greenSoft,
                            borderRadius:
                                BorderRadius.circular(AppleRadius.pill),
                          ),
                          child: Text(
                            '局域网直连',
                            style: AppleText.control(
                              p,
                              size: 11,
                              weight: FontWeight.w600,
                              color: p.green,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 3),
                  Text(
                    subtitleParts.join('  ·  '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppleText.mono(p, size: 11, color: p.inkTertiary),
                  ),
                ],
              ),
            ),

            const SizedBox(width: GdeskSpace.md),

            // Subtle trailing action icons + Connect button
            if (!widget.isSaved)
              Tooltip(
                message: '添加到我的设备',
                child: _RecordIconAction(
                  icon: Icons.add_to_queue_rounded,
                  color: p.inkSecondary,
                  onTap: widget.onImport,
                ),
              ),
            Tooltip(
              message: widget.isFavorite ? '取消收藏' : '加入收藏',
              child: _RecordIconAction(
                icon: widget.isFavorite
                    ? Icons.star_rounded
                    : Icons.star_outline_rounded,
                color: widget.isFavorite
                    ? const Color(0xFFD97706)
                    : p.inkTertiary,
                onTap: widget.onToggleFavorite,
              ),
            ),
            if (widget.onRemove != null)
              Tooltip(
                message: '移除记录',
                child: _RecordIconAction(
                  icon: Icons.close_rounded,
                  color: p.inkTertiary,
                  onTap: widget.onRemove!,
                ),
              ),
            const SizedBox(width: GdeskSpace.sm),
            AppleButton(
              label: isControlling ? '切回' : '连接',
              style: isControlling
                  ? AppleButtonStyle.accent
                  : AppleButtonStyle.secondary,
              compact: true,
              onPressed: isControlling
                  ? () => widget.onFocusActive(active)
                  : widget.onConnect,
            ),
          ],
        ),
      ),
    );
  }
}

class _RecordIconAction extends StatefulWidget {
  const _RecordIconAction({
    required this.icon,
    required this.color,
    required this.onTap,
  });

  final IconData icon;
  final Color color;
  final VoidCallback onTap;

  @override
  State<_RecordIconAction> createState() => _RecordIconActionState();
}

class _RecordIconActionState extends State<_RecordIconAction> {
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
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 110),
          width: 28,
          height: 28,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: _hovered ? p.controlFillHover : Colors.transparent,
            borderRadius: BorderRadius.circular(AppleRadius.xs),
          ),
          child: Icon(widget.icon, size: 15, color: widget.color),
        ),
      ),
    );
  }
}
