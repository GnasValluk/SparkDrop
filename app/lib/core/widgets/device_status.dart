import 'package:flutter/material.dart';

import '../../l10n/generated/app_localizations.dart';
import '../theme/tokens.dart';

/// Shared online/offline treatment for device cards and rows.
///
/// Status is never colour-only: every pill carries an icon and a word so the
/// two states stay distinguishable in greyscale, for colour-blind users and in
/// screenshots.
class DeviceStatusPill extends StatelessWidget {
  const DeviceStatusPill({
    super.key,
    required this.online,
    required this.onlineLabel,
    required this.offlineLabel,
  });

  final bool online;
  final String onlineLabel;
  final String offlineLabel;

  @override
  Widget build(BuildContext context) {
    final palette = SparkPalette.of(context);
    final text = Theme.of(context).textTheme;
    final color = online ? palette.success : palette.textTertiary;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(SparkRadii.pill),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            online ? Icons.wifi_tethering_rounded : Icons.cloud_off_rounded,
            size: 11,
            color: color,
          ),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              online ? onlineLabel : offlineLabel,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: text.labelSmall?.copyWith(
                color: color,
                fontVariations: const [FontVariation('wght', 500)],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Localised "seen … ago" copy for an offline device.
///
/// Returns an empty string when the trust store has no timestamp, so callers
/// can hide the secondary line instead of repeating the offline pill.
String lastSeenLabel(AppLocalizations l10n, int? lastSeen, {DateTime? now}) {
  if (lastSeen == null) return '';
  final seconds = (now ?? DateTime.now())
      .difference(DateTime.fromMillisecondsSinceEpoch(lastSeen * 1000))
      .inSeconds;
  if (seconds < 60) return l10n.lastSeenJustNow;
  if (seconds < 3600) return l10n.lastSeenMinutes(seconds ~/ 60);
  if (seconds < 86400) return l10n.lastSeenHours(seconds ~/ 3600);
  return l10n.lastSeenDays(seconds ~/ 86400);
}
