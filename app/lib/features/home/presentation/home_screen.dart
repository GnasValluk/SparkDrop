import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:sparkdrop/core/bridge/models.dart';
import 'package:sparkdrop/core/bridge/node_service.dart';
import 'package:sparkdrop/core/state/node_state.dart';
import 'package:sparkdrop/core/theme/tokens.dart';
import 'package:sparkdrop/core/utils/formatters.dart';
import 'package:sparkdrop/core/widgets/device_status.dart';
import 'package:sparkdrop/core/widgets/drop_zone.dart';
import 'package:sparkdrop/core/widgets/empty_state.dart';
import 'package:sparkdrop/core/widgets/motion_enter.dart';
import 'package:sparkdrop/core/widgets/page_scroll.dart';
import 'package:sparkdrop/core/widgets/path_input.dart';
import 'package:sparkdrop/core/widgets/section_header.dart';
import 'package:sparkdrop/core/widgets/spark_card.dart';
import 'package:sparkdrop/core/widgets/spark_notice.dart';
import 'package:sparkdrop/features/devices/widgets/pair_dialog.dart';
import 'package:sparkdrop/features/diagnostics/widgets/peer_probe_sheet.dart';
import 'package:sparkdrop/features/home/widgets/device_card.dart';
import 'package:sparkdrop/features/transfers/widgets/transfer_card.dart';
import 'package:sparkdrop/l10n/generated/app_localizations.dart';

enum _HomeAction { manualConnect, connectionCenter, diagnostics }

