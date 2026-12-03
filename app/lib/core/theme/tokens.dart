import 'package:flutter/material.dart';

/// Raw brand palette. Never use these directly in feature code — read
/// [SparkPalette] from the theme instead.
abstract final class SparkColors {
  // SparkDrop brand orange. 500 is the exact logo fill.
  static const orange50 = Color(0xFFFFF3EB);
  static const orange100 = Color(0xFFFFE2D1);
  static const orange200 = Color(0xFFFFC3A3);
  static const orange300 = Color(0xFFFF9A6A);
  static const orange400 = Color(0xFFFF7A3D);
  static const orange500 = Color(0xFFFF6A1A);
  static const orange600 = Color(0xFFEA5A0B);
  static const orange700 = Color(0xFFC24707);
  static const orange800 = Color(0xFF9A3908);
  static const orange900 = Color(0xFF7A2F0A);
  static const orange950 = Color(0xFF421705);

  static const canvasLight = Color(0xFFF6F7FC);
  static const surfaceLight = Color(0xFFFFFFFF);
  static const sunkenLight = Color(0xFFEEF0F8);
  static const borderLight = Color(0xFFE2E5F1);
  static const borderStrongLight = Color(0xFFC9CDE3);
  static const inkLight = Color(0xFF0F1130);
  static const inkSecondaryLight = Color(0xFF5B5F95);
  static const inkTertiaryLight = Color(0xFF8A8EB8);

  static const canvasDark = Color(0xFF0B0C1C);
  static const surfaceDark = Color(0xFF12142B);
  static const raisedDark = Color(0xFF191C3A);
  static const sunkenDark = Color(0xFF080915);
  static const borderDark = Color(0xFF262A4D);
  static const borderStrongDark = Color(0xFF343966);
  static const inkDark = Color(0xFFF4F6FF);
  static const inkSecondaryDark = Color(0xFFA9AEDB);
  static const inkTertiaryDark = Color(0xFF767BA8);

  static const successLight = Color(0xFF0E9E6B);
  static const successDark = Color(0xFF3DDC97);
  static const warningLight = Color(0xFFB26A00);
  static const warningDark = Color(0xFFFFB020);
  static const dangerLight = Color(0xFFD92D4B);
  static const dangerDark = Color(0xFFFF6B81);
}

/// Semantic colors for the current brightness. Available as
/// `Theme.of(context).extension<SparkPalette>()!` or `SparkPalette.of(context)`.
@immutable
class SparkPalette extends ThemeExtension<SparkPalette> {
  const SparkPalette({
    required this.canvas,
    required this.surface,
    required this.surfaceRaised,
    required this.surfaceSunken,
    required this.border,
    required this.borderStrong,
    required this.textPrimary,
    required this.textSecondary,
    required this.textTertiary,
    required this.brand,
    required this.brandSoft,
    required this.accent,
    required this.accentSoft,
    required this.accentText,
    required this.success,
    required this.warning,
    required this.danger,
    required this.glow,
    required this.shadow,
    required this.isDark,
  });

  final Color canvas;
  final Color surface;
  final Color surfaceRaised;
  final Color surfaceSunken;
  final Color border;
  final Color borderStrong;
  final Color textPrimary;
  final Color textSecondary;
  final Color textTertiary;
  final Color brand;
  final Color brandSoft;
  final Color accent;
  final Color accentSoft;

  /// Accessible brand colour for text/icons on light surfaces.
  final Color accentText;
  final Color success;
  final Color warning;
  final Color danger;
  final Color glow;
  final Color shadow;
  final bool isDark;

  static SparkPalette of(BuildContext context) =>
      Theme.of(context).extension<SparkPalette>() ?? light;

  static const light = SparkPalette(
    canvas: SparkColors.canvasLight,
    surface: SparkColors.surfaceLight,
    surfaceRaised: SparkColors.surfaceLight,
    surfaceSunken: SparkColors.sunkenLight,
    border: SparkColors.borderLight,
    borderStrong: SparkColors.borderStrongLight,
    textPrimary: SparkColors.inkLight,
    textSecondary: SparkColors.inkSecondaryLight,
    textTertiary: SparkColors.inkTertiaryLight,
    brand: SparkColors.orange700,
    brandSoft: SparkColors.orange50,
    accent: SparkColors.orange500,
    accentSoft: SparkColors.orange100,
    accentText: SparkColors.orange700,
    success: SparkColors.successLight,
    warning: SparkColors.warningLight,
    danger: SparkColors.dangerLight,
    glow: Color(0x22FF6A1A),
    shadow: Color(0x1A101230),
    isDark: false,
  );

