import 'dart:ui';

import 'package:flutter/material.dart';

/// Gdesk Desktop Design System v2.0 — Warm Champagne Diffuse Craft.
/// Grounded in Apple macOS HIG, Microsoft Fluent 2 (strict 4px integer grid
/// for crisp 125%/150% Windows DPI), Linear dimmed-chrome hierarchy, concentric
/// radii, and Windows/macOS CJK optical typography calibration.
class GdeskWindowGeometry {
  GdeskWindowGeometry._();

  /// Fixed golden-proportion launcher size (matching UU Remote's ~920x680 craft).
  static const Size mainWindowSize = Size(960, 650);
  static const double sidebarWidth = 216.0;
  static const double topbarHeight = 44.0;
  static const double stageHorizontalPadding = 32.0;
  static const double stageContentWidth = 680.0;
  static const double heroPreviewHeight = 382.0;
  static const double heroDockHeight = 48.0;
}

/// Strict 4px integer spacing scale (eliminates subpixel blur at 125%/150% DPI).
class GdeskSpace {
  GdeskSpace._();

  static const double xs = 4.0;
  static const double sm = 8.0;
  static const double md = 12.0;
  static const double lg = 16.0;
  static const double xl = 20.0;
  static const double xxl = 24.0;
  static const double gutter = 32.0;
}

class ApplePalette {
  const ApplePalette({
    required this.isDark,
    required this.sidebar,
    required this.canvas,
    required this.card,
    required this.cardSolid,
    required this.cardHover,
    required this.dockBg,
    required this.controlFill,
    required this.controlFillHover,
    required this.selectedFill,
    required this.hairline,
    required this.hairlineStrong,
    required this.ink,
    required this.inkSecondary,
    required this.inkTertiary,
    required this.primaryBg,
    required this.primaryBgHover,
    required this.primaryFg,
    required this.accent,
    required this.accentHover,
    required this.accentSoft,
    required this.warmAccent,
    required this.green,
    required this.greenSoft,
    required this.orange,
    required this.orangeSoft,
    required this.red,
    required this.redSoft,
    required this.shadow,
    required this.shadowAmbient,
    required this.glassBg,
    required this.glassBorder,
    required this.diffusePrimary,
    required this.diffuseSecondary,
  });

  final bool isDark;
  final Color sidebar;
  final Color canvas;
  final Color card;
  final Color cardSolid;
  final Color cardHover;
  final Color dockBg;
  final Color controlFill;
  final Color controlFillHover;
  final Color selectedFill;
  final Color hairline;
  final Color hairlineStrong;
  final Color ink;
  final Color inkSecondary;
  final Color inkTertiary;
  final Color primaryBg;
  final Color primaryBgHover;
  final Color primaryFg;
  final Color accent;
  final Color accentHover;
  final Color accentSoft;
  final Color warmAccent;
  final Color green;
  final Color greenSoft;
  final Color orange;
  final Color orangeSoft;
  final Color red;
  final Color redSoft;
  final Color shadow;
  final Color shadowAmbient;
  final Color glassBg;
  final Color glassBorder;
  final Color diffusePrimary;
  final Color diffuseSecondary;

  /// Scheme 1 Light: Warm Champagne Paper + 14-26% apricot/champagne diffuse glow
  /// + matte charcoal primary CTA (eliminates sterile blue SaaS template look).
  static const light = ApplePalette(
    isDark: false,
    sidebar: Color(0xFFF5F2EC),
    canvas: Color(0xFFFAF8F5),
    card: Color(0xCCFFFFFF),
    cardSolid: Color(0xFFFFFFFF),
    cardHover: Color(0xEBFFFFFF),
    dockBg: Color(0xDEFFFDFA),
    controlFill: Color(0x0D1C1917),
    controlFillHover: Color(0x161C1917),
    selectedFill: Color(0x141C1917),
    hairline: Color(0x141C1917),
    hairlineStrong: Color(0x221C1917),
    ink: Color(0xFF1C1917),
    inkSecondary: Color(0xFF645E58),
    inkTertiary: Color(0xFF968F88),
    primaryBg: Color(0xFF1C1917),
    primaryBgHover: Color(0xFF2E2A27),
    primaryFg: Color(0xFFFAF8F5),
    accent: Color(0xFF0F6CBD),
    accentHover: Color(0xFF145CA0),
    accentSoft: Color(0x1F0F6CBD),
    warmAccent: Color(0xFFC26D3A),
    green: Color(0xFF1F8A4C),
    greenSoft: Color(0x1C1F8A4C),
    orange: Color(0xFFC97A16),
    orangeSoft: Color(0x1CC97A16),
    red: Color(0xFFC93B32),
    redSoft: Color(0x1CC93B32),
    shadow: Color(0x0E1C1917),
    shadowAmbient: Color(0x121C1917),
    glassBg: Color(0xD91C1917),
    glassBorder: Color(0x26FFFFFF),
    diffusePrimary: Color(0x4AF0C6A4),
    diffuseSecondary: Color(0x38ECD6C0),
  );

