import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/common/shared_state.dart';
import 'package:flutter_hbb/common/widgets/dialog.dart';
import 'package:flutter_hbb/common/widgets/toolbar.dart';
import 'package:flutter_hbb/consts.dart';
import 'package:flutter_hbb/models/chat_model.dart';
import 'package:flutter_hbb/models/model.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:flutter_hbb/models/state_model.dart';
import 'package:get/get.dart';
import 'package:provider/provider.dart';

import 'apple_theme.dart';
import 'session_display_popover.dart';
import 'session_input_popover.dart';
import 'session_popover_host.dart';
import 'session_safety_dialogs.dart';
import 'session_tools_popover.dart';

/// High-level streaming presets mapped directly to RustDesk's native FFI hooks.
enum SessionPreset {
  officeClear,
  smoothHighFps,
  lowLatency,
}

extension SessionPresetMeta on SessionPreset {
  String get title {
    switch (this) {
      case SessionPreset.officeClear:
        return '清晰办公';
      case SessionPreset.smoothHighFps:
        return '流畅高帧';
      case SessionPreset.lowLatency:
        return '极速省流';
    }
  }

  String get subtitle {
    switch (this) {
      case SessionPreset.officeClear:
        return '高画质 · 60 FPS · 优先真彩文字';
      case SessionPreset.smoothHighFps:
        return '均衡画质 · 120 FPS · 丝滑滚动';
      case SessionPreset.lowLatency:
        return '响应优先 · 30 FPS · 弱网省流';
    }
  }

  String get imageQuality {
    switch (this) {
      case SessionPreset.officeClear:
        return kRemoteImageQualityBest;
      case SessionPreset.smoothHighFps:
        return kRemoteImageQualityBalanced;
      case SessionPreset.lowLatency:
        return kRemoteImageQualityLow;
    }
  }

  int get targetFps {
    switch (this) {
      case SessionPreset.officeClear:
        return 60;
      case SessionPreset.smoothHighFps:
        return 120;
      case SessionPreset.lowLatency:
        return 30;
    }
  }

  bool get preferTrueColor => this == SessionPreset.officeClear;
}

/// Applies a scene preset through RustDesk's native session FFI.
Future<void> applySessionPreset(FFI ffi, SessionPreset preset) async {
  final sessionId = ffi.sessionId;
  await bind.sessionSetImageQuality(
    sessionId: sessionId,
    value: preset.imageQuality,
  );
  await bind.sessionSetCustomFps(
    sessionId: sessionId,
    fps: preset.targetFps,
  );
  final currentI444 =
      bind.sessionGetToggleOptionSync(sessionId: sessionId, arg: kOptionI444);
  if (currentI444 != preset.preferTrueColor) {
    await bind.sessionToggleOption(sessionId: sessionId, value: kOptionI444);
    bind.sessionChangePreferCodec(sessionId: sessionId);
  }
}

/// Compact live telemetry capsule ("4ms · 60fps") inside the floating session
/// bar. Clicking toggles the expanded frosted QualityMonitor card.
class SessionMetricsPill extends StatelessWidget {
  const SessionMetricsPill({
    super.key,
    required this.ffi,
    this.compact = false,
  });

  final FFI ffi;
  final bool compact;

