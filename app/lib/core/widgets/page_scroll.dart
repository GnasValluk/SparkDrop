import 'package:flutter/material.dart';

import '../theme/tokens.dart';

/// Responsive page container used by every top-level screen.
///
/// It owns the page gutter (16 / 24 / 32), the maximum content width, the
/// scroll view and its scrollbar, so screens cannot drift into different
/// paddings or overflow on compact widths.
class PageScroll extends StatefulWidget {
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
  State<PageScroll> createState() => _PageScrollState();
}

class _PageScrollState extends State<PageScroll> {
  final ScrollController _controller = ScrollController();
  final PageStorageBucket _bucket = PageStorageBucket();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final gutter = SparkSpacing.gutter(constraints.maxWidth);
        return Scrollbar(
          controller: _controller,
          child: PageStorage(
            bucket: _bucket,
            child: SingleChildScrollView(
              controller: _controller,
              padding: EdgeInsets.fromLTRB(
                gutter,
                gutter,
                gutter,
                widget.bottomPadding,
              ),
              child: Center(
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: widget.maxWidth),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      ?widget.header,
                      if (widget.header != null)
                        const SizedBox(height: SparkSpacing.xxl),
                      widget.child,
                    ],
                  ),
                ),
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
