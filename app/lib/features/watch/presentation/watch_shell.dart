import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sparkdrop/core/app_info.dart';
import 'package:sparkdrop/core/bridge/models.dart';
import 'package:sparkdrop/core/bridge/node_service.dart';
import 'package:sparkdrop/core/layout/watch_layout.dart';
import 'package:sparkdrop/core/platform/platform_integration.dart';
import 'package:sparkdrop/core/state/app_state.dart';
import 'package:sparkdrop/core/state/node_state.dart';
import 'package:sparkdrop/core/theme/tokens.dart';
import 'package:sparkdrop/core/utils/formatters.dart';
import 'package:sparkdrop/core/widgets/device_status.dart';
import 'package:sparkdrop/core/widgets/spark_logo.dart';
import 'package:sparkdrop/features/devices/widgets/pair_dialog.dart'
    show PairMode;
import 'package:sparkdrop/features/watch/widgets/watch_controls.dart';
import 'package:sparkdrop/features/watch/widgets/watch_pair_sheet.dart';
import 'package:sparkdrop/l10n/generated/app_localizations.dart';

/// Dedicated shell for smartwatches and unusually shaped small frames.
///
/// Square/round watch screens (shortest side ≤ 300 logical pixels) and narrow
/// or short special frames get three vertically-swiped pages — Now, Devices
/// and Settings — with a compact icon strip instead of the rail/tab shell.
/// Round displays receive circular safe insets, wide short frames move the
/// strip to the leading edge, and every page scrolls so nothing can overflow.
class WatchShell extends ConsumerStatefulWidget {
  const WatchShell({
    super.key,
    this.currentIndex = 0,
    this.onSelect,
    this.roundScreen,
  });

  /// Branch selected in the router, so deep links open the matching page.
  final int currentIndex;

  /// Reports a swipe or nav-strip selection back to the router. When omitted
  /// (previews and widget tests) the shell just switches its local page.
  final ValueChanged<int>? onSelect;

  /// Overrides the platform round-screen query (mainly for tests/previews).
  final bool? roundScreen;

  @override
  ConsumerState<WatchShell> createState() => _WatchShellState();
}

class _WatchShellState extends ConsumerState<WatchShell> {
  late final PageController _controller = PageController(
    initialPage: widget.currentIndex,
  );
  late int _page = widget.currentIndex;