  Color _delayColor(int? delayMs) {
    if (delayMs == null) return LinkDeskSessionPalette.inkDim;
    if (delayMs <= 35) return LinkDeskSessionPalette.green;
    if (delayMs <= 100) return LinkDeskSessionPalette.orange;
    return LinkDeskSessionPalette.red;
  }

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider.value(
      value: ffi.qualityMonitorModel,
      child: Consumer<QualityMonitorModel>(
        builder: (context, model, _) {
          final delayRaw = model.data.delay;
          final delayMs = int.tryParse(delayRaw ?? '');
          final fpsRaw = model.data.fps;
          final fpsText = (fpsRaw != null && fpsRaw.trim().isNotEmpty)
              ? '${fpsRaw.trim()}fps'
              : '--fps';
          final delayText = delayMs != null ? '${delayMs}ms' : '--ms';
          final color = _delayColor(delayMs);

          return Tooltip(
            message: model.show
                ? '隐藏详细性能面板（$delayText · $fpsText）'
                : '显示详细性能面板（$delayText · $fpsText）',
            child: InkWell(
              borderRadius: BorderRadius.circular(AppleRadius.pill),
              onTap: () async {
                await bind.sessionToggleOption(
                  sessionId: ffi.sessionId,
                  value: 'show-quality-monitor',
                );
                await model.checkShowQualityMonitor(ffi.sessionId);
              },
              child: compact
                  ? Container(
                      width: 30,
                      padding: const EdgeInsets.symmetric(vertical: 5),
                      margin: const EdgeInsets.symmetric(vertical: 1.5),
                      decoration: BoxDecoration(
                        color: model.show
                            ? Colors.white.withOpacity(0.16)
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 6,
                            height: 6,
                            decoration: BoxDecoration(
                              color: color,
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            delayMs != null ? '$delayMs' : '--',
                            style: const TextStyle(
                              color: LinkDeskSessionPalette.inkPrimary,
                              fontSize: 10,
                              fontWeight: FontWeight.w600,
                              fontFeatures: [FontFeature.tabularFigures()],
                              height: 1.0,
                            ),
                          ),
                        ],
                      ),
                    )
                  : Container(
                      height: 28,
                      padding: const EdgeInsets.symmetric(horizontal: 9),
                      margin: const EdgeInsets.symmetric(horizontal: 1.5),
                      decoration: BoxDecoration(
                        color: model.show
                            ? Colors.white.withOpacity(0.16)
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(AppleRadius.pill),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 6,
                            height: 6,
                            decoration: BoxDecoration(
                              color: color,
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Text(
                            '$delayText · $fpsText',
                            style: const TextStyle(
                              color: LinkDeskSessionPalette.inkPrimary,
                              fontSize: 12,
                              fontWeight: FontWeight.w500,
                              fontFeatures: [FontFeature.tabularFigures()],
                              height: 1.0,
                            ),
                          ),
                        ],
                      ),
                    ),
            ),
          );
        },
      ),
    );
  }
}

/// Streamlined Apple Control-Center floating session bar uniting telemetry,
/// Display & Quality, Input & Shortcuts, Tools Grid, dynamic active-state
/// indicators, Pin, Fullscreen, and Disconnect in a single clean capsule.
class LinkDeskSessionControlBar extends StatefulWidget {
  const LinkDeskSessionControlBar({
    super.key,
    required this.id,
    required this.ffi,
    required this.pinned,
    required this.onTogglePin,
    required this.onToggleFullscreen,
    this.onCollapseToolbar,
    this.direction = Axis.horizontal,
    this.onRestoreRemoteFocus,
    this.onPopoverClosed,
  });

  final String id;
  final FFI ffi;
  final bool pinned;
  final VoidCallback onTogglePin;
  final ValueChanged<bool> onToggleFullscreen;
  final VoidCallback? onCollapseToolbar;
  final Axis direction;
  final VoidCallback? onRestoreRemoteFocus;
  final VoidCallback? onPopoverClosed;

  @override
  State<LinkDeskSessionControlBar> createState() =>
      _LinkDeskSessionControlBarState();
}

class _LinkDeskSessionControlBarState extends State<LinkDeskSessionControlBar> {
  void _refreshBar() {
    if (mounted) setState(() {});
  }

  Future<void> _openPopover({
    required BuildContext anchorContext,
    required double panelWidth,
    required Widget Function(BuildContext context, VoidCallback close) builder,
  }) async {
    await showLinkDeskSessionPopover(
      anchorContext: anchorContext,
      ffi: widget.ffi,
      panelWidth: panelWidth,
      anchorAxis: widget.direction,
      onRestoreRemoteFocus: widget.onRestoreRemoteFocus,
      onClosed: () {
        _refreshBar();
        widget.onPopoverClosed?.call();
      },
      builder: builder,
    );
    _refreshBar();
  }

