import 'package:flutter/material.dart';

import '../../../core/bridge/models.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/widgets/spark_card.dart';

class DeviceCard extends StatelessWidget {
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
  Widget build(BuildContext context) {
    final palette = SparkPalette.of(context);
    final text = Theme.of(context).textTheme;

    return SparkCard(
      onTap: onSend,
      padding: const EdgeInsets.all(SparkSpacing.lg),
      child: Row(
        children: [
          _DeviceAvatar(device: device),
          const SizedBox(width: SparkSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  device.name,
                  style: text.titleSmall,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 2),
                Text(
                  '${_platformLabel(device.platform)} · ${device.ip}',
                  style: text.bodySmall?.copyWith(color: palette.textTertiary),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: SparkSpacing.sm),
                Row(
                  children: [
                    _Badge(
                      icon: device.trusted
                          ? Icons.verified_user_rounded
                          : Icons.fiber_new_rounded,
                      label: device.trusted ? trustedLabel : newLabel,
                      color: device.trusted
                          ? palette.success
                          : palette.accentText,
                    ),
                    if (!device.online) ...[
                      const SizedBox(width: SparkSpacing.sm),
                      Container(
                        width: 5,
                        height: 5,
                        decoration: BoxDecoration(
                          color: palette.textTertiary,
                          shape: BoxShape.circle,
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: SparkSpacing.sm),
          IconButton(
            tooltip: sendLabel,
            onPressed: onSend,
            icon: const Icon(Icons.arrow_outward_rounded, size: 19),
          ),
        ],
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
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Container(
          width: 42,
          height: 42,
          decoration: BoxDecoration(
            color: palette.surfaceSunken,
            borderRadius: BorderRadius.circular(SparkRadii.md),
            border: Border.all(color: palette.border),
          ),
          child: Icon(device.icon, color: palette.textSecondary, size: 21),
        ),
        if (device.online)
          Positioned(
            right: -2,
            bottom: -2,
            child: Container(
              width: 11,
              height: 11,
              decoration: BoxDecoration(
                color: palette.success,
                shape: BoxShape.circle,
                border: Border.all(color: palette.surface, width: 2),
              ),
            ),
          ),
      ],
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
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(SparkRadii.pill),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 11, color: color),
          const SizedBox(width: 4),
          Text(
            label,
            style: text.labelSmall?.copyWith(
              color: color,
              fontVariations: const [FontVariation('wght', 500)],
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
