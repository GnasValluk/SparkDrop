import 'package:flutter/material.dart';

import '../theme/tokens.dart';

/// Responsive page container used by every top-level screen.
///
/// It owns the page gutter (16 / 24 / 32), the maximum content width and the
/// scroll view, so screens cannot drift into different paddings or overflow on
/// compact widths.
class PageScroll extends StatelessWidget {
  const PageScroll({
    super.key,
    required this.child,
    this.header,
    this.maxWidth = SparkSpacing.maxContent,
    this.bottomPadding = SparkSpacing.huge,
  });

  final Widget child;
  final Widget? header;
  final double maxWidth;
  final double bottomPadding;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final gutter = SparkSpacing.gutter(constraints.maxWidth);
        return SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(gutter, gutter, gutter, bottomPadding),
          child: Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: maxWidth),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ?header,
                  if (header != null) const SizedBox(height: SparkSpacing.xxl),
                  child,
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// A compact, responsive row of actions. Wraps instead of overflowing.
class ActionRow extends StatelessWidget {
  const ActionRow({
    super.key,
    required this.children,
    this.spacing = SparkSpacing.sm,
    this.alignment = WrapAlignment.end,
  });

  final List<Widget> children;
  final double spacing;
  final WrapAlignment alignment;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: spacing,
      runSpacing: spacing,
      alignment: alignment,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: children,
    );
  }
}
