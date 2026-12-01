import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

// Shared dark surface and text tokens. Keep these names stable because the
// client and desktop screens use them directly.
const shadPrimary = Color(0xFFE4E4E7);
const shadPrimaryForeground = Color(0xFF18181B);
const shadInk = Color(0xFFF4F4F5);
const shadMuted = Color(0xFFA1A1AA);
const shadSubtle = Color(0xFF71717A);
const shadLine = Color(0xFF2A2A2E);
const shadCanvas = Color(0xFF09090B);
const shadSurface = Color(0xFF111113);
const shadSurfaceElevated = Color(0xFF18181B);
const shadSurfaceHover = Color(0xFF202023);
const shadInput = Color(0xFF1B1B1F);
const shadFocus = Color(0xFFD4D4D8);
const shadSelection = Color(0xFF35445B);
const shadMutedBackground = shadSurfaceHover;
// A dedicated neutral surface keeps the dark Codex/OpenCode marks readable
// without introducing an extra accent color into the agent controls.
const shadAgentMarkBackground = Color(0xFF48484F);
const shadSuccess = Color(0xFF8FAE97);
const shadWarning = Color(0xFFC19A6B);
const shadError = Color(0xFFD58A8A);
const shadGlass = shadSurface;
const shadGlassBorder = Color(0xFF242428);

double clientCornerRadius(BuildContext context, double radius) {
  final platform = Theme.of(context).platform;
  final isClient =
      kIsWeb ||
      platform == TargetPlatform.android ||
      platform == TargetPlatform.iOS;
  return radius * (isClient ? 2 : 1);
}

ShadThemeData buildShadTheme({
  String fontFamily = 'Roboto',
  bool uniformWeight = false,
  double radiusScale = 1,
}) {
  TextStyle normalize(TextStyle style) =>
      style.copyWith(fontWeight: FontWeight.w400, letterSpacing: 0);

  final desktopTextTheme = ShadTextTheme(
    family: fontFamily,
    h1Large: normalize(ShadTextDefaultTheme.h1Large(family: fontFamily)),
    h1: normalize(ShadTextDefaultTheme.h1(family: fontFamily)),
    h2: normalize(ShadTextDefaultTheme.h2(family: fontFamily)),
    h3: normalize(ShadTextDefaultTheme.h3(family: fontFamily)),
    h4: normalize(ShadTextDefaultTheme.h4(family: fontFamily)),
    p: normalize(ShadTextDefaultTheme.p(family: fontFamily)),
    blockquote: normalize(ShadTextDefaultTheme.blockquote(family: fontFamily)),
    table: normalize(ShadTextDefaultTheme.table(family: fontFamily)),
    list: normalize(ShadTextDefaultTheme.list(family: fontFamily)),
    lead: normalize(ShadTextDefaultTheme.lead(family: fontFamily)),
    large: normalize(ShadTextDefaultTheme.large(family: fontFamily)),
    small: normalize(ShadTextDefaultTheme.small(family: fontFamily)),
    muted: normalize(ShadTextDefaultTheme.muted(family: fontFamily)),
  );

  return ShadThemeData(
    brightness: Brightness.dark,
    colorScheme: const ShadZincColorScheme.dark(
      background: shadCanvas,
      foreground: shadInk,
      card: shadSurface,
      cardForeground: shadInk,
      popover: shadSurfaceElevated,
      popoverForeground: shadInk,
      primary: shadPrimary,
      primaryForeground: shadPrimaryForeground,
      secondary: shadSurfaceHover,
      secondaryForeground: shadInk,
      muted: shadSurfaceHover,
      mutedForeground: shadMuted,
      accent: shadSurfaceHover,
      accentForeground: shadInk,
      destructive: shadError,
      destructiveForeground: shadInk,
      border: shadLine,
      input: shadInput,
      ring: shadFocus,
      selection: shadSelection,
    ),
    radius: BorderRadius.circular(8 * radiusScale),
    primaryDialogTheme: ShadDialogTheme(
      radius: BorderRadius.circular(8 * radiusScale),
      removeBorderRadiusWhenTiny: false,
    ),
    alertDialogTheme: ShadDialogTheme(
      radius: BorderRadius.circular(8 * radiusScale),
      removeBorderRadiusWhenTiny: false,
    ),
    cardTheme: ShadCardTheme(
      padding: EdgeInsets.all(18),
      backgroundColor: shadSurface,
      radius: BorderRadius.all(Radius.circular(8 * radiusScale)),
      border: ShadBorder.all(color: shadLine, width: 1),
      shadows: [
        BoxShadow(
          color: Color(0x33000000),
          offset: Offset(0, 4),
          blurRadius: 16,
          spreadRadius: -6,
        ),
      ],
    ),
    primaryToastTheme: const ShadToastTheme(
      alignment: Alignment.topRight,
      offset: Offset(0, 16),
      duration: Duration(seconds: 3),
    ),
    destructiveToastTheme: const ShadToastTheme(
      alignment: Alignment.topRight,
      offset: Offset(0, 16),
      duration: Duration(seconds: 3),
    ),
    textTheme: uniformWeight
        ? desktopTextTheme
        : ShadTextTheme(family: fontFamily),
  );
}

