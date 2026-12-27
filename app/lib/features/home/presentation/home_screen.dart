import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:sparkdrop/core/bridge/models.dart';
import 'package:sparkdrop/core/bridge/node_service.dart';
import 'package:sparkdrop/core/platform/platform_integration.dart';
import 'package:sparkdrop/core/platform/receive_folders.dart';
import 'package:sparkdrop/core/state/app_state.dart';
import 'package:sparkdrop/core/state/node_state.dart';
import 'package:sparkdrop/core/state/ui_state.dart';
import 'package:sparkdrop/core/theme/tokens.dart';
import 'package:sparkdrop/core/utils/formatters.dart';
import 'package:sparkdrop/core/widgets/adaptive_grid.dart';
import 'package:sparkdrop/core/widgets/page_scroll.dart';
import 'package:sparkdrop/core/widgets/section_header.dart';
import 'package:sparkdrop/core/widgets/spark_card.dart';
import 'package:sparkdrop/core/widgets/spark_logo.dart';
import 'package:sparkdrop/core/widgets/spark_notice.dart';
import 'package:sparkdrop/features/devices/widgets/pair_dialog.dart';
import 'package:sparkdrop/features/home/widgets/incoming_offer_card.dart';
import 'package:sparkdrop/features/media/widgets/media_item_icon.dart';
import 'package:sparkdrop/features/transfers/widgets/transfer_card.dart';
import 'package:sparkdrop/l10n/generated/app_localizations.dart';

