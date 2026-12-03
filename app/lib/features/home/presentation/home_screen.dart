import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:sparkdrop/core/bridge/models.dart';
import 'package:sparkdrop/core/bridge/node_service.dart';
import 'package:sparkdrop/core/state/app_state.dart';
import 'package:sparkdrop/core/state/node_state.dart';
import 'package:sparkdrop/core/theme/tokens.dart';
import 'package:sparkdrop/core/utils/formatters.dart';
import 'package:sparkdrop/core/widgets/drop_zone.dart';
import 'package:sparkdrop/core/widgets/empty_state.dart';
import 'package:sparkdrop/core/widgets/spark_card.dart';
import 'package:sparkdrop/core/widgets/spark_logo.dart';
import 'package:sparkdrop/core/widgets/radar_view.dart';
import 'package:sparkdrop/core/widgets/section_header.dart';
import 'package:sparkdrop/core/widgets/status_pill.dart';
import 'package:sparkdrop/features/devices/widgets/pair_dialog.dart';
import 'package:sparkdrop/features/home/widgets/device_card.dart';
import 'package:sparkdrop/features/transfers/widgets/transfer_card.dart';
import 'package:sparkdrop/l10n/generated/app_localizations.dart';

class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final palette = SparkPalette.of(context);
    final locale = ref.watch(localeProvider);
    final node = ref.watch(nodeProvider);
    final snapshot = node.snapshot;
    final status = snapshot.status;
    final text = Theme.of(context).textTheme;
    final active = snapshot.transfers.where((item) => item.active).toList();

    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 980;
        return SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(
            wide ? SparkSpacing.xxxl : SparkSpacing.lg,
            wide ? SparkSpacing.xxxl : SparkSpacing.xl,
            wide ? SparkSpacing.xxxl : SparkSpacing.lg,
            SparkSpacing.huge,
          ),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                maxWidth: SparkSpacing.maxContent,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              greetingFor(
                                DateTime.now(),
                                vietnamese: locale.languageCode == 'vi',
                              ),
                              style: wide
                                  ? text.headlineLarge
                                  : text.headlineMedium,
                            ),
                            const SizedBox(height: 6),
                            Row(
                              children: [
                                PulseDot(
                                  color: snapshot.running
                                      ? palette.success
                                      : palette.warning,
                                  size: 7,
                                ),
                                const SizedBox(width: 8),
                                Flexible(
                                  child: Text(
                                    l10n.homeSubtitle(
                                      status == null
                                          ? 'SparkDrop'
                                          : '${status.name} · :${status.port}',
                                    ),
                                    style: text.bodyMedium?.copyWith(
                                      color: palette.textSecondary,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      if (wide)
                        OutlinedButton.icon(
                          onPressed: () => _pair(context, PairMode.send),
                          icon: const Icon(Icons.link_rounded, size: 18),
                          label: Text(l10n.manualConnect),
                        )
                      else
                        IconButton(
                          tooltip: l10n.manualConnect,
                          onPressed: () => _pair(context, PairMode.send),
                          icon: const Icon(Icons.link_rounded),
                        ),
                    ],
                  ),
                  if (node.error != null) ...[
                    const SizedBox(height: SparkSpacing.md),
                    _ErrorBanner(
                      message: node.error!,
                      onRetry: () => ref.read(nodeProvider.notifier).refresh(),
                    ),
                  ],
                  if (snapshot.offers.isNotEmpty) ...[
                    const SizedBox(height: SparkSpacing.lg),
                    _OfferBanner(offers: snapshot.offers),
                  ],
                  SizedBox(height: wide ? SparkSpacing.xxxl : SparkSpacing.xxl),
                  if (wide)
                    SizedBox(
                      height: 320,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(
                            flex: 3,
                            child: _RadarCard(
                              l10n: l10n,
                              deviceCount: snapshot.peers.length,
                            ),
                          ),
                          const SizedBox(width: SparkSpacing.xl),
                          Expanded(
                            flex: 2,
                            child: _buildDropZone(context, l10n),
                          ),
                        ],
                      ),
                    )
                  else ...[
                    _RadarCard(l10n: l10n, deviceCount: snapshot.peers.length),
                    const SizedBox(height: SparkSpacing.lg),
                    _buildDropZone(context, l10n),
                  ],
                  const SizedBox(height: SparkSpacing.huge),
                  SectionHeader(
                    title: l10n.nearbyTitle,
                    subtitle: l10n.nearbyCount(snapshot.peers.length),
                    trailing: TextButton.icon(
                      onPressed: () =>
                          ref.read(nodeProvider.notifier).refresh(),
                      icon: const Icon(Icons.refresh_rounded, size: 16),
                      label: Text(l10n.refresh),
                    ),
                  ),
                  const SizedBox(height: SparkSpacing.lg),
                  if (snapshot.peers.isEmpty)
                    EmptyState(
                      icon: Icons.radar_rounded,
                      title: l10n.noDevicesTitle,
                      body: l10n.noDevicesBody,
                    )
                  else
                    _DeviceGrid(devices: snapshot.peers),
                  const SizedBox(height: SparkSpacing.huge),
                  SectionHeader(
                    title: l10n.activeTransfers,
                    trailing: TextButton(
                      onPressed: () => context.go('/transfers'),
                      child: Text(l10n.viewAll),
                    ),
                  ),
                  const SizedBox(height: SparkSpacing.md),
                  if (active.isEmpty)
                    EmptyState(
                      icon: Icons.check_rounded,
                      title: l10n.noTransfersTitle,
                      body: l10n.noTransfersBody,
                    )
                  else
                    for (final transfer in active.take(2))
                      Padding(
                        padding: const EdgeInsets.only(bottom: SparkSpacing.md),
                        child: TransferCard(
                          transfer: transfer,
                          expanded: false,
                          pausedLabel: l10n.paused,
                          etaLabel: l10n.eta,
                          onPause: () =>
                              ref.read(nodeProvider.notifier).pause(transfer),
                          onTap: () => context.go('/transfers'),
                        ),
                      ).animate().fadeIn(duration: 360.ms).slideY(begin: 0.04),
                  const SizedBox(height: SparkSpacing.huge),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildDropZone(BuildContext context, AppLocalizations l10n) {
    return Builder(
      builder: (context) => DropZone(
        height: 320,
        title: l10n.dropTitle,
        subtitle: l10n.dropSubtitle,
        chooseFilesLabel: l10n.chooseFiles,
        chooseFolderLabel: l10n.chooseFolder,
        onChooseFiles: () => _pickAndSend(context, folders: false),
        onChooseFolder: () => _pickAndSend(context, folders: true),
      ),
    );
  }

  Future<void> _pickAndSend(
    BuildContext context, {
    required bool folders,
  }) async {
    List<String> paths;
    try {
      paths = await NodeService.instance.pickPaths(
        folders: folders,
        multiple: !folders,
      );
    } catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('$error'), width: 520));
      }
      return;
    }
    if (paths.isEmpty || !context.mounted) return;
    final peer = await showDialog<String>(
      context: context,
      builder: (context) => const _SelectPeerDialog(),
    );
    if (peer == null || !context.mounted) return;
    final encoded = Uri.encodeComponent(jsonEncode(paths));
    context.push('/send?device=${Uri.encodeComponent(peer)}&paths=$encoded');
  }

  Future<void> _pair(BuildContext context, PairMode mode) async {
    await PairDeviceDialog.show(context, initialMode: mode);
  }
}