  /// Scheme 1 Dark: Warm Espresso-Charcoal + subtle umber corner glow
  /// + warm alabaster primary CTA.
  static const dark = ApplePalette(
    isDark: true,
    sidebar: Color(0xFF1A1714),
    canvas: Color(0xFF151311),
    card: Color(0xD6221E1B),
    cardSolid: Color(0xFF221E1B),
    cardHover: Color(0xE82A2521),
    dockBg: Color(0xE61E1B18),
    controlFill: Color(0x10FFF8F0),
    controlFillHover: Color(0x1AFFF4E8),
    selectedFill: Color(0x1AFFF4E8),
    hairline: Color(0x17FFF4E8),
    hairlineStrong: Color(0x26FFF4E8),
    ink: Color(0xFFF4EFEA),
    inkSecondary: Color(0xFFA89F96),
    inkTertiary: Color(0xFF736B63),
    primaryBg: Color(0xFFF4EFEA),
    primaryBgHover: Color(0xFFFFFFFF),
    primaryFg: Color(0xFF151311),
    accent: Color(0xFF4DA3FF),
    accentHover: Color(0xFF70B6FF),
    accentSoft: Color(0x294DA3FF),
    warmAccent: Color(0xFFE09F6D),
    green: Color(0xFF3DD678),
    greenSoft: Color(0x263DD678),
    orange: Color(0xFFF5A623),
    orangeSoft: Color(0x26F5A623),
    red: Color(0xFFFF645A),
    redSoft: Color(0x29FF645A),
    shadow: Color(0x52000000),
    shadowAmbient: Color(0x73000000),
    glassBg: Color(0xE01C1917),
    glassBorder: Color(0x24FFF4E8),
    diffusePrimary: Color(0x2EA86C3E),
    diffuseSecondary: Color(0x1C78583E),
  );

  static ApplePalette of(BuildContext context) {
    return Theme.of(context).brightness == Brightness.dark ? dark : light;
  }

  /// Dual-layer physical micro-elevation (contact + soft ambient shadow).
  List<BoxShadow> get cardElevation => [
        BoxShadow(
          color: shadow,
          blurRadius: 3,
          offset: const Offset(0, 1),
        ),
        BoxShadow(
          color: shadowAmbient,
          blurRadius: isDark ? 32 : 24,
          offset: Offset(0, isDark ? 12 : 8),
        ),
      ];
}

/// Low-saturation atmospheric diffuse backdrop (Warm Champagne Light /
/// Espresso Umber Dark) painted cheaply without runtime backdrop blur cost.
class GdeskDiffuseStage extends StatelessWidget {
  const GdeskDiffuseStage({
    super.key,
    required this.child,
  });

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final p = ApplePalette.of(context);
    return ColoredBox(
      color: p.canvas,
      child: Stack(
        fit: StackFit.expand,
        children: [
          IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: RadialGradient(
                  center: const Alignment(0.84, 0.78),
                  radius: 0.92,
                  colors: [
                    p.diffusePrimary,
                    p.diffusePrimary.withOpacity(0.0),
                  ],
                  stops: const [0.0, 1.0],
                ),
              ),
            ),
          ),
          IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: RadialGradient(
                  center: const Alignment(-0.78, -0.84),
                  radius: 0.78,
                  colors: [
                    p.diffuseSecondary,
                    p.diffuseSecondary.withOpacity(0.0),
                  ],
                  stops: const [0.0, 1.0],
                ),
              ),
            ),
          ),
          child,
        ],
      ),
    );
  }
}

/// Shared dark-glass palette for in-session floating toolbar & Control Center
/// popovers so all remote overlay surfaces share a single canonical color spec.
class LinkDeskSessionPalette {
  LinkDeskSessionPalette._();

