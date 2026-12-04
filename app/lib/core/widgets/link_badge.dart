import 'package:flutter/material.dart';
import 'package:sparkdrop/core/bridge/models.dart';
import 'package:sparkdrop/core/theme/tokens.dart';
import 'package:sparkdrop/core/utils/formatters.dart';
import 'package:sparkdrop/l10n/generated/app_localizations.dart';

/// Localised name for a link kind reported by Rust (`wifi`, `usb`, …).
String linkKindLabel(AppLocalizations l10n, String kind) {
  return switch (kind) {
    'wifi' || 'wifi_lan' || 'wlan' => l10n.linkWifi,
    'ethernet' => l10n.linkEthernet,
    'usb' => l10n.linkUsb,
    'hotspot' => l10n.linkHotspot,
    'wifi_direct' => l10n.linkWifiDirect,
    'manual' => l10n.linkManual,
    _ => l10n.linkUnknown,
  };
}

IconData linkKindIcon(String kind) {
  return switch (kind) {
    'wifi' || 'wifi_lan' || 'wlan' => Icons.wifi_rounded,
    'ethernet' => Icons.settings_ethernet_rounded,
    'usb' => Icons.usb_rounded,
    'hotspot' => Icons.wifi_tethering_rounded,
    'wifi_direct' => Icons.swap_horiz_rounded,
    'manual' => Icons.edit_location_alt_outlined,
    _ => Icons.lan_outlined,
  };
}

/// "38.4 MB/s · RTT 2 ms", or the localised "not measured" fallback.
String routeMeasureLabel(AppLocalizations l10n, {double? mbps, int? rttMs}) {
  if (mbps == null && rttMs == null) return l10n.linkNoMeasurement;
  final parts = <String>[];
  if (mbps != null && mbps > 0) {
    parts.add(formatSpeed((mbps * 1000000).round()));
  }
  if (rttMs != null) parts.add('RTT $rttMs ms');
  if (parts.isEmpty) return l10n.linkNoMeasurement;
  return parts.join(' · ');
}

/// Human explanation for a [RouteRecommendation].
String routeReasonLabel(AppLocalizations l10n, RouteRecommendation rec) {
  return switch (rec.reason) {
    'pinned' => l10n.recommendPinned,
    'cold_start' => l10n.recommendColdStart,
    'best' => l10n.recommendBest,
    'fastest' => l10n.recommendFastest(
      rec.routeCount,
      routeMeasureLabel(l10n, mbps: rec.mbps, rttMs: rec.rttMs),
    ),
    'stable' => l10n.recommendStable(
      ((rec.successRate ?? 0) * 10).round().clamp(0, 10),
      10,
      rec.rttMs ?? 0,
    ),
    _ => l10n.recommendOverall,
  };
}

/// Compact pill describing one network path.
class LinkChip extends StatelessWidget {
  const LinkChip({
    super.key,
    required this.kind,
    this.label,
    this.detail,
    this.mbps,
    this.rttMs,
    this.highlighted = false,
    this.dense = false,
    this.trailing,
  });

  final String kind;
  final String? label;
  final String? detail;
  final double? mbps;
  final int? rttMs;
  final bool highlighted;
  final bool dense;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final palette = SparkPalette.of(context);
    final text = Theme.of(context).textTheme;
    final measurement = routeMeasureLabel(l10n, mbps: mbps, rttMs: rttMs);
    final suffix = detail != null && detail!.isNotEmpty
        ? detail!
        : (measurement == l10n.linkNoMeasurement ? null : measurement);
    final color = highlighted ? palette.primary : palette.textSecondary;
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: dense ? 7 : 9,
        vertical: dense ? 3 : 4,
      ),
      decoration: BoxDecoration(
        color: highlighted ? palette.brandSoft : palette.surfaceSunken,
        borderRadius: BorderRadius.circular(SparkRadii.pill),
        border: Border.all(
          color: highlighted
              ? palette.accent.withValues(alpha: 0.45)
              : palette.border,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(linkKindIcon(kind), size: dense ? 12 : 14, color: color),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              label ?? linkKindLabel(l10n, kind),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: text.labelSmall?.copyWith(
                color: highlighted ? palette.brand : palette.textSecondary,
              ),
            ),
          ),
          if (suffix != null) ...[
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                suffix,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: SparkType.mono(
                  size: dense ? 9 : 10,
                  color: palette.textTertiary,
                ),
              ),
            ),
          ],
          if (trailing != null) ...[const SizedBox(width: 5), trailing!],
        ],
      ),
    );
  }
}

/// The "Đề xuất" label shown next to the recommended route.
class RecommendationBadge extends StatelessWidget {
  const RecommendationBadge({
    super.key,
    required this.recommendation,
    this.showReason = false,
  });

  final RouteRecommendation recommendation;
  final bool showReason;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final palette = SparkPalette.of(context);
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Wrap(
          spacing: SparkSpacing.xs,
          runSpacing: SparkSpacing.xs,
          children: [
            _Tag(
              label: recommendation.pinned ? l10n.routePinned : l10n.routeAuto,
              color: palette.primary,
            ),
            if (recommendation.fastest)
              _Tag(label: l10n.labelFastest, color: palette.success),
            if (recommendation.mostStable)
              _Tag(label: l10n.labelStable, color: palette.warning),
          ],
        ),
        if (showReason) ...[
          const SizedBox(height: 4),
          Text(
            routeReasonLabel(l10n, recommendation),
            style: text.labelSmall?.copyWith(color: palette.textTertiary),
          ),
        ],
      ],
    );
  }
}

class _Tag extends StatelessWidget {
  const _Tag({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(SparkRadii.pill),
      ),
      child: Text(
        label,
        style: text.labelSmall?.copyWith(
          color: color,
          fontVariations: const [FontVariation('wght', 600)],
        ),
      ),
    );
  }
}