class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final palette = SparkPalette.of(context);
    return SparkCard(
      padding: const EdgeInsets.all(SparkSpacing.md),
      liftOnHover: false,
      borderColor: palette.danger.withValues(alpha: 0.4),
      child: Row(
        children: [
          Icon(Icons.error_outline_rounded, color: palette.danger, size: 18),
          const SizedBox(width: SparkSpacing.sm),
          Expanded(
            child: Text(
              message,
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(color: palette.danger),
            ),
          ),
          TextButton(onPressed: onRetry, child: const Text('Retry')),
        ],
      ),
    );
  }
}

class _OfferBanner extends ConsumerWidget {
  const _OfferBanner({required this.offers});

  final List<IncomingOffer> offers;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final palette = SparkPalette.of(context);
    return Column(
      children: [
        for (final offer in offers)
          Padding(
            padding: const EdgeInsets.only(bottom: SparkSpacing.sm),
            child: SparkCard(
              padding: const EdgeInsets.all(SparkSpacing.md),
              liftOnHover: false,
              borderColor: palette.accent.withValues(alpha: 0.35),
              child: Row(
                children: [
                  Icon(Icons.download_rounded, color: palette.accentText),
                  const SizedBox(width: SparkSpacing.md),
                  Expanded(
                    child: Text(
                      l10n.offerBody(
                        offer.name,
                        offer.items,
                        formatBytes(offer.bytes),
                      ),
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                  ),
                  TextButton(
                    onPressed: () => ref
                        .read(nodeProvider.notifier)
                        .respondOffer(offer, false),
                    child: Text(l10n.cancel),
                  ),
                  FilledButton(
                    onPressed: () => ref
                        .read(nodeProvider.notifier)
                        .respondOffer(offer, true),
                    child: Text(l10n.accept),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class _SelectPeerDialog extends ConsumerWidget {
  const _SelectPeerDialog();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final peers = ref.watch(nodeProvider).snapshot.peers.where((p) => p.online);
    return AlertDialog(
      title: Text(l10n.destination),
      content: SizedBox(
        width: 380,
        child: peers.isEmpty
            ? Text(l10n.noDevicesBody)
            : Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final peer in peers)
                    ListTile(
                      leading: Icon(peer.icon),
                      title: Text(peer.name),
                      subtitle: Text('${peer.platform} · ${peer.ip}'),
                      onTap: () => Navigator.of(context).pop(peer.id),
                    ),
                ],
              ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.cancel),
        ),
      ],
    );
  }
}

class _RadarCard extends StatelessWidget {
  const _RadarCard({required this.l10n, required this.deviceCount});

  final AppLocalizations l10n;
  final int deviceCount;

  @override
  Widget build(BuildContext context) {
    final palette = SparkPalette.of(context);
    final text = Theme.of(context).textTheme;

    return SparkCard(
      padding: EdgeInsets.zero,
      clip: true,
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: palette.isDark
            ? [SparkColors.orange950.withValues(alpha: 0.85), palette.surface]
            : [
                SparkColors.orange800,
                SparkColors.orange600,
                SparkColors.orange500,
              ],
        stops: palette.isDark ? null : const [0, 0.62, 1],
      ),
      borderColor: palette.accent.withValues(alpha: 0.16),
      child: SizedBox(
        height: 320,
        child: Stack(
          children: [
            Positioned.fill(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final size = math.min(
                    280.0,
                    math.min(constraints.maxWidth, constraints.maxHeight) *
                        0.92,
                  );
                  return Center(
                    child: RadarView(size: size, deviceCount: deviceCount),
                  );
                },
              ),
            ),
            Positioned(
              top: SparkSpacing.lg,
              left: SparkSpacing.lg,
              child: StatusPill(
                label: l10n.radarScanning,
                pulse: true,
                dense: true,
                color: palette.isDark ? palette.accentText : Colors.white,
              ),
            ),
            Positioned(
              top: SparkSpacing.lg,
              right: SparkSpacing.lg,
              child: Opacity(
                opacity: palette.isDark ? 0.9 : 0.7,
                child: const SparkLogo(size: 30),
              ),
            ),
            Positioned(
              left: SparkSpacing.xl,
              right: SparkSpacing.xl,
              bottom: SparkSpacing.xl,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        l10n.radarFound(deviceCount),
                        style: text.titleMedium?.copyWith(
                          color: palette.isDark
                              ? palette.textPrimary
                              : Colors.white,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'mDNS · UDP 47201',
                        style: SparkType.mono(
                          size: 11,
                          color: palette.isDark
                              ? palette.textTertiary
                              : Colors.white.withValues(alpha: 0.62),
                        ),
                      ),
                    ],
                  ),
                  const Spacer(),
                  Icon(
                    Icons.graphic_eq_rounded,
                    color: palette.isDark
                        ? palette.accent
                        : Colors.white.withValues(alpha: 0.8),
                    size: 22,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    ).animate().fadeIn(duration: 420.ms).slideY(begin: 0.03);
  }
}

class _DeviceGrid extends StatelessWidget {
  const _DeviceGrid({required this.devices});

  final List<PeerDevice> devices;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final columns = width >= 1150
            ? 4
            : width >= 860
            ? 3
            : width >= 560
            ? 2
            : 1;
        return GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: devices.length,
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: columns,
            crossAxisSpacing: SparkSpacing.lg,
            mainAxisSpacing: SparkSpacing.lg,
            mainAxisExtent: 168,
          ),
          itemBuilder: (context, index) {
            final device = devices[index];
            return DeviceCard(
                  device: device,
                  trustedLabel: l10n.trusted,
                  newLabel: l10n.newDevice,
                  sendLabel: l10n.send,
                  onSend: () => context.push('/send?device=${device.id}'),
                )
                .animate()
                .fadeIn(
                  duration: 360.ms,
                  delay: (40 * index).ms,
                  curve: SparkMotion.standard,
                )
                .slideY(
                  begin: 0.06,
                  end: 0,
                  duration: 360.ms,
                  delay: (40 * index).ms,
                  curve: SparkMotion.emphasized,
                );
          },
        );
      },
    );
  }
}
