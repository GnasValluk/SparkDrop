import 'package:flutter/material.dart';

import '../theme/tokens.dart';

/// Flat surface card with a 1 px border.
///
/// Elevation is reserved for interactive hover on light backgrounds; the dark
/// theme relies on the border alone so surfaces never look muddy.
class SparkCard extends StatefulWidget {
  const SparkCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(SparkSpacing.xxl),
    this.onTap,
    this.color,
    this.borderColor,
    this.radius = SparkRadii.lg,
    this.liftOnHover = true,
    this.clip = false,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  final Color? color;
  final Color? borderColor;
  final double radius;
  final bool liftOnHover;
  final bool clip;

  @override
  State<SparkCard> createState() => _SparkCardState();
}

class _SparkCardState extends State<SparkCard> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final palette = SparkPalette.of(context);
    final interactive = widget.onTap != null;
    final lifted = _hovered && widget.liftOnHover && interactive;

    return MouseRegion(
      cursor: interactive ? SystemMouseCursors.click : MouseCursor.defer,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: AnimatedContainer(
        duration: SparkMotion.fast,
        curve: SparkMotion.standard,
        transform: Matrix4.translationValues(0, lifted ? -1 : 0, 0),
        decoration: BoxDecoration(
          color: widget.color ?? palette.surface,
          borderRadius: BorderRadius.circular(widget.radius),
          border: Border.all(
            color: lifted
                ? palette.borderStrong
                : (widget.borderColor ?? palette.border),
          ),
          boxShadow: lifted && !palette.isDark ? SparkShadows.e1 : null,
        ),
        clipBehavior: widget.clip ? Clip.antiAlias : Clip.none,
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: widget.onTap,
            borderRadius: BorderRadius.circular(widget.radius),
            splashColor: palette.primary.withValues(alpha: 0.05),
            highlightColor: Colors.transparent,
            child: Padding(padding: widget.padding, child: widget.child),
          ),
        ),
      ),
    );
  }
}
