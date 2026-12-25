import 'dart:async';

/// Deterministic state machine governing the floating session toolbar's
/// hover-expand (with anti-accidental delay) and symmetric pointer-exit
/// auto-collapse behavior.
///
/// Mental model (Windows RDP / Parsec / Apple HIG aligned):
/// - **Pinned (`pinned == true`)**: Toolbar stays expanded continuously until
///   the user explicitly unpins or clicks Collapse.
/// - **Unpinned (`pinned == false`, default)**:
///   1. When collapsed, hovering the edge indicator pill waits [expandDelay]
///      (default 380ms) before expanding so quick cursor sweeps across the
///      macOS menu bar / browser tabs never accidentally pop open the bar.
///      Clicking the pill always expands immediately.
///      If [hoverExpandEnabled] is false, only an explicit click expands it.
///   2. While the pointer is over the expanded bar (`pointerOverToolbar`),
///      a popover/dialog is open (`popoverOpen`), or the bar is being dragged
///      (`dragging`), auto-collapse is paused.
///   3. The moment the pointer leaves the expanded bar (or a popover closes
///      while the pointer is outside, or the user unpins while outside),
///      a [collapseDelay] (default 900ms) timer starts and reliably collapses
///      the bar back to the edge indicator — independent of canvas enter events.
class ToolbarAutoCollapseController {
  ToolbarAutoCollapseController({
    required this.onExpand,
    required this.onCollapse,
    this.expandDelay = const Duration(milliseconds: 380),
    this.collapseDelay = const Duration(milliseconds: 900),
    bool pinned = false,
    bool collapsed = false,
    bool hoverExpandEnabled = true,
  })  : _pinned = pinned,
        _collapsed = collapsed,
        _hoverExpandEnabled = hoverExpandEnabled;

  final void Function() onExpand;
  final void Function() onCollapse;
  final Duration expandDelay;
  final Duration collapseDelay;

  bool _pinned;
  bool _collapsed;
  bool _hoverExpandEnabled;
  bool _pointerOverHandle = false;
  bool _pointerOverToolbar = false;
  bool _popoverOpen = false;
  bool _dragging = false;
  bool _disposed = false;

  Timer? _expandTimer;
  Timer? _collapseTimer;

  bool get pinned => _pinned;
  bool get collapsed => _collapsed;
  bool get hoverExpandEnabled => _hoverExpandEnabled;
  bool get pointerOverToolbar => _pointerOverToolbar;
  bool get popoverOpen => _popoverOpen;

  void syncExternalState({
    bool? pinned,
    bool? collapsed,
    bool? hoverExpandEnabled,
  }) {
    if (_disposed) return;
    final wasPinned = _pinned;
    if (pinned != null) _pinned = pinned;
    if (collapsed != null) {
      _collapsed = collapsed;
      if (_collapsed) {
        _cancelCollapseTimer();
        _pointerOverToolbar = false;
      }
    }
    if (hoverExpandEnabled != null) {
      _hoverExpandEnabled = hoverExpandEnabled;
      if (!_hoverExpandEnabled) {
        _cancelExpandTimer();
      }
    }
    if (wasPinned && !_pinned && !_collapsed) {
      _scheduleCollapseIfEligible();
    } else if (_pinned) {
      _cancelCollapseTimer();
    }
  }

  /// Pointer entered the collapsed edge indicator pill.
  void onHandleHoverEnter() {
    if (_disposed) return;
    _pointerOverHandle = true;
    if (!_collapsed || !_hoverExpandEnabled || _dragging) return;
    _cancelExpandTimer();
    _expandTimer = Timer(expandDelay, () {
      if (_disposed || !_pointerOverHandle || !_collapsed || _dragging) return;
      _collapsed = false;
      onExpand();
      // If pointer isn't hovering the newly expanded bar after layout,
      // schedule a fallback collapse check so it can never get stuck open.
      _scheduleCollapseIfEligible();
    });
  }

  /// Pointer left the collapsed edge indicator pill.
  void onHandleHoverExit() {
    if (_disposed) return;
    _pointerOverHandle = false;
    _cancelExpandTimer();
  }

  /// User explicitly clicked the collapsed edge pill or collapse button.
  void onExplicitToggle({required bool nextCollapsed}) {
    if (_disposed) return;
    _cancelExpandTimer();
    _cancelCollapseTimer();
    _collapsed = nextCollapsed;
    if (nextCollapsed) {
      _pointerOverToolbar = false;
      onCollapse();
    } else {
      onExpand();
      _scheduleCollapseIfEligible();
    }
  }

  /// Pointer entered the expanded floating toolbar (or its attached handle).
  void onToolbarPointerEnter() {
    if (_disposed) return;
    _pointerOverToolbar = true;
    _cancelCollapseTimer();
  }

  /// Pointer left the expanded floating toolbar.
  void onToolbarPointerExit() {
    if (_disposed) return;
    _pointerOverToolbar = false;
    _scheduleCollapseIfEligible();
  }

  /// User moved pointer back onto the remote desktop canvas.
  void onCanvasPointerEnter() {
    if (_disposed) return;
    if (!_pointerOverToolbar) {
      _scheduleCollapseIfEligible();
    }
  }

  void setPopoverOpen(bool open) {
    if (_disposed) return;
    _popoverOpen = open;
    if (open) {
      _cancelCollapseTimer();
    } else {
      _scheduleCollapseIfEligible();
    }
  }

  void setDragging(bool dragging) {
    if (_disposed) return;
    _dragging = dragging;
    if (dragging) {
      _cancelExpandTimer();
      _cancelCollapseTimer();
    } else {
      _scheduleCollapseIfEligible();
    }
  }

  void _scheduleCollapseIfEligible() {
    _cancelCollapseTimer();
    if (_disposed ||
        _pinned ||
        _collapsed ||
        _pointerOverToolbar ||
        _popoverOpen ||
        _dragging) {
      return;
    }
    _collapseTimer = Timer(collapseDelay, () {
      if (_disposed ||
          _pinned ||
          _collapsed ||
          _pointerOverToolbar ||
          _popoverOpen ||
          _dragging) {
        return;
      }
      _collapsed = true;
      onCollapse();
    });
  }

  void _cancelExpandTimer() {
    _expandTimer?.cancel();
    _expandTimer = null;
  }

  void _cancelCollapseTimer() {
    _collapseTimer?.cancel();
    _collapseTimer = null;
  }

  void dispose() {
    _disposed = true;
    _cancelExpandTimer();
    _cancelCollapseTimer();
  }
}
