import 'package:flutter/material.dart';

import 'tokens.dart';

/// Builds the two SparkDrop themes from the semantic palette.
abstract final class SparkTheme {
  static ThemeData light() => _build(Brightness.light, SparkPalette.light);

  static ThemeData dark() => _build(Brightness.dark, SparkPalette.dark);

  static ThemeData _build(Brightness brightness, SparkPalette palette) {
    final isDark = brightness == Brightness.dark;
    final scheme = ColorScheme(
      brightness: brightness,
      primary: palette.primary,
      onPrimary: palette.onPrimary,
      primaryContainer: palette.brandSoft,
      onPrimaryContainer: palette.textPrimary,
      secondary: palette.accent,
      onSecondary: palette.onPrimary,
      secondaryContainer: palette.accentSoft,
      onSecondaryContainer: palette.textPrimary,
      tertiary: palette.accentText,
      onTertiary: isDark ? palette.onPrimary : Colors.white,
      error: palette.danger,
      onError: isDark ? SparkColors.canvasDark : Colors.white,
      surface: palette.surface,
      onSurface: palette.textPrimary,
      surfaceContainerLowest: palette.canvas,
      surfaceContainerLow: palette.surface,
      surfaceContainer: palette.surfaceRaised,
      surfaceContainerHigh: palette.surfaceRaised,
      surfaceContainerHighest: palette.surfaceSunken,
      onSurfaceVariant: palette.textSecondary,
      outline: palette.border,
      outlineVariant: palette.borderStrong,
      shadow: palette.shadow,
      scrim: Colors.black,
      inverseSurface: isDark ? SparkColors.inkDark : SparkColors.inkLight,
      onInverseSurface: isDark ? SparkColors.inkLight : Colors.white,
      inversePrimary: isDark ? SparkColors.inkLight : SparkColors.inkDark,
    );

    final textTheme = SparkType.textTheme(
      palette.textPrimary,
      palette.textSecondary,
      palette.textTertiary,
    );

    final base = ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      scaffoldBackgroundColor: palette.canvas,
      canvasColor: palette.canvas,
      fontFamily: 'Inter',
      textTheme: textTheme,
      extensions: [palette],
      visualDensity: VisualDensity.standard,
      splashFactory: InkRipple.splashFactory,
      hoverColor: palette.primary.withValues(alpha: 0.04),
      focusColor: palette.focus.withValues(alpha: 0.12),
      highlightColor: palette.primary.withValues(alpha: 0.04),
      splashColor: palette.primary.withValues(alpha: 0.06),
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.windows: _SparkPageTransitionsBuilder(),
          TargetPlatform.macOS: _SparkPageTransitionsBuilder(),
          TargetPlatform.linux: _SparkPageTransitionsBuilder(),
          TargetPlatform.android: _SparkPageTransitionsBuilder(),
          TargetPlatform.iOS: _SparkPageTransitionsBuilder(),
        },
      ),
    );

    final buttonShape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(SparkRadii.md),
    );

    return base.copyWith(
      dividerColor: palette.border,
      dividerTheme: DividerThemeData(
        color: palette.border,
        thickness: 1,
        space: 1,
      ),
      iconTheme: IconThemeData(color: palette.textSecondary, size: 20),
      appBarTheme: AppBarTheme(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        toolbarHeight: 56,
        titleTextStyle: textTheme.titleMedium,
        iconTheme: IconThemeData(color: palette.textSecondary, size: 20),
      ),
      cardTheme: CardThemeData(
        color: palette.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(SparkRadii.lg),
          side: BorderSide(color: palette.border),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: ButtonStyle(
          minimumSize: const WidgetStatePropertyAll(Size(0, 44)),
          padding: const WidgetStatePropertyAll(
            EdgeInsets.symmetric(horizontal: 18, vertical: 11),
          ),
          backgroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.disabled)) {
              return palette.surfaceSunken;
            }
            return palette.primary;
          }),
          foregroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.disabled)) {
              return palette.textTertiary;
            }
            return palette.onPrimary;
          }),
          overlayColor: WidgetStatePropertyAll(
            palette.onPrimary.withValues(alpha: 0.08),
          ),
          textStyle: WidgetStatePropertyAll(textTheme.labelLarge),
          shape: WidgetStatePropertyAll(buttonShape),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: ButtonStyle(
          minimumSize: const WidgetStatePropertyAll(Size(0, 44)),
          padding: const WidgetStatePropertyAll(
            EdgeInsets.symmetric(horizontal: 18, vertical: 11),
          ),
          foregroundColor: WidgetStatePropertyAll(palette.textPrimary),
          side: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.disabled)) {
              return BorderSide(color: palette.border);
            }
            return BorderSide(color: palette.borderStrong);
          }),
          textStyle: WidgetStatePropertyAll(textTheme.labelLarge),
          shape: WidgetStatePropertyAll(buttonShape),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: ButtonStyle(
          minimumSize: const WidgetStatePropertyAll(Size(0, 36)),
          padding: const WidgetStatePropertyAll(
            EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          ),
          foregroundColor: WidgetStatePropertyAll(palette.accentText),
          textStyle: WidgetStatePropertyAll(textTheme.labelLarge),
          shape: WidgetStatePropertyAll(
            RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(SparkRadii.sm),
            ),
          ),
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: ButtonStyle(
          foregroundColor: WidgetStatePropertyAll(palette.textSecondary),
          shape: WidgetStatePropertyAll(
            RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(SparkRadii.sm),
            ),
          ),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: palette.surfaceSunken,
        hintStyle: textTheme.bodyMedium?.copyWith(color: palette.textTertiary),
        labelStyle: textTheme.bodyMedium?.copyWith(
          color: palette.textSecondary,
        ),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 13,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(SparkRadii.sm),
          borderSide: BorderSide(color: palette.border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(SparkRadii.sm),
          borderSide: BorderSide(color: palette.border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(SparkRadii.sm),
          borderSide: BorderSide(color: palette.focus, width: 1.5),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(SparkRadii.sm),
          borderSide: BorderSide(color: palette.danger),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: palette.surfaceRaised,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(SparkRadii.xl),
          side: BorderSide(color: palette.border),
        ),
        titleTextStyle: textTheme.titleLarge,
        contentTextStyle: textTheme.bodyMedium,
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: palette.surfaceRaised,
        surfaceTintColor: Colors.transparent,
        modalBackgroundColor: palette.surfaceRaised,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(SparkRadii.xl),
          ),
        ),
        showDragHandle: true,
        dragHandleColor: palette.borderStrong,
      ),
      navigationBarTheme: NavigationBarThemeData(
        height: 64,
        backgroundColor: palette.surface,
        surfaceTintColor: Colors.transparent,
        indicatorColor: palette.brandSoft,
        elevation: 0,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        // Material's default overlay is a neutral grey, which reads as a
        // flicker on a flat surface. Use the brand tint instead.
        overlayColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.pressed)) {
            return palette.primary.withValues(alpha: 0.10);
          }
          if (states.contains(WidgetState.hovered)) {
            return palette.primary.withValues(alpha: 0.05);
          }
          if (states.contains(WidgetState.focused)) {
            return palette.focus.withValues(alpha: 0.08);
          }
          return null;
        }),
        iconTheme: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return IconThemeData(
            size: 22,
            color: selected
                ? (palette.isDark ? palette.primary : palette.accentText)
                : palette.textTertiary,
          );
        }),
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return textTheme.labelSmall?.copyWith(
            color: selected ? palette.textPrimary : palette.textTertiary,
            fontVariations: [FontVariation('wght', selected ? 600 : 500)],
          );
        }),
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: Colors.transparent,
        indicatorColor: palette.brandSoft,
        selectedIconTheme: IconThemeData(
          color: palette.isDark ? palette.primary : palette.accentText,
          size: 21,
        ),
        unselectedIconTheme: IconThemeData(
          color: palette.textTertiary,
          size: 21,
        ),
        selectedLabelTextStyle: textTheme.labelLarge?.copyWith(
          color: palette.textPrimary,
        ),
        unselectedLabelTextStyle: textTheme.labelLarge?.copyWith(
          color: palette.textTertiary,
        ),
        useIndicator: true,
        indicatorShape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(SparkRadii.md),
        ),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return palette.isDark ? palette.onPrimary : Colors.white;
          }
          return palette.textTertiary;
        }),
        trackColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return palette.primary;
          return palette.surfaceSunken;
        }),
        trackOutlineColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return palette.primary;
          return palette.borderStrong;
        }),
      ),
      sliderTheme: SliderThemeData(
        activeTrackColor: palette.primary,
        inactiveTrackColor: palette.border,
        thumbColor: palette.primary,
        overlayColor: palette.primary.withValues(alpha: 0.12),
        trackHeight: 4,
      ),
      chipTheme: ChipThemeData(
        backgroundColor: palette.surfaceSunken,
        selectedColor: palette.brandSoft,
        side: BorderSide(
          color: palette.isDark ? palette.border : palette.borderStrong,
        ),
        labelStyle: textTheme.labelMedium?.copyWith(
          color: palette.textSecondary,
        ),
        secondaryLabelStyle: textTheme.labelMedium?.copyWith(
          color: palette.isDark ? palette.textPrimary : palette.accentText,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(SparkRadii.pill),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      ),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(
          color: isDark ? palette.surfaceRaised : SparkColors.inkLight,
          borderRadius: BorderRadius.circular(SparkRadii.sm),
          border: Border.all(color: palette.border),
        ),
        textStyle: textTheme.bodySmall?.copyWith(
          color: isDark ? palette.textPrimary : Colors.white,
        ),
        waitDuration: const Duration(milliseconds: 400),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: isDark ? palette.surfaceRaised : SparkColors.inkLight,
        contentTextStyle: textTheme.bodyMedium?.copyWith(
          color: isDark ? palette.textPrimary : Colors.white,
        ),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(SparkRadii.md),
        ),
        elevation: 0,
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: palette.primary,
        linearTrackColor: palette.border,
        circularTrackColor: palette.border,
      ),
      scrollbarTheme: ScrollbarThemeData(
        thumbColor: WidgetStatePropertyAll(
          palette.borderStrong.withValues(alpha: 0.9),
        ),
        radius: const Radius.circular(SparkRadii.pill),
        thickness: const WidgetStatePropertyAll(6),
      ),
      listTileTheme: ListTileThemeData(
        iconColor: palette.textSecondary,
        textColor: palette.textPrimary,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(SparkRadii.md),
        ),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: palette.surfaceRaised,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(SparkRadii.md),
          side: BorderSide(color: palette.border),
        ),
      ),
      textSelectionTheme: TextSelectionThemeData(
        cursorColor: palette.primary,
        selectionColor: palette.primary.withValues(alpha: 0.18),
        selectionHandleColor: palette.primary,
      ),
    );
  }
}

class _SparkPageTransitionsBuilder extends PageTransitionsBuilder {
  const _SparkPageTransitionsBuilder();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final entering = CurvedAnimation(
      parent: animation,
      curve: SparkMotion.emphasized,
      reverseCurve: SparkMotion.accelerate,
    );
    // Dim the page underneath while the next one covers it so the switch has
    // a defined in/out instead of a hard cut at the end of the push.
    final leaving = CurvedAnimation(
      parent: secondaryAnimation,
      curve: SparkMotion.standard,
      reverseCurve: SparkMotion.standard,
    );
    return FadeTransition(
      opacity: entering,
      child: SlideTransition(
        position: Tween<Offset>(
          begin: const Offset(0, 0.014),
          end: Offset.zero,
        ).animate(entering),
        child: FadeTransition(
          opacity: Tween<double>(begin: 1, end: 0.92).animate(leaving),
          child: child,
        ),
      ),
    );
  }
}
