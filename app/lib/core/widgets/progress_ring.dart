import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/tokens.dart';

/// Gradient progress ring with a rounded cap and implicit value animation.
class SparkProgressRing extends StatelessWidget {
  const SparkProgressRing({
    super.key,
    required this.value,
    this.size = 64,
    this.strokeWidth = 7,
    this.child,
    this.trackColor,
    this.gradient,
    this.paused = false,
  });

  final double value;
  final double size;
  final double strokeWidth;
  final Widget? child;
  final Color? trackColor;
  final Gradient? gradient;
  final bool paused;

  @override
  Widget build(BuildContext context) {
    final palette = SparkPalette.of(context);
    final reduceMotion =
        MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: value.clamp(0, 1)),
      duration: reduceMotion
          ? Duration.zero
          : const Duration(milliseconds: 600),
      curve: SparkMotion.standard,
      builder: (context, animated, _) {
        return SizedBox.square(
          dimension: size,
          child: CustomPaint(
            painter: _RingPainter(
              value: animated,
              strokeWidth: strokeWidth,
              trackColor: trackColor ?? palette.border,
              gradient:
                  gradient ??
                  (paused
                      ? LinearGradient(
                          colors: [palette.warning, palette.warning],
                        )
                      : const SweepGradient(
                          startAngle: -math.pi / 2,
                          endAngle: math.pi * 1.5,
                          colors: [
                            SparkColors.orange800,
                            SparkColors.orange500,
                            SparkColors.orange300,
                          ],
                        )),
            ),
            child: Center(child: child),
          ),
        );
      },
    );
  }
}

class _RingPainter extends CustomPainter {
  const _RingPainter({
    required this.value,
    required this.strokeWidth,
    required this.trackColor,
    required this.gradient,
  });

  final double value;
  final double strokeWidth;
  final Color trackColor;
  final Gradient gradient;

  @override
  void paint(Canvas canvas, Size size) {
    final centre = size.center(Offset.zero);
    final radius = (size.shortestSide - strokeWidth) / 2;
    final rect = Rect.fromCircle(center: centre, radius: radius);

    final track = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..color = trackColor;
    canvas.drawCircle(centre, radius, track);

    if (value <= 0) return;

    final arc = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round
      ..shader = gradient.createShader(rect);
    canvas.drawArc(rect, -math.pi / 2, math.pi * 2 * value, false, arc);
  }

  @override
  bool shouldRepaint(covariant _RingPainter oldDelegate) {
    return oldDelegate.value != value ||
        oldDelegate.strokeWidth != strokeWidth ||
        oldDelegate.trackColor != trackColor ||
        oldDelegate.gradient != gradient;
  }
}
