import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:sparkdrop/core/bridge/models.dart';
import 'package:sparkdrop/core/state/node_state.dart';
import 'package:sparkdrop/core/theme/tokens.dart';
import 'package:sparkdrop/core/utils/formatters.dart';
import 'package:sparkdrop/core/widgets/device_status.dart';
import 'package:sparkdrop/core/widgets/empty_state.dart';
import 'package:sparkdrop/core/widgets/link_badge.dart';
import 'package:sparkdrop/core/widgets/motion_enter.dart';
import 'package:sparkdrop/core/widgets/page_scroll.dart';
import 'package:sparkdrop/core/widgets/section_header.dart';
import 'package:sparkdrop/core/widgets/spark_card.dart';
import 'package:sparkdrop/features/connection/widgets/route_picker_sheet.dart';
import 'package:sparkdrop/features/devices/widgets/pair_dialog.dart';
import 'package:sparkdrop/features/diagnostics/widgets/peer_probe_sheet.dart';
import 'package:sparkdrop/l10n/generated/app_localizations.dart';

class DevicesScreen extends ConsumerWidget {
  const DevicesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final palette = SparkPalette.of(context);
    final text = Theme.of(context).textTheme;
    final snapshot = ref.watch(nodeProvider).snapshot;
    final online = snapshot.peers.where((peer) => peer.online).toList();
    final offline = snapshot.peers.where((peer) => !peer.online).toList();
    final empty = snapshot.peers.isEmpty;

    return PageScroll(
      header: PageHeader(
        title: l10n.trustedTitle,
        subtitle: l10n.devicesRowHint,
        trailing: Wrap(
          spacing: SparkSpacing.sm,
          runSpacing: SparkSpacing.sm,
          children: [
            OutlinedButton.icon(
              onPressed: () => context.push('/connection'),
              icon: const Icon(Icons.hub_rounded, size: 18),
              label: Text(l10n.connectionCenter),
            ),
            FilledButton.icon(
              onPressed: () => PairDeviceDialog.show(context),
              icon: const Icon(Icons.qr_code_2_rounded, size: 18),
              label: Text(l10n.pairDevice),
            ),
          ],
        ),
      ),
      child: empty
          ? EmptyState(
              icon: Icons.verified_user_outlined,
              title: l10n.noDevicesTitle,
              body: l10n.noDevicesBody,
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SectionHeader(
                  title: l10n.onlineDevices,
                  subtitle: l10n.itemsCount(online.length),
                ),
                const SizedBox(height: SparkSpacing.md),
                if (online.isEmpty)
                  Text(
                    l10n.noOnlineDevicesBody,
                    style: text.bodySmall?.copyWith(
                      color: palette.textTertiary,
                    ),
                  )
                else
                  enterAnimated(
                    context,
                    SparkCard(
                      padding: const EdgeInsets.symmetric(
                        horizontal: SparkSpacing.lg,
                      ),
                      liftOnHover: false,
                      child: Column(
                        children: [
                          for (var i = 0; i < online.length; i++) ...[
                            _DeviceRow(device: online[i], l10n: l10n),
                            if (i != online.length - 1)
                              const Divider(height: 1),
                          ],
                        ],
                      ),
                    ),
                  ),
                if (offline.isNotEmpty) ...[
                  const SizedBox(height: SparkSpacing.xxxl),
                  SectionHeader(
                    title: l10n.knownDevices,
                    subtitle: l10n.itemsCount(offline.length),
                  ),
                  const SizedBox(height: SparkSpacing.md),
                  enterAnimated(
                    context,
                    SparkCard(
                      padding: const EdgeInsets.symmetric(
                        horizontal: SparkSpacing.lg,
                      ),
                      liftOnHover: false,
                      child: Column(
                        children: [
                          for (var i = 0; i < offline.length; i++) ...[
                            _DeviceRow(device: offline[i], l10n: l10n),
                            if (i != offline.length - 1)
                              const Divider(height: 1),
                          ],
                        ],
                      ),
                    ),
                    index: 1,
                  ),
                ],
              ],
            ),
    );
  }
}

class _TrustTag extends StatelessWidget {
  const _TrustTag({
    required this.label,
    required this.icon,
    required this.color,
  });

  final String label;
  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: SparkSpacing.sm,
        vertical: 2,
      ),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(SparkRadii.pill),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: SparkSizes.iconXs, color: color),
          const SizedBox(width: SparkSpacing.xs),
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

class _DeviceRow extends ConsumerWidget {
  const _DeviceRow({required this.device, required this.l10n});

  final PeerDevice device;
  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = SparkPalette.of(context);
    final text = Theme.of(context).textTheme;

    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 600;

