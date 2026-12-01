import 'package:flutter/material.dart';

/// Raw brand palette. Never use these directly in feature code — read
/// [MeshPalette] from the theme instead.
abstract final class MeshColors {
  static const indigo50 = Color(0xFFEEF0FA);
  static const indigo100 = Color(0xFFDDE0F4);
  static const indigo200 = Color(0xFFBFC4E8);
  static const indigo300 = Color(0xFF949BD6);
  static const indigo400 = Color(0xFF6A72C2);
  static const indigo500 = Color(0xFF4A50A8);
  static const indigo600 = Color(0xFF3A3E93);
  static const indigo700 = Color(0xFF2B2D6E);
  static const indigo800 = Color(0xFF22245A);
  static const indigo900 = Color(0xFF191B45);
  static const indigo950 = Color(0xFF0E0F26);

  static const teal50 = Color(0xFFE8FFFB);
  static const teal100 = Color(0xFFC9FFF7);
  static const teal200 = Color(0xFF96F8EA);
  static const teal300 = Color(0xFF6BF2DC);
  static const teal400 = Color(0xFF35E0C5);
  static const teal500 = Color(0xFF1CC7AE);
  static const teal600 = Color(0xFF0EA48F);
  static const teal700 = Color(0xFF0B7F70);
  static const teal800 = Color(0xFF0A6157);
  static const teal900 = Color(0xFF08463F);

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
/// `Theme.of(context).extension<MeshPalette>()!` or `MeshPalette.of(context)`.
@immutable
class MeshPalette extends ThemeExtension<MeshPalette> {
  const MeshPalette({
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

  /// Accessible teal for text/icons on light surfaces.
  final Color accentText;
  final Color success;
  final Color warning;
  final Color danger;
  final Color glow;
  final Color shadow;
  final bool isDark;

  static MeshPalette of(BuildContext context) =>
      Theme.of(context).extension<MeshPalette>() ?? light;

  static const light = MeshPalette(
    canvas: MeshColors.canvasLight,
    surface: MeshColors.surfaceLight,
    surfaceRaised: MeshColors.surfaceLight,
    surfaceSunken: MeshColors.sunkenLight,
    border: MeshColors.borderLight,
    borderStrong: MeshColors.borderStrongLight,
    textPrimary: MeshColors.inkLight,
    textSecondary: MeshColors.inkSecondaryLight,
    textTertiary: MeshColors.inkTertiaryLight,
    brand: MeshColors.indigo700,
    brandSoft: MeshColors.indigo50,
    accent: MeshColors.teal400,
    accentSoft: MeshColors.teal100,
    accentText: MeshColors.teal700,
    success: MeshColors.successLight,
    warning: MeshColors.warningLight,
    danger: MeshColors.dangerLight,
    glow: Color(0x2235E0C5),
    shadow: Color(0x1A101230),
    isDark: false,
  );

  static const dark = MeshPalette(
    canvas: MeshColors.canvasDark,
    surface: MeshColors.surfaceDark,
    surfaceRaised: MeshColors.raisedDark,
    surfaceSunken: MeshColors.sunkenDark,
    border: MeshColors.borderDark,
    borderStrong: MeshColors.borderStrongDark,
    textPrimary: MeshColors.inkDark,
    textSecondary: MeshColors.inkSecondaryDark,
    textTertiary: MeshColors.inkTertiaryDark,
    brand: MeshColors.teal400,
    brandSoft: Color(0x1F35E0C5),
    accent: MeshColors.teal400,
    accentSoft: Color(0x1F35E0C5),
    accentText: MeshColors.teal300,
    success: MeshColors.successDark,
    warning: MeshColors.warningDark,
    danger: MeshColors.dangerDark,
    glow: Color(0x3335E0C5),
    shadow: Color(0x66000000),
    isDark: true,
  );

  @override
  MeshPalette copyWith({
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
    return MeshPalette(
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
  MeshPalette lerp(ThemeExtension<MeshPalette>? other, double t) {
    if (other is! MeshPalette) return this;
    Color mix(Color a, Color b) => Color.lerp(a, b, t)!;
    return MeshPalette(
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

abstract final class MeshGradients {
  static const aurora = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [MeshColors.indigo700, MeshColors.indigo600, MeshColors.teal400],
    stops: [0, 0.55, 1],
  );

  static const auroraSoft = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [MeshColors.indigo700, Color(0xFF3F4BA8), MeshColors.teal400],
  );

  static const mark = LinearGradient(
    begin: Alignment(-0.68, -0.77),
    end: Alignment(0.68, 0.81),
    colors: [
      Color(0xFF4A30CC),
      Color(0xFF3B44D2),
      Color(0xFF2A66D8),
      Color(0xFF1E88D8),
      Color(0xFF23C7C7),
      MeshColors.teal400,
    ],
    stops: [0, 0.24, 0.48, 0.7, 0.87, 1],
  );

  static const markDark = LinearGradient(
    begin: Alignment(-0.68, -0.77),
    end: Alignment(0.68, 0.81),
    colors: [
      Color(0xFF5537DA),
      Color(0xFF3B44D2),
      Color(0xFF2A66D8),
      Color(0xFF1E88D8),
      Color(0xFF23C7C7),
      MeshColors.teal400,
    ],
    stops: [0, 0.24, 0.48, 0.7, 0.87, 1],
  );

  static const mesh = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [Color(0xFFD8FFF8), Color(0xFFA6FAEC), Color(0xFF6FEDDA)],
    stops: [0, 0.45, 1],
  );

  static const node = RadialGradient(
    center: Alignment(-0.28, -0.4),
    radius: 0.78,
    colors: [
      Color(0xFFF4FFFD),
      Color(0xFFC6FCF2),
      Color(0xFF8CF6E5),
      Color(0xFF5CE5D0),
    ],
    stops: [0, 0.38, 0.78, 1],
  );

  static const core = RadialGradient(
    center: Alignment(-0.2, -0.4),
    radius: 0.82,
    colors: [
      Colors.white,
      Color(0xFFF4FFFC),
      Color(0xFFE2FCF6),
      Color(0xFFCFF8EF),
    ],
    stops: [0, 0.4, 0.78, 1],
  );

  static RadialGradient glowRadial(Color color) => RadialGradient(
    colors: [color.withValues(alpha: 0.35), color.withValues(alpha: 0)],
  );
}

abstract final class MeshSpacing {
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

abstract final class MeshRadii {
  static const xs = 6.0;
  static const sm = 10.0;
  static const md = 14.0;
  static const lg = 20.0;
  static const xl = 28.0;
  static const pill = 999.0;
}

abstract final class MeshMotion {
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

abstract final class MeshShadows {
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
abstract final class MeshType {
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
