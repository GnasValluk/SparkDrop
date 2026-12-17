import 'dart:ui' show Size;

import '../theme/tokens.dart';

/// Classifies screens that need the dedicated watch / special-frame surface.
///
/// Smartwatches are square or round, usually 160–300 logical pixels wide, and
/// some embedded or foldable cover panels are unusually tall or short. Phones
/// (360×800, 20:9) and tablets keep the regular shell; the special threshold
/// only kicks in for narrow frames with an extreme aspect ratio.
abstract final class SparkViewport {
  /// True when [size] should use the watch shell rather than the tab shell.
  static bool isWatchFrame(Size size) {
    if (size.isEmpty) return false;
    final short = size.shortestSide;
    final long = size.longestSide;
    if (short <= SparkBreakpoints.watchShortSide) return true;
    if (short <= SparkBreakpoints.specialFrameShortSide &&
        long / short >= SparkBreakpoints.specialFrameAspect) {
      return true;
    }
    return false;
  }

  /// True when the frame is wider than it is tall by enough to warrant a side
  /// navigation strip inside the watch shell.
  static bool isWideFrame(Size size) {
    if (size.isEmpty) return false;
    return size.width > size.height * 1.25;
  }

  /// True when a round display should receive circular safe insets.
  ///
  /// Only square-ish frames can be round watches; a tall special frame stays
  /// rectangular even if the Android shell reports a round configuration.
  static bool isRoundDisplay(Size size, bool reportedRound) {
    if (!reportedRound || size.isEmpty) return false;
    return size.width > size.height * 0.9 && size.height > size.width * 0.9;
  }

  /// Safe inset per edge for a round display of [size].
  static double roundInset(Size size) =>
      size.shortestSide * SparkWatch.roundInsetRatio;
}
