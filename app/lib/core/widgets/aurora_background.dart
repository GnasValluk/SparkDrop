import 'package:flutter/material.dart';

import '../theme/tokens.dart';

/// Soft aurora wash used behind the app shell. Painted once and isolated in a
/// repaint boundary; it never animates, so it costs effectively nothing.
class AuroraBackground extends StatelessWidget {
  const AuroraBackground({super.key, this.child});

  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final palette = SparkPalette.of(context);
    return Stack(
      fit: StackFit.expand,
      children: [
        CustomPaint(
          painter: _AuroraPainter(palette: palette),
          isComplex: true,
          willChange: false,
        ),
        if (child != null) ?child,
      ],
    );
  }
}

class _AuroraPainter extends CustomPainter {
  const _AuroraPainter({required this.palette});

  final SparkPalette palette;

  @override
  void paint(Canvas canvas, Size size) {
    final topRight = Offset(size.width * 0.86, -size.height * 0.05);
    final bottomLeft = Offset(size.width * 0.05, size.height * 1.02);

    final glow = Paint()
      ..shader =
          RadialGradient(
            colors: [
              SparkColors.orange400.withValues(
                alpha: palette.isDark ? 0.12 : 0.08,
              ),
              SparkColors.orange400.withValues(alpha: 0),
            ],
          ).createShader(
            Rect.fromCircle(center: topRight, radius: size.width * 0.55),
          );
    canvas.drawCircle(topRight, size.width * 0.55, glow);

    final warm = Paint()
      ..shader =
          RadialGradient(
            colors: [
              SparkColors.orange700.withValues(
                alpha: palette.isDark ? 0.18 : 0.07,
              ),
              SparkColors.orange700.withValues(alpha: 0),
            ],
          ).createShader(
            Rect.fromCircle(center: bottomLeft, radius: size.width * 0.5),
          );
    canvas.drawCircle(bottomLeft, size.width * 0.5, warm);
  }

  @override
  bool shouldRepaint(covariant _AuroraPainter oldDelegate) {
    return oldDelegate.palette != palette;
  }
}