class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final node = ref.watch(nodeProvider);
    final snapshot = node.snapshot;
    final status = snapshot.status;
    final active = snapshot.transfers.where((item) => item.active).toList();
    final onlinePeers = snapshot.peers.where((peer) => peer.online).toList();
    final offlinePeers = snapshot.peers.where((peer) => !peer.online).toList();

    return PageScroll(
      header: PageHeader(
        title: 'SparkDrop',
        subtitle: status == null
            ? l10n.networkScanning
            : '${status.name} · ${l10n.homeReady}',
        trailing: PopupMenuButton<_HomeAction>(
          tooltip: l10n.connectionCenter,
          onSelected: (action) {
            switch (action) {
              case _HomeAction.manualConnect:
                _pair(context, PairMode.send);
              case _HomeAction.connectionCenter:
                context.push('/connection');
              case _HomeAction.diagnostics:
                context.push('/diagnostics');
            }
          },
          itemBuilder: (context) => [
            PopupMenuItem(
              value: _HomeAction.manualConnect,
              child: ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.link_rounded, size: 20),
                title: Text(l10n.manualConnect),
              ),
            ),
            PopupMenuItem(
              value: _HomeAction.connectionCenter,
              child: ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.hub_rounded, size: 20),
                title: Text(l10n.connectionCenter),
              ),
            ),
            PopupMenuItem(
              value: _HomeAction.diagnostics,
              child: ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.monitor_heart_outlined, size: 20),
                title: Text(l10n.diagnostics),
              ),
            ),
          ],
          icon: const Icon(Icons.more_horiz_rounded),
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
            textLabel: l10n.textPath,
            pasteLabel: l10n.pastePath,
            onChooseFiles: () => _pickAndSend(context, ref, folders: false),
            onChooseFolder: () => _pickAndSend(context, ref, folders: true),
            onText: () => _enterPaths(context, ref),
            onPaste: () => _pasteAndSend(context, ref),
          ),
          const SizedBox(height: SparkSpacing.xxxl),
          SectionHeader(
            title: l10n.nearbyTitle,
            subtitle: l10n.devicesOnlineCount(
              onlinePeers.length,
              offlinePeers.length,
            ),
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
          else ...[
            if (onlinePeers.isEmpty)
              EmptyState(
                icon: Icons.wifi_tethering_off_rounded,
                title: l10n.noOnlineDevicesTitle,
                body: l10n.noOnlineDevicesBody,
                dense: true,
              )
            else
              _DeviceGrid(devices: onlinePeers),
            if (offlinePeers.isNotEmpty) ...[
              const SizedBox(height: SparkSpacing.xxl),
              SectionHeader(
                title: l10n.knownDevices,
                subtitle: l10n.itemsCount(offlinePeers.length),
              ),
              const SizedBox(height: SparkSpacing.md),
              _DeviceGrid(devices: offlinePeers),
            ],
          ],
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
              enterAnimated(
                context,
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
                ),
              ),
          ],
        ],
      ),
    );
  }

  Future<void> _pickAndSend(
    BuildContext context,
    WidgetRef ref, {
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
        showSparkNotice(
          context,
          message: '$error',
          kind: SparkNoticeKind.error,
        );
      }
      return;
    }
    if (paths.isEmpty || !context.mounted) return;
    await _sendPaths(context, ref, paths);
  }

  Future<void> _enterPaths(BuildContext context, WidgetRef ref) async {
    final paths = await PathTextDialog.show(context);
    if (paths.isEmpty || !context.mounted) return;
    await _sendPaths(context, ref, paths);
  }

  Future<void> _pasteAndSend(BuildContext context, WidgetRef ref) async {
    final paths = await readClipboardPaths();
    if (!context.mounted) return;
    if (paths.isEmpty) {
      showSparkNotice(
        context,
        message: AppLocalizations.of(context).pasteEmpty,
        kind: SparkNoticeKind.warning,
      );
      return;
    }
    await _sendPaths(context, ref, paths);
  }

  /// One tap after picking files: choose a device in a sheet and start.
  ///
  /// The dedicated send screen stays available for multi-device sends and
  /// advanced options, but the common path never leaves the home screen.
  Future<void> _sendPaths(
    BuildContext context,
    WidgetRef ref,
    List<String> paths,
  ) async {
    final choice = await showModalBottomSheet<_SendChoice>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (context) => _QuickSendSheet(paths: paths),
    );
    if (choice == null || !context.mounted) return;
    if (choice.advanced) {
      final encoded = Uri.encodeComponent(jsonEncode(paths));
      context.push('/send?paths=$encoded');
      return;
    }
    final peerId = choice.peerId;
    if (peerId == null) return;
    try {
      await ref.read(nodeProvider.notifier).send(peer: peerId, paths: paths);
      if (context.mounted) context.go('/transfers');
    } catch (error) {
      if (!context.mounted) return;
      showSparkNotice(context, message: '$error', kind: SparkNoticeKind.error);
    }
  }

  Future<void> _pair(BuildContext context, PairMode mode) async {
    await PairDeviceDialog.show(context, initialMode: mode);
  }
}

/// Result of the quick-send sheet.
class _SendChoice {
  const _SendChoice.peer(this.peerId) : advanced = false;
  const _SendChoice.advanced() : peerId = null, advanced = true;

  final String? peerId;
  final bool advanced;
}

class _QuickSendSheet extends ConsumerStatefulWidget {
  const _QuickSendSheet({required this.paths});

  final List<String> paths;

  @override
  ConsumerState<_QuickSendSheet> createState() => _QuickSendSheetState();
}

class _QuickSendSheetState extends ConsumerState<_QuickSendSheet> {
  /// Measured once: walking a folder on every rebuild would jank the sheet
  /// while the peer list polls.
  late final ({int bytes, int files}) _stats = _measure(widget.paths);

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final palette = SparkPalette.of(context);
    final text = Theme.of(context).textTheme;
    final peers = ref.watch(
      nodeProvider.select(
        (state) => state.snapshot.peers.where((peer) => peer.online).toList(),
      ),
    );

