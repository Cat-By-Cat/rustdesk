import 'dart:ui';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import 'active_remote_sessions.dart';
import 'apple_theme.dart';
import 'desktop_thumbnail_store.dart';
import 'os_wallpaper_cover.dart';
import 'smart_device_store.dart';

export 'os_wallpaper_cover.dart';
export 'smart_device_card.dart';

IconData linkDeskPlatformIcon(String platform) {
  final lower = platform.toLowerCase();
  if (lower.contains('mac')) return Icons.laptop_mac_rounded;
  if (lower.contains('linux')) return Icons.terminal_rounded;
  if (lower.contains('android') || lower.contains('ios')) {
    return Icons.smartphone_rounded;
  }
  return Icons.desktop_windows_rounded;
}

String linkDeskPlatformLabel(String platform) {
  final lower = platform.toLowerCase();
  if (lower.contains('mac')) return 'macOS';
  if (lower.contains('linux')) return 'Linux';
  if (lower.contains('android')) return 'Android';
  return 'Windows';
}

Color linkDeskDeviceDotColor(ApplePalette p, DeviceProbeSummary? probe) {
  final best = probe?.bestRoute;
  if (best == null) return p.inkTertiary.withOpacity(0.55);
  if (best.kind == SmartRouteKind.lan && best.reachable) return p.green;
  if (best.kind == SmartRouteKind.tailscale && best.reachable) return p.accent;
  if (best.kind == SmartRouteKind.rustdeskId) {
    if (!best.statusVerified) return p.inkSecondary;
    return best.reachable ? p.green : p.orange;
  }
  return p.orange;
}

Widget buildLinkDeskStatusBadge(
  ApplePalette p,
  DeviceProbeSummary? probe,
  bool probing,
) {
  if (probing) {
    return AppleStatusBadge(
      label: '检测中',
      color: p.inkSecondary,
      background: p.controlFill,
    );
  }
  final best = probe?.bestRoute;
  if (best == null) {
    return AppleStatusBadge(
      label: '待检测',
      color: p.inkTertiary,
      background: p.controlFill,
    );
  }
  if (best.kind == SmartRouteKind.lan && best.reachable) {
    final ms = best.latencyMs != null ? ' ${best.latencyMs}ms' : '';
    return AppleStatusBadge(
      label: '在线 · 局域网$ms',
      color: p.green,
      background: p.greenSoft,
    );
  }
  if (best.kind == SmartRouteKind.tailscale && best.reachable) {
    final ms = best.latencyMs != null ? ' ${best.latencyMs}ms' : '';
    return AppleStatusBadge(
      label: '在线 · 直连$ms',
      color: p.accent,
      background: p.accentSoft,
    );
  }
  if (best.kind == SmartRouteKind.rustdeskId) {
    if (!best.statusVerified) {
      return AppleStatusBadge(
        label: '设备通道',
        color: p.inkSecondary,
        background: p.controlFill,
      );
    }
    if (best.reachable) {
      return AppleStatusBadge(
        label: '在线',
        color: p.green,
        background: p.greenSoft,
      );
    }
    return AppleStatusBadge(
      label: '离线',
      color: p.orange,
      background: p.orangeSoft,
    );
  }
  return AppleStatusBadge(
    label: '离线',
    color: p.orange,
    background: p.orangeSoft,
  );
}

