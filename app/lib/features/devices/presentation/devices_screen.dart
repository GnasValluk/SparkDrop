import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:meshgate/core/bridge/models.dart';
import 'package:meshgate/core/state/node_state.dart';
import 'package:meshgate/core/theme/tokens.dart';
import 'package:meshgate/core/utils/formatters.dart';
import 'package:meshgate/core/widgets/empty_state.dart';
import 'package:meshgate/core/widgets/mesh_card.dart';
import 'package:meshgate/core/widgets/section_header.dart';
import 'package:meshgate/features/devices/widgets/pair_dialog.dart';
import 'package:meshgate/l10n/generated/app_localizations.dart';

class DevicesScreen extends ConsumerWidget {
  const DevicesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final snapshot = ref.watch(nodeProvider).snapshot;
    final trusted = snapshot.trustedPeers;
    final recent = snapshot.recentPeers;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(MeshSpacing.xxxl),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1120),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              PageHeader(
                title: l10n.devicesTitle,
                subtitle: l10n.devicesSubtitle,
                trailing: FilledButton.icon(
                  onPressed: () => PairDeviceDialog.show(context),
                  icon: const Icon(Icons.qr_code_2_rounded, size: 18),
                  label: Text(l10n.pairDevice),
                ),
              ),
              const SizedBox(height: MeshSpacing.xxxl),
              SectionHeader(
                title: l10n.trustedDevices,
                subtitle: l10n.itemsCount(trusted.length),
              ),
              const SizedBox(height: MeshSpacing.md),
              if (trusted.isEmpty)
                EmptyState(
                  icon: Icons.verified_user_outlined,
                  title: l10n.noDevicesTitle,
                  body: l10n.noDevicesBody,
                )
              else
                MeshCard(
                  padding: const EdgeInsets.symmetric(
                    horizontal: MeshSpacing.lg,
                  ),
                  liftOnHover: false,
                  child: Column(
                    children: [
                      for (var i = 0; i < trusted.length; i++) ...[
                        _DeviceRow(device: trusted[i], l10n: l10n),
                        if (i != trusted.length - 1) const Divider(height: 1),
                      ],
                    ],
                  ),
                ).animate().fadeIn(duration: 320.ms),
              const SizedBox(height: MeshSpacing.xxxl),
              SectionHeader(
                title: l10n.seenRecently,
                subtitle: l10n.itemsCount(recent.length),
              ),
              const SizedBox(height: MeshSpacing.md),
              if (recent.isEmpty)
                EmptyState(
                  icon: Icons.radar_rounded,
                  title: l10n.noDevicesTitle,
                  body: l10n.noDevicesBody,
                )
              else
                MeshCard(
                  padding: const EdgeInsets.symmetric(
                    horizontal: MeshSpacing.lg,
                  ),
                  liftOnHover: false,
                  child: Column(
                    children: [
                      for (var i = 0; i < recent.length; i++) ...[
                        _DeviceRow(device: recent[i], l10n: l10n),
                        if (i != recent.length - 1) const Divider(height: 1),
                      ],
                    ],
                  ),
                ).animate().fadeIn(duration: 320.ms, delay: 60.ms),
              const SizedBox(height: MeshSpacing.huge),
            ],
          ),
        ),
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
    final palette = MeshPalette.of(context);
    final text = Theme.of(context).textTheme;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: MeshSpacing.md),
      child: Row(
        children: [
          Container(
            width: 46,
            height: 46,
            decoration: BoxDecoration(
              gradient: MeshGradients.aurora,
              borderRadius: BorderRadius.circular(MeshRadii.md),
            ),
            child: Icon(device.icon, color: Colors.white, size: 22),
          ),
          const SizedBox(width: MeshSpacing.md),
          Expanded(
            child: Column(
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
                    if (device.trusted) ...[
                      const SizedBox(width: 6),
                      Icon(
                        Icons.verified_user_rounded,
                        size: 14,
                        color: palette.success,
                      ),
                    ],
                    if (device.online) ...[
                      const SizedBox(width: 6),
                      Container(
                        width: 6,
                        height: 6,
                        decoration: BoxDecoration(
                          color: palette.success,
                          shape: BoxShape.circle,
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  '${platformLabel(device.platform)} · ${device.ip}',
                  style: text.bodySmall?.copyWith(color: palette.textTertiary),
                ),
              ],
            ),
          ),
          if (MediaQuery.sizeOf(context).width > 720)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: palette.surfaceSunken,
                borderRadius: BorderRadius.circular(MeshRadii.xs),
                border: Border.all(color: palette.border),
              ),
              child: Text(
                shortFingerprint(device.fingerprint ?? ''),
                style: MeshType.mono(size: 10, color: palette.textTertiary),
              ),
            ),
          const SizedBox(width: MeshSpacing.sm),
          if (device.trusted)
            PopupMenuButton<String>(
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
          else
            Padding(
              padding: const EdgeInsets.only(right: MeshSpacing.sm),
              child: Text(
                device.source,
                style: MeshType.mono(
                  size: 10,
                  color: palette.textTertiary,
                ),
              ),
            ),
        ],
      ),
    );
  }
}
