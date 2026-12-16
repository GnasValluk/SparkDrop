import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sparkdrop/core/bridge/models.dart';
import 'package:sparkdrop/core/bridge/node_service.dart';
import 'package:sparkdrop/core/state/node_state.dart';
import 'package:sparkdrop/core/state/ui_state.dart';
import 'package:sparkdrop/core/theme/tokens.dart';
import 'package:sparkdrop/core/utils/formatters.dart';
import 'package:sparkdrop/core/widgets/empty_state.dart';
import 'package:sparkdrop/core/widgets/path_input.dart';
import 'package:sparkdrop/core/widgets/spark_notice.dart';
import 'package:sparkdrop/features/devices/widgets/pair_dialog.dart';
import 'package:sparkdrop/features/diagnostics/widgets/peer_probe_sheet.dart';
import 'package:sparkdrop/features/home/widgets/chat_receipt_card.dart';
import 'package:sparkdrop/features/home/widgets/conversation_peer_tile.dart';
import 'package:sparkdrop/features/home/widgets/incoming_offer_card.dart';
import 'package:sparkdrop/features/transfers/widgets/transfer_card.dart';
import 'package:sparkdrop/l10n/generated/app_localizations.dart';

enum _ComposeAction { files, folder, path, paste }

/// The conversation surface of the Devices tab: a list of machines and a
/// chat-like thread per device.
///
/// Sending files works like messaging. A receiver only gets files after
/// accepting the request, unless it is a trusted device with auto-accept on.
/// Ending a conversation cancels its live transfers, rejects its requests and
/// clears its temporary history from the store.
class ConversationsView extends ConsumerStatefulWidget {
  const ConversationsView({super.key});

  @override
  ConsumerState<ConversationsView> createState() => _ConversationsViewState();
}

class _ConversationsViewState extends ConsumerState<ConversationsView> {
  String? _endingPeerId;
  String? _sendingPeerId;
  final Map<String, List<HistoryEntry>> _historyByPeer = {};
  bool _historyLoading = false;
  int _historyGeneration = 0;
  Timer? _historyTimer;
  StreamSubscription<NodeAlert>? _alerts;

