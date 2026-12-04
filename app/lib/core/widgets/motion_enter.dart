import 'package:flutter/widgets.dart';
import 'package:flutter_animate/flutter_animate.dart';

import '../theme/motion_scope.dart';
import '../theme/tokens.dart';

/// Small entrance animation that honours the motion preference.
///
/// - full: 240 ms fade + 3–4% slide with an optional stagger.
/// - reduced: 120 ms fade, no slide, no stagger.
/// - off: returns the child untouched, so no ticker is created at all.
Widget enterAnimated(
  BuildContext context,
  Widget child, {
  int index = 0,
  double slide = 0.03,
}) {
  final motion = SparkMotionScope.of(context);
  if (motion == MotionPreference.off ||
      (MediaQuery.maybeOf(context)?.disableAnimations ?? false)) {
    return child;
  }
  final reduced = motion == MotionPreference.reduced;
  final delay = reduced ? 0 : index * 30;
  final duration = (reduced ? 120 : 240).ms;
  return child
      .animate()
      .fadeIn(duration: duration, delay: delay.ms, curve: SparkMotion.standard)
      .slideY(
        begin: reduced ? 0 : slide,
        duration: duration,
        delay: delay.ms,
        curve: SparkMotion.emphasized,
      );
}