  @override
  Widget build(BuildContext context) {
    final id = widget.id;
    final ffi = widget.ffi;
    final isVertical = widget.direction == Axis.vertical;
    final hideDisplay =
        bind.mainGetBuildinOption(key: kOptionHideToolbarDisplaySettings) ==
            'Y';
    final hideKeyboard =
        bind.mainGetBuildinOption(key: kOptionHideToolbarKeyboardSettings) ==
            'Y';

    return MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: ffi.ffiModel),
        ChangeNotifierProvider.value(value: ffi.recordingModel),
      ],
      child: Consumer2<FfiModel, RecordingModel>(
        builder: (context, ffiModel, recordingModel, _) {
          final pi = ffiModel.pi;
          final privacyState = PrivacyModeState.find(id);
          final curDisplay = CurrentDisplayState.find(id);

          return Flex(
            direction: widget.direction,
            mainAxisSize: MainAxisSize.min,
            children: [
              // 1. Live telemetry capsule ("4ms · 60fps" -> toggles frosted HUD)
              SessionMetricsPill(ffi: ffi, compact: isVertical),

              // 2. Multi-monitor quick switcher (only when remote has >1 screens)
              Obx(() {
                final showMulti = (privacyState.isEmpty ||
                        allowDisplaySwitchInPrivacyMode(
                            pi, privacyState.value)) &&
                    pi.displaysCount.value > 1;
                if (!showMulti) return const SizedBox.shrink();
                final cur = curDisplay.value;
                final total = pi.displays.length;
                final label = cur == kAllDisplayValue
                    ? '全部屏'
                    : '屏 ${cur + 1}/$total';
                return _BarPopoverTrigger(
                  icon: Icons.monitor_outlined,
                  label: label,
                  compact: isVertical,
                  tooltip: '点击切换到下一块屏幕（$label）；在「画面」中可独立窗口分屏',
                  onTap: () {
                    final next = cur == kAllDisplayValue ? 0 : (cur + 1) % total;
                    openMonitorInTheSameTab(next, ffi, pi,
                        updateCursorPos: false);
                  },
                );
              }),

              // 3. Display & Quality unified Control Center popover
              if (!hideDisplay)
                Builder(
                  builder: (btnCtx) => _BarPopoverTrigger(
                    icon: Icons.tune_rounded,
                    label: '画面',
                    compact: isVertical,
                    tooltip: '画质、帧率、多屏分窗、虚拟屏与分辨率',
                    onTap: () => unawaited(_openPopover(
                      anchorContext: btnCtx,
                      panelWidth: 316,
                      builder: (_, close) => SessionDisplayPopover(
                        id: id,
                        ffi: ffi,
                        onClose: close,
                      ),
                    )),
                  ),
                ),

              // 4. Input, Win<->Mac & Shortcuts unified popover
              if (!hideKeyboard && ffiModel.keyboard)
                Builder(
                  builder: (btnCtx) {
                    final swapOn = bind.sessionGetToggleOptionSync(
                        sessionId: ffi.sessionId, arg: 'allow_swap_key');
                    final highlighted = ffiModel.viewOnly || swapOn;
                    return _BarPopoverTrigger(
                      icon: ffiModel.viewOnly
                          ? Icons.visibility_outlined
                          : Icons.keyboard_outlined,
                      label: ffiModel.viewOnly ? '只读' : '键鼠',
                      compact: isVertical,
                      tooltip: '键鼠模式、Mac 适配与系统组合键',
                      active: highlighted,
                      onTap: () => unawaited(_openPopover(
                        anchorContext: btnCtx,
                        panelWidth: 296,
                        builder: (_, close) => SessionInputPopover(
                          id: id,
                          ffi: ffi,
                          onClose: close,
                          onOptionChanged: _refreshBar,
                        ),
                      )),
                    );
                  },
                ),

              // 5. Tools 2-column Control Center grid popover
              Builder(
                builder: (btnCtx) => Obx(() {
                  final hasAlertDot = recordingModel.start ||
                      privacyState.isNotEmpty ||
                      ffi.chatModel.voiceCallStatus.value ==
                          VoiceCallStatus.connected;
                  return _BarPopoverTrigger(
                    icon: Icons.grid_view_rounded,
                    label: '工具',
                    compact: isVertical,
                    tooltip: '文件、终端、声音、防窥、录屏与更多',
                    alertDotColor: recordingModel.start
                        ? LinkDeskSessionPalette.red
                        : (privacyState.isNotEmpty
                            ? LinkDeskSessionPalette.purple
                            : (hasAlertDot
                                ? LinkDeskSessionPalette.green
                                : null)),
                    onTap: () => unawaited(_openPopover(
                      anchorContext: btnCtx,
                      panelWidth: 304,
                      builder: (_, close) => SessionToolsPopover(
                        id: id,
                        ffi: ffi,
                        onClose: close,
                      ),
                    )),
                  );
                }),
              ),

              // 6. Dynamic active-state quick stop pills (only visible when active!)
              if (recordingModel.start)
                _BarPopoverTrigger(
                  icon: Icons.fiber_manual_record_rounded,
                  label: 'REC',
                  compact: isVertical,
                  tooltip: '点击停止录屏',
                  active: true,
                  activeColor: LinkDeskSessionPalette.red,
                  onTap: () => recordingModel.toggle(),
                ),
              Obx(() {
                if (privacyState.isEmpty) return const SizedBox.shrink();
                return _BarPopoverTrigger(
                  icon: Icons.visibility_off_rounded,
                  label: '防窥中',
                  compact: isVertical,
                  tooltip: '点击退出防窥黑屏',
                  active: true,
                  activeColor: LinkDeskSessionPalette.purple,
                  onTap: () {
                    final menus = toolbarPrivacyMode(
                        privacyState, context, id, ffi);
                    if (menus.isNotEmpty) {
                      final active = menus.firstWhere((m) => m.value,
                          orElse: () => menus.first);
                      active.onChanged?.call(false);
                    }
                  },
                );
              }),
              Obx(() {
                final st = ffi.chatModel.voiceCallStatus.value;
                if (st != VoiceCallStatus.connected &&
                    st != VoiceCallStatus.waitingForResponse) {
                  return const SizedBox.shrink();
                }
                return _BarPopoverTrigger(
                  icon: Icons.call_end_rounded,
                  label: st == VoiceCallStatus.connected ? '通话中' : '呼叫中',
                  compact: isVertical,
                  tooltip: '点击结束语音通话',
                  active: true,
                  activeColor: LinkDeskSessionPalette.green,
                  onTap: () =>
                      bind.sessionCloseVoiceCall(sessionId: ffi.sessionId),
                );
              }),

              // Hairline divider before window/session controls
              Container(
                width: isVertical ? 16 : 1,
                height: isVertical ? 1 : 16,
                margin: isVertical
                    ? const EdgeInsets.symmetric(vertical: 5)
                    : const EdgeInsets.symmetric(horizontal: 5),
                color: Colors.white.withOpacity(0.14),
              ),

              // 7. Pin toolbar
              _BarIconButton(
                icon: widget.pinned
                    ? Icons.push_pin_rounded
                    : Icons.push_pin_outlined,
                tooltip: widget.pinned ? '取消常驻（移开自动收起）' : '固定常驻悬浮条',
                active: widget.pinned,
                onTap: widget.onTogglePin,
              ),

              // 8. Fullscreen toggle
              Obx(() {
                final fs = stateGlobal.fullscreen.value;
                return _BarIconButton(
                  icon: fs
                      ? Icons.fullscreen_exit_rounded
                      : Icons.fullscreen_rounded,
                  tooltip: fs ? '退出全屏' : '全屏显示',
                  active: fs,
                  onTap: () => widget.onToggleFullscreen(!fs),
                );
              }),

              // 9. Explicit collapse-to-edge button (smoothly tucks away while
              // pinned so the bar clearly reads as locked in place).
              if (widget.onCollapseToolbar != null)
                AnimatedSize(
                  duration: const Duration(milliseconds: 220),
                  curve: const Cubic(0.22, 1.0, 0.36, 1.0),
                  alignment: Alignment.center,
                  child: AnimatedOpacity(
                    duration: const Duration(milliseconds: 160),
                    opacity: widget.pinned ? 0.0 : 1.0,
                    child: widget.pinned
                        ? const SizedBox.shrink()
                        : _BarIconButton(
                            icon: isVertical
                                ? Icons.unfold_less_rounded
                                : Icons.keyboard_arrow_up_rounded,
                            tooltip: '收起悬浮条',
                            onTap: widget.onCollapseToolbar!,
                          ),
                  ),
                ),

              // Distinct divider separating toolbar chrome from session termination
              Container(
                width: isVertical ? 16 : 1,
                height: isVertical ? 1 : 16,
                margin: isVertical
                    ? const EdgeInsets.symmetric(vertical: 5)
                    : const EdgeInsets.symmetric(horizontal: 5),
                color: Colors.white.withOpacity(0.14),
              ),

              // 10. Explicit Disconnect session button (never ambiguous bare '×')
              _BarDisconnectButton(
                compact: isVertical,
                onTap: () async {
                  if (await showConnEndAuditDialogCloseCanceled(ffi: ffi)) {
                    return;
                  }
                  if (!context.mounted) return;
                  final ok = await showLinkDeskDisconnectConfirmDialog(
                    context,
                    deviceLabel: pi.hostname.isNotEmpty ? pi.hostname : id,
                  );
                  if (ok) {
                    closeConnection(id: id);
                  }
                },
              ),
            ],
          );
        },
      ),
    );
  }
}

