import 'package:flutter/material.dart';

import '../theme/tokens.dart';

/// The single gradient call-to-action allowed per screen.
class GradientButton extends StatefulWidget {
  const GradientButton({
    super.key,
    required this.label,
    this.icon,
    this.onPressed,
    this.expand = true,
    this.height = 50,
  });

  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;
  final bool expand;
  final double height;

  @override
  State<GradientButton> createState() => _GradientButtonState();
}

class _GradientButtonState extends State<GradientButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onPressed != null;
    final palette = MeshPalette.of(context);
    final radius = BorderRadius.circular(MeshRadii.md);

    return MouseRegion(
      cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: AnimatedScale(
        scale: _hovered && enabled ? 1.01 : 1,
        duration: MeshMotion.fast,
        curve: MeshMotion.standard,
        child: AnimatedOpacity(
          opacity: enabled ? 1 : 0.45,
          duration: MeshMotion.fast,
          child: SizedBox(
            height: widget.height,
            width: widget.expand ? double.infinity : null,
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: MeshGradients.aurora,
                borderRadius: radius,
                boxShadow: _hovered && enabled
                    ? [
                        BoxShadow(
                          color: palette.accent.withValues(alpha: 0.3),
                          blurRadius: 28,
                          offset: const Offset(0, 10),
                        ),
                      ]
                    : [
                        BoxShadow(
                          color: MeshColors.indigo700.withValues(alpha: 0.22),
                          blurRadius: 18,
                          offset: const Offset(0, 8),
                        ),
                      ],
              ),
              child: Material(
                type: MaterialType.transparency,
                child: InkWell(
                  onTap: widget.onPressed,
                  borderRadius: radius,
                  splashColor: Colors.white.withValues(alpha: 0.12),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: MeshSpacing.xxl,
                    ),
                    child: Row(
                      mainAxisSize: widget.expand
                          ? MainAxisSize.max
                          : MainAxisSize.min,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        if (widget.icon != null) ...[
                          Icon(widget.icon, color: Colors.white, size: 20),
                          const SizedBox(width: MeshSpacing.sm),
                        ],
                        Text(
                          widget.label,
                          style: Theme.of(context).textTheme.labelLarge
                              ?.copyWith(
                                color: Colors.white,
                                fontVariations: const [
                                  FontVariation('wght', 650),
                                ],
                              ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
