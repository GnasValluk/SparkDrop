import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/tokens.dart';

/// SparkDrop mark, drawn as vectors at runtime.
///
/// The previous implementation scaled a 256 px PNG/GIF, which produced visible
/// stair-stepping at 24–40 px and looked soft on high-DPI screens. This painter
/// reproduces the SVG geometry directly, so the mark stays crisp at any size.
/// The cut-outs are made with a transparent layer, which means the logo works
/// on any surface colour without baking in a background.
class SparkLogo extends StatefulWidget {
  const SparkLogo({
    super.key,
    this.size = 40,
    this.animated = false,
    this.showGlow = false,
    this.reveal,
  });

  final double size;

  /// Plays the slow brand loop: the centre spark breathes and a single ring
  /// expands from the mark edge. Never rotates the mark itself.
  final bool animated;

  /// Adds a flat, low-opacity halo. No gradient.
  final bool showGlow;

  /// Optional externally driven progress in `0..1` (splash, onboarding).
  final double? reveal;

  @override
  State<SparkLogo> createState() => _SparkLogoState();
}

class _SparkLogoState extends State<SparkLogo>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2600),
  );

  bool _reduceMotion = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    _sync();
  }

  @override
  void didUpdateWidget(covariant SparkLogo oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.animated != widget.animated) _sync();
  }

  void _sync() {
    final play = widget.animated && !_reduceMotion;
    if (play) {
      if (!_controller.isAnimating) _controller.repeat();
    } else {
      _controller.stop();
      _controller.value = 0;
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
    final play = widget.animated && !_reduceMotion;

    Widget mark = RepaintBoundary(
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) {
          return CustomPaint(
            size: Size.square(widget.size),
            painter: _SparkMarkPainter(
              color: palette.brand,
              progress: play ? _controller.value : 0,
              drawRing: play,
              showHalo: widget.showGlow,
            ),
          );
        },
      ),
    );

    final reveal = widget.reveal;
    if (reveal != null) {
      final value = reveal.clamp(0.0, 1.0);
      mark = Opacity(
        opacity: value,
        child: Transform.scale(scale: 0.94 + 0.06 * value, child: mark),
      );
    } else {
      mark = TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: _reduceMotion ? Duration.zero : SparkMotion.hero,
        curve: SparkMotion.emphasized,
        builder: (context, value, child) {
          return Opacity(
            opacity: value,
            child: Transform.scale(scale: 0.97 + 0.03 * value, child: child),
          );
        },
        child: mark,
      );
    }

    return Semantics(
      label: 'SparkDrop',
      image: true,
      child: SizedBox.square(dimension: widget.size, child: mark),
    );
  }
}

class _SparkMarkPainter extends CustomPainter {
  const _SparkMarkPainter({
    required this.color,
    required this.progress,
    required this.drawRing,
    required this.showHalo,
  });

  final Color color;
  final double progress;
  final bool drawRing;
  final bool showHalo;

  static const _size = 260.0;
  static const _centre = Offset(130, 130);

  @override
  void paint(Canvas canvas, Size size) {
    final box = size.shortestSide;
    // Keep the mark size stable whether or not the loop is playing; the ring
    // animates in the padding around it instead of resizing the logo.
    final markBox = box * 0.9;
    final scale = markBox / _size;
    final origin = Offset(
      (size.width - markBox) / 2,
      (size.height - markBox) / 2,
    );

    if (showHalo) {
      canvas.drawCircle(
        size.center(Offset.zero),
        box * 0.5,
        Paint()..color = color.withValues(alpha: 0.07),
      );
    }

    if (drawRing) {
      final t = progress;
      final radius = markBox * 0.5 + (box * 0.5 - markBox * 0.5) * t;
      canvas.drawCircle(
        size.center(Offset.zero),
        radius,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2
          ..color = color.withValues(alpha: 0.22 * (1 - t)),
      );
    }

    canvas.save();
    canvas.translate(origin.dx, origin.dy);
    canvas.scale(scale);

    final fill = Paint()
      ..color = color
      ..isAntiAlias = true;

    final cut = Paint()
      ..blendMode = BlendMode.clear
      ..isAntiAlias = true
      ..style = PaintingStyle.stroke
      ..strokeWidth = 28;

    final clearFill = Paint()
      ..blendMode = BlendMode.clear
      ..isAntiAlias = true;

    // The mask is applied to the circle, so a layer is required for the
    // transparent cut-outs to show the surface underneath.
    canvas.saveLayer(const Rect.fromLTWH(0, 0, _size, _size), Paint());

    canvas.drawCircle(_centre, 130, fill);

    // Three curved data bands cut through the sphere.
    final arcs = Path()
      ..moveTo(-30, 134)
      ..quadraticBezierTo(130, 30, 290, 134)
      ..moveTo(-30, 198)
      ..quadraticBezierTo(130, 94, 290, 198)
      ..moveTo(-30, 262)
      ..quadraticBezierTo(130, 158, 290, 262);
    canvas.drawPath(arcs, cut);

    // The outer star restores the middle of the sphere; the inner star is a
    // transparent hole. Both pulse together so the mark feels alive without
    // rotating or distorting the brand geometry.
    final pulse = 1 + 0.035 * (0.5 - 0.5 * math.cos(progress * math.pi * 2));
    canvas.save();
    canvas.translate(_centre.dx, _centre.dy);
    canvas.scale(pulse);
    canvas.translate(-_centre.dx, -_centre.dy);

    final outerStar = Path()
      ..moveTo(130, 42)
      ..quadraticBezierTo(152, 112, 222, 134)
      ..quadraticBezierTo(152, 156, 130, 226)
      ..quadraticBezierTo(108, 156, 38, 134)
      ..quadraticBezierTo(108, 112, 130, 42)
      ..close();
    canvas.drawPath(outerStar, fill);

    final innerStar = Path()
      ..moveTo(130, 62)
      ..quadraticBezierTo(144, 120, 202, 134)
      ..quadraticBezierTo(144, 148, 130, 206)
      ..quadraticBezierTo(116, 148, 58, 134)
      ..quadraticBezierTo(116, 120, 130, 62)
      ..close();
    canvas.drawPath(innerStar, clearFill);

    canvas.restore();
    canvas.restore();
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _SparkMarkPainter oldDelegate) {
    return oldDelegate.color != color ||
        oldDelegate.progress != progress ||
        oldDelegate.drawRing != drawRing ||
        oldDelegate.showHalo != showHalo;
  }
}

/// Mark plus wordmark lockup.
class SparkWordmark extends StatelessWidget {
  const SparkWordmark({
    super.key,
    this.markSize = 32,
    this.fontSize = 22,
    this.showTagline = false,
  });

  final double markSize;
  final double fontSize;
  final bool showTagline;

  @override
  Widget build(BuildContext context) {
    final palette = SparkPalette.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        SparkLogo(size: markSize),
        SizedBox(width: markSize * 0.3),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'SparkDrop',
              style: TextStyle(
                fontFamily: 'Inter',
                fontSize: fontSize,
                height: 1,
                letterSpacing: -fontSize * 0.04,
                color: palette.textPrimary,
                fontVariations: const [FontVariation('wght', 600)],
              ),
            ),
            if (showTagline) ...[
              const SizedBox(height: 4),
              Text(
                'FAST · PRIVATE · LOCAL',
                style: TextStyle(
                  fontFamily: 'Inter',
                  fontSize: fontSize * 0.25,
                  letterSpacing: 1.1,
                  color: palette.textTertiary,
                  fontVariations: const [FontVariation('wght', 500)],
                ),
              ),
            ],
          ],
        ),
      ],
    );
  }
}