  static const Color glassBg = Color(0xD91C1C1E);
  static const Color accent = Color(0xFF0A84FF);
  static const Color accentHover = Color(0xFF3399FF);
  static const Color accentTint = Color(0xFF7AC0FF);
  static const Color green = Color(0xFF30D158);
  static const Color orange = Color(0xFFFF9F0A);
  static const Color red = Color(0xFFFF453A);
  static const Color purple = Color(0xFFBF5AF2);

  static const Color inkPrimary = Color(0xFFF5F5F7);
  static const Color inkSoft = Color(0xFFE5E5EA);
  static const Color inkMuted = Color(0xFFD1D1D6);
  static const Color inkSecondary = Color(0xFFA1A1A6);
  static const Color inkTertiary = Color(0xFF98989F);
  static const Color inkDim = Color(0xFF8E8E93);
}

/// Concentric desktop corner radii (R_outer = R_inner + padding).
class AppleRadius {
  AppleRadius._();
  static const double xs = 6.0;
  static const double sm = 8.0;
  static const double md = 10.0;
  static const double lg = 12.0;
  static const double pill = 999.0;
}

/// 5-step CJK-calibrated desktop typography scale (`11 / 12 / 13 / 16 / 20`).
/// Eliminates negative CJK tracking, fractional sizes, and vertical baseline
/// drift on Windows Microsoft YaHei UI + macOS PingFang SC.
class AppleText {
  AppleText._();

  static const List<String> fontFallback = [
    'Segoe UI Variable Text',
    'Segoe UI',
    'PingFang SC',
    'Microsoft YaHei UI',
    'sans-serif',
  ];

  static TextStyle title(ApplePalette p, {double size = 20}) => TextStyle(
        fontSize: size,
        fontWeight: FontWeight.w600,
        letterSpacing: 0.0,
        color: p.ink,
        height: 1.25,
        leadingDistribution: TextLeadingDistribution.even,
        fontFamilyFallback: fontFallback,
      );

  static TextStyle heading(ApplePalette p) => TextStyle(
        fontSize: 16,
        fontWeight: FontWeight.w600,
        letterSpacing: 0.0,
        color: p.ink,
        height: 1.25,
        leadingDistribution: TextLeadingDistribution.even,
        fontFamilyFallback: fontFallback,
      );

  static TextStyle section(ApplePalette p) => TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w600,
        letterSpacing: 0.1,
        color: p.inkSecondary,
        height: 1.2,
        leadingDistribution: TextLeadingDistribution.even,
        fontFamilyFallback: fontFallback,
      );

  static TextStyle body(ApplePalette p,
          {double size = 13, FontWeight weight = FontWeight.w400}) =>
      TextStyle(
        fontSize: size,
        fontWeight: weight,
        letterSpacing: 0.0,
        color: p.ink,
        height: 1.38,
        leadingDistribution: TextLeadingDistribution.even,
        fontFamilyFallback: fontFallback,
      );

  static TextStyle control(ApplePalette p,
          {double size = 13, FontWeight weight = FontWeight.w400, Color? color}) =>
      TextStyle(
        fontSize: size,
        fontWeight: weight,
        letterSpacing: 0.0,
        color: color ?? p.ink,
        height: 1.0,
        leadingDistribution: TextLeadingDistribution.even,
        fontFamilyFallback: fontFallback,
      );

  static TextStyle caption(ApplePalette p, {double size = 12}) => TextStyle(
        fontSize: size,
        fontWeight: FontWeight.w400,
        letterSpacing: 0.0,
        color: p.inkSecondary,
        height: 1.35,
        leadingDistribution: TextLeadingDistribution.even,
        fontFamilyFallback: fontFallback,
      );

  static TextStyle mono(ApplePalette p,
          {double size = 12, FontWeight weight = FontWeight.w400, Color? color}) =>
      TextStyle(
        fontSize: size,
        fontWeight: weight,
        color: color ?? p.ink,
        fontFeatures: const [FontFeature.tabularFigures()],
        letterSpacing: 0.1,
        height: 1.2,
        leadingDistribution: TextLeadingDistribution.even,
        fontFamilyFallback: fontFallback,
      );
}

/// Minimal matte geometric Gdesk brand glyph rendered in pure vector primitives.
class AppleBrandMark extends StatelessWidget {
  const AppleBrandMark({super.key, this.size = 22});
  final double size;