/// Accent status badge rendered when this computer is actively controlling
/// the target device (mirrors UU Remote's active remote control indicator).
Widget buildLinkDeskActiveStatusBadge(
  ApplePalette p, {
  ActiveRemoteSession? session,
  DateTime? now,
}) {
  final label = session != null
      ? '远控中 · ${session.formatElapsed(now)}'
      : '远控中';
  return Container(
    height: 22,
    padding: const EdgeInsets.symmetric(horizontal: 8),
    decoration: BoxDecoration(
      color: p.accentSoft,
      borderRadius: BorderRadius.circular(AppleRadius.pill),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 6,
          height: 6,
          decoration: BoxDecoration(color: p.accent, shape: BoxShape.circle),
        ),
        const SizedBox(width: 6),
        Text(
          label,
          style: AppleText.control(
            p,
            size: 11,
            weight: FontWeight.w600,
            color: p.accent,
          ).copyWith(
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
    ),
  );
}

/// Translucent dark live-session pill overlaid on 16:9 previews when this
/// device is actively being controlled (`● 本机正在远控 · 01:24`).
Widget buildActiveSessionOverlayPill(
  ActiveRemoteSession session, {
  DateTime? now,
  String prefix = '远控中',
}) {
  return ClipRRect(
    borderRadius: BorderRadius.circular(AppleRadius.pill),
    child: BackdropFilter(
      filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
      child: Container(
        height: 26,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(
          color: const Color(0xBD121418),
          borderRadius: BorderRadius.circular(AppleRadius.pill),
          border: Border.all(color: Colors.white.withOpacity(0.20), width: 0.8),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 6,
              height: 6,
              decoration: const BoxDecoration(
                color: Color(0xFF34E86E),
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 6),
            Text(
              '$prefix · ${session.formatElapsed(now)}',
              style: const TextStyle(
                color: Colors.white,
                fontSize: 11,
                height: 1.0,
                fontWeight: FontWeight.w600,
                fontFeatures: [FontFeature.tabularFigures()],
                fontFamilyFallback: AppleText.fontFallback,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// Translucent dark status badge for overlaying cleanly on 16:9 screen previews.
Widget buildOverlayStatusPill(
  ApplePalette p,
  DeviceProbeSummary? probe,
  bool probing,
) {
  final Color dotColor;
  final String label;
  if (probing) {
    dotColor = const Color(0xFF98989D);
    label = '检测中';
  } else {
    final best = probe?.bestRoute;
    if (best == null) {
      dotColor = const Color(0xFF8E8E93);
      label = '待检测';
    } else if (best.kind == SmartRouteKind.lan && best.reachable) {
      dotColor = const Color(0xFF30D158);
      label = best.latencyMs != null ? '在线 · ${best.latencyMs}ms' : '在线';
    } else if (best.kind == SmartRouteKind.tailscale && best.reachable) {
      dotColor = const Color(0xFF4DA3FF);
      label = best.latencyMs != null ? '在线 · ${best.latencyMs}ms' : '在线';
    } else if (best.kind == SmartRouteKind.rustdeskId) {
      if (!best.statusVerified) {
        dotColor = const Color(0xFFAEAEB2);
        label = '设备通道';
      } else if (best.reachable) {
        dotColor = const Color(0xFF30D158);
        label = '在线';
      } else {
        dotColor = const Color(0xFFFF9F0A);
        label = '离线';
      }
    } else {
      dotColor = const Color(0xFFFF9F0A);
      label = '离线';
    }
  }

  return Container(
    height: 22,
    padding: const EdgeInsets.symmetric(horizontal: 8),
    decoration: BoxDecoration(
      color: const Color(0xB8141311),
      borderRadius: BorderRadius.circular(AppleRadius.pill),
      border: Border.all(color: Colors.white.withOpacity(0.14), width: 0.7),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 6,
          height: 6,
          decoration: BoxDecoration(color: dotColor, shape: BoxShape.circle),
        ),
        const SizedBox(width: 6),
        Text(
          label,
          style: const TextStyle(
            color: Color(0xFFF4EFEA),
            fontSize: 11,
            height: 1.0,
            fontWeight: FontWeight.w600,
            fontFeatures: [FontFeature.tabularFigures()],
            fontFamilyFallback: AppleText.fontFallback,
          ),
        ),
      ],
    ),
  );
}

enum _DockPopover { route, prefs }

/// Focused single-device UU × UTM hero stage designed for Gdesk's fixed
/// `960 × 650` golden-proportion window:
/// - Full-width 16:9 pure OS wallpaper focal stage (`680 × 382`)
/// - Centered frosted glass primary action (`进入桌面` / `切回画面` + `断开`)
/// - Seamless `48px` bottom unified dock (`文件传输 | 远程终端 | 线路 ▾ | 偏好设置 ▾`)
/// - Anchored frosted popovers for Routes and Preferences (zero card-stacking!)
/// - Quiet single-line metadata whisper footer.
class DeviceWorkbenchView extends StatefulWidget {
  const DeviceWorkbenchView({
    super.key,
    required this.device,
    required this.probe,
    required this.probing,
    required this.connecting,
    required this.isLocalMacOS,
    this.thumbnail,
    this.activeSession,
    this.activeRouteKind,
    this.onFocusActive,
    this.onDisconnectActive,
    this.onChangeCover,
    this.onWakeOnLan,
    this.osPasswordLabel,
    this.onConfigureOsPassword,
    required this.onConnect,
    required this.onFileTransfer,
    required this.onTerminal,
    required this.onConnectRoute,
    required this.onRefreshProbe,
    required this.onCopyTarget,
    required this.onUpdateDevice,
    required this.onTogglePin,
    required this.onEdit,
    required this.onDelete,
  });

  final SmartDevice device;
  final DeviceProbeSummary? probe;
  final bool probing;
  final bool connecting;
  final bool isLocalMacOS;
  final DesktopThumbnailEntry? thumbnail;
  final ActiveRemoteSession? activeSession;
  final SmartRouteKind? activeRouteKind;
  final VoidCallback? onFocusActive;
  final VoidCallback? onDisconnectActive;
  final VoidCallback? onChangeCover;
  final VoidCallback? onWakeOnLan;
  final String? osPasswordLabel;
  final VoidCallback? onConfigureOsPassword;
  final VoidCallback onConnect;
  final VoidCallback onFileTransfer;
  final VoidCallback onTerminal;
  final ValueChanged<SmartRouteKind> onConnectRoute;
  final VoidCallback onRefreshProbe;
  final void Function(String value, String label) onCopyTarget;
  final ValueChanged<SmartDevice> onUpdateDevice;
  final VoidCallback onTogglePin;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  State<DeviceWorkbenchView> createState() => _DeviceWorkbenchViewState();
}

class _DeviceWorkbenchViewState extends State<DeviceWorkbenchView> {
  _DockPopover? _openPopover;

  SmartDevice get device => widget.device;
  DeviceProbeSummary? get probe => widget.probe;
  bool get probing => widget.probing;
  bool get connecting => widget.connecting;

  @override
  void didUpdateWidget(covariant DeviceWorkbenchView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.device.uid != widget.device.uid && _openPopover != null) {
      _openPopover = null;
    }
  }

  void _togglePopover(_DockPopover kind) {
    setState(() {
      _openPopover = _openPopover == kind ? null : kind;
    });
  }

  String _presetLabel(String preset) {
    switch (preset) {
      case SmartDevicePreset.smooth:
        return '流畅高帧';
      case SmartDevicePreset.low:
        return '极速省流';
      case SmartDevicePreset.office:
      default:
        return '清晰办公';
    }
  }

  String _scaleLabel(String scale) {
    return scale == SmartDeviceScale.original ? '原始 1:1' : '适应窗口';
  }

  bool get _isDirectOffline {
    final best = probe?.bestRoute;
    if (best == null) return true;
    if (best.kind != SmartRouteKind.rustdeskId) {
      return !best.reachable;
    }
    return !(best.reachable && best.statusVerified);
  }

  @override
  Widget build(BuildContext context) {
    final p = ApplePalette.of(context);
    final activeSession = widget.activeSession;
    final isControlling = activeSession != null;
    final best = probe?.bestRoute;

    final String dockRouteLabel;
    final String? dockRouteLatency;
    final Color dockRouteDot;
    if (isControlling) {
      dockRouteLabel = widget.activeRouteKind?.shortLabel ?? '远控中';
      dockRouteLatency = '远控中';
      dockRouteDot = p.accent;
    } else if (probing) {
      dockRouteLabel = '测速中';
      dockRouteLatency = null;
      dockRouteDot = p.inkSecondary;
    } else if (best != null &&
        best.kind != SmartRouteKind.rustdeskId &&
        best.reachable) {
      dockRouteLabel = best.kind.shortLabel;
      dockRouteLatency =
          best.latencyMs != null ? '${best.latencyMs}ms' : '在线';
      dockRouteDot = best.kind == SmartRouteKind.lan ? p.green : p.accent;
    } else if (best?.kind == SmartRouteKind.rustdeskId) {
      dockRouteLabel = '设备通道';
      dockRouteLatency = best!.statusVerified
          ? (best.reachable ? '在线' : '离线')
          : '通道';
      dockRouteDot = best.statusVerified
          ? (best.reachable ? p.green : p.orange)
          : p.inkSecondary;
    } else {
      dockRouteLabel = '线路';
      dockRouteLatency = '离线';
      dockRouteDot = p.orange;
    }

    final footerTarget = isControlling
        ? activeSession.peerId
        : (best?.target ?? device.primarySubtitle);

    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onTap: _openPopover != null
          ? () => setState(() => _openPopover = null)
          : null,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            GdeskSpace.gutter,
            GdeskSpace.lg,
            GdeskSpace.gutter,
            GdeskSpace.xxl,
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              maxWidth: GdeskWindowGeometry.stageContentWidth,
            ),
            child: LayoutBuilder(
              builder: (context, constraints) {
                return Stack(
                  clipBehavior: Clip.none,
                  alignment: Alignment.center,
                  children: [
                    Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // Unified Concentric 12px Vessel: 16:9 Wallpaper + 48px Seamless Dock
                        Container(
                          decoration: BoxDecoration(
                            color: p.dockBg,
                            borderRadius: BorderRadius.circular(AppleRadius.lg),
                            border: Border.all(
                              color: isControlling
                                  ? p.accent.withOpacity(0.85)
                                  : p.hairline,
                              width: isControlling ? 1.5 : 1.0,
                            ),
                            boxShadow: p.cardElevation,
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              // Full-Bleed 16:9 OS Wallpaper Stage
                              DesktopPreviewSurface(
                                platform: device.platform,
                                thumbnail: widget.thumbnail,
                                resolveThumbnail: widget.thumbnail == null
                                    ? () => DesktopThumbnailStore
                                        .resolveCoverForDevice(device)
                                    : null,
                                activeSession: isControlling,
                                showInnerBorder: false,
                                showHoverPill: false,
                                leadingOverlay: isControlling
                                    ? buildActiveSessionOverlayPill(
                                        activeSession,
                                        prefix: '本机正在远控',
                                      )
                                    : null,
                                centerOverlay: AnimatedOpacity(
                                  opacity: _openPopover != null ? 0.0 : 1.0,
                                  duration: const Duration(milliseconds: 140),
                                  curve: Curves.easeOutCubic,
                                  child: IgnorePointer(
                                    ignoring: _openPopover != null,
                                    child: _buildHeroCenterAction(
                                      p,
                                      isControlling: isControlling,
                                    ),
                                  ),
                                ),
                                borderRadius: const BorderRadius.vertical(
                                  top: Radius.circular(AppleRadius.lg - 1),
                                ),
                                onTap: isControlling
                                    ? (widget.onFocusActive ?? widget.onConnect)
                                    : (connecting ? null : widget.onConnect),
                                onChangeCover: widget.onChangeCover,
                              ),

                              // 1px Hairline Divider into Seamless 48px Dock
                              Divider(height: 1, color: p.hairline),

                              // Unified 4-Slot Action Dock
                              SizedBox(
                                height: GdeskWindowGeometry.heroDockHeight,
                                child: ClipRRect(
                                  borderRadius: const BorderRadius.vertical(
                                    bottom: Radius.circular(AppleRadius.lg - 1),
                                  ),
                                  child: Row(
                                    children: [
                                      Expanded(
                                        flex: 10,
                                        child: _DockActionButton(
                                          icon: Icons.folder_outlined,
                                          label: '文件传输',
                                          onTap: () {
                                            setState(() => _openPopover = null);
                                            widget.onFileTransfer();
                                          },
                                        ),
                                      ),
                                      _DockVerticalDivider(color: p.hairline),
                                      Expanded(
                                        flex: 10,
                                        child: _DockActionButton(
                                          icon: Icons.terminal_rounded,
                                          label: '远程终端',
                                          onTap: () {
                                            setState(() => _openPopover = null);
                                            widget.onTerminal();
                                          },
                                        ),
                                      ),
                                      _DockVerticalDivider(color: p.hairline),
                                      Expanded(
                                        flex: 12,
                                        child: _DockRouteButton(
                                          dotColor: dockRouteDot,
                                          label: dockRouteLabel,
                                          meta: dockRouteLatency,
                                          active: _openPopover ==
                                              _DockPopover.route,
                                          onTap: () => _togglePopover(
                                              _DockPopover.route),
                                        ),
                                      ),
                                      _DockVerticalDivider(color: p.hairline),
                                      Expanded(
                                        flex: 10,
                                        child: _DockActionButton(
                                          icon: Icons.tune_rounded,
                                          label: '偏好设置',
                                          trailingChevron: true,
                                          active: _openPopover ==
                                              _DockPopover.prefs,
                                          onTap: () => _togglePopover(
                                              _DockPopover.prefs),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),

                        const SizedBox(height: GdeskSpace.lg),

                        // Quiet Single-Line Metadata Whisper Bar (Zero Card Bloat)
                        Padding(
                          padding: const EdgeInsets.symmetric(
                              horizontal: GdeskSpace.xs),
                          child: Row(
                            children: [
                              Expanded(
                                child: isControlling
                                    ? Text(
                                        '本机正在控制此设备  ·  ${widget.activeRouteKind?.shortLabel ?? "直连"} ($footerTarget)',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: AppleText.caption(p, size: 12)
                                            .copyWith(
                                          color: p.accent,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      )
                                    : Text(
                                        [
                                          linkDeskPlatformLabel(
                                              device.platform),
                                          if (device.group.trim().isNotEmpty)
                                            device.group.trim(),
                                          if (footerTarget.isNotEmpty)
                                            footerTarget,
                                          if (device.note.trim().isNotEmpty)
                                            device.note.trim()
                                          else if (device
                                              .lastConnectedAt.isNotEmpty)
                                            '上次连接 ${device.lastConnectedAt}',
                                        ].join('  ·  '),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: AppleText.caption(p, size: 12)
                                            .copyWith(color: p.inkTertiary),
                                      ),
                              ),
                              const SizedBox(width: GdeskSpace.md),
                              if (!isControlling &&
                                  widget.onWakeOnLan != null &&
                                  _isDirectOffline) ...[
                                _WhisperActionLink(
                                  icon: Icons.power_settings_new_rounded,
                                  label: '唤醒设备',
                                  onTap: widget.onWakeOnLan!,
                                ),
                                const SizedBox(width: GdeskSpace.md),
                              ],
                              Text(
                                '${_presetLabel(device.preferredPreset)} · ${_scaleLabel(device.preferredScale)}',
                                style: AppleText.caption(p, size: 12)
                                    .copyWith(color: p.inkTertiary),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),

                    // Anchored Frosted Popover: Routes
                    if (_openPopover == _DockPopover.route)
                      Positioned(
                        right: 120,
                        bottom: GdeskWindowGeometry.heroDockHeight + 36,
                        child: _buildRoutePopover(p),
                      ),

                    // Anchored Frosted Popover: Preferences
                    if (_openPopover == _DockPopover.prefs)
                      Positioned(
                        right: 0,
                        bottom: GdeskWindowGeometry.heroDockHeight + 36,
                        child: _buildPrefsPopover(p),
                      ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildHeroCenterAction(
    ApplePalette p, {
    required bool isControlling,
  }) {
    if (isControlling) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _FrostedHeroPill(
            icon: Icons.open_in_new_rounded,
            label: '切回画面',
            onTap: widget.onFocusActive ?? widget.onConnect,
          ),
          if (widget.onDisconnectActive != null) ...[
            const SizedBox(width: GdeskSpace.sm),
            _FrostedHeroPill(
              icon: Icons.power_settings_new_rounded,
              label: '断开',
              danger: true,
              onTap: widget.onDisconnectActive!,
            ),
          ],
        ],
      );
    }

    return _FrostedHeroPill(
      icon: Icons.play_arrow_rounded,
      label: connecting ? '正在进入…' : '进入桌面',
      loading: connecting,
      onTap: connecting ? null : widget.onConnect,
    );
  }

  Widget _buildRoutePopover(ApplePalette p) {
    final routes = device.configuredRoutes;
    return GestureDetector(
      onTap: () {}, // absorb background dismiss tap
      child: Container(
        width: 312,
        padding: const EdgeInsets.all(GdeskSpace.sm),
        decoration: BoxDecoration(
          color: p.cardSolid,
          borderRadius: BorderRadius.circular(AppleRadius.lg),
          border: Border.all(color: p.hairlineStrong),
          boxShadow: p.cardElevation,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 4, 4, 6),
              child: Row(
                children: [
                  Text('连接线路', style: AppleText.section(p)),
                  const Spacer(),
                  Tooltip(
                    message: '刷新测速',
                    child: InkWell(
                      borderRadius: BorderRadius.circular(AppleRadius.xs),
                      onTap: probing ? null : widget.onRefreshProbe,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 3),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.refresh_rounded,
                                size: 13, color: p.inkSecondary),
                            const SizedBox(width: 4),
                            Text(
                              probing ? '测速中' : '测速',
                              style: AppleText.control(p,
                                  size: 11, color: p.inkSecondary),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  if (routes.length < 3) ...[
                    const SizedBox(width: 4),
                    InkWell(
                      borderRadius: BorderRadius.circular(AppleRadius.xs),
                      onTap: () {
                        setState(() => _openPopover = null);
                        widget.onEdit();
                      },
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 3),
                        child: Text(
                          '+ 备用',
                          style: AppleText.control(p,
                              size: 11,
                              weight: FontWeight.w600,
                              color: p.accent),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            for (final route in routes) _buildPopoverRouteRow(p, route),
          ],
        ),
      ),
    );
  }

  Widget _buildPopoverRouteRow(
    ApplePalette p,
    ({SmartRouteKind kind, String target}) route,
  ) {
    RouteProbeOutcome? outcome;
    for (final o in probe?.outcomes ?? const <RouteProbeOutcome>[]) {
      if (o.kind == route.kind) {
        outcome = o;
        break;
      }
    }
    final isRouteActive = widget.activeSession != null &&
        widget.activeRouteKind == route.kind;
    final isBest = probe?.bestRoute?.kind == route.kind &&
        (probe?.bestRoute?.reachable ?? false);

    Color dotColor = p.inkTertiary.withOpacity(0.5);
    String stateText = '未探测';
    if (isRouteActive) {
      dotColor = p.accent;
      stateText = '远控中';
    } else if (route.kind == SmartRouteKind.rustdeskId) {
      dotColor = p.inkSecondary;
      stateText = '中继';
    } else if (probing) {
      dotColor = p.inkSecondary;
      stateText = '测速中';
    } else if (outcome != null) {
      if (outcome.reachable) {
        dotColor = route.kind == SmartRouteKind.lan ? p.green : p.accent;
        stateText = outcome.latencyMs != null ? '${outcome.latencyMs}ms' : '可达';
      } else {
        dotColor = p.orange;
        stateText = '不可达';
      }
    }

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        decoration: BoxDecoration(
          color: (isRouteActive || isBest) ? p.selectedFill : Colors.transparent,
          borderRadius: BorderRadius.circular(AppleRadius.sm),
        ),
        child: Row(
          children: [
            Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(color: dotColor, shape: BoxShape.circle),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Text(
                        route.kind.label,
                        style: AppleText.control(p,
                            size: 12, weight: FontWeight.w600),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        stateText,
                        style: AppleText.mono(
                          p,
                          size: 11,
                          color: (isRouteActive || isBest)
                              ? dotColor
                              : p.inkTertiary,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    route.target,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppleText.mono(p, size: 11, color: p.inkTertiary),
                  ),
                ],
              ),
            ),
            Tooltip(
              message: '复制地址',
              child: IconButton(
                onPressed: () =>
                    widget.onCopyTarget(route.target, route.kind.label),
                iconSize: 14,
                splashRadius: 14,
                constraints: const BoxConstraints(minWidth: 26, minHeight: 26),
                padding: EdgeInsets.zero,
                icon: Icon(Icons.copy_rounded, color: p.inkTertiary),
              ),
            ),
            const SizedBox(width: 4),
            AppleButton(
              label: isRouteActive ? '切回' : '直连',
              style: isRouteActive
                  ? AppleButtonStyle.accent
                  : (isBest
                      ? AppleButtonStyle.primary
                      : AppleButtonStyle.secondary),
              compact: true,
              onPressed: () {
                setState(() => _openPopover = null);
                if (isRouteActive) {
                  (widget.onFocusActive ??
                          () => widget.onConnectRoute(route.kind))
                      .call();
                } else {
                  widget.onConnectRoute(route.kind);
                }
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPrefsPopover(ApplePalette p) {
    return GestureDetector(
      onTap: () {},
      child: Container(
        width: 336,
        padding: const EdgeInsets.all(GdeskSpace.md),
        decoration: BoxDecoration(
          color: p.cardSolid,
          borderRadius: BorderRadius.circular(AppleRadius.lg),
          border: Border.all(color: p.hairlineStrong),
          boxShadow: p.cardElevation,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Text('远控偏好', style: AppleText.section(p)),
                const Spacer(),
                Text(
                  device.name,
                  style: AppleText.caption(p, size: 11)
                      .copyWith(color: p.inkTertiary),
                ),
              ],
            ),
            const SizedBox(height: GdeskSpace.md),
            _CompactPrefRow(
              title: '默认画质',
              trailing: AppleSegmentedControl<String>(
                compact: true,
                selected: device.preferredPreset,
                onChanged: (v) =>
                    widget.onUpdateDevice(device.copyWith(preferredPreset: v)),
                items: const [
                  (value: SmartDevicePreset.office, label: '清晰办公'),
                  (value: SmartDevicePreset.smooth, label: '流畅高帧'),
                  (value: SmartDevicePreset.low, label: '省流'),
                ],
              ),
            ),
            const SizedBox(height: GdeskSpace.sm),
            _CompactPrefRow(
              title: '画面比例',
              trailing: AppleSegmentedControl<String>(
                compact: true,
                selected: device.preferredScale,
                onChanged: (v) =>
                    widget.onUpdateDevice(device.copyWith(preferredScale: v)),
                items: const [
                  (value: SmartDeviceScale.adaptive, label: '适应窗口'),
                  (value: SmartDeviceScale.original, label: '原始 1:1'),
                ],
              ),
            ),
            const SizedBox(height: GdeskSpace.sm),
            _CompactPrefRow(
              title: '反转鼠标滚轮方向',
              trailing: Transform.scale(
                scale: 0.80,
                alignment: Alignment.centerRight,
                child: CupertinoSwitch(
                  value: device.reverseMouseWheel,
                  activeColor: p.green,
                  onChanged: (v) => widget
                      .onUpdateDevice(device.copyWith(reverseMouseWheel: v)),
                ),
              ),
            ),
            if (widget.onConfigureOsPassword != null) ...[
              const SizedBox(height: GdeskSpace.sm),
              Divider(height: 1, color: p.hairline),
              const SizedBox(height: GdeskSpace.sm),
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          '锁屏自动解锁',
                          style: AppleText.caption(p, size: 12)
                              .copyWith(color: p.ink),
                        ),
                        if ((widget.osPasswordLabel ?? '').isNotEmpty)
                          Text(
                            widget.osPasswordLabel!,
                            style: AppleText.caption(p, size: 10.5)
                                .copyWith(color: p.inkTertiary),
                          ),
                      ],
                    ),
                  ),
                  AppleButton(
                    label: (widget.osPasswordLabel ?? '').contains('已')
                        ? '修改'
                        : '设置密码',
                    icon: Icons.lock_open_rounded,
                    style: AppleButtonStyle.secondary,
                    compact: true,
                    onPressed: () {
                      setState(() => _openPopover = null);
                      widget.onConfigureOsPassword?.call();
                    },
                  ),
                ],
              ),
            ],
            if (widget.onWakeOnLan != null) ...[
              const SizedBox(height: GdeskSpace.sm),
              Divider(height: 1, color: p.hairline),
              const SizedBox(height: GdeskSpace.sm),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '局域网远程唤醒 (WoL)',
                      style: AppleText.caption(p, size: 12),
                    ),
                  ),
                  AppleButton(
                    label: '唤醒',
                    icon: Icons.power_settings_new_rounded,
                    style: AppleButtonStyle.secondary,
                    compact: true,
                    onPressed: () {
                      setState(() => _openPopover = null);
                      widget.onWakeOnLan?.call();
                    },
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _FrostedHeroPill extends StatefulWidget {
  const _FrostedHeroPill({
    required this.icon,
    required this.label,
    required this.onTap,
    this.danger = false,
    this.loading = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final bool danger;
  final bool loading;

  @override
  State<_FrostedHeroPill> createState() => _FrostedHeroPillState();
}

class _FrostedHeroPillState extends State<_FrostedHeroPill> {
  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final disabled = widget.onTap == null || widget.loading;
    final bg = widget.danger
        ? (_hovered ? const Color(0xE6D1362E) : const Color(0xD1C22E27))
        : (_hovered ? const Color(0xD6181614) : const Color(0xB8181614));
    final border = widget.danger
        ? const Color(0x66FF8A80)
        : Colors.white.withOpacity(_hovered ? 0.34 : 0.24);
    final isPlay = widget.icon == Icons.play_arrow_rounded;

    return MouseRegion(
      cursor: disabled ? SystemMouseCursors.basic : SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() {
        _hovered = false;
        _pressed = false;
      }),
      child: GestureDetector(
        onTapDown: disabled ? null : (_) => setState(() => _pressed = true),
        onTapUp: disabled ? null : (_) => setState(() => _pressed = false),
        onTapCancel: () => setState(() => _pressed = false),
        onTap: disabled ? null : widget.onTap,
        child: AnimatedScale(
          scale: _pressed && !disabled ? 0.97 : 1.0,
          duration: const Duration(milliseconds: 90),
          curve: Curves.easeOutCubic,
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(AppleRadius.pill),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withOpacity(0.28),
                  blurRadius: 24,
                  offset: const Offset(0, 8),
                ),
              ],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(AppleRadius.pill),
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 140),
                  height: 40,
                  padding: const EdgeInsets.only(left: 16, right: 20),
                  decoration: BoxDecoration(
                    color: bg,
                    borderRadius: BorderRadius.circular(AppleRadius.pill),
                    border: Border.all(color: border, width: 1.0),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (widget.loading)
                        const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            valueColor: AlwaysStoppedAnimation(Colors.white),
                          ),
                        )
                      else
                        Transform.translate(
                          offset: isPlay ? const Offset(1, 0) : Offset.zero,
                          child: Icon(widget.icon, size: 16, color: Colors.white),
                        ),
                      const SizedBox(width: 8),
                      Text(
                        widget.label,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 13,
                          height: 1.0,
                          fontWeight: FontWeight.w600,
                          fontFamilyFallback: AppleText.fontFallback,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _DockVerticalDivider extends StatelessWidget {
  const _DockVerticalDivider({required this.color});
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(width: 1, height: 22, color: color);
  }
}

class _DockActionButton extends StatefulWidget {
  const _DockActionButton({
    required this.icon,
    required this.label,
    required this.onTap,
    this.trailingChevron = false,
    this.active = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool trailingChevron;
  final bool active;

  @override
  State<_DockActionButton> createState() => _DockActionButtonState();
}

class _DockActionButtonState extends State<_DockActionButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final p = ApplePalette.of(context);
    final bg = widget.active
        ? p.selectedFill
        : (_hovered ? p.controlFill : Colors.transparent);
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 130),
          color: bg,
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                widget.icon,
                size: 15,
                color: widget.active ? p.ink : p.inkSecondary,
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  widget.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppleText.control(
                    p,
                    size: 13,
                    weight: widget.active ? FontWeight.w600 : FontWeight.w400,
                    color: p.ink,
                  ),
                ),
              ),
              if (widget.trailingChevron) ...[
                const SizedBox(width: 2),
                Icon(
                  widget.active
                      ? Icons.keyboard_arrow_up_rounded
                      : Icons.keyboard_arrow_down_rounded,
                  size: 15,
                  color: p.inkTertiary,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _DockRouteButton extends StatefulWidget {
  const _DockRouteButton({
    required this.dotColor,
    required this.label,
    required this.onTap,
    this.meta,
    this.active = false,
  });

  final Color dotColor;
  final String label;
  final String? meta;
  final bool active;
  final VoidCallback onTap;

  @override
  State<_DockRouteButton> createState() => _DockRouteButtonState();
}

class _DockRouteButtonState extends State<_DockRouteButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final p = ApplePalette.of(context);
    final bg = widget.active
        ? p.selectedFill
        : (_hovered ? p.controlFill : Colors.transparent);
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 130),
          color: bg,
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 6,
                height: 6,
                decoration: BoxDecoration(
                  color: widget.dotColor,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  widget.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppleText.control(
                    p,
                    size: 13,
                    weight: widget.active ? FontWeight.w600 : FontWeight.w400,
                    color: p.ink,
                  ),
                ),
              ),
              if (widget.meta != null) ...[
                const SizedBox(width: 6),
                Text(
                  widget.meta!,
                  style: AppleText.mono(p, size: 11, color: p.inkTertiary),
                ),
              ],
              const SizedBox(width: 2),
              Icon(
                widget.active
                    ? Icons.keyboard_arrow_up_rounded
                    : Icons.keyboard_arrow_down_rounded,
                size: 15,
                color: p.inkTertiary,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _WhisperActionLink extends StatefulWidget {
  const _WhisperActionLink({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  State<_WhisperActionLink> createState() => _WhisperActionLinkState();
}

class _WhisperActionLinkState extends State<_WhisperActionLink> {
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
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(widget.icon,
                size: 13, color: _hovered ? p.ink : p.inkSecondary),
            const SizedBox(width: 4),
            Text(
              widget.label,
              style: AppleText.control(
                p,
                size: 12,
                color: _hovered ? p.ink : p.inkSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CompactPrefRow extends StatelessWidget {
  const _CompactPrefRow({
    required this.title,
    required this.trailing,
  });

  final String title;
  final Widget trailing;

  @override
  Widget build(BuildContext context) {
    final p = ApplePalette.of(context);
    return Row(
      children: [
        Expanded(
          child: Text(
            title,
            style: AppleText.control(p, size: 12, weight: FontWeight.w600),
          ),
        ),
        const SizedBox(width: GdeskSpace.sm),
        trailing,
      ],
    );
  }
}
