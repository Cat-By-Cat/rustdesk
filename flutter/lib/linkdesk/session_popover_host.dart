import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hbb/models/model.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:get/get.dart';

/// Persisted lightweight LinkDesk toolbar & session UX preferences.
class LinkDeskToolbarPrefs {
  LinkDeskToolbarPrefs._();

  static const String _kOpacityKey = 'linkdesk_toolbar_opacity';
  static const String _kConfirmDisconnectKey = 'linkdesk_confirm_disconnect';
  static const String _kHoverExpandKey = 'linkdesk_toolbar_hover_expand';

  static final RxDouble opacity = _loadInitialOpacity().obs;
  static final RxBool confirmDisconnect =
      _loadBool(_kConfirmDisconnectKey, fallback: true).obs;
  static final RxBool hoverExpand =
      _loadBool(_kHoverExpandKey, fallback: true).obs;

  static double _loadInitialOpacity() {
    try {
      final raw = bind.getLocalFlutterOption(k: _kOpacityKey);
      final parsed = double.tryParse(raw);
      if (parsed != null) {
        return parsed.clamp(0.55, 1.0);
      }
    } catch (e) {
      debugPrint('[LinkDesk] read toolbar opacity failed: $e');
    }
    return 0.92;
  }

  static bool _loadBool(String key, {required bool fallback}) {
    try {
      final raw = bind.getLocalFlutterOption(k: key).trim();
      if (raw == 'Y' || raw == 'true') return true;
      if (raw == 'N' || raw == 'false') return false;
    } catch (e) {
      debugPrint('[LinkDesk] read toolbar pref $key failed: $e');
    }
    return fallback;
  }

  static void setOpacity(double value) {
    final clamped = value.clamp(0.55, 1.0);
    opacity.value = clamped;
    try {
      bind.setLocalFlutterOption(
        k: _kOpacityKey,
        v: clamped.toStringAsFixed(2),
      );
    } catch (e) {
      debugPrint('[LinkDesk] save toolbar opacity failed: $e');
    }
  }

  static void setConfirmDisconnect(bool value) {
    confirmDisconnect.value = value;
    try {
      bind.setLocalFlutterOption(
        k: _kConfirmDisconnectKey,
        v: value ? 'Y' : 'N',
      );
    } catch (e) {
      debugPrint('[LinkDesk] save confirmDisconnect pref failed: $e');
    }
  }

  static void setHoverExpand(bool value) {
    hoverExpand.value = value;
    try {
      bind.setLocalFlutterOption(
        k: _kHoverExpandKey,
        v: value ? 'Y' : 'N',
      );
    } catch (e) {
      debugPrint('[LinkDesk] save hoverExpand pref failed: $e');
    }
  }
}

/// Pure resolved key payload compensating for RustDesk's `swap_modifier_key`
/// so quick-shortcut buttons always deliver the exact intended remote key combo.
class ResolvedRemoteShortcut {
  const ResolvedRemoteShortcut({
    required this.name,
    required this.alt,
    required this.ctrl,
    required this.shift,
    required this.command,
  });

  final String name;
  final bool alt;
  final bool ctrl;
  final bool shift;
  final bool command;
}

ResolvedRemoteShortcut resolveRemoteShortcutSpec({
  required String name,
  bool alt = false,
  bool ctrl = false,
  bool shift = false,
  bool command = false,
  required bool swapCtrlCmdActive,
}) {
  if (!swapCtrlCmdActive) {
    return ResolvedRemoteShortcut(
      name: name,
      alt: alt,
      ctrl: ctrl,
      shift: shift,
      command: command,
    );
  }
  String adjustedName = name;
  if (name == 'Meta') {
    adjustedName = 'VK_CONTROL';
  } else if (name == 'VK_CONTROL') {
    adjustedName = 'Meta';
  }
  return ResolvedRemoteShortcut(
    name: adjustedName,
    alt: alt,
    ctrl: command,
    shift: shift,
    command: ctrl,
  );
}

