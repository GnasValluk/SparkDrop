import 'package:flutter/material.dart';

import '../theme/tokens.dart';

/// SparkDrop mark backed by the generated brand assets.
///
/// The static mark is used by chrome and compact layouts. Pass [animated] to
/// play the looping brand animation (for example while the drop zone is
/// hovered); reduced-motion users always get the static icon.
class SparkLogo extends StatelessWidget {
  const SparkLogo({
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

  static const _staticAsset = 'assets/logo/logo_mark_256.png';
  static const _animatedAsset = 'assets/logo/animation/logo_mark_loop.gif';

  @override
  Widget build(BuildContext context) {
    final palette = SparkPalette.of(context);
    final reduceMotion =
        MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    final play = animated && !reduceMotion;
    final image = Image.asset(
      play ? _animatedAsset : _staticAsset,
      width: size,
      height: size,
      fit: BoxFit.contain,
      gaplessPlayback: true,
      filterQuality: FilterQuality.high,
    );

    Widget child = image;
    if (showGlow) {
      child = DecoratedBox(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          boxShadow: [
            BoxShadow(
              color: palette.accent.withValues(alpha: 0.34),
              blurRadius: size * 0.5,
              spreadRadius: size * 0.02,
            ),
          ],
        ),
        child: image,
      );
    }

    final progress = reveal;
    if (progress != null) {
      final value = progress.clamp(0.0, 1.0);
      child = Opacity(
        opacity: value,
        child: Transform.scale(scale: 0.9 + 0.1 * value, child: child),
      );
    } else if (animated && !reduceMotion) {
      child = TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: SparkMotion.hero,
        curve: SparkMotion.emphasized,
        builder: (context, value, child) {
          return Transform.scale(
            scale: 0.94 + 0.06 * value,
            child: Opacity(opacity: value, child: child),
          );
        },
        child: child,
      );
    }

    return Semantics(
      label: 'SparkDrop',
      image: true,
      child: SizedBox.square(dimension: size, child: child),
    );
  }
}

/// Mark plus wordmark lockup.
class SparkWordmark extends StatelessWidget {
  const SparkWordmark({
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
    final palette = SparkPalette.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        SparkLogo(size: markSize),
        SizedBox(width: markSize * 0.32),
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
