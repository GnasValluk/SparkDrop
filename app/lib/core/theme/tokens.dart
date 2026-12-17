import 'package:flutter/material.dart';

/// Raw brand palette. Never use these directly in feature code — read
/// [SparkPalette] from the theme instead.
///
/// v2 direction: a warm product surface. The light theme leans on brand orange
/// for primary actions, selection and focus, with orange-tinted paper neutrals;
/// the dark theme stays deliberately monochrome with white as the action colour.
abstract final class SparkColors {
  // SparkDrop brand orange. 500 is the exact logo fill.
  static const orange50 = Color(0xFFFFF4EE);
  static const orange100 = Color(0xFFFFE6D8);
  static const orange200 = Color(0xFFFFC3A3);
  static const orange300 = Color(0xFFFF9A6A);
  static const orange400 = Color(0xFFFF7A3D);
  static const orange500 = Color(0xFFFF6A1A);
  static const orange600 = Color(0xFFF25504);
  static const orange700 = Color(0xFFD64000);
  static const orange800 = Color(0xFFA83300);
  static const orange900 = Color(0xFF7A2A00);
  static const orange950 = Color(0xFF431600);

  // Light neutrals — crisp warm white. Deliberately low-chroma so the orange
  // accents stay clean instead of turning the whole surface beige.
  static const canvasLight = Color(0xFFFCFBFA);
  static const surfaceLight = Color(0xFFFFFFFF);
  static const sunkenLight = Color(0xFFF6F3F1);
  static const borderLight = Color(0xFFEDE8E4);
  static const borderStrongLight = Color(0xFFDCD3CC);
  static const inkLight = Color(0xFF1A1A19);
  static const inkSecondaryLight = Color(0xFF62625C);
  static const inkTertiaryLight = Color(0xFF8C8C85);

  // Dark neutrals — true neutral, no navy cast.
  static const canvasDark = Color(0xFF0B0B0C);
  static const surfaceDark = Color(0xFF131314);
  static const raisedDark = Color(0xFF1A1A1C);
  static const sunkenDark = Color(0xFF080809);
  static const borderDark = Color(0xFF262628);
  static const borderStrongDark = Color(0xFF3A3A3D);
  static const inkDark = Color(0xFFF4F4F1);
  static const inkSecondaryDark = Color(0xFFA5A59E);
  static const inkTertiaryDark = Color(0xFF6F6F68);

  static const successLight = Color(0xFF127A57);
  static const successDark = Color(0xFF5CD6A4);
  static const warningLight = Color(0xFF9A5B00);
  static const warningDark = Color(0xFFE8B45A);
  static const dangerLight = Color(0xFFC02A3C);
  static const dangerDark = Color(0xFFFF7C87);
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
    required this.primary,
    required this.onPrimary,
    required this.brand,
    required this.brandSoft,
    required this.accent,
    required this.accentSoft,
    required this.accentText,
    required this.focus,
    required this.success,
    required this.warning,
    required this.danger,
    required this.shadow,
    required this.qrSurface,
    required this.qrInk,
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

  /// Main action colour: vivid brand orange on light, white on dark.
  final Color primary;

  /// Foreground on [primary].
  final Color onPrimary;

  /// Logo / identity colour. White in dark mode.
  final Color brand;
  final Color brandSoft;

  /// Graphic accent (icons, charts).
  final Color accent;
  final Color accentSoft;

  /// Accessible accent colour for text and links.
  final Color accentText;
  final Color focus;
  final Color success;
  final Color warning;
  final Color danger;
  final Color shadow;

