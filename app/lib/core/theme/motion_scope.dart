import 'package:flutter/widgets.dart';

/// How much decorative motion the shell is allowed to draw.
///
/// - [full]: the designed experience, including list stagger and page fades.
/// - [reduced]: short fades only; loops, staggers and hero moves are skipped.
/// - [off]: no decorative animation at all; for very weak machines and users
///   who ask the system to disable animations.
enum MotionPreference { full, reduced, off }

/// Exposes the motion choice to any widget without threading a provider.
class SparkMotionScope extends InheritedWidget {
  const SparkMotionScope({
    super.key,
    required this.motion,
    required super.child,
  });

  final MotionPreference motion;

  static MotionPreference of(BuildContext context) {
    return context
            .dependOnInheritedWidgetOfExactType<SparkMotionScope>()
            ?.motion ??
        MotionPreference.full;
  }

  /// True when decorative animation must not run at all.
  static bool animationsOff(BuildContext context) =>
      of(context) == MotionPreference.off;

  /// Scales a designed duration for the current preference.
  static Duration duration(BuildContext context, Duration full) {
    return switch (of(context)) {
      MotionPreference.full => full,
      MotionPreference.reduced => Duration(
        milliseconds: (full.inMilliseconds * 0.5).round(),
      ),
      MotionPreference.off => Duration.zero,
    };
  }

  @override
  bool updateShouldNotify(SparkMotionScope oldWidget) =>
      motion != oldWidget.motion;
}
