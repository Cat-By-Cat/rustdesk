import 'dart:ui';

import 'package:flutter/material.dart';

import 'apple_theme.dart';
import 'desktop_thumbnail_store.dart';
import 'device_wallpaper_store.dart';

/// Natural full-bleed photographic OS desktop wallpaper (zero fake vector
/// docks, zero fake menu bars, zero privacy-leaking app screenshots).
///
/// Used cleanly whenever a remote peer has not yet synced its live desktop
/// wallpaper via [DeviceWallpaperStore]:
/// - macOS: bundled 16:9 Sierra alpine lake daylight / blue-hour photography.
/// - Windows: host OS's native Windows 11 Bloom Light/Dark stock wallpaper
///   when running on Windows (falls back gracefully to bundled photography).
/// - Linux: bundled 16:9 alpine aurora night photography.
class OsDesktopWallpaper extends StatelessWidget {
  const OsDesktopWallpaper({
    super.key,
    required this.platform,
    this.compact = false,
  });

  final String platform;
  final bool compact;

  static String normalizedOsKind(String platform) {
    final lower = platform.toLowerCase();
    if (lower.contains('mac')) return 'macos';
    if (lower.contains('linux')) return 'linux';
    if (lower.contains('android') || lower.contains('ios')) return 'mobile';
    return 'windows';
  }

  static String assetPathFor(String platform, {required bool isDark}) {
    final kind = normalizedOsKind(platform);
    switch (kind) {
      case 'linux':
        return 'assets/wallpapers/linux_default.jpg';
      case 'macos':
      case 'mobile':
      case 'windows':
      default:
        return isDark
            ? 'assets/wallpapers/macos_dark.jpg'
            : 'assets/wallpapers/macos_light.jpg';
    }
  }

  Widget _neutralFallback(bool isDark) {
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: isDark
              ? const [Color(0xFF141E30), Color(0xFF243B55)]
              : const [Color(0xFFBFD9F2), Color(0xFF6FA3D6)],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final kind = normalizedOsKind(platform);
    final decodeW = compact ? 480 : 960;

    // On Windows hosts, render the OS's genuine built-in Windows 11 Bloom
    // wallpaper for Windows peers when no synced remote wallpaper exists yet.
    if (kind == 'windows') {
      final stock = DeviceWallpaperStore.resolveWindowsStockWallpaper(
        isDark: isDark,
      );
      if (stock != null) {
        return RepaintBoundary(
          child: Image.file(
            stock,
            fit: BoxFit.cover,
            cacheWidth: decodeW,
            filterQuality: FilterQuality.medium,
            gaplessPlayback: true,
            errorBuilder: (_, __, ___) => _buildBundledAsset(isDark, decodeW),
          ),
        );
      }
    }

    return RepaintBoundary(
      child: _buildBundledAsset(isDark, decodeW),
    );
  }

  Widget _buildBundledAsset(bool isDark, int decodeW) {
    return Image.asset(
      assetPathFor(platform, isDark: isDark),
      fit: BoxFit.cover,
      cacheWidth: decodeW,
      filterQuality: FilterQuality.medium,
      gaplessPlayback: true,
      errorBuilder: (_, __, ___) => _neutralFallback(isDark),
    );
  }
}

/// 16:9 remote desktop cover surface.
/// Resolves covers in UU-style priority order:
/// 1) User-picked custom image (`customImage`)
/// 2) Real remote OS desktop wallpaper synced via [DeviceWallpaperStore]
/// 3) Opt-in live session capture (`liveCapture`)
/// 4) Natural full-bleed photographic OS default wallpaper ([OsDesktopWallpaper])
class DesktopPreviewSurface extends StatefulWidget {
  const DesktopPreviewSurface({
    super.key,
    required this.platform,
    this.thumbnail,
    this.resolveThumbnail,
    this.statusOverlay,
    this.leadingOverlay,
    this.centerOverlay,
    this.showHoverPill = true,
    this.showInnerBorder = true,
    this.activeSession = false,
    this.hoverLabel = '进入桌面',
    this.hoverIcon = Icons.play_arrow_rounded,
    this.compact = false,
    this.borderRadius = BorderRadius.zero,
    this.onTap,
    this.onChangeCover,
  });

  final String platform;
  final DesktopThumbnailEntry? thumbnail;
  final DesktopThumbnailEntry? Function()? resolveThumbnail;
  final Widget? statusOverlay;
  final Widget? leadingOverlay;
  final Widget? centerOverlay;
  final bool showHoverPill;
  final bool showInnerBorder;
  final bool activeSession;
  final String hoverLabel;
  final IconData hoverIcon;
  final bool compact;
  final BorderRadius borderRadius;
  final VoidCallback? onTap;
  final VoidCallback? onChangeCover;

  @override
  State<DesktopPreviewSurface> createState() => _DesktopPreviewSurfaceState();
}

class _DesktopPreviewSurfaceState extends State<DesktopPreviewSurface> {
  bool _hovered = false;
  DesktopThumbnailEntry? _lastEntry;

  DesktopThumbnailEntry? _currentEntry() =>
      widget.resolveThumbnail?.call() ?? widget.thumbnail;

  void _evictIfModified(DesktopThumbnailEntry? next) {
    final prev = _lastEntry;
    if (prev != null &&
        next != null &&
        prev.file.path == next.file.path &&
        prev.cacheKey != next.cacheKey) {
      FileImage(next.file).evict();
    }
    _lastEntry = next;
  }