class _BarPopoverTrigger extends StatefulWidget {
  const _BarPopoverTrigger({
    required this.icon,
    required this.label,
    required this.tooltip,
    required this.onTap,
    this.compact = false,
    this.active = false,
    this.activeColor = LinkDeskSessionPalette.accent,
    this.alertDotColor,
  });

  final IconData icon;
  final String label;
  final String tooltip;
  final VoidCallback onTap;
  final bool compact;
  final bool active;
  final Color activeColor;
  final Color? alertDotColor;

  @override
  State<_BarPopoverTrigger> createState() => _BarPopoverTriggerState();
}

class _BarPopoverTriggerState extends State<_BarPopoverTrigger> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final bg = widget.active
        ? widget.activeColor.withOpacity(_hovered ? 0.34 : 0.24)
        : (_hovered ? Colors.white.withOpacity(0.14) : Colors.transparent);
    final fg = widget.active ? Colors.white : LinkDeskSessionPalette.inkPrimary;

    return Tooltip(
      message: widget.tooltip,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          onTap: widget.onTap,
          child: widget.compact
              ? AnimatedContainer(
                  duration: const Duration(milliseconds: 110),
                  width: 30,
                  height: 30,
                  margin: const EdgeInsets.symmetric(vertical: 1.5),
                  decoration: BoxDecoration(
                    color: bg,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      Icon(widget.icon, size: 15.5, color: fg),
                      if (widget.alertDotColor != null)
                        Positioned(
                          top: 4,
                          right: 4,
                          child: Container(
                            width: 5,
                            height: 5,
                            decoration: BoxDecoration(
                              color: widget.alertDotColor,
                              shape: BoxShape.circle,
                            ),
                          ),
                        ),
                    ],
                  ),
                )
              : AnimatedContainer(
                  duration: const Duration(milliseconds: 110),
                  height: 28,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  margin:
                      const EdgeInsets.symmetric(horizontal: 1.5, vertical: 2),
                  decoration: BoxDecoration(
                    color: bg,
                    borderRadius: BorderRadius.circular(AppleRadius.pill),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(widget.icon, size: 14.5, color: fg),
                      const SizedBox(width: 5),
                      Text(
                        widget.label,
                        style: TextStyle(
                          color: fg,
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                          height: 1.0,
                          fontFamilyFallback: AppleText.fontFallback,
                        ),
                      ),
                      if (widget.alertDotColor != null) ...[
                        const SizedBox(width: 5),
                        Container(
                          width: 5.5,
                          height: 5.5,
                          decoration: BoxDecoration(
                            color: widget.alertDotColor,
                            shape: BoxShape.circle,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
        ),
      ),
    );
  }
}

