import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/tokens.dart';

/// Animated radar used on the home screen. The sweep and blips are painted on
/// a single canvas and isolated in a repaint boundary.
class RadarView extends StatefulWidget {
  const RadarView({
    super.key,
    this.size = 260,
    this.deviceCount = 4,
    this.scanning = true,
  });

  final double size;
  final int deviceCount;
  final bool scanning;

  @override
  State<RadarView> createState() => _RadarViewState();
}

class _RadarViewState extends State<RadarView>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 6),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduceMotion =
        MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    if (widget.scanning && !reduceMotion) {
      if (!_controller.isAnimating) _controller.repeat();
    } else {
      _controller.stop();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = SparkPalette.of(context);
    final reduceMotion =
        MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) {
          return CustomPaint(
            size: Size.square(widget.size),
            painter: _RadarPainter(
              progress: reduceMotion ? 0.18 : _controller.value,
              palette: palette,
              blips: widget.deviceCount,
              animate: !reduceMotion && widget.scanning,
            ),
          );
        },
      ),
    );
  }
}

class _RadarPainter extends CustomPainter {
  const _RadarPainter({
    required this.progress,
    required this.palette,
    required this.blips,
    required this.animate,
  });

  final double progress;
  final SparkPalette palette;
  final int blips;
  final bool animate;

  static const _blipLayout = [
    (0.62, 0.54),
    (2.15, 0.73),
    (3.55, 0.44),
    (4.85, 0.66),
    (5.65, 0.36),
    (1.35, 0.38),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final centre = size.center(Offset.zero);
    final maxRadius = size.shortestSide / 2 - 6;

    final wash = Paint()
      ..shader = RadialGradient(
        colors: [
          palette.accent.withValues(alpha: palette.isDark ? 0.10 : 0.06),
          palette.accent.withValues(alpha: 0),
        ],
      ).createShader(Rect.fromCircle(center: centre, radius: maxRadius));
    canvas.drawCircle(centre, maxRadius, wash);

    final ringPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = palette.border.withValues(alpha: palette.isDark ? 0.9 : 1);

    for (final fraction in [0.26, 0.45, 0.64, 0.83]) {
      canvas.drawCircle(centre, maxRadius * fraction, ringPaint);
    }

    _drawDashedRing(
      canvas,
      centre,
      maxRadius,
      palette.accent.withValues(alpha: 0.28),
    );

    // Crosshair ticks.
    final tick = Paint()
      ..strokeWidth = 1
      ..color = palette.borderStrong.withValues(alpha: 0.5);
    for (var i = 0; i < 4; i++) {
      final angle = i * math.pi / 2;
      final inner = centre + Offset(math.cos(angle), math.sin(angle)) * 10;
      final outer = centre + Offset(math.cos(angle), math.sin(angle)) * 18;
      canvas.drawLine(inner, outer, tick);
    }

    if (animate) {
      final sweepAngle = progress * math.pi * 2;
      final sweepRect = Rect.fromCircle(center: centre, radius: maxRadius);
      final sweep = Paint()
        ..shader = SweepGradient(
          startAngle: sweepAngle,
          endAngle: sweepAngle + math.pi * 2,
          colors: [
            palette.accent.withValues(alpha: 0),
            palette.accent.withValues(alpha: 0.02),
            palette.accent.withValues(alpha: 0.22),
            palette.accent.withValues(alpha: 0),
          ],
          stops: const [0, 0.55, 0.86, 1],
        ).createShader(sweepRect);
      canvas.drawCircle(centre, maxRadius, sweep);
    }

    final count = math.min(blips, _blipLayout.length);
    for (var i = 0; i < count; i++) {
      final (angle, radiusFraction) = _blipLayout[i];
      final position =
          centre +
          Offset(math.cos(angle), math.sin(angle)) *
              (maxRadius * radiusFraction);

      var intensity = 1.0;
      if (animate) {
        final normalized = (angle / (math.pi * 2)) % 1;
        final phase = (progress - normalized) % 1;
        intensity = math
            .pow(1 - phase, 4)
            .toDouble()
            .clamp(0.25, 1.0)
            .toDouble();
      }

      final glow = Paint()
        ..color = palette.accent.withValues(alpha: 0.18 * intensity)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 10);
      canvas.drawCircle(position, 12, glow);

      canvas.drawCircle(
        position,
        4.2,
        Paint()
          ..color = palette.accent.withValues(alpha: 0.55 + 0.45 * intensity),
      );
      canvas.drawCircle(
        position,
        1.6,
        Paint()..color = Colors.white.withValues(alpha: 0.9),
      );
    }
  }

  void _drawDashedRing(
    Canvas canvas,
    Offset centre,
    double radius,
    Color color,
  ) {
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..strokeCap = StrokeCap.round
      ..color = color;
    final path = Path()
      ..addOval(Rect.fromCircle(center: centre, radius: radius));
    for (final metric in path.computeMetrics()) {
      var distance = 0.0;
      while (distance < metric.length) {
        final end = (distance + 2.5).clamp(0.0, metric.length);
        canvas.drawPath(metric.extractPath(distance, end), paint);
        distance += 8;
      }
    }
  }

  @override
  bool shouldRepaint(covariant _RadarPainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.palette != palette ||
        oldDelegate.blips != blips ||
        oldDelegate.animate != animate;
  }
}