  /// QR codes need a light quiet zone and dark modules regardless of theme so
  /// cameras can scan them on both light and dark surfaces.
  final Color qrSurface;
  final Color qrInk;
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
    primary: SparkColors.orange500,
    onPrimary: Color(0xFF241200),
    brand: SparkColors.orange500,
    brandSoft: SparkColors.orange50,
    accent: SparkColors.orange600,
    accentSoft: SparkColors.orange100,
    accentText: SparkColors.orange700,
    focus: SparkColors.orange700,
    success: SparkColors.successLight,
    warning: SparkColors.warningLight,
    danger: SparkColors.dangerLight,
    shadow: Color(0x14000000),
    qrSurface: Color(0xFFFFFFFF),
    qrInk: Color(0xFF000000),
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
    primary: SparkColors.inkDark,
    onPrimary: SparkColors.canvasDark,
    brand: SparkColors.inkDark,
    brandSoft: Color(0x14F4F4F1),
    accent: SparkColors.inkDark,
    accentSoft: Color(0x1FF4F4F1),
    accentText: SparkColors.inkDark,
    focus: SparkColors.inkDark,
    success: SparkColors.successDark,
    warning: SparkColors.warningDark,
    danger: SparkColors.dangerDark,
    shadow: Color(0x00000000),
    qrSurface: Color(0xFFFFFFFF),
    qrInk: Color(0xFF000000),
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
    Color? primary,
    Color? onPrimary,
    Color? brand,
    Color? brandSoft,
    Color? accent,
    Color? accentSoft,
    Color? accentText,
    Color? focus,
    Color? success,
    Color? warning,
    Color? danger,
    Color? shadow,
    Color? qrSurface,
    Color? qrInk,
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
      primary: primary ?? this.primary,
      onPrimary: onPrimary ?? this.onPrimary,
      brand: brand ?? this.brand,
      brandSoft: brandSoft ?? this.brandSoft,
      accent: accent ?? this.accent,
      accentSoft: accentSoft ?? this.accentSoft,
      accentText: accentText ?? this.accentText,
      focus: focus ?? this.focus,
      success: success ?? this.success,
      warning: warning ?? this.warning,
      danger: danger ?? this.danger,
      shadow: shadow ?? this.shadow,
      qrSurface: qrSurface ?? this.qrSurface,
      qrInk: qrInk ?? this.qrInk,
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
      primary: mix(primary, other.primary),
      onPrimary: mix(onPrimary, other.onPrimary),
      brand: mix(brand, other.brand),
      brandSoft: mix(brandSoft, other.brandSoft),
      accent: mix(accent, other.accent),
      accentSoft: mix(accentSoft, other.accentSoft),
      accentText: mix(accentText, other.accentText),
      focus: mix(focus, other.focus),
      success: mix(success, other.success),
      warning: mix(warning, other.warning),
      danger: mix(danger, other.danger),
      shadow: mix(shadow, other.shadow),
      qrSurface: mix(qrSurface, other.qrSurface),
      qrInk: mix(qrInk, other.qrInk),
      isDark: t < 0.5 ? isDark : other.isDark,
    );
  }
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
  static const maxContent = 1180.0;
  static const maxForm = 760.0;
  static const rail = 232.0;
  static const railCompact = 76.0;

  /// Responsive page gutter: 16 / 24 / 32.
  static double gutter(double width) {
    if (width < 600) return lg;
    if (width < 1000) return xxl;
    return xxxl;
  }

  /// Inner padding for a card. Tightens on phones so more than one column
  /// still fits a readable amount of content.
  static double cardPadding(double width) {
    if (width < 380) return md;
    if (width < 640) return lg;
    return xl;
  }
}

/// Component dimensions shared by cards, lists and the conversation surface.
abstract final class SparkSizes {
  static const controlHeight = 46.0;
  static const avatarSm = 32.0;
  static const avatarMd = 38.0;
  static const avatarLg = 42.0;
  static const iconTileSm = 34.0;
  static const iconTileMd = 36.0;
  static const iconTileLg = 40.0;
  static const composerButton = 34.0;
  static const iconXs = 11.0;
  static const iconSm = 14.0;
  static const iconMd = 18.0;
  static const iconLg = 21.0;
  static const dot = 10.0;
  static const dotLg = 11.0;
  static const progress = 14.0;
  static const progressSm = 11.0;
  static const badgeMin = 18.0;
  static const qrPreview = 196.0;
  static const pairCodeInput = 26.0;
  static const pinDisplay = 36.0;
  static const sasDisplay = 40.0;
  static const sidebarWidth = 304.0;
  static const threadMax = 860.0;
  static const bubbleMax = 460.0;
  static const offerMax = 560.0;
  static const sheetMax = 520.0;
  static const dialogMax = 440.0;
}

/// Width classes shared by the shell, pages and individual cards.
///
/// Cards read the width of *their own* box through a `LayoutBuilder`, so a
/// three-column desktop grid and a one-column phone stack can use the same
/// widget without guessing the window size.
abstract final class SparkBreakpoints {
  /// Below this, cards drop secondary rows and side actions collapse.
  static const compact = 420.0;

  /// Side rail appears at this window width.
  static const rail = 880.0;

  /// Rail gains its labels at this width.
  static const railExpanded = 1120.0;

  /// A frame whose shortest side is this small is a watch or a tiny panel.
  static const watchShortSide = 300.0;

  /// Narrow/tall or short/wide special frames up to this shortest side.
  static const specialFrameShortSide = 380.0;

  /// Aspect ratio (long side / short side) that marks a special frame.
  static const specialFrameAspect = 2.5;
}

/// Tokens for the compact watch/special-frame surface.
///
/// The watch layout uses the same palette and type scale as the rest of the
/// app, but with tighter spacing and larger relative controls so a 200 px
/// screen stays readable and every primary action remains tappable.
abstract final class SparkWatch {
  /// Bottom (or side) navigation strip extent in logical pixels.
  static const navExtent = 42.0;

