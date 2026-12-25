import 'package:flutter/material.dart';

import 'apple_theme.dart';

/// Pure presentation data for a single remote display monitor.
class DisplayMonitorItem {
  const DisplayMonitorItem({
    required this.index,
    required this.width,
    required this.height,
    required this.isCurrent,
    this.isVirtual = false,
  });

  final int index;
  final int width;
  final int height;
  final bool isCurrent;
  final bool isVirtual;

  String get title => '屏幕 ${index + 1}';
  String get resolutionLabel =>
      (width > 0 && height > 0) ? '$width×$height' : '';
}

/// Picks the smallest unused 1-based virtual display slot in `[1..maxCount]`,
/// or `null` when all slots are active.
int? nextAvailableVirtualDisplaySlot(
  Iterable<int> activeSlots, {
  int maxCount = 4,
}) {
  final occupied = activeSlots.toSet();
  for (var slot = 1; slot <= maxCount; slot++) {
    if (!occupied.contains(slot)) return slot;
  }
  return null;
}

/// Top-level multi-monitor switcher supporting same-window switching,
/// pop-out into an independent window (multi-monitor to multi-monitor),
/// merged "all screens" view, and one-click span across all local monitors.
class SessionMultiDisplaySection extends StatelessWidget {
  const SessionMultiDisplaySection({
    super.key,
    required this.monitors,
    required this.isAllDisplaysSelected,
    required this.supportsMultiWindow,
    required this.localMonitorCount,
    required this.onSelectInSameWindow,
    this.onOpenInNewWindow,
    this.onSelectAllDisplays,
    this.onSpanAllLocalMonitors,
    this.privacyLocked = false,
  });

  final List<DisplayMonitorItem> monitors;
  final bool isAllDisplaysSelected;
  final bool supportsMultiWindow;
  final int localMonitorCount;
  final ValueChanged<int> onSelectInSameWindow;
  final ValueChanged<int>? onOpenInNewWindow;
  final VoidCallback? onSelectAllDisplays;
  final VoidCallback? onSpanAllLocalMonitors;
  final bool privacyLocked;

  @override
  Widget build(BuildContext context) {
    final canSpanAll = supportsMultiWindow &&
        localMonitorCount > 1 &&
        monitors.length > 1 &&
        onSpanAllLocalMonitors != null &&
        !privacyLocked;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const Text(
              '多屏显示',
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: LinkDeskSessionPalette.inkTertiary,
                letterSpacing: 0.2,
                fontFamilyFallback: AppleText.fontFallback,
              ),
            ),
            const Spacer(),
            Text(
              '共 ${monitors.length} 块屏',
              style: const TextStyle(
                fontSize: 11,
                color: LinkDeskSessionPalette.inkTertiary,
                fontFeatures: [FontFeature.tabularFigures()],
                fontFamilyFallback: AppleText.fontFallback,
              ),
            ),
          ],
        ),
        const SizedBox(height: 7),
        Column(
          children: [
            for (var i = 0; i < monitors.length; i++) ...[
              _MonitorRowTile(
                item: monitors[i],
                disabled: privacyLocked,
                showPopOut: supportsMultiWindow && onOpenInNewWindow != null,
                onTap: privacyLocked
                    ? null
                    : () => onSelectInSameWindow(monitors[i].index),
                onPopOut: privacyLocked || onOpenInNewWindow == null
                    ? null
                    : () => onOpenInNewWindow!(monitors[i].index),
              ),
              if (i != monitors.length - 1) const SizedBox(height: 5),
            ],
          ],
        ),
        if (supportsMultiWindow || canSpanAll) ...[
          const SizedBox(height: 7),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              if (supportsMultiWindow && onSelectAllDisplays != null)
                _DisplayActionPill(
                  icon: Icons.view_carousel_outlined,
                  label: '合并查看全部屏',
                  active: isAllDisplaysSelected,
                  onTap: privacyLocked ? null : onSelectAllDisplays,
                ),
              if (canSpanAll)
                _DisplayActionPill(
                  icon: Icons.fit_screen_rounded,
                  label: '铺满我的 $localMonitorCount 块屏',
                  highlight: true,
                  onTap: onSpanAllLocalMonitors,
                ),
            ],
          ),
        ],
      ],
    );
  }
}

