import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/tokens.dart';

/// Compact speed history graph. Values are normalized to the window maximum.
class SpeedSparkline extends StatelessWidget {
  const SpeedSparkline({
    super.key,
    required this.samples,
    this.height = 44,
    this.color,
  });

  final List<double> samples;
  final double height;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final palette = SparkPalette.of(context);
    return RepaintBoundary(
      child: SizedBox(
        height: height,
        width: double.infinity,
        child: CustomPaint(
          painter: _SparklinePainter(
            samples: samples,
            color: color ?? palette.accent,
            gridColor: palette.border.withValues(alpha: 0.6),
          ),
        ),
      ),
    );
  }
}

class _SparklinePainter extends CustomPainter {
  const _SparklinePainter({
    required this.samples,
    required this.color,
    required this.gridColor,
  });

  final List<double> samples;
  final Color color;
  final Color gridColor;

  @override
  void paint(Canvas canvas, Size size) {
    if (samples.length < 2) return;
    final maxValue = samples.reduce(math.max).clamp(1, double.infinity);

    final path = Path();
    for (var i = 0; i < samples.length; i++) {
      final x = size.width * (i / (samples.length - 1));
      final normalized = (samples[i] / maxValue).clamp(0.0, 1.0);
      final y = size.height - 2 - normalized * (size.height - 6);
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }

    final fill = Path.from(path)
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();

    canvas.drawPath(
      fill,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [color.withValues(alpha: 0.24), color.withValues(alpha: 0)],
        ).createShader(Offset.zero & size),
    );

    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..color = color,
    );

    final last = samples.last;
    final x = size.width;
    final y = size.height - 2 - (last / maxValue) * (size.height - 6);
    canvas.drawCircle(
      Offset(x, y),
      4,
      Paint()..color = color.withValues(alpha: 0.2),
    );
    canvas.drawCircle(Offset(x, y), 2, Paint()..color = color);
  }

  @override
  bool shouldRepaint(covariant _SparklinePainter oldDelegate) {
    return oldDelegate.samples != samples ||
        oldDelegate.color != color ||
        oldDelegate.gridColor != gridColor;
  }
}