  @override
  void didUpdateWidget(covariant DesktopPreviewSurface oldWidget) {
    super.didUpdateWidget(oldWidget);
    _evictIfModified(_currentEntry());
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: DesktopThumbnailStore.revision,
      builder: (context, _, __) {
        final p = ApplePalette.of(context);
        final entry = _currentEntry();
        _evictIfModified(entry);
        final hasImage = entry != null && entry.file.existsSync();
        final decodeW = widget.compact ? 480 : 960;

        Widget content = ClipRRect(
          borderRadius: widget.borderRadius,
          child: AspectRatio(
            aspectRatio: 16 / 9,
            child: Stack(
              fit: StackFit.expand,
              children: [
                AnimatedScale(
                  scale: _hovered && widget.onTap != null ? 1.02 : 1.0,
                  duration: const Duration(milliseconds: 180),
                  curve: Curves.easeOutCubic,
                  child: hasImage
                      ? Image.file(
                          entry.file,
                          key: ValueKey(entry.cacheKey),
                          fit: BoxFit.cover,
                          cacheWidth: decodeW,
                          filterQuality: FilterQuality.medium,
                          gaplessPlayback: true,
                          errorBuilder: (_, __, ___) => OsDesktopWallpaper(
                            platform: widget.platform,
                            compact: widget.compact,
                          ),
                        )
                      : OsDesktopWallpaper(
                          platform: widget.platform,
                          compact: widget.compact,
                        ),
                ),

                // Gentle edge vignette when status badges or centered hero overlay sit atop the photo
                if (widget.statusOverlay != null ||
                    widget.leadingOverlay != null ||
                    widget.centerOverlay != null)
                  Positioned.fill(
                    child: IgnorePointer(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              Colors.black.withOpacity(0.16),
                              Colors.black.withOpacity(
                                  widget.centerOverlay != null ? 0.04 : 0.0),
                              Colors.black.withOpacity(
                                  widget.centerOverlay != null ? 0.24 : 0.12),
                            ],
                            stops: const [0.0, 0.45, 1.0],
                          ),
                        ),
                      ),
                    ),
                  ),

                // Optional persistent hero center CTA overlay (UU Remote style)
                if (widget.centerOverlay != null)
                  Positioned.fill(
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 160),
                      color: _hovered
                          ? Colors.black.withOpacity(0.08)
                          : Colors.transparent,
                      alignment: Alignment.center,
                      child: widget.centerOverlay!,
                    ),
                  ),

                // Hover connect pill (mounted strictly on hover to keep idle GPU cost 0)
                if (widget.centerOverlay == null &&
                    widget.showHoverPill &&
                    widget.onTap != null &&
                    _hovered)
                  Positioned.fill(
                    child: Container(
                      color: Colors.black.withOpacity(0.16),
                      alignment: Alignment.center,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(AppleRadius.pill),
                        child: BackdropFilter(
                          filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
                          child: Container(
                            padding: const EdgeInsets.only(
                                left: 12, right: 16, top: 7, bottom: 7),
                            decoration: BoxDecoration(
                              color: const Color(0xCC18181B),
                              borderRadius:
                                  BorderRadius.circular(AppleRadius.pill),
                              border: Border.all(
                                color: Colors.white.withOpacity(0.18),
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Transform.translate(
                                  offset: widget.hoverIcon ==
                                          Icons.play_arrow_rounded
                                      ? const Offset(1, 0)
                                      : Offset.zero,
                                  child: Icon(widget.hoverIcon,
                                      size: 15, color: Colors.white),
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  widget.hoverLabel,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 12,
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

                // Optional top-left overlay (e.g. live active session pill)
                if (widget.leadingOverlay != null)
                  Positioned(
                    top: 12,
                    left: 12,
                    child: widget.leadingOverlay!,
                  ),

                // Optional top-right status overlay
                if (widget.statusOverlay != null)
                  Positioned(
                    top: 10,
                    right: 10,
                    child: widget.statusOverlay!,
                  ),

                // Optional cover customization chip (quiet at rest when hero stage, hover-only on cards)
                if (widget.onChangeCover != null &&
                    (_hovered || widget.centerOverlay != null))
                  Positioned(
                    right: 12,
                    bottom: 12,
                    child: AnimatedOpacity(
                      duration: const Duration(milliseconds: 140),
                      opacity: _hovered ? 1.0 : 0.72,
                      child: Tooltip(
                        message: '更换设备封面',
                        child: GestureDetector(
                          onTap: widget.onChangeCover,
                          child: Container(
                            height: 24,
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                            decoration: BoxDecoration(
                              color: const Color(0x99141311),
                              borderRadius:
                                  BorderRadius.circular(AppleRadius.xs),
                              border: Border.all(
                                color: Colors.white.withOpacity(0.16),
                                width: 0.8,
                              ),
                            ),
                            child: const Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.wallpaper_rounded,
                                    size: 12, color: Colors.white),
                                SizedBox(width: 4),
                                Text(
                                  '换封面',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 11,
                                    height: 1.0,
                                    fontWeight: FontWeight.w400,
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

                // Concentric inner border (highlighted in accent blue while active)
                if (widget.showInnerBorder)
                  Positioned.fill(
                    child: IgnorePointer(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          borderRadius: widget.borderRadius,
                          border: Border.all(
                            color: widget.activeSession
                                ? p.accent.withOpacity(0.85)
                                : (p.isDark
                                    ? Colors.white.withOpacity(0.10)
                                    : Colors.black.withOpacity(0.08)),
                            width: widget.activeSession ? 1.8 : 0.75,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );

        if (widget.onTap != null || widget.onChangeCover != null) {
          content = MouseRegion(
            cursor: widget.onTap != null
                ? SystemMouseCursors.click
                : SystemMouseCursors.basic,
            onEnter: (_) => setState(() => _hovered = true),
            onExit: (_) => setState(() => _hovered = false),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: widget.onTap,
              child: content,
            ),
          );
        }
        return content;
      },
    );
  }
}
