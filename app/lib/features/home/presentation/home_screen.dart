import 'dart:convert';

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
import 'package:sparkdrop/core/widgets/page_scroll.dart';
import 'package:sparkdrop/core/widgets/path_input.dart';
import 'package:sparkdrop/core/widgets/section_header.dart';
import 'package:sparkdrop/core/widgets/spark_card.dart';
import 'package:sparkdrop/features/devices/widgets/pair_dialog.dart';
import 'package:sparkdrop/features/home/widgets/device_card.dart';
import 'package:sparkdrop/features/transfers/widgets/transfer_card.dart';
import 'package:sparkdrop/l10n/generated/app_localizations.dart';

class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final locale = ref.watch(localeProvider);
    final node = ref.watch(nodeProvider);
    final snapshot = node.snapshot;
    final status = snapshot.status;
    final active = snapshot.transfers.where((item) => item.active).toList();

    return PageScroll(
      header: PageHeader(
        title: greetingFor(
          DateTime.now(),
          vietnamese: locale.languageCode == 'vi',
        ),
        subtitle: l10n.homeSubtitle(
          status == null ? 'SparkDrop' : '${status.name} · :${status.port}',
        ),
        trailing: OutlinedButton.icon(
          onPressed: () => _pair(context, PairMode.send),
          icon: const Icon(Icons.link_rounded, size: 18),
          label: Text(l10n.manualConnect),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (node.error != null) ...[
            _ErrorBanner(
              message: node.error!,
              retryLabel: l10n.refresh,
              onRetry: () => ref.read(nodeProvider.notifier).refresh(),
            ),
            const SizedBox(height: SparkSpacing.lg),
          ],
          if (snapshot.offers.isNotEmpty) ...[
            _OfferBanner(offers: snapshot.offers),
            const SizedBox(height: SparkSpacing.lg),
          ],
          DropZone(
            title: l10n.dropTitle,
            subtitle: l10n.dropSubtitle,
            chooseFilesLabel: l10n.chooseFiles,
            chooseFolderLabel: l10n.chooseFolder,
            pasteLabel: l10n.pastePathTitle,
            onChooseFiles: () => _pickAndSend(context, folders: false),
            onChooseFolder: () => _pickAndSend(context, folders: true),
            onPaste: () => _pasteAndSend(context),
          ),
          const SizedBox(height: SparkSpacing.xxxl),
          SectionHeader(
            title: l10n.nearbyTitle,
            subtitle: l10n.nearbyCount(snapshot.peers.length),
            trailing: TextButton.icon(
              onPressed: () => ref.read(nodeProvider.notifier).refresh(),
              icon: const Icon(Icons.refresh_rounded, size: 16),
              label: Text(l10n.refresh),
            ),
          ),
          const SizedBox(height: SparkSpacing.md),
          if (snapshot.peers.isEmpty)
            EmptyState(
              icon: Icons.radar_rounded,
              title: l10n.noDevicesTitle,
              body: l10n.noDevicesBody,
              dense: true,
            )
          else
            _DeviceGrid(devices: snapshot.peers),
          if (active.isNotEmpty) ...[
            const SizedBox(height: SparkSpacing.xxxl),
            SectionHeader(
              title: l10n.activeTransfers,
              trailing: TextButton(
                onPressed: () => context.go('/transfers'),
                child: Text(l10n.viewAll),
              ),
            ),
            const SizedBox(height: SparkSpacing.md),
            for (final transfer in active.take(3))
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
                  )
                  .animate()
                  .fadeIn(duration: 240.ms, curve: SparkMotion.standard)
                  .slideY(begin: 0.03, duration: 240.ms),
          ],
        ],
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
    await _sendPaths(context, paths);
  }

  Future<void> _pasteAndSend(BuildContext context) async {
    final paths = await PathPasteDialog.show(context);
    if (paths.isEmpty || !context.mounted) return;
    await _sendPaths(context, paths);
  }

  Future<void> _sendPaths(BuildContext context, List<String> paths) async {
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
  const _ErrorBanner({
    required this.message,
    required this.retryLabel,
    required this.onRetry,
  });

  final String message;
  final String retryLabel;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final palette = SparkPalette.of(context);
    return SparkCard(
      padding: const EdgeInsets.all(SparkSpacing.md),
      liftOnHover: false,
      borderColor: palette.danger.withValues(alpha: 0.35),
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
          TextButton(onPressed: onRetry, child: Text(retryLabel)),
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
              padding: const EdgeInsets.all(SparkSpacing.lg),
              liftOnHover: false,
              borderColor: palette.borderStrong,
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final compact = constraints.maxWidth < 560;
                  final copy = Row(
                    children: [
                      Icon(
                        Icons.download_rounded,
                        color: palette.textSecondary,
                        size: 20,
                      ),
                      const SizedBox(width: SparkSpacing.md),
                      Expanded(
                        child: Text(
                          offer.peerName.isEmpty
                              ? l10n.offerBody(
                                  offer.name,
                                  offer.items,
                                  formatBytes(offer.bytes),
                                )
                              : l10n.offerFromBody(
                                  offer.peerName,
                                  offer.name,
                                  offer.items,
                                  formatBytes(offer.bytes),
                                ),
                          style: Theme.of(context).textTheme.bodyMedium,
                        ),
                      ),
                    ],
                  );
                  final actions = Wrap(
                    spacing: SparkSpacing.sm,
                    alignment: WrapAlignment.end,
                    children: [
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
                  );
                  if (compact) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        copy,
                        const SizedBox(height: SparkSpacing.md),
                        actions,
                      ],
                    );
                  }
                  return Row(
                    children: [
                      Expanded(child: copy),
                      const SizedBox(width: SparkSpacing.md),
                      actions,
                    ],
                  );
                },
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
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 380),
        child: peers.isEmpty
            ? Text(l10n.noDevicesBody)
            : SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final peer in peers)
                      ListTile(
                        leading: Icon(peer.icon, size: 20),
                        title: Text(peer.name),
                        subtitle: Text('${peer.platform} · ${peer.ip}'),
                        onTap: () => Navigator.of(context).pop(peer.id),
                      ),
                  ],
                ),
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

class _DeviceGrid extends StatelessWidget {
  const _DeviceGrid({required this.devices});

  final List<PeerDevice> devices;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final columns = width >= 980
            ? 3
            : width >= 640
            ? 2
            : 1;
        final gap = SparkSpacing.lg;
        final cardWidth = (width - gap * (columns - 1)) / columns;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            for (var index = 0; index < devices.length; index++)
              SizedBox(
                width: cardWidth,
                child:
                    DeviceCard(
                          device: devices[index],
                          trustedLabel: l10n.trusted,
                          newLabel: l10n.newDevice,
                          sendLabel: l10n.send,
                          onSend: () =>
                              context.push('/send?device=${devices[index].id}'),
                        )
                        .animate()
                        .fadeIn(
                          duration: 240.ms,
                          delay: (30 * index).ms,
                          curve: SparkMotion.standard,
                        )
                        .slideY(
                          begin: 0.04,
                          end: 0,
                          duration: 240.ms,
                          delay: (30 * index).ms,
                          curve: SparkMotion.emphasized,
                        ),
              ),
          ],
        );
      },
    );
  }
}