  @override
  void initState() {
    super.initState();
    _alerts = ref
        .read(nodeProvider.notifier)
        .alerts
        .listen((_) => _scheduleHistoryRefresh());
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadHistory());
  }

  @override
  void dispose() {
    _historyTimer?.cancel();
    _alerts?.cancel();
    super.dispose();
  }

  void _scheduleHistoryRefresh({int delayMs = 300}) {
    _historyTimer?.cancel();
    _historyTimer = Timer(Duration(milliseconds: delayMs), () {
      if (mounted) unawaited(_loadHistory());
    });
  }

  Future<void> _loadHistory() async {
    if (_historyLoading) return;
    _historyLoading = true;
    final generation = _historyGeneration;
    try {
      final entries = await ref.read(nodeProvider.notifier).history();
      if (!mounted || generation != _historyGeneration) return;
      final grouped = <String, List<HistoryEntry>>{};
      for (final entry in entries) {
        grouped.putIfAbsent(entry.peerId, () => []).add(entry);
      }
      for (final list in grouped.values) {
        list.sort((a, b) => b.startedAt.compareTo(a.startedAt));
      }
      setState(() {
        _historyByPeer
          ..clear()
          ..addAll(grouped);
      });
    } catch (_) {
      // Keep the last known rows; transport errors surface in the banner.
    } finally {
      _historyLoading = false;
    }
  }

  void _selectPeer(String peerId) {
    if (ref.read(selectedPeerProvider) == peerId) return;
    ref.read(selectedPeerProvider.notifier).select(peerId);
  }

  Future<void> _confirmEndSession(PeerDevice peer) async {
    final l10n = AppLocalizations.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        final palette = SparkPalette.of(dialogContext);
        return AlertDialog(
          icon: Icon(Icons.logout_rounded, color: palette.danger),
          title: Text(l10n.endSessionTitle),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: SparkSizes.dialogMax),
            child: Text(l10n.endSessionBody),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(l10n.cancel),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: palette.danger,
                foregroundColor: palette.surface,
              ),
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text(l10n.endSessionAction),
            ),
          ],
        );
      },
    );
    if (confirmed != true || !mounted) return;
    setState(() => _endingPeerId = peer.id);
    _historyGeneration += 1;
    try {
      await ref.read(nodeProvider.notifier).clearSession(peer.id);
      if (!mounted) return;
      setState(() => _historyByPeer.remove(peer.id));
      _scheduleHistoryRefresh(delayMs: 50);
      unawaited(ref.read(mediaFeedProvider.notifier).load());
      showSparkNotice(
        context,
        message: l10n.sessionCleared,
        kind: SparkNoticeKind.info,
      );
    } catch (error) {
      if (mounted) {
        showSparkNotice(
          context,
          message: '$error',
          kind: SparkNoticeKind.error,
        );
      }
    } finally {
      if (mounted) setState(() => _endingPeerId = null);
    }
  }

  Future<void> _showComposeActions(PeerDevice peer) async {
    final l10n = AppLocalizations.of(context);
    final action = await showModalBottomSheet<_ComposeAction>(
      context: context,
      useSafeArea: true,
      showDragHandle: true,
      builder: (sheetContext) {
        final palette = SparkPalette.of(sheetContext);
        final text = Theme.of(sheetContext).textTheme;
        Widget option(IconData icon, String label, _ComposeAction value) {
          return ListTile(
            leading: Container(
              width: SparkSizes.iconTileMd,
              height: SparkSizes.iconTileMd,
              decoration: BoxDecoration(
                color: palette.brandSoft,
                borderRadius: BorderRadius.circular(SparkRadii.md),
              ),
              child: Icon(
                icon,
                size: SparkSizes.iconMd,
                color: palette.accentText,
              ),
            ),
            title: Text(label, style: text.bodyMedium),
            onTap: () => Navigator.of(sheetContext).pop(value),
          );
        }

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
                    child: Text(l10n.sendTo(peer.name), style: text.titleSmall),
                  ),
                  option(
                    Icons.insert_drive_file_outlined,
                    l10n.chooseFilesAction,
                    _ComposeAction.files,
                  ),
                  option(
                    Icons.folder_outlined,
                    l10n.chooseFolderAction,
                    _ComposeAction.folder,
                  ),
                  option(
                    Icons.subdirectory_arrow_right_rounded,
                    l10n.enterPathAction,
                    _ComposeAction.path,
                  ),
                  option(
                    Icons.content_paste_rounded,
                    l10n.pastePathAction,
                    _ComposeAction.paste,
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
    if (action == null || !mounted) return;
    await _runComposeAction(peer, action);
  }

  Future<void> _runComposeAction(PeerDevice peer, _ComposeAction action) async {
    final l10n = AppLocalizations.of(context);
    List<String> paths = const [];
    try {
      switch (action) {
        case _ComposeAction.files:
          paths = await NodeService.instance.pickPaths(
            folders: false,
            multiple: true,
          );
        case _ComposeAction.folder:
          paths = await NodeService.instance.pickPaths(
            folders: true,
            multiple: false,
          );
        case _ComposeAction.path:
          if (!mounted) return;
          paths = await PathTextDialog.show(context);
        case _ComposeAction.paste:
          paths = await readClipboardPaths();
          if (paths.isEmpty && mounted) {
            showSparkNotice(
              context,
              message: l10n.pasteEmpty,
              kind: SparkNoticeKind.warning,
            );
            return;
          }
      }
    } catch (error) {
      if (mounted) {
        showSparkNotice(
          context,
          message: '$error',
          kind: SparkNoticeKind.error,
        );
      }
      return;
    }
    if (paths.isEmpty || !mounted) return;
    await _sendPaths(peer, paths);
  }

  Future<void> _sendPaths(PeerDevice peer, List<String> paths) async {
    if (_sendingPeerId != null) return;
    setState(() => _sendingPeerId = peer.id);
    try {
      await ref.read(nodeProvider.notifier).send(peer: peer.id, paths: paths);
      _scheduleHistoryRefresh(delayMs: 150);
    } catch (error) {
      if (mounted) {
        showSparkNotice(
          context,
          message: '$error',
          kind: SparkNoticeKind.error,
        );
      }
    } finally {
      if (mounted) setState(() => _sendingPeerId = null);
    }
  }

  Future<void> _respondOffer(IncomingOffer offer, bool accept) async {
    try {
      await ref.read(nodeProvider.notifier).respondOffer(offer, accept);
      _scheduleHistoryRefresh(delayMs: 150);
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
      _scheduleHistoryRefresh(delayMs: 150);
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

  Future<void> _refresh() async {
    await ref.read(nodeProvider.notifier).refresh();
    await _loadHistory();
  }

  List<IncomingOffer> _offersFor(PeerDevice peer, List<IncomingOffer> offers) {
    return [
      for (final offer in offers)
        if (offer.peerId == peer.id ||
            (offer.peerId.isEmpty && offer.peerName == peer.name))
          offer,
    ];
  }

  List<ActiveTransfer> _activeFor(
    PeerDevice peer,
    List<ActiveTransfer> transfers,
  ) {
    return [
      for (final transfer in transfers)
        if (transfer.peerId == peer.id && transfer.active) transfer,
    ];
  }

  String _previewFor(
    BuildContext context,
    PeerDevice peer,
    List<IncomingOffer> offers,
    List<ActiveTransfer> transfers,
  ) {
    final l10n = AppLocalizations.of(context);
    final pending = _offersFor(peer, offers).length;
    if (pending > 0) return l10n.offersWaiting(pending);
    if (_activeFor(peer, transfers).isNotEmpty) return l10n.activeNow;
    final history = _historyByPeer[peer.id];
    if (history != null && history.isNotEmpty) {
      final latest = history.first;
      final failed = latest.state == 'failed' || latest.state == 'cancelled';
      final label = failed
          ? l10n.messageFailedTitle
          : latest.sent
          ? l10n.messageSentTitle
          : l10n.messageReceivedTitle;
      return '$label · ${formatBytes(latest.totalBytes)}';
    }
    return l10n.noActivityPreview;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final palette = SparkPalette.of(context);
    final node = ref.watch(nodeProvider);
    final snapshot = node.snapshot;

    final peersById = <String, PeerDevice>{
      for (final peer in snapshot.peers) peer.id: peer,
    };
    for (final offer in snapshot.offers) {
      final id = offer.peerId;
      if (id.isEmpty || peersById.containsKey(id)) continue;
      peersById[id] = PeerDevice(
        id: id,
        name: offer.peerName.isEmpty ? 'SparkDrop' : offer.peerName,
        platform: 'unknown',
        trusted: false,
        online: true,
        source: 'offer',
      );
    }
    final peers = peersById.values.toList()
      ..sort((a, b) {
        if (a.online != b.online) return a.online ? -1 : 1;
        if (a.trusted != b.trusted) return a.trusted ? -1 : 1;
        return a.name.toLowerCase().compareTo(b.name.toLowerCase());
      });

    var selectedId = ref.watch(selectedPeerProvider);
    if (selectedId == null || !peersById.containsKey(selectedId)) {
      selectedId = peers.isEmpty ? null : peers.first.id;
    }
    final selected = selectedId == null ? null : peersById[selectedId];

    if (peers.isEmpty) {
      return EmptyState(
        icon: Icons.forum_outlined,
        title: l10n.noConversationTitle,
        body: l10n.noConversationBody,
        action: FilledButton.icon(
          onPressed: () => PairDeviceDialog.show(context),
          icon: const Icon(Icons.link_rounded, size: SparkSizes.iconMd),
          label: Text(l10n.pairDevice),
        ),
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final gutter = SparkSpacing.gutter(constraints.maxWidth);
        final wide = constraints.maxWidth >= SparkBreakpoints.rail;

        final thread = selected == null
            ? const SizedBox.shrink()
            : _ThreadPane(
                key: ValueKey(selected.id),
                peer: selected,
                status: snapshot.status,
                offers: _offersFor(selected, snapshot.offers),
                activeTransfers: _activeFor(selected, snapshot.transfers),
                history: _historyByPeer[selected.id] ?? const [],
                nodeError: node.error,
                online: selected.online,
                sending: _sendingPeerId == selected.id,
                ending: _endingPeerId == selected.id,
                onRespondOffer: _respondOffer,
                onPause: _pauseTransfer,
                onCancel: _cancelTransfer,
                onCompose: () => _showComposeActions(selected),
                onEndSession: () => _confirmEndSession(selected),
                onProbe: () => PeerProbeSheet.show(context, selected),
                onRetry: _refresh,
              );

        if (!wide) {
          return Column(
            children: [
              _PeerStrip(
                peers: peers,
                selectedId: selectedId,
                gutter: gutter,
                previewFor: (peer) => _previewFor(
                  context,
                  peer,
                  snapshot.offers,
                  snapshot.transfers,
                ),
                pendingFor: (peer) => _offersFor(peer, snapshot.offers).length,
                activeFor: (peer) =>
                    _activeFor(peer, snapshot.transfers).isNotEmpty,
                onSelect: _selectPeer,
              ),
              Divider(height: 1, color: palette.border),
              Expanded(child: thread),
            ],
          );
        }

        return Row(
          children: [
            SizedBox(
              width: SparkSizes.sidebarWidth,
              child: ColoredBox(
                color: palette.surface,
                child: Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(
                        SparkSpacing.lg,
                        SparkSpacing.md,
                        SparkSpacing.sm,
                        SparkSpacing.sm,
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              l10n.conversations,
                              style: Theme.of(context).textTheme.titleSmall,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          IconButton(
                            tooltip: l10n.refresh,
                            onPressed: _refresh,
                            icon: const Icon(
                              Icons.refresh_rounded,
                              size: SparkSizes.iconMd,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: ListView.builder(
                        padding: const EdgeInsets.fromLTRB(
                          SparkSpacing.sm,
                          0,
                          SparkSpacing.sm,
                          SparkSpacing.lg,
                        ),
                        itemCount: peers.length,
                        itemBuilder: (context, index) {
                          final peer = peers[index];
                          return Padding(
                            padding: const EdgeInsets.only(
                              bottom: SparkSpacing.xs,
                            ),
                            child: ConversationPeerTile(
                              name: peer.name,
                              icon: peer.icon,
                              online: peer.online,
                              trusted: peer.trusted,
                              selected: peer.id == selectedId,
                              preview: _previewFor(
                                context,
                                peer,
                                snapshot.offers,
                                snapshot.transfers,
                              ),
                              pendingOffers: _offersFor(
                                peer,
                                snapshot.offers,
                              ).length,
                              active: _activeFor(
                                peer,
                                snapshot.transfers,
                              ).isNotEmpty,
                              onTap: () => _selectPeer(peer.id),
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ),
            VerticalDivider(width: 1, color: palette.border),
            Expanded(child: thread),
          ],
        );
      },
    );
  }
}

class _PeerStrip extends StatelessWidget {
  const _PeerStrip({
    required this.peers,
    required this.selectedId,
    required this.gutter,
    required this.previewFor,
    required this.pendingFor,
    required this.activeFor,
    required this.onSelect,
  });

  final List<PeerDevice> peers;
  final String? selectedId;
  final double gutter;
  final String Function(PeerDevice peer) previewFor;
  final int Function(PeerDevice peer) pendingFor;
  final bool Function(PeerDevice peer) activeFor;
  final ValueChanged<String> onSelect;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: SparkSizes.peerStripHeight,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: EdgeInsets.symmetric(
          horizontal: gutter,
          vertical: SparkSpacing.sm,
        ),
        itemCount: peers.length,
        separatorBuilder: (context, index) =>
            const SizedBox(width: SparkSpacing.sm),
        itemBuilder: (context, index) {
          final peer = peers[index];
          return ConversationPeerTile(
            name: peer.name,
            icon: peer.icon,
            online: peer.online,
            trusted: peer.trusted,
            selected: peer.id == selectedId,
            preview: previewFor(peer),
            pendingOffers: pendingFor(peer),
            active: activeFor(peer),
            compact: true,
            onTap: () => onSelect(peer.id),
          );
        },
      ),
    );
  }
}

class _ThreadPane extends StatelessWidget {
  const _ThreadPane({
    super.key,
    required this.peer,
    required this.status,
    required this.offers,
    required this.activeTransfers,
    required this.history,
    required this.nodeError,
    required this.online,
    required this.sending,
    required this.ending,
    required this.onRespondOffer,
    required this.onPause,
    required this.onCancel,
    required this.onCompose,
    required this.onEndSession,
    required this.onProbe,
    required this.onRetry,
  });

  final PeerDevice peer;
  final NodeStatus? status;
  final List<IncomingOffer> offers;
  final List<ActiveTransfer> activeTransfers;
  final List<HistoryEntry> history;
  final String? nodeError;
  final bool online;
  final bool sending;
  final bool ending;
  final Future<void> Function(IncomingOffer offer, bool accept) onRespondOffer;
  final Future<void> Function(ActiveTransfer transfer) onPause;
  final Future<void> Function(ActiveTransfer transfer) onCancel;
  final VoidCallback onCompose;
  final VoidCallback onEndSession;
  final VoidCallback onProbe;
  final Future<void> Function() onRetry;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final palette = SparkPalette.of(context);
    final text = Theme.of(context).textTheme;

    final receipts = <ChatReceipt>[];
    final entries = [...history]
      ..sort((a, b) => a.startedAt.compareTo(b.startedAt));
    for (final entry in entries) {
      if (entry.state != 'completed' &&
          entry.state != 'failed' &&
          entry.state != 'cancelled') {
        continue;
      }
      receipts.add(
        ChatReceipt(
          sessionId: entry.sessionId,
          peerId: entry.peerId,
          peerName: entry.peerName,
          direction: entry.direction,
          failed: entry.state != 'completed',
          bytes: entry.totalBytes > 0 ? entry.totalBytes : entry.bytesDone,
          files: entry.fileCount,
          at: DateTime.fromMillisecondsSinceEpoch(
            (entry.finishedAt ?? entry.startedAt) * 1000,
          ),
          error: entry.error,
        ),
      );
    }

    final items = <Widget>[
      for (final receipt in receipts) ChatReceiptCard(receipt: receipt),
      for (final transfer in activeTransfers)
        TransferCard(
          transfer: transfer,
          pausedLabel: l10n.paused,
          etaLabel: l10n.eta,
          onPause: () => onPause(transfer),
          onCancel: () => onCancel(transfer),
        ),
      for (final offer in offers)
        IncomingOfferCard(
          offer: offer,
          onRespond: (accept) => onRespondOffer(offer, accept),
        ),
    ];

    final autoTrusted = peer.trusted && (status?.autoAccept ?? false);
    final subtitleParts = <String>[
      if (peer.platform != 'unknown') platformLabel(peer.platform),
      if (peer.online) peer.ip,
    ];
    final subtitle = subtitleParts.isEmpty
        ? (peer.online ? l10n.online : l10n.offline)
        : subtitleParts.join(' · ');

    return Column(
      children: [
        _ThreadHeader(
          peer: peer,
          subtitle: subtitle,
          autoTrusted: autoTrusted,
          ending: ending,
          online: online,
          onProbe: onProbe,
          onEndSession: onEndSession,
        ),
        if (nodeError != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              SparkSpacing.lg,
              SparkSpacing.md,
              SparkSpacing.lg,
              0,
            ),
            child: _ErrorBanner(
              message: nodeError!,
              retryLabel: l10n.refresh,
              onRetry: onRetry,
            ),
          ),
        Expanded(
          child: items.isEmpty
              ? EmptyState(
                  icon: Icons.chat_bubble_outline_rounded,
                  title: l10n.noMessagesTitle,
                  body: l10n.noMessagesBody,
                )
              : ListView(
                  reverse: true,
                  padding: const EdgeInsets.fromLTRB(
                    SparkSpacing.lg,
                    SparkSpacing.lg,
                    SparkSpacing.lg,
                    SparkSpacing.md,
                  ),
                  children: [
                    for (final item in items.reversed)
                      Padding(
                        padding: const EdgeInsets.only(bottom: SparkSpacing.sm),
                        child: item,
                      ),
                  ],
                ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: SparkSpacing.lg,
            vertical: SparkSpacing.xs,
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                Icons.lock_outline_rounded,
                size: SparkSizes.iconSm,
                color: palette.textTertiary,
              ),
              const SizedBox(width: SparkSpacing.xs),
              Flexible(
                child: Text(
                  l10n.conversationNote,
                  style: text.labelSmall?.copyWith(color: palette.textTertiary),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                ),
              ),
            ],
          ),
        ),
        _Composer(
          peer: peer,
          online: online,
          sending: sending,
          enabled: !ending,
          onCompose: onCompose,
        ),
      ],
    );
  }
}

class _ThreadHeader extends StatelessWidget {
  const _ThreadHeader({
    required this.peer,
    required this.subtitle,
    required this.autoTrusted,
    required this.ending,
    required this.online,
    required this.onProbe,
    required this.onEndSession,
  });

  final PeerDevice peer;
  final String subtitle;
  final bool autoTrusted;
  final bool ending;
  final bool online;
  final VoidCallback onProbe;
  final VoidCallback onEndSession;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final palette = SparkPalette.of(context);
    final text = Theme.of(context).textTheme;

    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 520;
        final avatar = Stack(
          clipBehavior: Clip.none,
          children: [
            Container(
              width: compact ? SparkSizes.iconTileMd : SparkSizes.iconTileLg,
              height: compact ? SparkSizes.iconTileMd : SparkSizes.iconTileLg,
              decoration: BoxDecoration(
                color: palette.surfaceSunken,
                borderRadius: BorderRadius.circular(SparkRadii.md),
                border: Border.all(color: palette.border),
              ),
              child: Icon(
                peer.icon,
                size: SparkSizes.iconMd,
                color: online ? palette.textSecondary : palette.textTertiary,
              ),
            ),
            Positioned(
              right: -2,
              bottom: -2,
              child: Container(
                width: SparkSizes.dotLg,
                height: SparkSizes.dotLg,
                decoration: BoxDecoration(
                  color: online ? palette.success : palette.textTertiary,
                  shape: BoxShape.circle,
                  border: Border.all(color: palette.surface, width: 2),
                ),
              ),
            ),
          ],
        );

        return Container(
          padding: EdgeInsets.symmetric(
            horizontal: SparkSpacing.lg,
            vertical: compact ? SparkSpacing.sm : SparkSpacing.md,
          ),
          decoration: BoxDecoration(
            color: palette.canvas,
            border: Border(bottom: BorderSide(color: palette.border)),
          ),
          child: Row(
            children: [
              avatar,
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
                            style: text.titleMedium,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (peer.trusted) ...[
                          const SizedBox(width: SparkSpacing.xs),
                          Tooltip(
                            message: autoTrusted
                                ? l10n.receivingAuto
                                : l10n.trustedAutoHint,
                            child: Icon(
                              Icons.verified_user_rounded,
                              size: SparkSizes.iconSm,
                              color: palette.success,
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 1),
                    Text(
                      subtitle,
                      style: text.bodySmall?.copyWith(
                        color: palette.textTertiary,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              if (!compact)
                IconButton(
                  tooltip: l10n.probeTitle,
                  onPressed: online ? onProbe : null,
                  icon: const Icon(
                    Icons.speed_rounded,
                    size: SparkSizes.iconMd,
                  ),
                ),
              if (compact)
                IconButton(
                  tooltip: l10n.endSession,
                  onPressed: ending ? null : onEndSession,
                  icon: ending
                      ? const SizedBox(
                          width: SparkSizes.progress,
                          height: SparkSizes.progress,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(
                          Icons.logout_rounded,
                          size: SparkSizes.iconMd,
                        ),
                )
              else
                TextButton.icon(
                  onPressed: ending ? null : onEndSession,
                  icon: ending
                      ? const SizedBox(
                          width: SparkSizes.progress,
                          height: SparkSizes.progress,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(
                          Icons.logout_rounded,
                          size: SparkSizes.iconMd,
                        ),
                  label: Text(l10n.endSession),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _Composer extends StatelessWidget {
  const _Composer({
    required this.peer,
    required this.online,
    required this.sending,
    required this.enabled,
    required this.onCompose,
  });

  final PeerDevice peer;
  final bool online;
  final bool sending;
  final bool enabled;
  final VoidCallback onCompose;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final palette = SparkPalette.of(context);
    final canSend = online && enabled && !sending;

    return Padding(
      padding: EdgeInsets.fromLTRB(
        SparkSpacing.lg,
        SparkSpacing.xs,
        SparkSpacing.lg,
        SparkSpacing.lg,
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: SparkSizes.threadMax),
          child: Material(
            color: online ? palette.surface : palette.surfaceSunken,
            borderRadius: BorderRadius.circular(SparkRadii.pill),
            child: InkWell(
              onTap: canSend ? onCompose : null,
              borderRadius: BorderRadius.circular(SparkRadii.pill),
              child: Container(
                constraints: const BoxConstraints(
                  minHeight: SparkSizes.controlHeight,
                ),
                padding: const EdgeInsets.fromLTRB(
                  SparkSpacing.lg,
                  SparkSpacing.xs,
                  SparkSpacing.xs,
                  SparkSpacing.xs,
                ),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(SparkRadii.pill),
                  border: Border.all(color: palette.border),
                ),
                child: Row(
                  children: [
                    Icon(
                      online
                          ? Icons.attach_file_rounded
                          : Icons.wifi_off_rounded,
                      size: SparkSizes.iconMd,
                      color: online
                          ? palette.textSecondary
                          : palette.textTertiary,
                    ),
                    const SizedBox(width: SparkSpacing.sm),
                    Expanded(
                      child: Text(
                        online
                            ? l10n.composerHint(peer.name)
                            : l10n.composerOffline(peer.name),
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: palette.textTertiary,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: SparkSpacing.sm),
                    Container(
                      width: SparkSizes.composerButton,
                      height: SparkSizes.composerButton,
                      decoration: BoxDecoration(
                        color: canSend
                            ? palette.primary
                            : palette.surfaceSunken,
                        shape: BoxShape.circle,
                      ),
                      alignment: Alignment.center,
                      child: sending
                          ? SizedBox(
                              width: SparkSizes.progress,
                              height: SparkSizes.progress,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: palette.onPrimary,
                              ),
                            )
                          : Icon(
                              Icons.arrow_upward_rounded,
                              size: SparkSizes.iconMd,
                              color: canSend
                                  ? palette.onPrimary
                                  : palette.textTertiary,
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
}

class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner({
    required this.message,
    required this.retryLabel,
    required this.onRetry,
  });

  final String message;
  final String retryLabel;
  final Future<void> Function() onRetry;

  @override
  Widget build(BuildContext context) {
    final palette = SparkPalette.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: SparkSpacing.md,
        vertical: SparkSpacing.sm,
      ),
      decoration: BoxDecoration(
        color: palette.danger.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(SparkRadii.md),
        border: Border.all(color: palette.danger.withValues(alpha: 0.3)),
      ),
      child: Row(
        children: [
          Icon(
            Icons.error_outline_rounded,
            color: palette.danger,
            size: SparkSizes.iconMd,
          ),
          const SizedBox(width: SparkSpacing.sm),
          Expanded(
            child: Text(
              message,
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(color: palette.danger),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          TextButton(onPressed: onRetry, child: Text(retryLabel)),
        ],
      ),
    );
  }
}
