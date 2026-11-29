import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/tokens.dart';

/// The Meshgate mark: a rounded hexagon with a four-node mesh and a bright
/// centre. Painted, not rasterized, so it stays crisp at any size and can
/// animate its own reveal.
class MeshLogo extends StatelessWidget {
  const MeshLogo({
    super.key,
    this.size = 48,
    this.animated = false,
    this.showGlow = false,
    this.reveal,
  });

  final double size;
  final bool animated;
  final bool showGlow;

  /// Optional externally driven progress in `0..1` (splash, onboarding).
  final double? reveal;

  @override
  Widget build(BuildContext context) {
    final palette = MeshPalette.of(context);
    final painter = CustomPaint(
      size: Size.square(size),
      painter: _MeshLogoPainter(
        reveal: reveal ?? 1,
        dark: palette.isDark,
        showGlow: showGlow,
      ),
    );

    final reduceMotion =
        MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    if (!animated || reduceMotion || reveal != null) {
      return Semantics(
        label: 'Meshgate',
        image: true,
        child: SizedBox.square(dimension: size, child: painter),
      );
    }

    return Semantics(
      label: 'Meshgate',
      image: true,
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: MeshMotion.hero,
        curve: MeshMotion.emphasized,
        builder: (context, value, child) {
          return Transform.scale(
            scale: 0.94 + 0.06 * value,
            child: Opacity(opacity: value.clamp(0, 1), child: child),
          );
        },
        child: SizedBox.square(dimension: size, child: painter),
      ),
    );
  }
}

/// Mark plus wordmark lockup.
class MeshWordmark extends StatelessWidget {
  const MeshWordmark({
    super.key,
    this.markSize = 36,
    this.fontSize = 26,
    this.showTagline = false,
  });

  final double markSize;
  final double fontSize;
  final bool showTagline;

  @override
  Widget build(BuildContext context) {
    final palette = MeshPalette.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        MeshLogo(size: markSize),
        SizedBox(width: markSize * 0.32),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Meshgate',
              style: TextStyle(
                fontFamily: 'Inter',
                fontSize: fontSize,
                height: 1,
                letterSpacing: -fontSize * 0.045,
                color: palette.textPrimary,
                fontVariations: const [FontVariation('wght', 650)],
              ),
            ),
            if (showTagline) ...[
              const SizedBox(height: 4),
              Text(
                'FAST · PRIVATE · LOCAL',
                style: TextStyle(
                  fontFamily: 'Inter',
                  fontSize: fontSize * 0.24,
                  letterSpacing: 1.2,
                  color: palette.textTertiary,
                  fontVariations: const [FontVariation('wght', 550)],
                ),
              ),
            ],
          ],
        ),
      ],
    );
  }
}

class _MeshLogoPainter extends CustomPainter {
  const _MeshLogoPainter({
    required this.reveal,
    required this.dark,
    required this.showGlow,
  });

  final double reveal;
  final bool dark;
  final bool showGlow;

  static final Path _hex = _hexPath(256, 256, 196, 48);

  @override
  void paint(Canvas canvas, Size size) {
    final scale = size.width / 512;
    canvas.save();
    canvas.scale(scale);

    final hexAlpha = (reveal * 2.2).clamp(0.0, 1.0);
    final meshAlpha = ((reveal - 0.18) / 0.55).clamp(0.0, 1.0);
    final nodeScale = ((reveal - 0.4) / 0.6).clamp(0.0, 1.0);

    if (showGlow) {
      final glowPaint = Paint()
        ..shader = RadialGradient(
          colors: [
            MeshColors.teal400.withValues(alpha: 0.34),
            MeshColors.teal400.withValues(alpha: 0),
          ],
        ).createShader(const Rect.fromLTWH(0, 0, 512, 512))
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 18);
      canvas.drawCircle(const Offset(256, 256), 230, glowPaint);
    }

