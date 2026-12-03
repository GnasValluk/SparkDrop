import 'package:flutter/material.dart';

import '../theme/tokens.dart';

/// Surface card with Fluent-like layered elevation and a subtle hover lift.
class SparkCard extends StatefulWidget {
  const SparkCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(SparkSpacing.xxl),
    this.onTap,
    this.gradient,
    this.color,
    this.borderColor,
    this.radius = SparkRadii.lg,
    this.liftOnHover = true,
    this.clip = false,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  final Gradient? gradient;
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

    final decoration = BoxDecoration(
      color: widget.gradient == null ? (widget.color ?? palette.surface) : null,
      gradient: widget.gradient,
      borderRadius: BorderRadius.circular(widget.radius),
      border: Border.all(color: widget.borderColor ?? palette.border),
      boxShadow: palette.isDark
          ? null
          : (lifted ? SparkShadows.e2 : SparkShadows.e1),
    );

    return MouseRegion(
      cursor: interactive ? SystemMouseCursors.click : MouseCursor.defer,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: AnimatedContainer(
        duration: SparkMotion.fast,
        curve: SparkMotion.standard,
        transform: Matrix4.translationValues(0, lifted ? -2 : 0, 0),
        decoration: decoration,
        clipBehavior: widget.clip ? Clip.antiAlias : Clip.none,
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: widget.onTap,
            borderRadius: BorderRadius.circular(widget.radius),
            splashColor: palette.accent.withValues(alpha: 0.06),
            highlightColor: Colors.transparent,
            child: Padding(padding: widget.padding, child: widget.child),
          ),
        ),
      ),
    );
  }
}