  /// Minimum height of a primary watch action.
  static const controlHeight = 42.0;

  /// Square numeric keypad key height in the pairing sheet.
  static const keyHeight = 34.0;

  /// Icon tile size inside a compact watch list row.
  static const tileIcon = 28.0;

  /// Maximum width of a watch page so wide special frames stay readable.
  static const pageMaxWidth = 360.0;

  /// Maximum width of a watch sheet.
  static const sheetMaxWidth = 420.0;

  /// Share of the shortest side inset on each edge of a round display.
  ///
  /// Inscribing a square in a circle leaves `1 - 1/sqrt(2)` of the diameter
  /// split across both edges (~0.146 per edge). That square is the safe area
  /// inside a round bezel.
  static const roundInsetRatio = 0.146;

  /// Font size for a 6-digit pairing code on a watch.
  static const codeSize = 24.0;
}

abstract final class SparkRadii {
  static const xs = 6.0;
  static const sm = 10.0;
  static const md = 12.0;
  static const lg = 16.0;
  static const xl = 22.0;
  static const xxl = 28.0;
  static const pill = 999.0;
}

abstract final class SparkMotion {
  static const instant = Duration(milliseconds: 80);
  static const fast = Duration(milliseconds: 140);
  static const base = Duration(milliseconds: 200);
  static const slow = Duration(milliseconds: 280);

  /// A surface pushed on top of the tabs: one fade plus a 1.4 % rise. Tabs
  /// themselves are not animated (their branches swap in an [IndexedStack]),
  /// so this only covers pushes such as History, Trusted devices and Send.
  static const page = Duration(milliseconds: 240);
  static const hero = Duration(milliseconds: 560);
  static const celebrate = Duration(milliseconds: 800);
  static const logoStart = Duration(milliseconds: 1100);
  static const logoLoop = Duration(milliseconds: 2400);
  static const logoEnd = Duration(milliseconds: 800);

  static const standard = Cubic(0.2, 0, 0, 1);
  static const decelerate = Cubic(0, 0, 0, 1);
  static const accelerate = Cubic(0.3, 0, 1, 1);
  static const emphasized = Cubic(0.05, 0.7, 0.1, 1);
}

abstract final class SparkShadows {
  static const e1 = [
    BoxShadow(color: Color(0x0A171716), blurRadius: 2, offset: Offset(0, 1)),
    BoxShadow(color: Color(0x08171716), blurRadius: 8, offset: Offset(0, 2)),
  ];

  static const e2 = [
    BoxShadow(color: Color(0x0F171716), blurRadius: 6, offset: Offset(0, 2)),
    BoxShadow(color: Color(0x12171716), blurRadius: 24, offset: Offset(0, 10)),
  ];

  static const e3 = [
    BoxShadow(color: Color(0x14171716), blurRadius: 20, offset: Offset(0, 8)),
    BoxShadow(color: Color(0x1F171716), blurRadius: 56, offset: Offset(0, 24)),
  ];
}

/// Type scale. Weights are applied through variable-font axes so Inter
/// renders at 400/500/600 exactly as designed.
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
        size: 52,
        height: 60,
        weight: 600,
        tracking: -1.4,
      ).copyWith(color: primary),
      displayMedium: _style(
        size: 42,
        height: 50,
        weight: 600,
        tracking: -1.1,
      ).copyWith(color: primary),
      displaySmall: _style(
        size: 36,
        height: 44,
        weight: 600,
        tracking: -0.9,
      ).copyWith(color: primary),
      headlineLarge: _style(
        size: 34,
        height: 42,
        weight: 600,
        tracking: -0.8,
      ).copyWith(color: primary),
      headlineMedium: _style(
        size: 28,
        height: 36,
        weight: 600,
        tracking: -0.5,
      ).copyWith(color: primary),
      headlineSmall: _style(
        size: 22,
        height: 30,
        weight: 600,
        tracking: -0.3,
      ).copyWith(color: primary),
      titleLarge: _style(
        size: 19,
        height: 26,
        weight: 600,
        tracking: -0.2,
      ).copyWith(color: primary),
      titleMedium: _style(
        size: 16,
        height: 23,
        weight: 600,
        tracking: -0.1,
      ).copyWith(color: primary),
      titleSmall: _style(
        size: 14.5,
        height: 21,
        weight: 600,
      ).copyWith(color: primary),
      bodyLarge: body.copyWith(fontSize: 16, height: 25 / 16, color: primary),
      bodyMedium: body.copyWith(color: primary),
      bodySmall: _style(
        size: 13,
        height: 18,
        weight: 400,
        tracking: 0.05,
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
        tracking: 0.1,
      ).copyWith(color: secondary),
      labelSmall: _style(
        size: 11,
        height: 16,
        weight: 500,
        tracking: 0.2,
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