    // Hexagon body with a soft top-light sheen.
    canvas.saveLayer(
      const Rect.fromLTWH(0, 0, 512, 512),
      Paint()..color = Colors.white.withValues(alpha: hexAlpha),
    );
    final body = Paint()
      ..shader = (dark ? MeshGradients.markDark : MeshGradients.mark)
          .createShader(const Rect.fromLTWH(0, 0, 512, 512));
    canvas.drawPath(_hex, body);

    canvas.save();
    canvas.clipPath(_hex);
    final sheen = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Color(0x29FFFFFF), Color(0x00FFFFFF)],
      ).createShader(const Rect.fromLTWH(0, 60, 512, 260));
    canvas.drawRect(const Rect.fromLTWH(0, 0, 512, 330), sheen);
    canvas.restore();
    canvas.restore();

    // Mesh: diamond ring + spokes.
    final meshPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 15
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..shader = MeshGradients.mesh.createShader(
        const Rect.fromLTWH(148, 148, 216, 216),
      );

    canvas.saveLayer(
      const Rect.fromLTWH(0, 0, 512, 512),
      Paint()..color = Colors.white.withValues(alpha: meshAlpha),
    );

    final ring = Path()
      ..moveTo(256, 148)
      ..lineTo(364, 256)
      ..lineTo(256, 364)
      ..lineTo(148, 256)
      ..close();
    canvas.drawPath(ring, meshPaint);

    final spokes = Path()
      ..moveTo(256, 256)
      ..lineTo(256, 148)
      ..moveTo(256, 256)
      ..lineTo(364, 256)
      ..moveTo(256, 256)
      ..lineTo(256, 364)
      ..moveTo(256, 256)
      ..lineTo(148, 256);
    canvas.drawPath(spokes, meshPaint);

    final nodePaint = Paint()..color = MeshColors.teal400;
    for (final node in const [
      Offset(256, 148),
      Offset(364, 256),
      Offset(256, 364),
      Offset(148, 256),
    ]) {
      canvas.drawCircle(node, 19 * nodeScale, nodePaint);
    }

    final centreHalo = Paint()
      ..color = MeshColors.teal400.withValues(alpha: 0.22 * nodeScale)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 12);
    canvas.drawCircle(const Offset(256, 256), 38 * nodeScale, centreHalo);

    canvas.drawCircle(
      const Offset(256, 256),
      25 * nodeScale,
      Paint()..color = const Color(0xFFEAFFFB),
    );
    canvas.drawCircle(
      const Offset(256, 256),
      25 * nodeScale,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 13 * nodeScale
        ..color = MeshColors.teal400,
    );

    canvas.restore();

    // Hairline edge keeps the mark crisp on dark surfaces.
    canvas.drawPath(
      _hex,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..color = MeshColors.teal400.withValues(
          alpha: (dark ? 0.45 : 0.28) * hexAlpha,
        ),
    );

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _MeshLogoPainter oldDelegate) {
    return oldDelegate.reveal != reveal ||
        oldDelegate.dark != dark ||
        oldDelegate.showGlow != showGlow;
  }
}

Path _hexPath(double cx, double cy, double radius, double corner) {
  final tangent = corner / math.sqrt(3);
  final points = List.generate(6, (i) {
    final angle = math.pi / 180 * (60 * i);
    return Offset(cx + radius * math.cos(angle), cy + radius * math.sin(angle));
  });
  final path = Path();
  for (var i = 0; i < 6; i++) {
    final previous = points[(i + 5) % 6];
    final vertex = points[i];
    final next = points[(i + 1) % 6];
    final incoming = (vertex - previous) / radius;
    final outgoing = (next - vertex) / radius;
    final start = vertex - incoming * tangent;
    final end = vertex + outgoing * tangent;
    if (i == 0) {
      path.moveTo(start.dx, start.dy);
    } else {
      path.lineTo(start.dx, start.dy);
    }
    path.quadraticBezierTo(vertex.dx, vertex.dy, end.dx, end.dy);
  }
  path.close();
  return path;
}
