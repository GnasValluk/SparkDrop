import 'package:flutter/material.dart';

import '../theme/tokens.dart';

class StatusPill extends StatelessWidget {
  const StatusPill({
    super.key,
    required this.label,
    this.color,
    this.icon,
    this.pulse = false,
    this.dense = false,
  });

  final String label;
  final Color? color;
  final IconData? icon;
  final bool pulse;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final palette = SparkPalette.of(context);
    final tone = color ?? palette.accentText;
    final text = Theme.of(context).textTheme;
    return Container(
      constraints: const BoxConstraints(maxWidth: 260),
      padding: EdgeInsets.symmetric(
        horizontal: dense ? 8 : 10,
        vertical: dense ? 4 : 6,
      ),
      decoration: BoxDecoration(
        color: tone.withValues(alpha: palette.isDark ? 0.10 : 0.07),
        borderRadius: BorderRadius.circular(SparkRadii.pill),
        border: Border.all(color: tone.withValues(alpha: 0.18)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null)
            Icon(icon, size: 13, color: tone)
          else
            PulseDot(color: tone, active: pulse, size: 6),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: text.labelMedium?.copyWith(
                color: tone,
                fontVariations: const [FontVariation('wght', 500)],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Small dot that breathes while a network scan is running.
///
/// v2 uses opacity only: no blur, no glow, no gradient.
class PulseDot extends StatefulWidget {
  const PulseDot({
    super.key,
    required this.color,
    this.active = true,
    this.size = 8,
  });

  final Color color;
  final bool active;
  final double size;

  @override
  State<PulseDot> createState() => _PulseDotState();
}

class _PulseDotState extends State<PulseDot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1800),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduceMotion =
        MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    if (widget.active && !reduceMotion) {
      if (!_controller.isAnimating) _controller.repeat(reverse: true);
    } else {
      _controller.stop();
      _controller.value = 1;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final t = _controller.value;
        return Opacity(
          opacity: 0.55 + 0.45 * t,
          child: Container(
            width: widget.size,
            height: widget.size,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: widget.color,
            ),
          ),
        );
      },
    );
  }
}