  static const dark = SparkPalette(
    canvas: SparkColors.canvasDark,
    surface: SparkColors.surfaceDark,
    surfaceRaised: SparkColors.raisedDark,
    surfaceSunken: SparkColors.sunkenDark,
    border: SparkColors.borderDark,
    borderStrong: SparkColors.borderStrongDark,
    textPrimary: SparkColors.inkDark,
    textSecondary: SparkColors.inkSecondaryDark,
    textTertiary: SparkColors.inkTertiaryDark,
    brand: SparkColors.orange400,
    brandSoft: Color(0x3DFF6A1A),
    accent: SparkColors.orange400,
    accentSoft: Color(0x29FF6A1A),
    accentText: SparkColors.orange300,
    success: SparkColors.successDark,
    warning: SparkColors.warningDark,
    danger: SparkColors.dangerDark,
    glow: Color(0x33FF6A1A),
    shadow: Color(0x66000000),
    isDark: true,
  );

  @override
  SparkPalette copyWith({
    Color? canvas,
    Color? surface,
    Color? surfaceRaised,
    Color? surfaceSunken,
    Color? border,
    Color? borderStrong,
    Color? textPrimary,
    Color? textSecondary,
    Color? textTertiary,
    Color? brand,
    Color? brandSoft,
    Color? accent,
    Color? accentSoft,
    Color? accentText,
    Color? success,
    Color? warning,
    Color? danger,
    Color? glow,
    Color? shadow,
    bool? isDark,
  }) {
    return SparkPalette(
      canvas: canvas ?? this.canvas,
      surface: surface ?? this.surface,
      surfaceRaised: surfaceRaised ?? this.surfaceRaised,
      surfaceSunken: surfaceSunken ?? this.surfaceSunken,
      border: border ?? this.border,
      borderStrong: borderStrong ?? this.borderStrong,
      textPrimary: textPrimary ?? this.textPrimary,
      textSecondary: textSecondary ?? this.textSecondary,
      textTertiary: textTertiary ?? this.textTertiary,
      brand: brand ?? this.brand,
      brandSoft: brandSoft ?? this.brandSoft,
      accent: accent ?? this.accent,
      accentSoft: accentSoft ?? this.accentSoft,
      accentText: accentText ?? this.accentText,
      success: success ?? this.success,
      warning: warning ?? this.warning,
      danger: danger ?? this.danger,
      glow: glow ?? this.glow,
      shadow: shadow ?? this.shadow,
      isDark: isDark ?? this.isDark,
    );
  }

  @override
  SparkPalette lerp(ThemeExtension<SparkPalette>? other, double t) {
    if (other is! SparkPalette) return this;
    Color mix(Color a, Color b) => Color.lerp(a, b, t)!;
    return SparkPalette(
      canvas: mix(canvas, other.canvas),
      surface: mix(surface, other.surface),
      surfaceRaised: mix(surfaceRaised, other.surfaceRaised),
      surfaceSunken: mix(surfaceSunken, other.surfaceSunken),
      border: mix(border, other.border),
      borderStrong: mix(borderStrong, other.borderStrong),
      textPrimary: mix(textPrimary, other.textPrimary),
      textSecondary: mix(textSecondary, other.textSecondary),
      textTertiary: mix(textTertiary, other.textTertiary),
      brand: mix(brand, other.brand),
      brandSoft: mix(brandSoft, other.brandSoft),
      accent: mix(accent, other.accent),
      accentSoft: mix(accentSoft, other.accentSoft),
      accentText: mix(accentText, other.accentText),
      success: mix(success, other.success),
      warning: mix(warning, other.warning),
      danger: mix(danger, other.danger),
      glow: mix(glow, other.glow),
      shadow: mix(shadow, other.shadow),
      isDark: t < 0.5 ? isDark : other.isDark,
    );
  }
}

abstract final class SparkGradients {
  static const aurora = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [
      SparkColors.orange900,
      SparkColors.orange700,
      SparkColors.orange500,
    ],
    stops: [0, 0.55, 1],
  );
}

abstract final class SparkSpacing {
  static const xs = 4.0;
  static const sm = 8.0;
  static const md = 12.0;
  static const lg = 16.0;
  static const xl = 20.0;
  static const xxl = 24.0;
  static const xxxl = 32.0;
  static const huge = 40.0;
  static const giant = 48.0;
  static const maxContent = 1320.0;
  static const rail = 264.0;
  static const railCompact = 88.0;
}

abstract final class SparkRadii {
  static const xs = 6.0;
  static const sm = 10.0;
  static const md = 14.0;
  static const lg = 20.0;
  static const xl = 28.0;
  static const pill = 999.0;
}