Future<void> sendLinkDeskRemoteShortcut(
  FFI ffi, {
  required String name,
  bool alt = false,
  bool ctrl = false,
  bool shift = false,
  bool command = false,
}) async {
  final swapActive = bind.sessionGetToggleOptionSync(
    sessionId: ffi.sessionId,
    arg: 'allow_swap_key',
  );
  final spec = resolveRemoteShortcutSpec(
    name: name,
    alt: alt,
    ctrl: ctrl,
    shift: shift,
    command: command,
    swapCtrlCmdActive: swapActive,
  );
  await bind.sessionInputKey(
    sessionId: ffi.sessionId,
    name: spec.name,
    down: false,
    press: true,
    alt: spec.alt,
    ctrl: spec.ctrl,
    shift: spec.shift,
    command: spec.command,
  );
}

/// Tracks whether any LinkDesk floating control popover is currently open so
/// `RemoteToolbar` pauses auto-collapse while the user interacts with it.
class LinkDeskPopoverState {
  LinkDeskPopoverState._();

  static final RxBool isOpen = false.obs;
}

/// Pure computed anchor coordinates for a floating Control-Center popover.
class PopoverAnchorLayout {
  const PopoverAnchorLayout({
    required this.left,
    this.top,
    this.bottom,
    required this.maxHeight,
    required this.scaleAlignment,
  });

  final double left;
  final double? top;
  final double? bottom;
  final double maxHeight;
  final Alignment scaleAlignment;
}

/// Computes non-overlapping viewport-clamped anchor bounds for both horizontal
/// (top/bottom) and vertical (left/right) docked session toolbars.
PopoverAnchorLayout computePopoverAnchorLayout({
  required Offset anchorTopLeft,
  required Size anchorSize,
  required Size screenSize,
  required double panelWidth,
  Axis anchorAxis = Axis.horizontal,
  double margin = 12.0,
  double gap = 10.0,
}) {
  final maxLeft =
      (screenSize.width - panelWidth - margin).clamp(margin, double.infinity);

  if (anchorAxis == Axis.vertical) {
    final anchorCenterX = anchorTopLeft.dx + anchorSize.width / 2;
    final openToRight = anchorCenterX < screenSize.width * 0.5;
    final rawLeft = openToRight
        ? (anchorTopLeft.dx + anchorSize.width + gap)
        : (anchorTopLeft.dx - panelWidth - gap);
    final left = rawLeft.clamp(margin, maxLeft).toDouble();

    final openBelow = anchorTopLeft.dy < screenSize.height * 0.65;
    final double? top = openBelow
        ? anchorTopLeft.dy
            .clamp(margin, (screenSize.height - 220.0).clamp(margin, double.infinity))
            .toDouble()
        : null;
    final double? bottom = openBelow
        ? null
        : (screenSize.height - anchorTopLeft.dy - anchorSize.height)
            .clamp(margin, (screenSize.height - margin).clamp(margin, double.infinity))
            .toDouble();
    final maxHeight = (openBelow
            ? (screenSize.height - (top ?? margin) - margin)
            : (anchorTopLeft.dy + anchorSize.height - margin))
        .clamp(220.0, (screenSize.height - margin * 2).clamp(220.0, double.infinity))
        .toDouble();

    return PopoverAnchorLayout(
      left: left,
      top: top,
      bottom: bottom,
      maxHeight: maxHeight,
      scaleAlignment: openToRight
          ? (openBelow ? Alignment.topLeft : Alignment.bottomLeft)
          : (openBelow ? Alignment.topRight : Alignment.bottomRight),
    );
  }

  final left = (anchorTopLeft.dx + anchorSize.width / 2 - panelWidth / 2)
      .clamp(margin, maxLeft)
      .toDouble();
  final showBelow = anchorTopLeft.dy < screenSize.height * 0.55;
  final double? top = showBelow ? anchorTopLeft.dy + anchorSize.height + gap : null;
  final double? bottom = showBelow
      ? null
      : (screenSize.height - anchorTopLeft.dy + gap)
          .clamp(margin, (screenSize.height - margin).clamp(margin, double.infinity))
          .toDouble();
  final maxHeight = (showBelow
          ? (screenSize.height - (top ?? 60) - margin)
          : (anchorTopLeft.dy - 20))
      .clamp(220.0, (screenSize.height - 40).clamp(220.0, double.infinity))
      .toDouble();

  return PopoverAnchorLayout(
    left: left,
    top: top,
    bottom: bottom,
    maxHeight: maxHeight,
    scaleAlignment: showBelow ? Alignment.topCenter : Alignment.bottomCenter,
  );
}

