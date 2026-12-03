import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/tokens.dart';

/// Flat progress ring with a rounded cap and implicit value animation.
class SparkProgressRing extends StatelessWidget {
  const SparkProgressRing({
    super.key,
    required this.value,
    this.size = 56,
    this.strokeWidth = 6,
    this.child,
    this.trackColor,
    this.color,
    this.paused = false,
  });

  final double value;
  final double size;
  final double strokeWidth;
  final Widget? child;
  final Color? trackColor;
  final Color? color;
  final bool paused;

  @override
  Widget build(BuildContext context) {
    final palette = SparkPalette.of(context);
    final reduceMotion =
        MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    final tone = color ?? (paused ? palette.warning : palette.primary);

    return RepaintBoundary(
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: value.clamp(0, 1)),
        duration: reduceMotion
            ? Duration.zero
            : const Duration(milliseconds: 480),
        curve: SparkMotion.standard,
        builder: (context, animated, _) {
          return SizedBox.square(
            dimension: size,
            child: CustomPaint(
              painter: _RingPainter(
                value: animated,
                strokeWidth: strokeWidth,
                trackColor: trackColor ?? palette.border,
                color: tone,
              ),
              child: Center(child: child),
            ),
          );
        },
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  const _RingPainter({
    required this.value,
    required this.strokeWidth,
    required this.trackColor,
    required this.color,
  });

  final double value;
  final double strokeWidth;
  final Color trackColor;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final centre = size.center(Offset.zero);
    final radius = (size.shortestSide - strokeWidth) / 2;
    final rect = Rect.fromCircle(center: centre, radius: radius);

    canvas.drawCircle(
      centre,
      radius,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth
        ..color = trackColor,
    );

    if (value <= 0) return;

    canvas.drawArc(
      rect,
      -math.pi / 2,
      math.pi * 2 * value,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth
        ..strokeCap = StrokeCap.round
        ..color = color,
    );
  }

  @override
  bool shouldRepaint(covariant _RingPainter oldDelegate) {
    return oldDelegate.value != value ||
        oldDelegate.strokeWidth != strokeWidth ||
        oldDelegate.trackColor != trackColor ||
        oldDelegate.color != color;
  }
}
