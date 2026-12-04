import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/motion_scope.dart';
import '../theme/tokens.dart';

/// The three designed phases of the brand mark.
///
/// - [idle]: static mark, no ticker.
/// - [start]: sphere, bands and spark assemble once, then settle into [loop].
/// - [loop]: slow breathing spark, traveling band shimmer and a single ring.
/// - [end]: the spark contracts into the centre and the mark fades out.
enum SparkLogoPhase { idle, start, loop, end }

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
    this.phase = SparkLogoPhase.idle,
    this.animated = false,
    this.showGlow = false,
    this.reveal,
    this.onCompleted,
  });

  final double size;

  /// Requested phase. When [start] finishes the widget moves itself into the
  /// loop until the parent asks for [end].
  final SparkLogoPhase phase;

  /// Legacy switch kept for callers written before 0.1.3. It behaves as
  /// [SparkLogoPhase.loop] when [phase] is [SparkLogoPhase.idle].
  final bool animated;

  /// Adds a flat, low-opacity halo. No gradient.
  final bool showGlow;

  /// Optional externally driven progress in `0..1` (splash, onboarding).
  /// When set, the phase animation is skipped and only this reveal is drawn.
  final double? reveal;

  /// Fired when [start] hands over to the loop, and when [end] finishes.
  final VoidCallback? onCompleted;

  @override
  State<SparkLogo> createState() => _SparkLogoState();
}