        final avatar = Opacity(
          opacity: device.online ? 1 : 0.55,
          child: Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: palette.surfaceSunken,
              borderRadius: BorderRadius.circular(SparkRadii.md),
              border: Border.all(color: palette.border),
            ),
            child: Icon(device.icon, color: palette.textSecondary, size: 20),
          ),
        );

        final copy = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Flexible(
                  child: Text(
                    device.name,
                    style: text.titleSmall,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (device.trusted && wide) ...[
                  const SizedBox(width: 5),
                  Icon(
                    Icons.verified_user_rounded,
                    size: 13,
                    color: palette.success,
                  ),
                ],
                const SizedBox(width: 6),
                DeviceStatusPill(
                  online: device.online,
                  onlineLabel: l10n.online,
                  offlineLabel: l10n.offline,
                ),
              ],
            ),
            const SizedBox(height: 2),
            Text(
              [
                platformLabel(device.platform),
                device.ip,
                if (device.version.isNotEmpty) 'v${device.version}',
              ].join(' · '),
              style: text.bodySmall?.copyWith(color: palette.textTertiary),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            if (!device.online &&
                lastSeenLabel(l10n, device.lastSeen).isNotEmpty) ...[
              const SizedBox(height: 1),
              Text(
                lastSeenLabel(l10n, device.lastSeen),
                style: text.labelSmall?.copyWith(color: palette.textTertiary),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ],
            if (device.addresses.isNotEmpty) ...[
              const SizedBox(height: 5),
              Wrap(
                spacing: SparkSpacing.xs,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  for (final address in device.addresses)
                    LinkChip(
                      kind: address.kind,
                      mbps: address.mbps,
                      rttMs: address.rttMs,
                      highlighted: address.recommended || address.pinned,
                      dense: true,
                    ),
                  if (device.recommendation != null)
                    RecommendationBadge(
                      recommendation: device.recommendation!,
                      showReason: device.hasRoutes,
                    ),
                ],
              ),
            ],
            const SizedBox(height: SparkSpacing.xs),
            Wrap(
              spacing: SparkSpacing.xs,
              runSpacing: SparkSpacing.xs,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (device.trusted)
                  _TrustTag(
                    label: l10n.trusted,
                    icon: Icons.verified_user_rounded,
                    color: palette.success,
                  )
                else ...[
                  _TrustTag(
                    label: l10n.unpairedLabel,
                    icon: Icons.link_off_rounded,
                    color: palette.warning,
                  ),
                  TextButton.icon(
                    onPressed: () => PairDeviceDialog.show(
                      context,
                      initialMode: PairMode.send,
                      initialAddress: device.address,
                    ),
                    style: TextButton.styleFrom(
                      minimumSize: Size.zero,
                      padding: const EdgeInsets.symmetric(
                        horizontal: SparkSpacing.sm,
                        vertical: SparkSpacing.xs,
                      ),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      visualDensity: VisualDensity.compact,
                    ),
                    icon: const Icon(
                      Icons.link_rounded,
                      size: SparkSizes.iconSm,
                    ),
                    label: Text(l10n.pairNow),
                  ),
                ],
              ],
            ),
          ],
        );

        final menu = device.trusted
            ? PopupMenuButton<String>(
                icon: const Icon(Icons.more_horiz_rounded, size: 20),
                tooltip: '',
                onSelected: (value) {
                  if (value == 'forget') {
                    ref.read(nodeProvider.notifier).forget(device.id);
                  }
                },
                itemBuilder: (context) => [
                  PopupMenuItem(
                    value: 'forget',
                    child: Text(
                      l10n.forgetDevice,
                      style: TextStyle(color: palette.danger),
                    ),
                  ),
                ],
              )
            : null;

        final actions = <Widget>[
          if (device.hasRoutes)
            IconButton(
              tooltip: l10n.routeChange,
              onPressed: () => RoutePickerSheet.show(context, device),
              icon: const Icon(Icons.alt_route_rounded, size: 18),
            ),
          if (device.online)
            IconButton(
              tooltip: l10n.measureLink,
              onPressed: () => PeerProbeSheet.show(context, device),
              icon: const Icon(Icons.speed_rounded, size: 18),
            ),
          ?menu,
        ];

        final padding = const EdgeInsets.symmetric(vertical: SparkSpacing.md);
        if (!wide) {
          return Padding(
            padding: padding,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    avatar,
                    const SizedBox(width: SparkSpacing.md),
                    Expanded(child: copy),
                  ],
                ),
                if (actions.isNotEmpty) ...[
                  const SizedBox(height: SparkSpacing.xs),
                  Align(
                    alignment: Alignment.centerRight,
                    child: Wrap(spacing: SparkSpacing.xs, children: actions),
                  ),
                ],
              ],
            ),
          );
        }

        return Padding(
          padding: padding,
          child: Row(
            children: [
              avatar,
              const SizedBox(width: SparkSpacing.md),
              Expanded(child: copy),
              if (device.fingerprint?.isNotEmpty ?? false) ...[
                const SizedBox(width: SparkSpacing.md),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: palette.surfaceSunken,
                    borderRadius: BorderRadius.circular(SparkRadii.xs),
                    border: Border.all(color: palette.border),
                  ),
                  child: Text(
                    shortFingerprint(device.fingerprint!),
                    style: SparkType.mono(
                      size: 10,
                      color: palette.textTertiary,
                    ),
                  ),
                ),
              ],
              if (actions.isNotEmpty) ...[
                const SizedBox(width: SparkSpacing.xs),
                Wrap(spacing: SparkSpacing.xs, children: actions),
              ],
            ],
          ),
        );
      },
    );
  }
}