/// Home dashboard: the state of this machine, live work and recent media,
/// without duplicating the full conversation surface.
class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(ref.read(mediaFeedProvider.notifier).load());
    });
  }

  Future<void> _respondOffer(IncomingOffer offer, bool accept) async {
    try {
      await ref.read(nodeProvider.notifier).respondOffer(offer, accept);
    } catch (error) {
      if (mounted) {
        showSparkNotice(
          context,
          message: '$error',
          kind: SparkNoticeKind.error,
        );
      }
    }
  }

  Future<void> _pauseTransfer(ActiveTransfer transfer) async {
    try {
      await ref.read(nodeProvider.notifier).pause(transfer);
    } catch (error) {
      if (mounted) {
        showSparkNotice(
          context,
          message: '$error',
          kind: SparkNoticeKind.error,
        );
      }
    }
  }

  Future<void> _cancelTransfer(ActiveTransfer transfer) async {
    try {
      await ref.read(nodeProvider.notifier).cancel(transfer);
    } catch (error) {
      if (mounted) {
        showSparkNotice(
          context,
          message: '$error',
          kind: SparkNoticeKind.error,
        );
      }
    }
  }

  Future<void> _chooseReceiveFolder() async {
    final l10n = AppLocalizations.of(context);
    if (!PlatformIntegration.isAndroid) return;
    try {
      final picked = await PlatformIntegration.pickReceiveFolder();
      if (!mounted) return;
      if (picked.unavailable) {
        showSparkNotice(
          context,
          message: l10n.receiveFolderUnavailable,
          kind: SparkNoticeKind.warning,
        );
        return;
      }
      final name = picked.name;
      if (name == null) return;
      await ref.read(receiveFolderProvider.notifier).set(name);
      await ref
          .read(nodeProvider.notifier)
          .refreshReceiveDestination(ensureStorageAccess: true);
      ref.read(nodeProvider.notifier).retryPublishes(prompt: true);
    } catch (error) {
      if (mounted) {
        showSparkNotice(
          context,
          message: '$error',
          kind: SparkNoticeKind.error,
        );
      }
    }
  }

  Future<void> _openReceiveFolder() async {
    final l10n = AppLocalizations.of(context);
    final path = ref.read(nodeProvider).snapshot.status?.receiveDir;
    if (path == null || path.isEmpty) return;
    try {
      await NodeService.instance.openPath(path);
    } catch (_) {
      if (mounted) {
        showSparkNotice(
          context,
          message: l10n.openLocationFailed,
          kind: SparkNoticeKind.error,
        );
      }
    }
  }

  Future<void> _quickSend() async {
    final l10n = AppLocalizations.of(context);
    final peers = ref
        .read(nodeProvider)
        .snapshot
        .peers
        .where((peer) => peer.online)
        .toList();
    if (peers.isEmpty) {
      showSparkNotice(
        context,
        message: l10n.quickSendEmpty,
        kind: SparkNoticeKind.warning,
      );
      return;
    }
    final peer = await showModalBottomSheet<PeerDevice>(
      context: context,
      useSafeArea: true,
      showDragHandle: true,
      builder: (sheetContext) {
        final palette = SparkPalette.of(sheetContext);
        final text = Theme.of(sheetContext).textTheme;
        return SafeArea(
          top: false,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: SparkSizes.sheetMax),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                SparkSpacing.sm,
                0,
                SparkSpacing.sm,
                SparkSpacing.lg,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      SparkSpacing.lg,
                      0,
                      SparkSpacing.lg,
                      SparkSpacing.sm,
                    ),
                    child: Text(
                      l10n.homeDevicePickerTitle,
                      style: text.titleSmall,
                    ),
                  ),
                  for (final peer in peers)
                    ListTile(
                      onTap: () => Navigator.of(sheetContext).pop(peer),
                      leading: Container(
                        width: SparkSizes.iconTileMd,
                        height: SparkSizes.iconTileMd,
                        decoration: BoxDecoration(
                          color: palette.surfaceSunken,
                          borderRadius: BorderRadius.circular(SparkRadii.md),
                          border: Border.all(color: palette.border),
                        ),
                        child: Icon(
                          peer.icon,
                          size: SparkSizes.iconMd,
                          color: palette.textSecondary,
                        ),
                      ),
                      title: Text(peer.name, style: text.bodyMedium),
                      subtitle: Text(
                        peer.trusted
                            ? '${platformLabel(peer.platform)} · ${l10n.trusted}'
                            : platformLabel(peer.platform),
                        style: text.bodySmall?.copyWith(
                          color: palette.textTertiary,
                        ),
                      ),
                      trailing: Icon(
                        Icons.north_east_rounded,
                        size: SparkSizes.iconMd,
                        color: palette.textTertiary,
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
    if (peer == null || !mounted) return;
    ref.read(selectedPeerProvider.notifier).select(peer.id);
    ref.read(devicesViewProvider.notifier).show(DevicesView.devices);
    context.go('/devices');
  }

  void _openPeer(PeerDevice peer) {
    ref.read(selectedPeerProvider.notifier).select(peer.id);
    ref.read(devicesViewProvider.notifier).show(DevicesView.devices);
    context.go('/devices');
  }

  void _openDevices() {
    ref.read(devicesViewProvider.notifier).show(DevicesView.devices);
    context.go('/devices');
  }

  void _openMedia() {
    ref.read(devicesViewProvider.notifier).show(DevicesView.media);
    context.go('/devices');
  }

  Future<void> _openMediaItem(MediaEntry entry) async {
    if (entry.hasIssues) return;
    final l10n = AppLocalizations.of(context);
    final path = entry.items.isNotEmpty
        ? entry.items.first.path
        : entry.savePath ?? '';
    if (path.isEmpty) return;
    try {
      final opened = await NodeService.instance.openPath(path);
      if (opened || !mounted) return;
      showSparkNotice(
        context,
        message: l10n.openLocationFailed,
        kind: SparkNoticeKind.error,
      );
    } catch (_) {
      if (mounted) {
        showSparkNotice(
          context,
          message: l10n.openLocationFailed,
          kind: SparkNoticeKind.error,
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final palette = SparkPalette.of(context);
    final text = Theme.of(context).textTheme;
    final node = ref.watch(nodeProvider);
    final snapshot = node.snapshot;
    final status = snapshot.status;
    final media = ref.watch(mediaFeedProvider).entries;
    final peers = [...snapshot.peers]
      ..sort((a, b) {
        if (a.online != b.online) return a.online ? -1 : 1;
        if (a.trusted != b.trusted) return a.trusted ? -1 : 1;
        return a.name.toLowerCase().compareTo(b.name.toLowerCase());
      });
    final online = peers.where((peer) => peer.online).length;
    final active = snapshot.transfers
        .where((transfer) => transfer.active)
        .toList(growable: false);
    final hasLive = active.isNotEmpty || snapshot.offers.isNotEmpty;
    final receiveDir = PlatformIntegration.isAndroid
        ? ref.watch(receiveFolderProvider)
        : (status?.receiveDir.isNotEmpty ?? false)
        ? status!.receiveDir
        : kDesktopReceiveFolderLabel;
    final deviceName = (status?.name.isNotEmpty ?? false)
        ? status!.name
        : 'SparkDrop';
    final hour = DateTime.now().hour;
    final greeting = hour < 11
        ? l10n.homeGreetingMorning(deviceName)
        : hour < 14
        ? l10n.homeGreetingNoon(deviceName)
        : hour < 18
        ? l10n.homeGreetingAfternoon(deviceName)
        : l10n.homeGreetingEvening(deviceName);

    return PageScroll(
      maxWidth: 1100,
      header: PageHeader(
        leading: const SparkLogo(size: 40),
        title: greeting,
        subtitle: l10n.homeLead,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _StatusCard(
            deviceName: status?.name ?? 'SparkDrop',
            online: snapshot.running,
            onlinePeers: online,
            receiveDir: receiveDir,
            activeCount: active.length,
            onSend: _quickSend,
            onPair: () => PairDeviceDialog.show(context),
            onOpenFolder: PlatformIntegration.isAndroid
                ? null
                : _openReceiveFolder,
          ),
          if (node.error != null) ...[
            const SizedBox(height: SparkSpacing.md),
            _Banner(
              message: node.error!,
              actionLabel: l10n.refresh,
              onAction: () => ref.read(nodeProvider.notifier).refresh(),
              tone: palette.danger,
            ),
          ],
          if (node.pendingPublishCount > 0 && node.publishError != null) ...[
            const SizedBox(height: SparkSpacing.md),
            _Banner(
              message: node.publishError == 'permission_denied'
                  ? l10n.receivePublishPermissionHint
                  : node.publishError == 'folder_permission_lost'
                  ? l10n.receivePublishFolderLost
                  : l10n.receivePublishPending(node.pendingPublishCount),
              actionLabel: l10n.chooseFolder,
              onAction: _chooseReceiveFolder,
              tone: palette.warning,
            ),
          ],
          if (hasLive) ...[
            const SizedBox(height: SparkSpacing.xxxl),
            SectionHeader(
              title: l10n.homeActiveSection,
              subtitle: l10n.itemsCount(active.length + snapshot.offers.length),
            ),
            const SizedBox(height: SparkSpacing.md),
            for (final transfer in active) ...[
              TransferCard(
                transfer: transfer,
                pausedLabel: l10n.paused,
                etaLabel: l10n.eta,
                onPause: () => _pauseTransfer(transfer),
                onCancel: () => _cancelTransfer(transfer),
              ),
              const SizedBox(height: SparkSpacing.sm),
            ],
            for (final offer in snapshot.offers) ...[
              IncomingOfferCard(
                offer: offer,
                onRespond: (accept) => _respondOffer(offer, accept),
              ),
              const SizedBox(height: SparkSpacing.sm),
            ],
          ],
          const SizedBox(height: SparkSpacing.xxxl),
          SectionHeader(
            title: l10n.homeDevicesSection,
            subtitle: l10n.homeStatusOnline(online),
            trailing: TextButton(
              onPressed: _openDevices,
              child: Text(l10n.homeSeeAll),
            ),
          ),
          const SizedBox(height: SparkSpacing.md),
          if (peers.isEmpty)
            SparkCard(
              liftOnHover: false,
              padding: const EdgeInsets.all(SparkSpacing.lg),
              child: Row(
                children: [
                  Icon(
                    Icons.devices_other_rounded,
                    size: SparkSizes.iconMd,
                    color: palette.textTertiary,
                  ),
                  const SizedBox(width: SparkSpacing.sm),
                  Expanded(
                    child: Text(
                      l10n.homeNoPeers,
                      style: text.bodySmall?.copyWith(
                        color: palette.textTertiary,
                      ),
                    ),
                  ),
                  const SizedBox(width: SparkSpacing.sm),
                  OutlinedButton(
                    onPressed: () => PairDeviceDialog.show(context),
                    child: Text(l10n.homePairAction),
                  ),
                ],
              ),
            )
          else
            SparkAdaptiveGrid(
              minItemWidth: 250,
              maxColumns: 3,
              children: [
                for (final peer in peers.take(6))
                  _PeerShortcut(peer: peer, onTap: () => _openPeer(peer)),
              ],
            ),
          const SizedBox(height: SparkSpacing.xxxl),
          SectionHeader(
            title: l10n.homeRecentMediaSection,
            subtitle: l10n.homeRecentMediaHint,
            trailing: TextButton(
              onPressed: _openMedia,
              child: Text(l10n.homeSeeAll),
            ),
          ),
          const SizedBox(height: SparkSpacing.md),
          if (media.isEmpty)
            SparkCard(
              liftOnHover: false,
              padding: const EdgeInsets.all(SparkSpacing.lg),
              child: Row(
                children: [
                  Icon(
                    Icons.inbox_outlined,
                    size: SparkSizes.iconMd,
                    color: palette.textTertiary,
                  ),
                  const SizedBox(width: SparkSpacing.sm),
                  Expanded(
                    child: Text(
                      l10n.mediaEmptyBody,
                      style: text.bodySmall?.copyWith(
                        color: palette.textTertiary,
                      ),
                    ),
                  ),
                ],
              ),
            )
          else
            SparkAdaptiveGrid(
              minItemWidth: 300,
              maxColumns: 2,
              children: [
                for (final entry in media.take(4))
                  _RecentMediaCard(
                    entry: entry,
                    onOpen: () => _openMediaItem(entry),
                    onShowAll: _openMedia,
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

class _StatusCard extends StatelessWidget {
  const _StatusCard({
    required this.deviceName,
    required this.online,
    required this.onlinePeers,
    required this.receiveDir,
    required this.activeCount,
    required this.onSend,
    required this.onPair,
    required this.onOpenFolder,
  });

  final String deviceName;
  final bool online;
  final int onlinePeers;
  final String receiveDir;
  final int activeCount;
  final VoidCallback onSend;
  final VoidCallback onPair;
  final Future<void> Function()? onOpenFolder;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final palette = SparkPalette.of(context);
    final text = Theme.of(context).textTheme;

    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 560;
        final header = Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: SparkSizes.iconTileLg,
              height: SparkSizes.iconTileLg,
              decoration: BoxDecoration(
                color: palette.brandSoft,
                borderRadius: BorderRadius.circular(SparkRadii.md),
                border: Border.all(color: palette.border),
              ),
              child: Icon(
                Icons.bolt_rounded,
                size: SparkSizes.iconLg,
                color: palette.accentText,
              ),
            ),
            const SizedBox(width: SparkSpacing.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    deviceName,
                    style: text.titleMedium,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    online
                        ? onlinePeers > 0
                              ? l10n.homeStatusOnline(onlinePeers)
                              : l10n.homeStatusReady
                        : l10n.networkScanning,
                    style: text.bodySmall?.copyWith(
                      color: palette.textTertiary,
                    ),
                  ),
                ],
              ),
            ),
            if (!compact) ...[
              const SizedBox(width: SparkSpacing.sm),
              _PulseLabel(online: online, activeCount: activeCount),
            ],
          ],
        );

        final folder = Row(
          children: [
            Icon(
              Icons.folder_open_rounded,
              size: SparkSizes.iconSm,
              color: palette.textTertiary,
            ),
            const SizedBox(width: SparkSpacing.sm),
            Text(
              l10n.homeReceiveFolder,
              style: text.labelSmall?.copyWith(color: palette.textTertiary),
            ),
            const SizedBox(width: SparkSpacing.sm),
            Expanded(
              child: Text(
                receiveDir,
                style: SparkType.mono(size: 11.5, color: palette.textSecondary),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        );

        final actions = Wrap(
          spacing: SparkSpacing.sm,
          runSpacing: SparkSpacing.sm,
          children: [
            FilledButton.icon(
              onPressed: onSend,
              icon: const Icon(Icons.arrow_upward_rounded, size: 18),
              label: Text(l10n.homeSendAction),
            ),
            OutlinedButton.icon(
              onPressed: onPair,
              icon: const Icon(Icons.qr_code_2_rounded, size: 18),
              label: Text(l10n.homePairAction),
            ),
            if (onOpenFolder != null)
              TextButton.icon(
                onPressed: onOpenFolder,
                icon: const Icon(Icons.folder_open_rounded, size: 18),
                label: Text(l10n.homeOpenFolder),
              ),
          ],
        );

        return SparkCard(
          liftOnHover: false,
          padding: EdgeInsets.all(compact ? SparkSpacing.lg : SparkSpacing.xxl),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              header,
              if (compact) ...[
                const SizedBox(height: SparkSpacing.md),
                _PulseLabel(online: online, activeCount: activeCount),
              ],
              const SizedBox(height: SparkSpacing.lg),
              folder,
              const SizedBox(height: SparkSpacing.lg),
              actions,
            ],
          ),
        );
      },
    );
  }
}

class _PulseLabel extends StatelessWidget {
  const _PulseLabel({required this.online, required this.activeCount});

  final bool online;
  final int activeCount;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final palette = SparkPalette.of(context);
    final text = Theme.of(context).textTheme;
    final tone = online ? palette.success : palette.warning;
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: SparkSpacing.md,
        vertical: 5,
      ),
      decoration: BoxDecoration(
        color: tone.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(SparkRadii.pill),
        border: Border.all(color: tone.withValues(alpha: 0.25)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(color: tone, shape: BoxShape.circle),
          ),
          const SizedBox(width: 6),
          Text(
            activeCount > 0 ? l10n.activeNow : l10n.homeReady,
            style: text.labelSmall?.copyWith(color: tone),
          ),
        ],
      ),
    );
  }
}