  @override
  Widget build(BuildContext context) {
    final p = ApplePalette.of(context);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: p.primaryBg,
        borderRadius: BorderRadius.circular(AppleRadius.xs),
      ),
      child: CustomPaint(
        painter: _BrandMarkPainter(strokeColor: p.primaryFg),
      ),
    );
  }
}

class _BrandMarkPainter extends CustomPainter {
  const _BrandMarkPainter({required this.strokeColor});
  final Color strokeColor;

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = Paint()
      ..color = strokeColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = size.width * 0.088
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final w = size.width;
    final h = size.height;

    final p1 = Path()
      ..moveTo(w * 0.24, h * 0.45)
      ..lineTo(w * 0.24, h * 0.28)
      ..lineTo(w * 0.61, h * 0.28)
      ..lineTo(w * 0.74, h * 0.40);
    final p2 = Path()
      ..moveTo(w * 0.76, h * 0.55)
      ..lineTo(w * 0.76, h * 0.72)
      ..lineTo(w * 0.39, h * 0.72)
      ..lineTo(w * 0.26, h * 0.60);

    canvas.drawPath(p1, stroke);
    canvas.drawPath(p2, stroke);

    final link = Paint()
      ..color = const Color(0xFFF0C6A4)
      ..style = PaintingStyle.stroke
      ..strokeWidth = size.width * 0.086
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(
      Offset(w * 0.40, h * 0.56),
      Offset(w * 0.60, h * 0.44),
      link,
    );
  }

  @override
  bool shouldRepaint(covariant _BrandMarkPainter oldDelegate) =>
      oldDelegate.strokeColor != strokeColor;
}

/// Tactile surface card with hairline border and gentle hover transition.
class AppleSurfaceCard extends StatefulWidget {
  const AppleSurfaceCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.radius = AppleRadius.lg,
    this.onTap,
    this.onDoubleTap,
    this.interactive = false,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;
  final VoidCallback? onTap;
  final VoidCallback? onDoubleTap;
  final bool interactive;

  @override
  State<AppleSurfaceCard> createState() => _AppleSurfaceCardState();
}

class _AppleSurfaceCardState extends State<AppleSurfaceCard> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final p = ApplePalette.of(context);
    final canHover =
        widget.interactive || widget.onTap != null || widget.onDoubleTap != null;
    final box = AnimatedContainer(
      duration: const Duration(milliseconds: 140),
      curve: Curves.easeOutCubic,
      padding: widget.padding,
      decoration: BoxDecoration(
        color: canHover && _hovered ? p.cardHover : p.card,
        borderRadius: BorderRadius.circular(widget.radius),
        border: Border.all(
          color: canHover && _hovered ? p.hairlineStrong : p.hairline,
          width: 1.0,
        ),
        boxShadow: p.cardElevation,
      ),
      child: widget.child,
    );

    if (!canHover) return box;

    return MouseRegion(
      cursor: widget.onTap != null || widget.onDoubleTap != null
          ? SystemMouseCursors.click
          : SystemMouseCursors.basic,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        onDoubleTap: widget.onDoubleTap,
        child: box,
      ),
    );
  }
}

enum AppleButtonStyle { primary, accent, secondary, subtle, danger }

/// Optically calibrated desktop button (`32px` standard / `28px` compact) with
/// asymmetric icon padding, subtle `0.98` tactile press scale, and matte
/// charcoal primary styling.
class AppleButton extends StatefulWidget {
  const AppleButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.style = AppleButtonStyle.secondary,
    this.compact = false,
    this.loading = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final AppleButtonStyle style;
  final bool compact;
  final bool loading;

  @override
  State<AppleButton> createState() => _AppleButtonState();
}

class _AppleButtonState extends State<AppleButton> {
  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final p = ApplePalette.of(context);
    final disabled = widget.onPressed == null || widget.loading;

    Color bg;
    Color fg;
    Color? borderColor;
    switch (widget.style) {
      case AppleButtonStyle.primary:
        bg = disabled
            ? p.primaryBg.withOpacity(0.42)
            : (_hovered ? p.primaryBgHover : p.primaryBg);
        fg = p.primaryFg;
        break;
      case AppleButtonStyle.accent:
        bg = disabled
            ? p.accent.withOpacity(0.45)
            : (_hovered ? p.accentHover : p.accent);
        fg = Colors.white;
        break;
      case AppleButtonStyle.secondary:
        bg = _hovered && !disabled ? p.controlFillHover : p.controlFill;
        fg = disabled ? p.inkTertiary : p.ink;
        borderColor = p.hairline;
        break;
      case AppleButtonStyle.subtle:
        bg = _hovered && !disabled
            ? p.controlFill
            : p.controlFill.withOpacity(0.0);
        fg = disabled ? p.inkTertiary : p.inkSecondary;
        break;
      case AppleButtonStyle.danger:
        bg = _hovered && !disabled ? p.red.withOpacity(0.18) : p.redSoft;
        fg = p.red;
        break;
    }