    return SafeArea(
      top: false,
      child: Center(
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
                Row(
                  children: [
                    Container(
                      width: 42,
                      height: 42,
                      decoration: BoxDecoration(
                        color: palette.brandSoft,
                        borderRadius: BorderRadius.circular(SparkRadii.md),
                      ),
                      child: Icon(
                        Icons.arrow_upward_rounded,
                        color: palette.primary,
                        size: 21,
                      ),
                    ),
                    const SizedBox(width: SparkSpacing.md),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(l10n.quickSendTitle, style: text.titleMedium),
                          const SizedBox(height: 2),
                          Text(
                            '${l10n.itemsCount(_stats.files)} · '
                            '${formatBytes(_stats.bytes)}',
                            style: text.bodySmall?.copyWith(
                              color: palette.textTertiary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: l10n.commonClose,
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.close_rounded, size: 20),
                    ),
                  ],
                ),
                const SizedBox(height: SparkSpacing.sm),
                Text(
                  l10n.quickSendHint,
                  style: text.bodySmall?.copyWith(color: palette.textSecondary),
                ),
                const SizedBox(height: SparkSpacing.md),
                if (peers.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      vertical: SparkSpacing.xl,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          l10n.quickSendEmpty,
                          style: text.bodyMedium?.copyWith(
                            color: palette.textSecondary,
                          ),
                        ),
                        const SizedBox(height: SparkSpacing.sm),
                        TextButton.icon(
                          onPressed: () =>
                              ref.read(nodeProvider.notifier).refresh(),
                          icon: const Icon(Icons.refresh_rounded, size: 17),
                          label: Text(l10n.refresh),
                        ),
                      ],
                    ),
                  )
                else
                  Flexible(
                    child: ListView.separated(
                      shrinkWrap: true,
                      padding: EdgeInsets.zero,
                      itemCount: peers.length,
                      separatorBuilder: (context, index) =>
                          Divider(height: 1, color: palette.border),
                      itemBuilder: (context, index) {
                        final peer = peers[index];
                        return ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: Icon(peer.icon, size: 22),
                          title: Text(peer.name),
                          subtitle: Text(
                            '${platformLabel(peer.platform)} · ${peer.ip}'
                            '${peer.trusted ? ' · ${l10n.trusted}' : ''}',
                          ),
                          trailing: const Icon(
                            Icons.arrow_forward_rounded,
                            size: 18,
                          ),
                          onTap: () => Navigator.of(
                            context,
                          ).pop(_SendChoice.peer(peer.id)),
                        );
                      },
                    ),
                  ),
                const SizedBox(height: SparkSpacing.sm),
                Divider(height: 1, color: palette.border),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton.icon(
                    onPressed: () =>
                        Navigator.of(context).pop(const _SendChoice.advanced()),
                    icon: const Icon(Icons.tune_rounded, size: 17),
                    label: Text(l10n.quickSendOptions),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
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

({int bytes, int files}) _measure(List<String> paths) {
  var bytes = 0;
  var files = 0;

  void walk(String path) {
    final type = FileSystemEntity.typeSync(path, followLinks: false);
    if (type == FileSystemEntityType.file) {
      bytes += File(path).lengthSync();
      files += 1;
      return;
    }
    if (type != FileSystemEntityType.directory) return;
    try {
      for (final entry in Directory(path).listSync(followLinks: false)) {
        walk(entry.path);
      }
    } on FileSystemException {
      // Skip a folder we cannot read; the Rust estimate is authoritative for
      // the transfer itself.
    }
  }

  for (final path in paths) {
    walk(path);
  }
  return (bytes: bytes, files: files);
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
                child: enterAnimated(
                  context,
                  DeviceCard(
                    device: devices[index],
                    trustedLabel: l10n.trusted,
                    newLabel: l10n.newDevice,
                    sendLabel: l10n.send,
                    onlineLabel: l10n.online,
                    offlineLabel: l10n.offline,
                    lastSeenLabel: lastSeenLabel(l10n, devices[index].lastSeen),
                    probeLabel: l10n.probeTitle,
                    onSend: () =>
                        context.push('/send?device=${devices[index].id}'),
                    onProbe: () => PeerProbeSheet.show(context, devices[index]),
                  ),
                  index: index,
                  slide: 0.04,
                ),
              ),
          ],
        );
      },
    );
  }
}