class _PeerShortcut extends StatelessWidget {
  const _PeerShortcut({required this.peer, required this.onTap});

  final PeerDevice peer;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final palette = SparkPalette.of(context);
    final text = Theme.of(context).textTheme;
    return SparkCard(
      onTap: onTap,
      padding: const EdgeInsets.all(SparkSpacing.lg),
      child: Row(
        children: [
          Stack(
            clipBehavior: Clip.none,
            children: [
              Container(
                width: SparkSizes.avatarMd,
                height: SparkSizes.avatarMd,
                decoration: BoxDecoration(
                  color: palette.surfaceSunken,
                  borderRadius: BorderRadius.circular(SparkRadii.md),
                  border: Border.all(color: palette.border),
                ),
                child: Icon(
                  peer.icon,
                  size: SparkSizes.iconMd,
                  color: peer.online
                      ? palette.textSecondary
                      : palette.textTertiary,
                ),
              ),
              Positioned(
                right: -2,
                bottom: -2,
                child: Container(
                  width: SparkSizes.dot,
                  height: SparkSizes.dot,
                  decoration: BoxDecoration(
                    color: peer.online ? palette.success : palette.textTertiary,
                    shape: BoxShape.circle,
                    border: Border.all(color: palette.surface, width: 2),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(width: SparkSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        peer.name,
                        style: text.titleSmall,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (peer.trusted) ...[
                      const SizedBox(width: 4),
                      Icon(
                        Icons.verified_user_rounded,
                        size: SparkSizes.iconSm,
                        color: palette.success,
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  peer.online ? l10n.online : l10n.offline,
                  style: text.bodySmall?.copyWith(
                    color: peer.online ? palette.success : palette.textTertiary,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          Icon(
            Icons.chevron_right_rounded,
            size: SparkSizes.iconMd,
            color: palette.textTertiary,
          ),
        ],
      ),
    );
  }
}

class _RecentMediaCard extends StatelessWidget {
  const _RecentMediaCard({
    required this.entry,
    required this.onOpen,
    required this.onShowAll,
  });

  final MediaEntry entry;
  final VoidCallback onOpen;
  final VoidCallback onShowAll;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final palette = SparkPalette.of(context);
    final text = Theme.of(context).textTheme;
    final item = entry.items.isEmpty ? null : entry.items.first;
    final title =
        item?.name ??
        (entry.savePath?.split(RegExp(r'[\\/]')).last ?? entry.peerName);
    final icon = item == null
        ? Icons.insert_drive_file_outlined
        : mediaItemIcon(item);
    final unavailable = entry.hasIssues;
    final strike = unavailable ? TextDecoration.lineThrough : null;
    return SparkCard(
      onTap: unavailable ? null : onShowAll,
      padding: const EdgeInsets.all(SparkSpacing.lg),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: SparkSizes.iconTileSm,
            height: SparkSizes.iconTileSm,
            decoration: BoxDecoration(
              color: palette.surfaceSunken,
              borderRadius: BorderRadius.circular(SparkRadii.md),
              border: Border.all(color: palette.border),
            ),
            child: Icon(
              icon,
              size: SparkSizes.iconMd,
              color: unavailable ? palette.textTertiary : palette.textSecondary,
            ),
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
                    color: unavailable
                        ? palette.textTertiary
                        : palette.textPrimary,
                    decoration: strike,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 2),
                Text(
                  '${entry.peerName} · ${formatBytes(entry.bytes)}',
                  style: text.bodySmall?.copyWith(
                    color: palette.textTertiary,
                    decoration: strike,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: l10n.mediaOpen,
            onPressed: unavailable ? null : onOpen,
            icon: const Icon(
              Icons.open_in_new_rounded,
              size: SparkSizes.iconMd,
            ),
          ),
        ],
      ),
    );
  }
}

class _Banner extends StatelessWidget {
  const _Banner({
    required this.message,
    required this.actionLabel,
    required this.onAction,
    required this.tone,
  });

  final String message;
  final String actionLabel;
  final Future<void> Function() onAction;
  final Color tone;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: SparkSpacing.md,
        vertical: SparkSpacing.sm,
      ),
      decoration: BoxDecoration(
        color: tone.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(SparkRadii.md),
        border: Border.all(color: tone.withValues(alpha: 0.3)),
      ),
      child: Row(
        children: [
          Icon(
            Icons.error_outline_rounded,
            color: tone,
            size: SparkSizes.iconMd,
          ),
          const SizedBox(width: SparkSpacing.sm),
          Expanded(
            child: Text(
              message,
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(color: tone),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          TextButton(onPressed: onAction, child: Text(actionLabel)),
        ],
      ),
    );
  }
}