class _BarIconButton extends StatefulWidget {
  const _BarIconButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.active = false,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final bool active;

  @override
  State<_BarIconButton> createState() => _BarIconButtonState();
}

class _BarIconButtonState extends State<_BarIconButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final bg = widget.active
        ? LinkDeskSessionPalette.accent.withOpacity(_hovered ? 0.34 : 0.24)
        : (_hovered ? Colors.white.withOpacity(0.14) : Colors.transparent);
    final fg = widget.active ? Colors.white : LinkDeskSessionPalette.inkSoft;

    return Tooltip(
      message: widget.tooltip,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          onTap: widget.onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 110),
            width: 28,
            height: 28,
            margin: const EdgeInsets.symmetric(horizontal: 1.5, vertical: 2),
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(AppleRadius.pill),
            ),
            child: Icon(widget.icon, size: 15.5, color: fg),
          ),
        ),
      ),
    );
  }
}

class _BarDisconnectButton extends StatefulWidget {
  const _BarDisconnectButton({
    required this.compact,
    required this.onTap,
  });

  final bool compact;
  final VoidCallback onTap;

  @override
  State<_BarDisconnectButton> createState() => _BarDisconnectButtonState();
}

class _BarDisconnectButtonState extends State<_BarDisconnectButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final bg = _hovered
        ? LinkDeskSessionPalette.red
        : LinkDeskSessionPalette.red.withOpacity(0.14);
    final fg = _hovered ? Colors.white : const Color(0xFFFF6961);

    return Tooltip(
      message: '断开远控连接',
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          onTap: widget.onTap,
          child: widget.compact
              ? AnimatedContainer(
                  duration: const Duration(milliseconds: 110),
                  width: 30,
                  height: 30,
                  margin: const EdgeInsets.symmetric(vertical: 1.5),
                  decoration: BoxDecoration(
                    color: bg,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Icon(Icons.power_settings_new_rounded,
                      size: 15.5, color: fg),
                )
              : AnimatedContainer(
                  duration: const Duration(milliseconds: 110),
                  height: 28,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  margin:
                      const EdgeInsets.symmetric(horizontal: 1.5, vertical: 2),
                  decoration: BoxDecoration(
                    color: bg,
                    borderRadius: BorderRadius.circular(AppleRadius.pill),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.power_settings_new_rounded,
                          size: 14, color: fg),
                      const SizedBox(width: 4.5),
                      Text(
                        '断开',
                        style: TextStyle(
                          color: fg,
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                          height: 1.0,
                          fontFamilyFallback: AppleText.fontFallback,
                        ),
                      ),
                    ],
                  ),
                ),
        ),
      ),
    );
  }
}