class _SparkLogoState extends State<SparkLogo>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: SparkMotion.logoLoop,
  )..addStatusListener(_onStatus);

  SparkLogoPhase _phase = SparkLogoPhase.idle;
  String? _appliedKey;

  SparkLogoPhase get _requested {
    if (widget.phase != SparkLogoPhase.idle) return widget.phase;
    return widget.animated ? SparkLogoPhase.loop : SparkLogoPhase.idle;
  }

  bool get _systemStill =>
      MediaQuery.maybeOf(context)?.disableAnimations ?? false;

  MotionPreference get _motion => SparkMotionScope.of(context);

  bool get _still => _systemStill || _motion == MotionPreference.off;

  bool get _reduced => _motion == MotionPreference.reduced;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(covariant SparkLogo oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  void _sync() {
    final requested = _requested;
    final key = '$requested|$_still|$_reduced';
    if (key == _appliedKey) return;
    _appliedKey = key;

    if (_still) {
      _controller.stop();
      _controller.value = 0;
      _phase = SparkLogoPhase.idle;
      if (requested == SparkLogoPhase.end) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) widget.onCompleted?.call();
        });
      }
      return;
    }

    switch (requested) {
      case SparkLogoPhase.idle:
        _controller.stop();
        _controller.value = 0;
        _phase = SparkLogoPhase.idle;
      case SparkLogoPhase.start:
        _phase = SparkLogoPhase.start;
        _controller
          ..duration = _reduced ? SparkMotion.fast : SparkMotion.logoStart
          ..reset()
          ..forward();
      case SparkLogoPhase.loop:
        if (_reduced) {
          _controller.stop();
          _controller.value = 0;
          _phase = SparkLogoPhase.idle;
          return;
        }
        _phase = SparkLogoPhase.loop;
        _controller
          ..duration = SparkMotion.logoLoop
          ..repeat();
      case SparkLogoPhase.end:
        _phase = SparkLogoPhase.end;
        _controller
          ..duration = _reduced ? SparkMotion.fast : SparkMotion.logoEnd
          ..reset()
          ..forward();
    }
  }

  void _onStatus(AnimationStatus status) {
    if (status != AnimationStatus.completed) return;
    final finished = _phase;
    if (finished == SparkLogoPhase.start) {
      if (!_reduced && widget.phase == SparkLogoPhase.start) {
        _phase = SparkLogoPhase.loop;
        _controller
          ..duration = SparkMotion.logoLoop
          ..repeat();
      } else {
        _phase = SparkLogoPhase.idle;
        _controller.value = 0;
      }
      widget.onCompleted?.call();
    } else if (finished == SparkLogoPhase.end) {
      _phase = SparkLogoPhase.idle;
      _controller.value = 0;
      widget.onCompleted?.call();
    }
  }

  @override
  void dispose() {
    _controller
      ..removeStatusListener(_onStatus)
      ..dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = SparkPalette.of(context);

    Widget mark = RepaintBoundary(
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) {
          return CustomPaint(
            size: Size.square(widget.size),
            painter: _SparkMarkPainter(
              color: palette.brand,
              phase: _phase,
              progress: _controller.value,
              showHalo: widget.showGlow,
              reduced: _reduced || _still,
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
    required this.phase,
    required this.progress,
    required this.showHalo,
    required this.reduced,
  });

  final Color color;
  final SparkLogoPhase phase;
  final double progress;
  final bool showHalo;
  final bool reduced;

  static const _size = 260.0;
  static const _centre = Offset(130, 130);

  static Path _band(double y0, double controlY, double y1) {
    return Path()
      ..moveTo(-30, y0)
      ..quadraticBezierTo(130, controlY, 290, y1);
  }

  static final List<Path> _bands = [
    _band(134, 30, 134),
    _band(198, 94, 198),
    _band(262, 158, 262),
  ];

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

    final t = progress.clamp(0.0, 1.0);
    var alpha = 1.0;
    var globalScale = 1.0;
    var starScale = 1.0;
    var starGrow = -1.0;
    var ring = -1.0;
    var shimmer = -1.0;

    switch (phase) {
      case SparkLogoPhase.idle:
        break;
      case SparkLogoPhase.start:
        alpha = Curves.easeOutCubic.transform((t / 0.5).clamp(0.0, 1.0));
        globalScale =
            0.92 +
            0.08 * Curves.easeOutCubic.transform((t / 0.6).clamp(0.0, 1.0));
        starGrow = ((t - 0.18) / 0.5).clamp(0.0, 1.0);
        ring = ((t - 0.1) / 0.9).clamp(0.0, 1.0);
      case SparkLogoPhase.loop:
        starScale = 1 + 0.035 * (0.5 - 0.5 * math.cos(t * math.pi * 2));
        ring = t;
        shimmer = t;
      case SparkLogoPhase.end:
        final e = Curves.easeInCubic.transform(t);
        alpha = 1 - Curves.easeIn.transform((t / 0.8).clamp(0.0, 1.0));
        globalScale = 1 - 0.06 * e;
        starScale = 1 - 0.9 * e;
    }

    if (reduced) {
      globalScale = 1;
      starScale = 1;
      starGrow = -1;
      ring = -1;
      shimmer = -1;
      alpha = switch (phase) {
        SparkLogoPhase.start => t,
        SparkLogoPhase.end => 1 - t,
        _ => 1.0,
      };
    }

    if (alpha <= 0.001) return;

    final centre = size.center(Offset.zero);

    canvas.saveLayer(
      Offset.zero & size,
      Paint()..color = const Color(0xFF000000).withValues(alpha: alpha),
    );

    if (showHalo) {
      canvas.drawCircle(
        centre,
        box * 0.5,
        Paint()..color = color.withValues(alpha: 0.07),
      );
    }

    if (ring >= 0) {
      final radius = markBox * 0.5 + (box * 0.5 - markBox * 0.5) * ring;
      canvas.drawCircle(
        centre,
        radius,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2
          ..color = color.withValues(alpha: 0.22 * (1 - ring)),
      );
    }

    canvas.save();
    canvas.translate(centre.dx, centre.dy);
    canvas.scale(globalScale);
    canvas.translate(-centre.dx, -centre.dy);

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

    final sphere = Path()
      ..addOval(Rect.fromCircle(center: _centre, radius: 130));
    canvas.drawPath(sphere, fill);

    // Three curved data bands cut through the sphere.
    final arcs = Path();
    for (final band in _bands) {
      arcs.addPath(band, Offset.zero);
    }
    canvas.drawPath(arcs, cut);

    // Light travelling through the cut bands. The bands run past the sphere so
    // they can be sampled along their whole length, but the visible highlight
    // is clipped to the sphere: a spark may never leave the mark.
    final highlight = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.5
      ..strokeCap = StrokeCap.round
      ..isAntiAlias = true
      ..color = Colors.white.withValues(alpha: 0.5);

    canvas.save();
    canvas.clipPath(sphere);
    if (starGrow >= 0) {
      for (var i = 0; i < _bands.length; i++) {
        final local = ((t - 0.06 - i * 0.07) / 0.42).clamp(0.0, 1.0);
        if (local <= 0) continue;
        _drawPartial(canvas, _bands[i], local, highlight);
      }
    } else if (shimmer >= 0) {
      for (var i = 0; i < _bands.length; i++) {
        final position = (shimmer + i * 0.16) % 1.0;
        _drawSegment(canvas, _bands[i], position, highlight);
      }
    }
    canvas.restore();

    // The star is painted after the highlight, so the spark passes *behind*
    // the star instead of over it. The outer star restores the middle of the
    // sphere; the inner star is a transparent hole. Both pulse together so the
    // mark feels alive without rotating or distorting the brand geometry.
    final grow = starGrow >= 0 ? _easeOutBack(starGrow) : 1.0;
    canvas.save();
    canvas.translate(_centre.dx, _centre.dy);
    canvas.scale(starScale * grow);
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
    canvas.restore();
  }

  static double _easeOutBack(double x) {
    const c1 = 1.70158;
    const c3 = c1 + 1;
    final p = x - 1;
    return 1 + c3 * p * p * p + c1 * p * p;
  }

  static void _drawPartial(
    Canvas canvas,
    Path path,
    double fraction,
    Paint paint,
  ) {
    for (final metric in path.computeMetrics()) {
      canvas.drawPath(metric.extractPath(0, metric.length * fraction), paint);
    }
  }

  static void _drawSegment(
    Canvas canvas,
    Path path,
    double position,
    Paint paint,
  ) {
    for (final metric in path.computeMetrics()) {
      final end = metric.length * position;
      final start = math.max(0.0, end - metric.length * 0.12);
      canvas.drawPath(metric.extractPath(start, end), paint);
    }
  }

  @override
  bool shouldRepaint(covariant _SparkMarkPainter oldDelegate) {
    return oldDelegate.color != color ||
        oldDelegate.phase != phase ||
        oldDelegate.progress != progress ||
        oldDelegate.showHalo != showHalo ||
        oldDelegate.reduced != reduced;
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
