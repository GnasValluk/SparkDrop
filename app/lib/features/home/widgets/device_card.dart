import 'package:flutter/material.dart';

import '../../../core/bridge/models.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/widgets/spark_card.dart';

class DeviceCard extends StatefulWidget {
  const DeviceCard({
    super.key,
    required this.device,
    this.onSend,
    this.trustedLabel = 'Trusted',
    this.newLabel = 'New',
    this.sendLabel = 'Send',
  });

  final PeerDevice device;
  final VoidCallback? onSend;
  final String trustedLabel;
  final String newLabel;
  final String sendLabel;

  @override
  State<DeviceCard> createState() => _DeviceCardState();
}

class _DeviceCardState extends State<DeviceCard> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final palette = SparkPalette.of(context);
    final text = Theme.of(context).textTheme;
    final device = widget.device;

    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: SparkCard(
        onTap: widget.onSend,
        padding: const EdgeInsets.all(SparkSpacing.xl),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _DeviceAvatar(device: device),
                const Spacer(),
                _SignalBars(strength: device.online ? 4 : 1),
              ],
            ),
            const Spacer(),
            Text(
              device.name,
              style: text.titleMedium,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 3),
            Row(
              children: [
                Text(
                  _platformLabel(device.platform),
                  style: text.bodySmall?.copyWith(color: palette.textTertiary),
                ),
                const SizedBox(width: 6),
                Container(
                  width: 3,
                  height: 3,
                  decoration: BoxDecoration(
                    color: palette.textTertiary,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    device.ip,
                    style: SparkType.mono(
                      size: 11,
                      color: palette.textTertiary,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
            const SizedBox(height: SparkSpacing.md),
            Row(
              children: [
                if (device.trusted)
                  _Badge(
                    icon: Icons.verified_user_rounded,
                    label: widget.trustedLabel,
                    color: palette.success,
                  )
                else
                  _Badge(
                    icon: Icons.fiber_new_rounded,
                    label: widget.newLabel,
                    color: palette.accentText,
                  ),
                const Spacer(),
                AnimatedOpacity(
                  opacity: _hovered ? 1 : 0,
                  duration: SparkMotion.fast,
                  child: AnimatedSlide(
                    offset: _hovered ? Offset.zero : const Offset(-0.1, 0),
                    duration: SparkMotion.fast,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          widget.sendLabel,
                          style: text.labelMedium?.copyWith(
                            color: palette.accentText,
                          ),
                        ),
                        const SizedBox(width: 4),
                        Icon(
                          Icons.arrow_forward_rounded,
                          size: 15,
                          color: palette.accentText,
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _DeviceAvatar extends StatelessWidget {
  const _DeviceAvatar({required this.device});

  final PeerDevice device;

  @override
  Widget build(BuildContext context) {
    final palette = SparkPalette.of(context);
    final gradient = switch (device.platform) {
      'windows' => const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [SparkColors.orange600, SparkColors.orange800],
      ),
      'android' => const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [SparkColors.orange400, SparkColors.orange600],
      ),
      'macos' => const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFFFFB020), SparkColors.orange500],
      ),
      _ => const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [SparkColors.orange700, SparkColors.orange900],
      ),
    };

    return Stack(
      clipBehavior: Clip.none,
      children: [
        Container(
          width: 48,
          height: 48,
          decoration: BoxDecoration(
            gradient: gradient,
            borderRadius: BorderRadius.circular(SparkRadii.md),
            boxShadow: [
              BoxShadow(
                color: gradient.colors.last.withValues(alpha: 0.28),
                blurRadius: 16,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: Icon(device.icon, color: Colors.white, size: 24),
        ),
        if (device.online)
          Positioned(
            right: -2,
            bottom: -2,
            child: Container(
              width: 13,
              height: 13,
              decoration: BoxDecoration(
                color: palette.success,
                shape: BoxShape.circle,
                border: Border.all(color: palette.surface, width: 2.5),
              ),
            ),
          ),
      ],
    );
  }
}

class _SignalBars extends StatelessWidget {
  const _SignalBars({required this.strength});

  final int strength;

  @override
  Widget build(BuildContext context) {
    final palette = SparkPalette.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: List.generate(4, (index) {
        final active = index < strength;
        return Container(
          margin: const EdgeInsets.only(left: 2),
          width: 3,
          height: 5 + index * 3,
          decoration: BoxDecoration(
            color: active ? palette.accent : palette.borderStrong,
            borderRadius: BorderRadius.circular(2),
          ),
        );
      }),
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge({required this.icon, required this.label, required this.color});

  final IconData icon;
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(SparkRadii.pill),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 12, color: color),
          const SizedBox(width: 4),
          Text(
            label,
            style: text.labelSmall?.copyWith(
              color: color,
              fontVariations: const [FontVariation('wght', 600)],
            ),
          ),
        ],
      ),
    );
  }
}

String _platformLabel(String platform) => switch (platform) {
  'windows' => 'Windows',
  'macos' => 'macOS',
  'android' => 'Android',
  'ios' => 'iOS',
  _ => platform,
};