ThemeData buildShadMaterialTheme({
  String fontFamily = 'Roboto',
  bool uniformWeight = false,
}) {
  final textWeight = uniformWeight ? FontWeight.w400 : FontWeight.w500;
  final baseTextTheme = uniformWeight
      ? ThemeData.dark().textTheme.apply(fontFamily: fontFamily)
      : const TextTheme();
  final configuredTextTheme = baseTextTheme.copyWith(
    headlineSmall: TextStyle(
      color: shadInk,
      fontSize: 22,
      fontWeight: textWeight,
      height: 1.2,
    ),
    titleLarge: TextStyle(
      color: shadInk,
      fontSize: 18,
      fontWeight: textWeight,
    ),
    titleMedium: TextStyle(
      color: shadInk,
      fontSize: 14,
      fontWeight: textWeight,
    ),
    bodyLarge: TextStyle(
      color: shadInk,
      fontSize: 14,
      fontWeight: textWeight,
      height: 1.45,
    ),
    bodyMedium: TextStyle(
      color: shadInk,
      fontSize: 13,
      fontWeight: textWeight,
      height: 1.4,
    ),
    bodySmall: TextStyle(
      color: shadMuted,
      fontSize: 12,
      fontWeight: textWeight,
      height: 1.35,
    ),
    labelLarge: TextStyle(
      color: shadInk,
      fontSize: 13,
      fontWeight: textWeight,
    ),
  );
  final textTheme = uniformWeight
      ? _withUniformFontWeight(configuredTextTheme, fontFamily)
      : configuredTextTheme;
  return ThemeData(
    useMaterial3: true,
    brightness: Brightness.dark,
    colorScheme:
        ColorScheme.fromSeed(
          seedColor: shadPrimary,
          brightness: Brightness.dark,
        ).copyWith(
          primary: shadPrimary,
          onPrimary: shadPrimaryForeground,
          surface: shadSurface,
          onSurface: shadInk,
          error: shadError,
          onError: shadInk,
          outline: shadLine,
        ),
    scaffoldBackgroundColor: shadCanvas,
    fontFamily: fontFamily,
    dividerColor: shadLine,
    textTheme: textTheme,
  );
}

TextTheme _withUniformFontWeight(TextTheme theme, String fontFamily) {
  TextStyle? normalize(TextStyle? style) => style?.copyWith(
    fontFamily: fontFamily,
    fontWeight: FontWeight.w400,
    letterSpacing: 0,
  );

  return theme.copyWith(
    displayLarge: normalize(theme.displayLarge),
    displayMedium: normalize(theme.displayMedium),
    displaySmall: normalize(theme.displaySmall),
    headlineLarge: normalize(theme.headlineLarge),
    headlineMedium: normalize(theme.headlineMedium),
    headlineSmall: normalize(theme.headlineSmall),
    titleLarge: normalize(theme.titleLarge),
    titleMedium: normalize(theme.titleMedium),
    titleSmall: normalize(theme.titleSmall),
    bodyLarge: normalize(theme.bodyLarge),
    bodyMedium: normalize(theme.bodyMedium),
    bodySmall: normalize(theme.bodySmall),
    labelLarge: normalize(theme.labelLarge),
    labelMedium: normalize(theme.labelMedium),
    labelSmall: normalize(theme.labelSmall),
  );
}