    final height = widget.compact ? 28.0 : 32.0;
    final hasLeading = widget.icon != null || widget.loading;
    final EdgeInsets pad;
    if (widget.label.isEmpty) {
      pad = EdgeInsets.symmetric(horizontal: widget.compact ? 6.0 : 8.0);
    } else if (hasLeading) {
      // Asymmetric horizontal padding compensates for icon optical side-bearing.
      pad = widget.compact
          ? const EdgeInsets.only(left: 10.0, right: 12.0)
          : const EdgeInsets.only(left: 12.0, right: 16.0);
    } else {
      pad = EdgeInsets.symmetric(horizontal: widget.compact ? 12.0 : 16.0);
    }

    final isPlayIcon = widget.icon == Icons.play_arrow_rounded;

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
        onTap: disabled ? null : widget.onPressed,
        child: AnimatedScale(
          scale: _pressed && !disabled ? 0.98 : 1.0,
          duration: const Duration(milliseconds: 90),
          curve: Curves.easeOutCubic,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 140),
            curve: Curves.easeOutCubic,
            height: height,
            padding: pad,
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(
                widget.compact ? AppleRadius.xs : AppleRadius.sm,
              ),
              border: borderColor == null
                  ? null
                  : Border.all(color: borderColor, width: 1.0),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (widget.loading)
                  SizedBox(
                    width: 12,
                    height: 12,
                    child: CircularProgressIndicator(
                      strokeWidth: 1.8,
                      valueColor: AlwaysStoppedAnimation(fg),
                    ),
                  )
                else if (widget.icon != null)
                  Transform.translate(
                    offset: isPlayIcon ? const Offset(1, 0) : Offset.zero,
                    child: Icon(
                      widget.icon,
                      size: widget.compact ? 14 : 16,
                      color: fg,
                    ),
                  ),
                if (widget.label.isNotEmpty) ...[
                  if (hasLeading) const SizedBox(width: 6),
                  Text(
                    widget.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppleText.control(
                      p,
                      size: widget.compact ? 12 : 13,
                      weight: widget.style == AppleButtonStyle.primary ||
                              widget.style == AppleButtonStyle.accent
                          ? FontWeight.w600
                          : FontWeight.w400,
                      color: fg,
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

/// macOS-style segmented control for switching concise views.
class AppleSegmentedControl<T> extends StatelessWidget {
  const AppleSegmentedControl({
    super.key,
    required this.items,
    required this.selected,
    required this.onChanged,
    this.compact = false,
  });

  final List<({T value, String label})> items;
  final T selected;
  final ValueChanged<T> onChanged;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final p = ApplePalette.of(context);
    return Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: p.controlFill,
        borderRadius: BorderRadius.circular(AppleRadius.sm),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: items.map((item) {
          final active = item.value == selected;
          return GestureDetector(
            onTap: () => onChanged(item.value),
            child: MouseRegion(
              cursor: SystemMouseCursors.click,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 140),
                curve: Curves.easeOutCubic,
                height: compact ? 24 : 28,
                alignment: Alignment.center,
                padding: EdgeInsets.symmetric(
                  horizontal: compact ? 10 : 12,
                ),
                decoration: BoxDecoration(
                  color: active ? p.cardSolid : p.cardSolid.withOpacity(0.0),
                  borderRadius: BorderRadius.circular(AppleRadius.xs),
                  boxShadow: active && !p.isDark
                      ? [
                          BoxShadow(
                            color: p.shadow,
                            blurRadius: 3,
                            offset: const Offset(0, 1),
                          ),
                        ]
                      : null,
                ),
                child: Text(
                  item.label,
                  style: AppleText.control(
                    p,
                    size: compact ? 12 : 13,
                    weight: active ? FontWeight.w600 : FontWeight.w400,
                    color: active ? p.ink : p.inkSecondary,
                  ),
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }
}

class AppleStatusBadge extends StatelessWidget {
  const AppleStatusBadge({
    super.key,
    required this.label,
    required this.color,
    this.background,
    this.showDot = true,
  });

  final String label;
  final Color color;
  final Color? background;
  final bool showDot;

  @override
  Widget build(BuildContext context) {
    final p = ApplePalette.of(context);
    return Container(
      height: 22,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        color: background ?? color.withOpacity(0.12),
        borderRadius: BorderRadius.circular(AppleRadius.pill),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (showDot) ...[
            Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(
                color: color,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 6),
          ],
          Text(
            label,
            style: AppleText.control(
              p,
              size: 11,
              weight: FontWeight.w600,
              color: color,
            ).copyWith(
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}

/// Standard Apple HIG inset settings row used inside grouped `AppleSurfaceCard`s.
class AppleInsetRow extends StatelessWidget {
  const AppleInsetRow({
    super.key,
    required this.title,
    this.subtitle,
    required this.trailing,
    this.leading,
    this.onTap,
  });

  final String title;
  final String? subtitle;
  final Widget trailing;
  final Widget? leading;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final p = ApplePalette.of(context);
    final row = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
      child: Row(
        children: [
          if (leading != null) ...[
            leading!,
            const SizedBox(width: 12),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    style: AppleText.body(p, size: 14, weight: FontWeight.w500)),
                if (subtitle != null && subtitle!.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(subtitle!, style: AppleText.caption(p, size: 12)),
                ],
              ],
            ),
          ),
          const SizedBox(width: 16),
          trailing,
        ],
      ),
    );
    if (onTap == null) return row;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: row,
      ),
    );
  }
}

/// Collapsible sidebar group header modeled after macOS Finder / System Settings.
class AppleSidebarGroupHeader extends StatefulWidget {
  const AppleSidebarGroupHeader({
    super.key,
    required this.label,
    required this.expanded,
    required this.onToggle,
    this.trailingAction,
  });

  final String label;
  final bool expanded;
  final VoidCallback onToggle;
  final Widget? trailingAction;

  @override
  State<AppleSidebarGroupHeader> createState() =>
      _AppleSidebarGroupHeaderState();
}

class _AppleSidebarGroupHeaderState extends State<AppleSidebarGroupHeader> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final p = ApplePalette.of(context);
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onToggle,
        child: SizedBox(
          height: 24,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Row(
              children: [
                AnimatedRotation(
                  duration: const Duration(milliseconds: 140),
                  turns: widget.expanded ? 0.25 : 0.0,
                  child: Icon(
                    Icons.chevron_right_rounded,
                    size: 14,
                    color: _hovered ? p.ink : p.inkTertiary,
                  ),
                ),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    widget.label,
                    style: AppleText.control(
                      p,
                      size: 11,
                      weight: FontWeight.w600,
                      color: _hovered ? p.inkSecondary : p.inkTertiary,
                    ).copyWith(letterSpacing: 0.1),
                  ),
                ),
                if (widget.trailingAction != null) widget.trailingAction!,
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Frosted dark Control Center surface for in-session floating popovers.
class AppleDarkGlassPanel extends StatelessWidget {
  const AppleDarkGlassPanel({
    super.key,
    required this.child,
    this.width = 328,
    this.padding = const EdgeInsets.all(14),
    this.radius = 16,
  });

  final Widget child;
  final double width;
  final EdgeInsetsGeometry padding;
  final double radius;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.42),
            blurRadius: 28,
            offset: const Offset(0, 12),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 22, sigmaY: 22),
          child: Container(
            padding: padding,
            decoration: BoxDecoration(
              color: const Color(0xEB1E1E22),
              borderRadius: BorderRadius.circular(radius),
              border: Border.all(
                color: Colors.white.withOpacity(0.14),
                width: 0.85,
              ),
            ),
            child: child,
          ),
        ),
      ),
    );
  }
}