abstract final class SparkMotion {
  static const instant = Duration(milliseconds: 90);
  static const fast = Duration(milliseconds: 160);
  static const base = Duration(milliseconds: 220);
  static const slow = Duration(milliseconds: 320);
  static const page = Duration(milliseconds: 420);
  static const hero = Duration(milliseconds: 640);
  static const celebrate = Duration(milliseconds: 900);

  static const standard = Cubic(0.2, 0, 0, 1);
  static const decelerate = Cubic(0, 0, 0, 1);
  static const accelerate = Cubic(0.3, 0, 1, 1);
  static const emphasized = Cubic(0.05, 0.7, 0.1, 1);
}

abstract final class SparkShadows {
  static const e1 = [
    BoxShadow(color: Color(0x0F101230), blurRadius: 2, offset: Offset(0, 1)),
    BoxShadow(color: Color(0x0D101230), blurRadius: 8, offset: Offset(0, 2)),
  ];

  static const e2 = [
    BoxShadow(color: Color(0x12101230), blurRadius: 6, offset: Offset(0, 2)),
    BoxShadow(color: Color(0x14101230), blurRadius: 24, offset: Offset(0, 10)),
  ];

  static const e3 = [
    BoxShadow(color: Color(0x1A101230), blurRadius: 20, offset: Offset(0, 8)),
    BoxShadow(color: Color(0x29101230), blurRadius: 56, offset: Offset(0, 24)),
  ];
}

/// Type scale. Weights are applied through variable-font axes so Inter
/// renders at 450/600 exactly as designed.
abstract final class SparkType {
  static const _family = 'Inter';
  static const _mono = 'JetBrainsMono';

  static TextStyle _style({
    required double size,
    required double height,
    required double weight,
    double tracking = 0,
    FontFeature? feature,
  }) {
    return TextStyle(
      fontFamily: _family,
      fontSize: size,
      height: height / size,
      letterSpacing: tracking,
      fontVariations: [FontVariation('wght', weight)],
      fontFeatures: feature == null ? null : [feature],
    );
  }

  static TextTheme textTheme(Color primary, Color secondary, Color tertiary) {
    final body = _style(size: 15, height: 22, weight: 400);
    return TextTheme(
      displayLarge: _style(
        size: 56,
        height: 64,
        weight: 600,
        tracking: -1.5,
      ).copyWith(color: primary),
      displayMedium: _style(
        size: 44,
        height: 52,
        weight: 600,
        tracking: -1.2,
      ).copyWith(color: primary),
      displaySmall: _style(
        size: 40,
        height: 48,
        weight: 600,
        tracking: -1,
      ).copyWith(color: primary),
      headlineLarge: _style(
        size: 40,
        height: 48,
        weight: 600,
        tracking: -1,
      ).copyWith(color: primary),
      headlineMedium: _style(
        size: 32,
        height: 40,
        weight: 600,
        tracking: -0.6,
      ).copyWith(color: primary),
      headlineSmall: _style(
        size: 24,
        height: 32,
        weight: 600,
        tracking: -0.3,
      ).copyWith(color: primary),
      titleLarge: _style(
        size: 20,
        height: 28,
        weight: 600,
        tracking: -0.2,
      ).copyWith(color: primary),
      titleMedium: _style(
        size: 17,
        height: 24,
        weight: 600,
        tracking: -0.1,
      ).copyWith(color: primary),
      titleSmall: _style(
        size: 15,
        height: 22,
        weight: 600,
      ).copyWith(color: primary),
      bodyLarge: body.copyWith(fontSize: 17, height: 26 / 17, color: primary),
      bodyMedium: body.copyWith(color: primary),
      bodySmall: _style(
        size: 13,
        height: 18,
        weight: 450,
        tracking: 0.1,
      ).copyWith(color: secondary),
      labelLarge: _style(
        size: 14,
        height: 20,
        weight: 600,
      ).copyWith(color: primary),
      labelMedium: _style(
        size: 12,
        height: 16,
        weight: 500,
        tracking: 0.2,
      ).copyWith(color: secondary),
      labelSmall: _style(
        size: 11,
        height: 16,
        weight: 500,
        tracking: 0.3,
      ).copyWith(color: tertiary),
    );
  }

  static TextStyle mono({double size = 13, double weight = 500, Color? color}) {
    return TextStyle(
      fontFamily: _mono,
      fontSize: size,
      height: 1.4,
      letterSpacing: 0,
      color: color,
      fontFeatures: const [FontFeature.tabularFigures()],
      fontVariations: [FontVariation('wght', weight)],
    );
  }
}
