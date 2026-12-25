import 'dart:ui' as ui;

import 'package:flutter/material.dart';

/// Docked screen edge for [LinkDeskAnimatedToolbarDock].
enum LinkDeskDockEdge { top, bottom, left, right }

/// Apple Dynamic-Island / macOS Control-Center inspired fluid dock transition
/// between the expanded floating glass pill and the slim edge indicator notch.
///
/// Key UX properties:
/// - **Edge-anchored spring feel**: expands smoothly out from the docked edge
///   (`320ms`, `Cubic(0.16, 1.0, 0.30, 1.0)`) and tucks back smoothly into the
///   edge (`260ms`, `Cubic(0.32, 0.0, 0.22, 1.0)`), handling mid-flight
///   interruptions seamlessly without snapping.
/// - **Zero idle GPU/hit-test bloat**: when settled expanded (`t == 0`), the
///   collapsed notch is `Offstage`; when settled collapsed (`t == 1`), the
///   expanded glass pill (and its `BackdropFilter`) is `Offstage`, leaving
///   exact layout bounds for hit-testing and drag-preview measurement.
class LinkDeskAnimatedToolbarDock extends StatefulWidget {
  const LinkDeskAnimatedToolbarDock({
    super.key,
    required this.collapsed,
    required this.edge,
    required this.expandedChild,
    required this.collapsedChild,
    this.expandDuration = const Duration(milliseconds: 320),
    this.collapseDuration = const Duration(milliseconds: 260),
    this.onAnimationSettled,
  });

  final bool collapsed;
  final LinkDeskDockEdge edge;
  final Widget expandedChild;
  final Widget collapsedChild;
  final Duration expandDuration;
  final Duration collapseDuration;
  final VoidCallback? onAnimationSettled;

  /// Apple fluid spring-out deceleration (snappy takeoff, silky velvet settle).
  static const Curve expandCurve = Cubic(0.16, 1.0, 0.30, 1.0);

  /// Smooth macOS tuck-away curve back into the screen bezel.
  static const Curve collapseCurve = Cubic(0.32, 0.0, 0.22, 1.0);

  @override
  State<LinkDeskAnimatedToolbarDock> createState() =>
      _LinkDeskAnimatedToolbarDockState();
}

class _LinkDeskAnimatedToolbarDockState
    extends State<LinkDeskAnimatedToolbarDock>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      value: widget.collapsed ? 1.0 : 0.0,
    )..addStatusListener(_handleStatus);
  }

  void _handleStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed ||
        status == AnimationStatus.dismissed) {
      widget.onAnimationSettled?.call();
    }
  }

  @override
  void didUpdateWidget(covariant LinkDeskAnimatedToolbarDock oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.collapsed != oldWidget.collapsed) {
      if (widget.collapsed) {
        _controller.animateTo(
          1.0,
          duration: widget.collapseDuration,
          curve: LinkDeskAnimatedToolbarDock.collapseCurve,
        );
      } else {
        _controller.animateTo(
          0.0,
          duration: widget.expandDuration,
          curve: LinkDeskAnimatedToolbarDock.expandCurve,
        );
      }
    }
  }

  @override
  void dispose() {
    _controller.removeStatusListener(_handleStatus);
    _controller.dispose();
    super.dispose();
  }

  Alignment _edgeAlignment(LinkDeskDockEdge edge) {
    switch (edge) {
      case LinkDeskDockEdge.top:
        return Alignment.topCenter;
      case LinkDeskDockEdge.bottom:
        return Alignment.bottomCenter;
      case LinkDeskDockEdge.left:
        return Alignment.centerLeft;
      case LinkDeskDockEdge.right:
        return Alignment.centerRight;
    }
  }

  Offset _retractOffset(LinkDeskDockEdge edge, double px) {
    switch (edge) {
      case LinkDeskDockEdge.top:
        return Offset(0, -px);
      case LinkDeskDockEdge.bottom:
        return Offset(0, px);
      case LinkDeskDockEdge.left:
        return Offset(-px, 0);
      case LinkDeskDockEdge.right:
        return Offset(px, 0);
    }
  }

  @override
  Widget build(BuildContext context) {
    final anchor = _edgeAlignment(widget.edge);
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final t = _controller.value;

        // Expanded frosted pill: glides & scales smoothly into the docked edge.
        final expandedOpacity = (1.0 - (t / 0.72)).clamp(0.0, 1.0);
        final expandedScale = ui.lerpDouble(1.0, 0.86, t)!;
        final expandedOffset = _retractOffset(widget.edge, 14.0 * t);

        // Collapsed slim notch: emerges smoothly out of the bezel in the
        // second half of collapse, and yields rapidly on expand.
        final handleT = ((t - 0.38) / 0.62).clamp(0.0, 1.0);
        final handleOpacity = handleT;
        final handleScale = ui.lerpDouble(0.76, 1.0, handleT)!;
        final handleOffset = _retractOffset(widget.edge, 6.0 * (1.0 - handleT));

        return Stack(
          alignment: anchor,
          clipBehavior: Clip.none,
          children: [
            Offstage(
              offstage: t >= 1.0,
              child: IgnorePointer(
                ignoring: t > 0.15,
                child: Transform.translate(
                  offset: expandedOffset,
                  child: Transform.scale(
                    scale: expandedScale,
                    alignment: anchor,
                    child: Opacity(
                      opacity: expandedOpacity,
                      child: widget.expandedChild,
                    ),
                  ),
                ),
              ),
            ),
            Offstage(
              offstage: t <= 0.0,
              child: IgnorePointer(
                ignoring: t < 0.75,
                child: Transform.translate(
                  offset: handleOffset,
                  child: Transform.scale(
                    scale: handleScale,
                    alignment: anchor,
                    child: Opacity(
                      opacity: handleOpacity,
                      child: widget.collapsedChild,
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}