/// Top-level virtual display manager tailored for everyday users (headless PC,
/// closed laptop lid, or needing an extra remote workspace screen).
class SessionVirtualDisplaySection extends StatelessWidget {
  const SessionVirtualDisplaySection({
    super.key,
    required this.isRustDeskIdd,
    required this.isAmyuniIdd,
    required this.activeRustDeskSlots,
    required this.amyuniCount,
    required this.maxVirtualDisplays,
    required this.privacyActive,
    this.onAddVirtualDisplay,
    this.onRemoveRustDeskSlot,
    this.onRemoveOneAmyuni,
    this.onRemoveAllRustDesk,
  });

  final bool isRustDeskIdd;
  final bool isAmyuniIdd;
  final List<int> activeRustDeskSlots;
  final int amyuniCount;
  final int maxVirtualDisplays;
  final bool privacyActive;
  final VoidCallback? onAddVirtualDisplay;
  final ValueChanged<int>? onRemoveRustDeskSlot;
  final VoidCallback? onRemoveOneAmyuni;
  final VoidCallback? onRemoveAllRustDesk;

  @override
  Widget build(BuildContext context) {
    if (!isRustDeskIdd && !isAmyuniIdd) return const SizedBox.shrink();

    final sortedSlots = List<int>.from(activeRustDeskSlots)..sort();
    final activeCount = isRustDeskIdd ? sortedSlots.length : amyuniCount;
    final canAdd = !privacyActive &&
        activeCount < maxVirtualDisplays &&
        onAddVirtualDisplay != null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const Text(
              '虚拟扩展屏',
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: LinkDeskSessionPalette.inkTertiary,
                letterSpacing: 0.2,
                fontFamilyFallback: AppleText.fontFallback,
              ),
            ),
            const Spacer(),
            Text(
              activeCount > 0 ? '已开启 $activeCount 块' : '无显示器/合盖可用',
              style: const TextStyle(
                fontSize: 11,
                color: LinkDeskSessionPalette.inkTertiary,
                fontFamilyFallback: AppleText.fontFallback,
              ),
            ),
          ],
        ),
        const SizedBox(height: 7),
        if (privacyActive)
          Container(
            margin: const EdgeInsets.only(bottom: 7),
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
            decoration: BoxDecoration(
              color: LinkDeskSessionPalette.purple.withOpacity(0.14),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: LinkDeskSessionPalette.purple.withOpacity(0.32),
                width: 0.8,
              ),
            ),
            child: const Row(
              children: [
                Icon(
                  Icons.info_outline_rounded,
                  size: 13.5,
                  color: Color(0xFFD69BFF),
                ),
                SizedBox(width: 6),
                Expanded(
                  child: Text(
                    '开启防窥黑屏时暂不可增删虚拟屏',
                    style: TextStyle(
                      fontSize: 11,
                      color: Color(0xFFE6C8FF),
                      fontFamilyFallback: AppleText.fontFallback,
                    ),
                  ),
                ),
              ],
            ),
          ),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            _DisplayActionPill(
              icon: Icons.add_to_queue_rounded,
              label: activeCount >= maxVirtualDisplays
                  ? '已达上限 ($maxVirtualDisplays)'
                  : '+ 添加虚拟屏',
              highlight: canAdd,
              onTap: canAdd ? onAddVirtualDisplay : null,
            ),
            if (isRustDeskIdd) ...[
              for (final slot in sortedSlots)
                _DisplayActionPill(
                  icon: Icons.close_rounded,
                  label: '虚拟屏 $slot',
                  active: true,
                  onTap: privacyActive || onRemoveRustDeskSlot == null
                      ? null
                      : () => onRemoveRustDeskSlot!(slot),
                ),
              if (sortedSlots.length > 1 && onRemoveAllRustDesk != null)
                _DisplayActionPill(
                  icon: Icons.layers_clear_outlined,
                  label: '全部拔出',
                  onTap: privacyActive ? null : onRemoveAllRustDesk,
                ),
            ] else if (isAmyuniIdd && amyuniCount > 0) ...[
              _DisplayActionPill(
                icon: Icons.remove_circle_outline_rounded,
                label: '移除一块虚拟屏',
                onTap: privacyActive ? null : onRemoveOneAmyuni,
              ),
            ],
          ],
        ),
      ],
    );
  }
}

