import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sparkdrop/core/bridge/models.dart';
import 'package:sparkdrop/core/state/node_state.dart';
import 'package:sparkdrop/core/theme/tokens.dart';
import 'package:sparkdrop/core/widgets/link_badge.dart';
import 'package:sparkdrop/l10n/generated/app_localizations.dart';

/// Bottom sheet that compares every known path to a peer and lets the user
/// keep automatic selection or pin one route for that peer.
///
/// The choice is persisted in the node's SQLite store (`route_pin:<peer>`), so
/// it survives restarts and applies to later sends.
class RoutePickerSheet extends ConsumerWidget {
  const RoutePickerSheet({super.key, required this.peer});

  final PeerDevice peer;

  static Future<void> show(BuildContext context, PeerDevice peer) {
    return showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) => RoutePickerSheet(peer: peer),
    );
  }

  String _key(PeerAddress address) =>
      '${address.kind}|${address.host}|${address.port}';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final palette = SparkPalette.of(context);
    final text = Theme.of(context).textTheme;
    final live = ref.watch(
      nodeProvider.select((state) {
        final matches = state.snapshot.peers.where(
          (item) => item.id == peer.id,
        );
        return matches.isEmpty ? null : matches.first;
      }),
    );
    final current = live ?? peer;
    final routes = current.addresses;
    final pinnedMatches = routes.where((route) => route.pinned);
    final pinned = pinnedMatches.isEmpty ? null : pinnedMatches.first;

    Future<void> choose(String? key) async {
      await ref.read(nodeProvider.notifier).setRoutePin(peer.id, key);
      if (context.mounted) Navigator.of(context).pop();
    }

    return SafeArea(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            SparkSpacing.xl,
            0,
            SparkSpacing.xl,
            SparkSpacing.xl,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(l10n.routePickerTitle(current.name), style: text.titleLarge),
              const SizedBox(height: 4),
              Text(
                l10n.routePinHint,
                style: text.bodySmall?.copyWith(color: palette.textTertiary),
              ),
              const SizedBox(height: SparkSpacing.lg),
              _RouteTile(
                selected: pinned == null,
                title: l10n.routeAuto,
                subtitle: l10n.routeAutoHint,
                icon: Icons.auto_awesome_rounded,
                onTap: () => choose(null),
              ),
              for (final route in routes) ...[
                const SizedBox(height: SparkSpacing.xs),
                _RouteTile(
                  selected: pinned != null && _key(pinned) == _key(route),
                  title: linkKindLabel(l10n, route.kind),
                  subtitle: [
                    route.address,
                    if (route.interface != null && route.interface!.isNotEmpty)
                      route.interface!,
                    route.note == 'unreachable'
                        ? l10n.recommendUnreachable
                        : routeMeasureLabel(
                            l10n,
                            mbps: route.mbps,
                            rttMs: route.rttMs,
                          ),
                  ].join(' · '),
                  trailing: route.recommended
                      ? RecommendationBadge(
                          recommendation: RouteRecommendation(
                            route: _key(route),
                            address: route.address,
                            kind: route.kind,
                            score: route.score,
                            reason: 'best',
                            measured: route.measured,
                            fastest: route.fastest,
                            mostStable: route.mostStable,
                            pinned: route.pinned,
                            routeCount: routes.length,
                            mbps: route.mbps,
                            rttMs: route.rttMs,
                          ),
                        )
                      : null,
                  icon: linkKindIcon(route.kind),
                  onTap: () => choose(_key(route)),
                ),
              ],
              if (routes.isEmpty) ...[
                const SizedBox(height: SparkSpacing.sm),
                Text(
                  l10n.connectionLinkEmpty,
                  style: text.labelSmall?.copyWith(color: palette.textTertiary),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _RouteTile extends StatelessWidget {
  const _RouteTile({
    required this.selected,
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.onTap,
    this.trailing,
  });

  final bool selected;
  final String title;
  final String subtitle;
  final IconData icon;
  final VoidCallback onTap;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final palette = SparkPalette.of(context);
    final text = Theme.of(context).textTheme;
    return InkWell(
      borderRadius: BorderRadius.circular(SparkRadii.md),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: SparkSpacing.md,
          vertical: SparkSpacing.md,
        ),
        decoration: BoxDecoration(
          color: selected ? palette.brandSoft : palette.surfaceSunken,
          borderRadius: BorderRadius.circular(SparkRadii.md),
          border: Border.all(
            color: selected
                ? palette.accent.withValues(alpha: 0.45)
                : palette.border,
          ),
        ),
        child: Row(
          children: [
            Icon(
              icon,
              size: 20,
              color: selected ? palette.brand : palette.textSecondary,
            ),
            const SizedBox(width: SparkSpacing.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    style: text.titleSmall?.copyWith(
                      color: selected ? palette.brand : palette.textPrimary,
                    ),
                  ),
                  Text(
                    subtitle,
                    style: text.labelSmall?.copyWith(
                      color: palette.textTertiary,
                    ),
                  ),
                ],
              ),
            ),
            if (trailing != null) ...[
              const SizedBox(width: SparkSpacing.sm),
              trailing!,
            ],
            const SizedBox(width: SparkSpacing.sm),
            Icon(
              selected
                  ? Icons.radio_button_checked_rounded
                  : Icons.radio_button_unchecked_rounded,
              size: 19,
              color: selected ? palette.brand : palette.textTertiary,
            ),
          ],
        ),
      ),
    );
  }
}
