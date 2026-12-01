import 'package:flutter/material.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../shad_theme.dart';

enum SurfaceTone { canvas, card, elevated, hover }

Color surfaceColor(SurfaceTone tone) => switch (tone) {
  SurfaceTone.canvas => shadCanvas,
  SurfaceTone.card => shadSurface,
  SurfaceTone.elevated => shadSurfaceElevated,
  SurfaceTone.hover => shadSurfaceHover,
};

class GlassSurface extends StatelessWidget {
  const GlassSurface({
    required this.child,
    this.padding,
    this.margin,
    this.radius = 8,
    this.blur = 14,
    this.tone = SurfaceTone.card,
    this.tint,
    this.borderColor,
    this.shadow = true,
    super.key,
  });

  final Widget child;
  final EdgeInsetsGeometry? padding;
  final EdgeInsetsGeometry? margin;
  final double radius;

  /// Kept for source compatibility. Surfaces intentionally do not animate
  /// blur because that causes unnecessary raster work on mobile.
  final double blur;
  final SurfaceTone tone;
  final Color? tint;
  final Color? borderColor;
  final bool shadow;

  @override
  Widget build(BuildContext context) {
    final theme = ShadTheme.of(context);
    final effectiveRadius = clientCornerRadius(context, radius);
    return Padding(
      padding: margin ?? EdgeInsets.zero,
      child: ShadCard(
        padding: padding,
        backgroundColor: tint ?? surfaceColor(tone),
        radius: BorderRadius.circular(effectiveRadius),
        border: ShadBorder.all(
          color: borderColor ?? shadGlassBorder,
          radius: BorderRadius.circular(effectiveRadius),
        ),
        shadows: shadow ? theme.cardTheme.shadows : const [],
        child: child,
      ),
    );
  }
}