/// Compact segmented control tuned for dark frosted in-session popovers.
class AppleDarkSegmentedControl<T> extends StatelessWidget {
  const AppleDarkSegmentedControl({
    super.key,
    required this.items,
    required this.selected,
    required this.onChanged,
  });

  final List<({T value, String label})> items;
  final T? selected;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(2.5),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.08),
        borderRadius: BorderRadius.circular(9),
      ),
      child: Row(
        children: items.map((item) {
          final active = item.value == selected;
          return Expanded(
            child: GestureDetector(
              onTap: () => onChanged(item.value),
              child: MouseRegion(
                cursor: SystemMouseCursors.click,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 140),
                  curve: Curves.easeOutCubic,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
                  decoration: BoxDecoration(
                    color: active
                        ? Colors.white.withOpacity(0.19)
                        : Colors.white.withOpacity(0.0),
                    borderRadius: BorderRadius.circular(7),
                  ),
                  child: Text(
                    item.label,
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: active ? FontWeight.w600 : FontWeight.w400,
                      color: active
                          ? const Color(0xFFF5F5F7)
                          : const Color(0xFFA1A1A6),
                      fontFamilyFallback: AppleText.fontFallback,
                    ),
                  ),
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }
}

/// macOS Control Center tile for toggleable or action items in a 2-column grid.
class AppleDarkControlTile extends StatefulWidget {
  const AppleDarkControlTile({
    super.key,
    required this.icon,
    required this.label,
    this.subtitle,
    this.active = false,
    this.activeColor = const Color(0xFF0A84FF),
    this.enabled = true,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final String? subtitle;
  final bool active;
  final Color activeColor;
  final bool enabled;
  final VoidCallback? onTap;

  @override
  State<AppleDarkControlTile> createState() => _AppleDarkControlTileState();
}

class _AppleDarkControlTileState extends State<AppleDarkControlTile> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final disabled = !widget.enabled || widget.onTap == null;
    final hasSubtitle =
        widget.subtitle != null && widget.subtitle!.isNotEmpty;
    final bg = widget.active
        ? widget.activeColor.withOpacity(_hovered ? 0.30 : 0.22)
        : Colors.white.withOpacity(_hovered && !disabled ? 0.13 : 0.07);
    final border = widget.active
        ? widget.activeColor.withOpacity(0.45)
        : Colors.white.withOpacity(0.08);
    final iconBg = widget.active
        ? widget.activeColor
        : Colors.white.withOpacity(0.11);

    return MouseRegion(
      cursor: disabled ? SystemMouseCursors.basic : SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        onTap: disabled ? null : widget.onTap,
        child: Opacity(
          opacity: disabled ? 0.42 : 1.0,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 130),
            padding: EdgeInsets.symmetric(
              horizontal: 9,
              vertical: hasSubtitle ? 7.5 : 7,
            ),
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: border, width: 0.8),
            ),
            child: Row(
              children: [
                Container(
                  width: 26,
                  height: 26,
                  decoration: BoxDecoration(
                    color: iconBg,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    widget.icon,
                    size: 14,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        widget.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                          color: Color(0xFFF5F5F7),
                          height: 1.2,
                          fontFamilyFallback: AppleText.fontFallback,
                        ),
                      ),
                      if (hasSubtitle)
                        Text(
                          widget.subtitle!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 10.5,
                            color: Color(0xFF98989F),
                            height: 1.2,
                            fontFamilyFallback: AppleText.fontFallback,
                          ),
                        ),
                    ],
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

/// Native Windows/macOS compact desktop menu item (`32px` 4px-grid row height,
/// replacing Material's oversized `48px` Android touch height).
PopupMenuItem<T> appleMenuItem<T>({
  required T value,
  required String label,
  IconData? icon,
  bool selected = false,
  bool danger = false,
  bool enabled = true,
}) {
  return PopupMenuItem<T>(
    value: value,
    enabled: enabled,
    height: 32,
    padding: const EdgeInsets.symmetric(horizontal: 12),
    child: Builder(
      builder: (context) {
        final p = ApplePalette.of(context);
        final fg = !enabled
            ? p.inkTertiary
            : (danger ? p.red : p.ink);
        final iconColor = !enabled
            ? p.inkTertiary
            : (danger ? p.red : (selected ? p.accent : p.inkSecondary));
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(icon, size: 15, color: iconColor),
              const SizedBox(width: 8),
            ],
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppleText.control(
                  p,
                  size: 12,
                  weight: selected ? FontWeight.w600 : FontWeight.w400,
                  color: fg,
                ),
              ),
            ),
            if (selected) ...[
              const SizedBox(width: 12),
              Icon(Icons.check_rounded, size: 14, color: p.accent),
            ],
          ],
        );
      },
    ),
  );
}

/// Compact desktop menu divider aligned with `appleMenuItem`.
PopupMenuDivider appleMenuDivider() => const PopupMenuDivider(height: 8);
