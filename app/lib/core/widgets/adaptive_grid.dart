import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/tokens.dart';

/// Wrapping grid that derives its column count from the width it is given.
///
/// Unlike a fixed `GridView`, every child keeps its intrinsic height, so cards
/// with different content (a one-line device, a transfer with a progress bar)
/// stay tidy in the same row.
class SparkAdaptiveGrid extends StatelessWidget {
  const SparkAdaptiveGrid({
    super.key,
    required this.children,
    this.minItemWidth = 288,
    this.maxColumns = 3,
    this.gap = SparkSpacing.lg,
  });

  final List<Widget> children;
  final double minItemWidth;
  final int maxColumns;
  final double gap;

  @override
  Widget build(BuildContext context) {
    if (children.isEmpty) return const SizedBox.shrink();
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final columns = math.max(
          1,
          math.min(maxColumns, ((width + gap) / (minItemWidth + gap)).floor()),
        );
        final itemWidth = (width - gap * (columns - 1)) / columns;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            for (final child in children)
              SizedBox(width: itemWidth, child: child),
          ],
        );
      },
    );
  }
}

/// Layout mode for a single card, measured from the card's own width.
enum SparkCardSize {
  /// Phones and narrow rail cards: one column of information.
  compact,

  /// Tablet / half-width desktop: room for a subtitle and one action.
  regular,

  /// Wide desktop: full detail and secondary actions.
  wide,
}

extension SparkCardSizeContext on SparkCardSize {
  bool get isCompact => this == SparkCardSize.compact;
  bool get isWide => this == SparkCardSize.wide;
}

SparkCardSize sparkCardSize(double width) {
  if (width < 360) return SparkCardSize.compact;
  if (width < 520) return SparkCardSize.regular;
  return SparkCardSize.wide;
}

/// Constrains a card's content to a comfortable line length while keeping the
/// card itself full width.
class SparkCardBody extends StatelessWidget {
  const SparkCardBody({super.key, required this.child, this.maxWidth = 720});

  final Widget child;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: child,
      ),
    );
  }
}