  @override
  void didUpdateWidget(covariant WatchShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    final desired = widget.currentIndex;
    if (desired != _page) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _animateTo(desired, updateState: true);
      });
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _animateTo(int index, {bool updateState = false}) {
    if (updateState && _page != index) {
      setState(() => _page = index);
    }
    if (!_controller.hasClients) return;
    final still = MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    if (still) {
      _controller.jumpToPage(index);
    } else {
      unawaited(
        _controller.animateToPage(
          index,
          duration: SparkMotion.base,
          curve: SparkMotion.standard,
        ),
      );
    }
  }

  void _goTo(int index) {
    if (index == _page) return;
    setState(() => _page = index);
    widget.onSelect?.call(index);
    _animateTo(index);
  }

  void _onPageChanged(int index) {
    if (index != _page) {
      setState(() => _page = index);
    }
    widget.onSelect?.call(index);
  }

  Future<void> _refresh() async {
    try {
      await ref.read(nodeProvider.notifier).refresh();
    } catch (error) {
      if (mounted) showWatchMessage(context, '$error');
    }
  }

  Future<void> _respondOffer(IncomingOffer offer, bool accept) async {
    try {
      await ref.read(nodeProvider.notifier).respondOffer(offer, accept);
    } catch (error) {
      if (mounted) showWatchMessage(context, '$error');
    }
  }

  Future<void> _togglePause(ActiveTransfer transfer) async {
    try {
      await ref.read(nodeProvider.notifier).pause(transfer);
    } catch (error) {
      if (mounted) showWatchMessage(context, '$error');
    }
  }

  Future<void> _cancelTransfer(ActiveTransfer transfer) async {
    try {
      await ref.read(nodeProvider.notifier).cancel(transfer);
    } catch (error) {
      if (mounted) showWatchMessage(context, '$error');
    }
  }

  Future<void> _sendFlow({PeerDevice? target}) async {
    final l10n = AppLocalizations.of(context);
    final online = ref
        .read(nodeProvider)
        .snapshot
        .peers
        .where((peer) => peer.online)
        .toList(growable: false);
    var peer = target;
    if (peer == null) {
      if (online.isEmpty) {
        showWatchMessage(context, l10n.quickSendEmpty);
        return;
      }
      if (online.length == 1) {
        peer = online.first;
      } else {
        peer = await _choosePeer(online);
        if (peer == null || !mounted) return;
      }
    } else if (!peer.online) {
      showWatchMessage(context, l10n.offlineSendHint);
      return;
    }
    final paths = await NodeService.instance.pickPaths(
      folders: false,
      multiple: true,
    );
    if (paths.isEmpty || !mounted) return;
    try {
      await ref.read(nodeProvider.notifier).send(peer: peer.id, paths: paths);
    } catch (error) {
      if (mounted) showWatchMessage(context, '$error');
    }
  }

  Future<PeerDevice?> _choosePeer(List<PeerDevice> peers) {
    final l10n = AppLocalizations.of(context);
    return showWatchSheet<PeerDevice>(
      context,
      builder: (sheetContext) => WatchSheetFrame(
        title: l10n.homeDevicePickerTitle,
        onClose: () => Navigator.of(sheetContext).pop(),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final peer in peers)
              Padding(
                padding: const EdgeInsets.only(bottom: SparkSpacing.xs),
                child: WatchCard(
                  onTap: () => Navigator.of(sheetContext).pop(peer),
                  child: Row(
                    children: [
                      Icon(
                        peer.icon,
                        size: SparkSizes.iconMd,
                        color: SparkPalette.of(sheetContext).textSecondary,
                      ),
                      const SizedBox(width: SparkSpacing.sm),
                      Expanded(
                        child: Text(
                          peer.name,
                          style: Theme.of(sheetContext).textTheme.bodySmall,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _openPair({
    PairMode initialMode = PairMode.receive,
    String? initialAddress,
  }) async {
    await WatchPairSheet.show(
      context,
      initialMode: initialMode,
      initialAddress: initialAddress,
    );
  }

  Future<void> _showPeer(PeerDevice peer) async {
    await showWatchSheet<void>(
      context,
      builder: (sheetContext) => _WatchPeerSheet(
        peer: peer,
        onSend: (selected) {
          Navigator.of(sheetContext).pop();
          unawaited(_sendFlow(target: selected));
        },
        onPair: (selected) {
          Navigator.of(sheetContext).pop();
          unawaited(
            _openPair(
              initialMode: PairMode.send,
              initialAddress: selected.address,
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = SparkPalette.of(context);
    final size = MediaQuery.sizeOf(context);
    final reportedRound =
        widget.roundScreen ?? PlatformIntegration.isRoundScreen;
    final round = SparkViewport.isRoundDisplay(size, reportedRound);
    final wide = SparkViewport.isWideFrame(size);
    final inset = round ? SparkViewport.roundInset(size) : 0.0;
    final attention = ref.watch(
      nodeProvider.select(
        (state) =>
            state.snapshot.offers.isNotEmpty ||
            state.snapshot.transfers.any((transfer) => transfer.active),
      ),
    );

    final pages = <Widget>[
      _NowPage(
        onSend: () => unawaited(_sendFlow()),
        onPair: () => unawaited(_openPair()),
        onOffer: (offer, accept) => unawaited(_respondOffer(offer, accept)),
        onPause: (transfer) => unawaited(_togglePause(transfer)),
        onCancel: (transfer) => unawaited(_cancelTransfer(transfer)),
        onRefresh: () => unawaited(_refresh()),
      ),
      _PeersPage(
        onPeer: (peer) => unawaited(_showPeer(peer)),
        onPair: () => unawaited(_openPair()),
        onRefresh: () => unawaited(_refresh()),
      ),
      _SettingsPage(onRefresh: () => unawaited(_refresh())),
    ];

    final pageView = PageView(
      controller: _controller,
      onPageChanged: _onPageChanged,
      children: pages,
    );
    final nav = _WatchNav(
      page: _page,
      attention: attention,
      wide: wide,
      onSelect: _goTo,
    );
    final body = wide
        ? Row(
            children: [
              nav,
              Expanded(child: pageView),
            ],
          )
        : Column(
            children: [
              Expanded(child: pageView),
              nav,
            ],
          );

    return Scaffold(
      backgroundColor: palette.canvas,
      body: SafeArea(
        child: Padding(
          padding: EdgeInsets.all(inset),
          child: MediaQuery.withClampedTextScaling(
            minScaleFactor: 0.85,
            maxScaleFactor: 1.15,
            child: body,
          ),
        ),
      ),
    );
  }
}

class _WatchScroll extends StatelessWidget {
  const _WatchScroll({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(SparkSpacing.xs),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: SparkWatch.pageMaxWidth),
          child: child,
        ),
      ),
    );
  }
}

class _StatusDot extends StatelessWidget {
  const _StatusDot({required this.online});

  final bool online;

  @override
  Widget build(BuildContext context) {
    final palette = SparkPalette.of(context);
    final tone = online ? palette.success : palette.warning;
    return Container(
      width: SparkSizes.dot,
      height: SparkSizes.dot,
      decoration: BoxDecoration(color: tone, shape: BoxShape.circle),
    );
  }
}

class _NowPage extends ConsumerWidget {
  const _NowPage({
    required this.onSend,
    required this.onPair,
    required this.onOffer,
    required this.onPause,
    required this.onCancel,
    required this.onRefresh,
  });

  final VoidCallback onSend;
  final VoidCallback onPair;
  final void Function(IncomingOffer offer, bool accept) onOffer;
  final void Function(ActiveTransfer transfer) onPause;
  final void Function(ActiveTransfer transfer) onCancel;
  final VoidCallback onRefresh;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final palette = SparkPalette.of(context);
    final text = Theme.of(context).textTheme;
    final snapshot = ref.watch(nodeProvider).snapshot;
    final status = snapshot.status;
    final deviceName = (status?.name.isNotEmpty ?? false)
        ? status!.name
        : 'SparkDrop';
    final online = snapshot.peers.where((peer) => peer.online).length;
    final active = snapshot.transfers
        .where((transfer) => transfer.active)
        .toList(growable: false);

    return _WatchScroll(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const SparkLogo(size: 18),
              const SizedBox(width: SparkSpacing.xs),
              Expanded(
                child: Text(
                  'SparkDrop',
                  style: text.titleSmall,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              _StatusDot(online: snapshot.running),
            ],
          ),
          const SizedBox(height: SparkSpacing.sm),
          Text(
            deviceName,
            style: text.titleMedium,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 2),
          Text(
            snapshot.running
                ? (online > 0
                      ? l10n.homeStatusOnline(online)
                      : l10n.homeStatusReady)
                : l10n.networkScanning,
            style: text.bodySmall?.copyWith(color: palette.textTertiary),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          for (final offer in snapshot.offers) ...[
            const SizedBox(height: SparkSpacing.sm),
            _WatchOfferCard(
              offer: offer,
              onRespond: (accept) => onOffer(offer, accept),
            ),
          ],
          for (final transfer in active) ...[
            const SizedBox(height: SparkSpacing.sm),
            _WatchTransferCard(
              transfer: transfer,
              onPause: () => onPause(transfer),
              onCancel: () => onCancel(transfer),
            ),
          ],
          const SizedBox(height: SparkSpacing.md),
          WatchButton(
            label: l10n.homeSendAction,
            icon: Icons.arrow_upward_rounded,
            primary: true,
            onPressed: onSend,
          ),
          const SizedBox(height: SparkSpacing.xs),
          WatchButton(
            label: l10n.homePairAction,
            icon: Icons.qr_code_2_rounded,
            onPressed: onPair,
          ),
          const SizedBox(height: SparkSpacing.xs),
          Row(
            children: [
              Expanded(
                child: Text(
                  l10n.encryptedNote,
                  style: text.labelSmall,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              WatchIconButton(
                icon: Icons.refresh_rounded,
                tooltip: l10n.refresh,
                onTap: onRefresh,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _WatchOfferCard extends StatelessWidget {
  const _WatchOfferCard({required this.offer, required this.onRespond});

  final IncomingOffer offer;
  final ValueChanged<bool> onRespond;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final palette = SparkPalette.of(context);
    final text = Theme.of(context).textTheme;
    return WatchCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                Icons.download_rounded,
                size: SparkSizes.iconMd,
                color: palette.accentText,
              ),
              const SizedBox(width: SparkSpacing.xs),
              Expanded(
                child: Text(
                  offer.name,
                  style: text.titleSmall,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            '${offer.peerName} · ${l10n.incomingItems(offer.items, formatBytes(offer.bytes))}',
            style: text.bodySmall,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          if (offer.scanning) ...[
            const SizedBox(height: SparkSpacing.xs),
            Text(
              l10n.scanningFiles,
              style: text.labelSmall,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ],
          const SizedBox(height: SparkSpacing.sm),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () => onRespond(false),
                  style: watchSmallButtonStyle(context),
                  child: Text(
                    l10n.reject,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
              const SizedBox(width: SparkSpacing.xs),
              Expanded(
                child: FilledButton(
                  onPressed: () => onRespond(true),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(0, SparkWatch.keyHeight),
                    padding: const EdgeInsets.symmetric(
                      horizontal: SparkSpacing.xs,
                    ),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    textStyle: text.labelMedium,
                  ),
                  child: Text(
                    l10n.accept,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _WatchTransferCard extends StatelessWidget {
  const _WatchTransferCard({
    required this.transfer,
    required this.onPause,
    required this.onCancel,
  });

  final ActiveTransfer transfer;
  final VoidCallback onPause;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final palette = SparkPalette.of(context);
    final text = Theme.of(context).textTheme;
    final percent = (transfer.progress * 100).clamp(0, 100).toStringAsFixed(0);
    final sending = transfer.direction == 'send';
    return WatchCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(
                sending
                    ? Icons.arrow_upward_rounded
                    : Icons.arrow_downward_rounded,
                size: SparkSizes.iconSm,
                color: palette.textSecondary,
              ),
              const SizedBox(width: SparkSpacing.xs),
              Expanded(
                child: Text(
                  transfer.peerName,
                  style: text.titleSmall,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              Text(
                '$percent%',
                style: SparkType.mono(size: 11, color: palette.textSecondary),
              ),
            ],
          ),
          const SizedBox(height: SparkSpacing.xs),
          ClipRRect(
            borderRadius: BorderRadius.circular(SparkRadii.pill),
            child: LinearProgressIndicator(
              value: transfer.progress.clamp(0, 1),
              minHeight: 4,
              backgroundColor: palette.surfaceSunken,
            ),
          ),
          const SizedBox(height: SparkSpacing.xs),
          Row(
            children: [
              Expanded(
                child: Text(
                  '${formatBytes(transfer.bytesDone)} / ${formatBytes(transfer.bytesTotal)}',
                  style: text.labelSmall,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              WatchIconButton(
                icon: transfer.paused
                    ? Icons.play_arrow_rounded
                    : Icons.pause_rounded,
                tooltip: transfer.paused ? l10n.resume : l10n.pause,
                onTap: onPause,
              ),
              WatchIconButton(
                icon: Icons.close_rounded,
                tooltip: l10n.cancel,
                onTap: onCancel,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _PeersPage extends ConsumerWidget {
  const _PeersPage({
    required this.onPeer,
    required this.onPair,
    required this.onRefresh,
  });

  final ValueChanged<PeerDevice> onPeer;
  final VoidCallback onPair;
  final VoidCallback onRefresh;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final text = Theme.of(context).textTheme;
    final peers = [...ref.watch(nodeProvider).snapshot.peers]
      ..sort((a, b) {
        if (a.online != b.online) return a.online ? -1 : 1;
        if (a.trusted != b.trusted) return a.trusted ? -1 : 1;
        return a.name.toLowerCase().compareTo(b.name.toLowerCase());
      });

    return _WatchScroll(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  l10n.homeDevicesSection,
                  style: text.titleSmall,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              WatchIconButton(
                icon: Icons.refresh_rounded,
                tooltip: l10n.refresh,
                onTap: onRefresh,
              ),
            ],
          ),
          if (peers.isEmpty)
            WatchCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(l10n.noDevicesTitle, style: text.titleSmall),
                  const SizedBox(height: SparkSpacing.xs),
                  Text(l10n.noDevicesBody, style: text.bodySmall),
                  const SizedBox(height: SparkSpacing.sm),
                  WatchButton(
                    label: l10n.homePairAction,
                    icon: Icons.qr_code_2_rounded,
                    primary: true,
                    onPressed: onPair,
                  ),
                ],
              ),
            )
          else
            for (final peer in peers)
              Padding(
                padding: const EdgeInsets.only(bottom: SparkSpacing.xs),
                child: _WatchPeerTile(peer: peer, onTap: () => onPeer(peer)),
              ),
        ],
      ),
    );
  }
}

class _WatchPeerTile extends StatelessWidget {
  const _WatchPeerTile({required this.peer, required this.onTap});

  final PeerDevice peer;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final palette = SparkPalette.of(context);
    final text = Theme.of(context).textTheme;
    final seen = !peer.online ? lastSeenLabel(l10n, peer.lastSeen) : '';
    final subtitle = peer.online
        ? l10n.online
        : (seen.isEmpty ? l10n.offline : '${l10n.offline} · $seen');
    return WatchCard(
      onTap: onTap,
      padding: const EdgeInsets.all(SparkSpacing.sm),
      child: Row(
        children: [
          Container(
            width: SparkWatch.tileIcon,
            height: SparkWatch.tileIcon,
            decoration: BoxDecoration(
              color: palette.surfaceSunken,
              borderRadius: BorderRadius.circular(SparkRadii.sm),
              border: Border.all(color: palette.border),
            ),
            child: Icon(
              peer.icon,
              size: SparkSizes.iconSm,
              color: peer.online ? palette.textSecondary : palette.textTertiary,
            ),
          ),
          const SizedBox(width: SparkSpacing.xs),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  peer.name,
                  style: text.titleSmall,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                Text(
                  subtitle,
                  style: text.labelSmall?.copyWith(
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

class _WatchPeerSheet extends ConsumerWidget {
  const _WatchPeerSheet({
    required this.peer,
    required this.onSend,
    required this.onPair,
  });

  final PeerDevice peer;
  final ValueChanged<PeerDevice> onSend;
  final ValueChanged<PeerDevice> onPair;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final palette = SparkPalette.of(context);
    final text = Theme.of(context).textTheme;
    final peers = ref.watch(nodeProvider.select((s) => s.snapshot.peers));
    final current = peers.firstWhere(
      (item) => item.id == peer.id,
      orElse: () => peer,
    );
    final seen = !current.online ? lastSeenLabel(l10n, current.lastSeen) : '';
    final address = current.address ?? '';
    return WatchSheetFrame(
      title: current.name,
      onClose: () => Navigator.of(context).pop(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Wrap(
            spacing: SparkSpacing.xs,
            runSpacing: SparkSpacing.xs,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              DeviceStatusPill(
                online: current.online,
                onlineLabel: l10n.online,
                offlineLabel: l10n.offline,
              ),
              Text(
                '${platformLabel(current.platform)} · '
                '${current.trusted ? l10n.trusted : l10n.unpairedLabel}',
                style: text.labelSmall,
              ),
            ],
          ),
          if (seen.isNotEmpty) ...[
            const SizedBox(height: SparkSpacing.xs),
            Text(l10n.lastSeen, style: text.labelSmall),
            Text(seen, style: text.bodySmall),
          ],
          if (address.isNotEmpty) ...[
            const SizedBox(height: SparkSpacing.xs),
            Text(l10n.pairAddress, style: text.labelSmall),
            Text(
              address,
              style: SparkType.mono(size: 10.5, color: palette.textTertiary),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ],
          const SizedBox(height: SparkSpacing.sm),
          if (current.trusted) ...[
            if (current.online)
              WatchButton(
                label: l10n.homeSendAction,
                icon: Icons.arrow_upward_rounded,
                primary: true,
                onPressed: () => onSend(current),
              )
            else
              Text(
                l10n.offlineSendHint,
                style: text.bodySmall?.copyWith(color: palette.textTertiary),
              ),
          ] else
            WatchButton(
              label: l10n.pairNow,
              icon: Icons.link_rounded,
              primary: true,
              onPressed: () => onPair(current),
            ),
        ],
      ),
    );
  }
}

class _SettingsPage extends ConsumerWidget {
  const _SettingsPage({required this.onRefresh});

  final VoidCallback onRefresh;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final text = Theme.of(context).textTheme;
    final themeMode = ref.watch(themeModeProvider);
    final locale = ref.watch(localeProvider);
    final palette = SparkPalette.of(context);

    return _WatchScroll(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            l10n.tabSettings,
            style: text.titleSmall,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: SparkSpacing.sm),
          Text(l10n.appearance, style: text.labelSmall),
          const SizedBox(height: SparkSpacing.xs),
          Row(
            children: [
              _WatchChoice(
                label: l10n.themeSystem,
                icon: Icons.brightness_auto_rounded,
                selected: themeMode == ThemeMode.system,
                onTap: () =>
                    ref.read(themeModeProvider.notifier).set(ThemeMode.system),
              ),
              const SizedBox(width: SparkSpacing.xs),
              _WatchChoice(
                label: l10n.themeLight,
                icon: Icons.light_mode_rounded,
                selected: themeMode == ThemeMode.light,
                onTap: () =>
                    ref.read(themeModeProvider.notifier).set(ThemeMode.light),
              ),
              const SizedBox(width: SparkSpacing.xs),
              _WatchChoice(
                label: l10n.themeDark,
                icon: Icons.dark_mode_rounded,
                selected: themeMode == ThemeMode.dark,
                onTap: () =>
                    ref.read(themeModeProvider.notifier).set(ThemeMode.dark),
              ),
            ],
          ),
          const SizedBox(height: SparkSpacing.md),
          Text(l10n.language, style: text.labelSmall),
          const SizedBox(height: SparkSpacing.xs),
          Row(
            children: [
              _WatchChoice(
                label: l10n.languageVietnamese,
                selected: locale.languageCode == 'vi',
                onTap: () =>
                    ref.read(localeProvider.notifier).set(const Locale('vi')),
              ),
              const SizedBox(width: SparkSpacing.xs),
              _WatchChoice(
                label: l10n.languageEnglish,
                selected: locale.languageCode == 'en',
                onTap: () =>
                    ref.read(localeProvider.notifier).set(const Locale('en')),
              ),
            ],
          ),
          const SizedBox(height: SparkSpacing.md),
          WatchCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(l10n.about, style: text.labelSmall),
                const SizedBox(height: 2),
                Text('SparkDrop $appVersion', style: text.titleSmall),
                const SizedBox(height: 2),
                Text(
                  l10n.encryptedNote,
                  style: text.labelSmall?.copyWith(color: palette.textTertiary),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          const SizedBox(height: SparkSpacing.sm),
          WatchButton(
            label: l10n.refresh,
            icon: Icons.refresh_rounded,
            onPressed: onRefresh,
          ),
        ],
      ),
    );
  }
}

class _WatchChoice extends StatelessWidget {
  const _WatchChoice({
    required this.label,
    required this.selected,
    required this.onTap,
    this.icon,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final palette = SparkPalette.of(context);
    final text = Theme.of(context).textTheme;
    final radius = BorderRadius.circular(SparkRadii.sm);
    final foreground = selected ? palette.accentText : palette.textSecondary;
    return Expanded(
      child: Tooltip(
        message: label,
        child: Semantics(
          button: true,
          selected: selected,
          label: label,
          child: Material(
            color: selected ? palette.brandSoft : palette.surfaceSunken,
            shape: RoundedRectangleBorder(
              borderRadius: radius,
              side: BorderSide(
                color: selected ? palette.accentText : palette.border,
              ),
            ),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onTap,
              borderRadius: radius,
              child: SizedBox(
                height: SparkWatch.keyHeight,
                child: Center(
                  child: icon != null
                      ? Icon(icon, size: SparkSizes.iconMd, color: foreground)
                      : Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: SparkSpacing.xs,
                          ),
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              label,
                              maxLines: 1,
                              style: text.labelSmall?.copyWith(
                                color: foreground,
                                fontVariations: [
                                  FontVariation('wght', selected ? 600 : 500),
                                ],
                              ),
                            ),
                          ),
                        ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _WatchNav extends StatelessWidget {
  const _WatchNav({
    required this.page,
    required this.attention,
    required this.wide,
    required this.onSelect,
  });

  final int page;
  final bool attention;
  final bool wide;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final palette = SparkPalette.of(context);
    final items = [
      (icon: Icons.bolt_rounded, label: l10n.watchNow),
      (icon: Icons.devices_rounded, label: l10n.tabDevices),
      (icon: Icons.settings_rounded, label: l10n.tabSettings),
    ];
    Widget navButton(int index) {
      final selected = page == index;
      return Tooltip(
        message: items[index].label,
        child: Semantics(
          button: true,
          selected: selected,
          label: items[index].label,
          child: InkResponse(
            key: ValueKey('watch-nav-$index'),
            onTap: () => onSelect(index),
            radius: 24,
            child: SizedBox(
              height: SparkWatch.navExtent,
              child: Center(
                child: Container(
                  padding: const EdgeInsets.all(SparkSpacing.xs),
                  decoration: BoxDecoration(
                    color: selected ? palette.brandSoft : Colors.transparent,
                    borderRadius: BorderRadius.circular(SparkRadii.pill),
                  ),
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Icon(
                        items[index].icon,
                        size: SparkSizes.iconMd,
                        color: selected
                            ? palette.accentText
                            : palette.textTertiary,
                      ),
                      if (index == 1 && attention)
                        Positioned(
                          right: -2,
                          top: -2,
                          child: Container(
                            width: 6,
                            height: 6,
                            decoration: BoxDecoration(
                              color: palette.danger,
                              shape: BoxShape.circle,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    if (wide) {
      return Material(
        color: palette.canvas,
        child: SizedBox(
          width: SparkWatch.navExtent + SparkSpacing.xs,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (var index = 0; index < items.length; index++)
                SizedBox(width: SparkWatch.navExtent, child: navButton(index)),
            ],
          ),
        ),
      );
    }
    return Material(
      color: palette.canvas,
      child: Row(
        children: [
          for (var index = 0; index < items.length; index++)
            Expanded(child: navButton(index)),
        ],
      ),
    );
  }
}