/// Compact one-click resolution match / restore banner surfaced whenever the
/// remote screen can match the local monitor resolution (especially useful
/// right after creating a virtual display).
class SessionQuickResolutionBanner extends StatelessWidget {
  const SessionQuickResolutionBanner({
    super.key,
    this.fitWidth,
    this.fitHeight,
    this.originalWidth,
    this.originalHeight,
    this.onMatchLocal,
    this.onRestoreOriginal,
  });

  final int? fitWidth;
  final int? fitHeight;
  final int? originalWidth;
  final int? originalHeight;
  final VoidCallback? onMatchLocal;
  final VoidCallback? onRestoreOriginal;

  @override
  Widget build(BuildContext context) {
    final showMatch =
        fitWidth != null && fitHeight != null && onMatchLocal != null;
    final showRestore = originalWidth != null &&
        originalHeight != null &&
        onRestoreOriginal != null;
    if (!showMatch && !showRestore) return const SizedBox.shrink();

    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        if (showMatch)
          _DisplayActionPill(
            icon: Icons.aspect_ratio_rounded,
            label: '一键匹配本机 ${fitWidth!}×${fitHeight!}',
            highlight: true,
            onTap: onMatchLocal,
          ),
        if (showRestore)
          _DisplayActionPill(
            icon: Icons.settings_backup_restore_rounded,
            label: '恢复原分辨率 ${originalWidth!}×${originalHeight!}',
            onTap: onRestoreOriginal,
          ),
      ],
    );
  }
}

class _MonitorRowTile extends StatefulWidget {
  const _MonitorRowTile({
    required this.item,
    required this.disabled,
    required this.showPopOut,
    required this.onTap,
    required this.onPopOut,
  });

  final DisplayMonitorItem item;
  final bool disabled;
  final bool showPopOut;
  final VoidCallback? onTap;
  final VoidCallback? onPopOut;

  @override
  State<_MonitorRowTile> createState() => _MonitorRowTileState();
}

class _MonitorRowTileState extends State<_MonitorRowTile> {
  bool _hovered = false;
  bool _popHovered = false;

