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

  static final Path _hex = _hexPath(256, 256, 212, 82);

  static const _arm = 102.0;
  static const _line = 17.0;
  static const _nodeRadius = 18.0;
  static const _coreRadius = 27.0;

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

    // Soft ambient shadow beneath the tile.
    canvas.save();
    canvas.translate(0, 12);
    canvas.drawPath(
      _hex,
      Paint()
        ..color = const Color(0xFF241A6B).withValues(alpha: 0.32 * hexAlpha)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 16),
    );
    canvas.restore();

    // Tile: brand spectrum with glows, sheen and a bottom shade.
    const tileRect = Rect.fromLTWH(0, 0, 512, 512);
    canvas.saveLayer(
      tileRect,
      Paint()..color = Colors.white.withValues(alpha: hexAlpha),
    );
    canvas.drawPath(
      _hex,
      Paint()
        ..shader = (dark ? MeshGradients.markDark : MeshGradients.mark)
            .createShader(tileRect),
    );

    canvas.save();
    canvas.clipPath(_hex);
    canvas.drawRect(
      tileRect,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(-0.64, -0.88),
          radius: 0.78,
          colors: [
            const Color(0xFF8163FF).withValues(alpha: dark ? 0.55 : 0.38),
            const Color(0xFF7A5BFF).withValues(alpha: 0.1),
            const Color(0xFF7A5BFF).withValues(alpha: 0),
          ],
          stops: const [0, 0.55, 1],
        ).createShader(tileRect),
    );
    canvas.drawRect(
      tileRect,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(0.68, 0.8),
          radius: 0.72,
          colors: [
            const Color(0xFF68F6D8).withValues(alpha: dark ? 0.7 : 0.58),
            const Color(0xFF4FEDD0).withValues(alpha: 0.12),
            const Color(0xFF4FEDD0).withValues(alpha: 0),
          ],
          stops: const [0, 0.6, 1],
        ).createShader(tileRect),
    );
    canvas.drawRect(
      const Rect.fromLTWH(0, 48, 512, 252),
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Color(0x33FFFFFF),
            Color(0x0AFFFFFF),
            Color(0x00FFFFFF),
          ],
          stops: [0, 0.55, 1],
        ).createShader(const Rect.fromLTWH(0, 48, 512, 252)),
    );
    canvas.drawRect(
      const Rect.fromLTWH(0, 340, 512, 130),
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0x002A2380), Color(0x382A2380)],
        ).createShader(const Rect.fromLTWH(0, 340, 512, 130)),
    );
    canvas.restore();
    canvas.restore();

    // Mesh: diamond ring + spokes, with a soft drop shadow.
    final meshRect = Rect.fromLTWH(0, 256 - _arm, 512, _arm * 2);
    final linePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = _line
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..shader = MeshGradients.mesh.createShader(meshRect);

    final ring = Path()
      ..moveTo(256, 256 - _arm)
      ..lineTo(256 + _arm, 256)
      ..lineTo(256, 256 + _arm)
      ..lineTo(256 - _arm, 256)
      ..close();

    final spokes = Path()
      ..moveTo(256, 256)
      ..lineTo(256, 256 - _arm)
      ..moveTo(256, 256)
      ..lineTo(256 + _arm, 256)
      ..moveTo(256, 256)
      ..lineTo(256, 256 + _arm)
      ..moveTo(256, 256)
      ..lineTo(256 - _arm, 256);

    final nodes = <Offset>[
      Offset(256, 256 - _arm),
      Offset(256 + _arm, 256),
      Offset(256, 256 + _arm),
      Offset(256 - _arm, 256),
    ];

    canvas.saveLayer(
      tileRect,
      Paint()..color = Colors.white.withValues(alpha: meshAlpha),
    );

    canvas.save();
    canvas.translate(0, 8);
    final shadowPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = _line
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = const Color(0xFF0C1A55).withValues(alpha: 0.42)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 7);
    canvas.drawPath(ring, shadowPaint);
    canvas.drawPath(spokes, shadowPaint);
    canvas.restore();

    canvas.drawPath(ring, linePaint);
    canvas.drawPath(spokes, linePaint);

    // Top-left specular highlight along the connectors.
    canvas.save();
    canvas.translate(-1.4, -2.2);
    final highlightPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 5
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..shader = const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          Color(0x8CFFFFFF),
          Color(0x1FFFFFFF),
          Color(0x00FFFFFF),
        ],
        stops: [0, 0.5, 1],
      ).createShader(const Rect.fromLTWH(180, 150, 150, 210));
    canvas.drawPath(ring, highlightPaint);
    canvas.drawPath(spokes, highlightPaint);
    canvas.restore();

    for (final node in nodes) {
      canvas.drawCircle(
        node,
        _nodeRadius * nodeScale,
        Paint()
          ..shader = MeshGradients.node.createShader(
            Rect.fromCircle(center: node, radius: _nodeRadius),
          ),
      );
    }

    if (nodeScale > 0.35) {
      final glint = Paint()
        ..color = Colors.white.withValues(alpha: 0.34 * nodeScale);
      for (final node in nodes) {
        canvas.drawCircle(node.translate(-4, -5), 3.4 * nodeScale, glint);
      }
    }

    canvas.restore();

    // Bright core with its own shadow.
    final core = Offset(256, 256);
    canvas.save();
    canvas.translate(0, 4);
    canvas.drawCircle(
      core,
      _coreRadius * nodeScale,
      Paint()
        ..color = const Color(0xFF0C1A55).withValues(alpha: 0.32 * nodeScale)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5),
    );
    canvas.restore();

    canvas.drawCircle(
      core,
      _coreRadius * nodeScale,
      Paint()
        ..shader = MeshGradients.core.createShader(
          Rect.fromCircle(center: core, radius: _coreRadius),
        ),
    );

    if (nodeScale > 0.35) {
      canvas.save();
      canvas.translate(245, 241);
      canvas.rotate(-28 * math.pi / 180);
      canvas.drawOval(
        Rect.fromCenter(
          center: Offset.zero,
          width: 18 * nodeScale,
          height: 12 * nodeScale,
        ),
        Paint()..color = Colors.white.withValues(alpha: 0.75 * nodeScale),
      );
      canvas.restore();
    }

    // Hairline rim keeps the tile crisp on any surface.
    canvas.drawPath(
      _hex,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.6
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color(0x85FFFFFF),
            Color(0x24FFFFFF),
            Color(0x0FFFFFFF),
          ],
          stops: [0, 0.42, 1],
        ).createShader(tileRect),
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