/// Anchors a frosted Apple Control-Center popover directly next to a toolbar
/// pill button, with outside-click & Escape dismiss, native keyboard-grab
/// suspension while open, and automatic remote focus restoration on dismiss.
Future<void> showLinkDeskSessionPopover({
  required BuildContext anchorContext,
  required FFI ffi,
  required double panelWidth,
  required Widget Function(BuildContext context, VoidCallback close) builder,
  Axis anchorAxis = Axis.horizontal,
  VoidCallback? onRestoreRemoteFocus,
  VoidCallback? onClosed,
}) async {
  final renderBox = anchorContext.findRenderObject() as RenderBox?;
  final overlayBox =
      Overlay.of(anchorContext, rootOverlay: true).context.findRenderObject()
          as RenderBox?;
  if (renderBox == null || overlayBox == null) return;

  final anchorTopLeft =
      renderBox.localToGlobal(Offset.zero, ancestor: overlayBox);
  final layout = computePopoverAnchorLayout(
    anchorTopLeft: anchorTopLeft,
    anchorSize: renderBox.size,
    screenSize: overlayBox.size,
    panelWidth: panelWidth,
    anchorAxis: anchorAxis,
  );

  LinkDeskPopoverState.isOpen.value = true;
  // Release native remote keyboard grab before opening the local dialog so
  // Escape / local inputs never leak to the remote desktop.
  ffi.inputModel.enterOrLeave(false);

  try {
    await showGeneralDialog<void>(
      context: anchorContext,
      useRootNavigator: true,
      barrierDismissible: true,
      barrierLabel: 'Dismiss control popover',
      barrierColor: Colors.transparent,
      transitionDuration: const Duration(milliseconds: 145),
      pageBuilder: (dialogCtx, _, __) {
        void close() {
          if (Navigator.of(dialogCtx, rootNavigator: true).canPop()) {
            Navigator.of(dialogCtx, rootNavigator: true).pop();
          }
        }

        return Focus(
          autofocus: true,
          onKeyEvent: (_, evt) {
            if (evt is KeyDownEvent &&
                evt.logicalKey == LogicalKeyboardKey.escape) {
              close();
              return KeyEventResult.handled;
            }
            return KeyEventResult.ignored;
          },
          child: Stack(
            children: [
              Positioned.fill(
                child: GestureDetector(
                  behavior: HitTestBehavior.translucent,
                  onTap: close,
                  onSecondaryTap: close,
                ),
              ),
              Positioned(
                left: layout.left,
                top: layout.top,
                bottom: layout.bottom,
                child: Material(
                  type: MaterialType.transparency,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(maxHeight: layout.maxHeight),
                    child: SingleChildScrollView(
                      child: builder(dialogCtx, close),
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
      transitionBuilder: (ctx, anim, _, child) {
        final curved =
            CurvedAnimation(parent: anim, curve: Curves.easeOutCubic);
        return FadeTransition(
          opacity: curved,
          child: ScaleTransition(
            scale: Tween<double>(begin: 0.96, end: 1.0).animate(curved),
            alignment: layout.scaleAlignment,
            child: child,
          ),
        );
      },
    );
  } finally {
    LinkDeskPopoverState.isOpen.value = false;
    ffi.inputModel.refreshMousePos();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!LinkDeskPopoverState.isOpen.value) {
        onRestoreRemoteFocus?.call();
        onClosed?.call();
      }
    });
  }
}