  @override
  Widget build(BuildContext context) {
    final active = widget.item.isCurrent;
    final bg = active
        ? LinkDeskSessionPalette.accent.withOpacity(0.24)
        : Colors.white.withOpacity(_hovered && !widget.disabled ? 0.13 : 0.06);
    final borderColor = active
        ? LinkDeskSessionPalette.accent.withOpacity(0.65)
        : Colors.white.withOpacity(0.08);

    return Opacity(
      opacity: widget.disabled ? 0.45 : 1.0,
      child: MouseRegion(
        cursor: widget.disabled
            ? SystemMouseCursors.basic
            : SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: Container(
          height: 34,
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: borderColor, width: 0.8),
          ),
          child: Row(
            children: [
              Expanded(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: widget.onTap,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 9),
                    child: Row(
                      children: [
                        Icon(
                          widget.item.isVirtual
                              ? Icons.connected_tv_rounded
                              : Icons.desktop_windows_outlined,
                          size: 14,
                          color: active
                              ? LinkDeskSessionPalette.accentTint
                              : LinkDeskSessionPalette.inkSecondary,
                        ),
                        const SizedBox(width: 7),
                        Text(
                          widget.item.title,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight:
                                active ? FontWeight.w600 : FontWeight.w500,
                            color: active
                                ? Colors.white
                                : LinkDeskSessionPalette.inkPrimary,
                            fontFamilyFallback: AppleText.fontFallback,
                          ),
                        ),
                        if (widget.item.isVirtual) ...[
                          const SizedBox(width: 5),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 5, vertical: 1.5),
                            decoration: BoxDecoration(
                              color: LinkDeskSessionPalette.accent
                                  .withOpacity(0.22),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: const Text(
                              '虚拟',
                              style: TextStyle(
                                fontSize: 9.5,
                                fontWeight: FontWeight.w600,
                                color: LinkDeskSessionPalette.accentTint,
                                height: 1.1,
                                fontFamilyFallback: AppleText.fontFallback,
                              ),
                            ),
                          ),
                        ],
                        const Spacer(),
                        if (widget.item.resolutionLabel.isNotEmpty)
                          Text(
                            widget.item.resolutionLabel,
                            style: TextStyle(
                              fontSize: 11,
                              color: active
                                  ? Colors.white.withOpacity(0.86)
                                  : LinkDeskSessionPalette.inkTertiary,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
              if (widget.showPopOut) ...[
                Container(
                  width: 1,
                  height: 18,
                  color: Colors.white.withOpacity(0.10),
                ),
                Tooltip(
                  message: '在独立窗口打开${widget.item.title}（多屏控多屏）',
                  child: MouseRegion(
                    cursor: widget.disabled
                        ? SystemMouseCursors.basic
                        : SystemMouseCursors.click,
                    onEnter: (_) => setState(() => _popHovered = true),
                    onExit: (_) => setState(() => _popHovered = false),
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: widget.onPopOut,
                      child: Container(
                        width: 34,
                        height: 34,
                        decoration: BoxDecoration(
                          color: _popHovered && !widget.disabled
                              ? Colors.white.withOpacity(0.14)
                              : Colors.transparent,
                          borderRadius: const BorderRadius.horizontal(
                            right: Radius.circular(7),
                          ),
                        ),
                        child: Icon(
                          Icons.open_in_new_rounded,
                          size: 13.5,
                          color: _popHovered && !widget.disabled
                              ? Colors.white
                              : LinkDeskSessionPalette.inkSecondary,
                        ),
                      ),
                    ),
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

class _DisplayActionPill extends StatefulWidget {
  const _DisplayActionPill({
    required this.icon,
    required this.label,
    required this.onTap,
    this.active = false,
    this.highlight = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final bool active;
  final bool highlight;

  @override
  State<_DisplayActionPill> createState() => _DisplayActionPillState();
}

class _DisplayActionPillState extends State<_DisplayActionPill> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final disabled = widget.onTap == null;
    final bg = widget.active
        ? LinkDeskSessionPalette.accent
        : (widget.highlight
            ? LinkDeskSessionPalette.accent
                .withOpacity(_hovered && !disabled ? 0.36 : 0.24)
            : Colors.white
                .withOpacity(_hovered && !disabled ? 0.16 : 0.08));
    final fg = widget.active
        ? Colors.white
        : (widget.highlight
            ? LinkDeskSessionPalette.accentTint
            : LinkDeskSessionPalette.inkSoft);

    return MouseRegion(
      cursor: disabled ? SystemMouseCursors.basic : SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: Opacity(
          opacity: disabled ? 0.42 : 1.0,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 120),
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5.5),
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(7),
              border: Border.all(
                color: widget.active
                    ? LinkDeskSessionPalette.accentHover
                    : (widget.highlight
                        ? LinkDeskSessionPalette.accent.withOpacity(0.42)
                        : Colors.white.withOpacity(0.08)),
                width: 0.8,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(widget.icon, size: 12.5, color: fg),
                const SizedBox(width: 5),
                Text(
                  widget.label,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: (widget.active || widget.highlight)
                        ? FontWeight.w600
                        : FontWeight.w500,
                    color: fg,
                    fontFeatures: const [FontFeature.tabularFigures()],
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
