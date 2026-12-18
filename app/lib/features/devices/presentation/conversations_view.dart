import 'dart:async';
import 'dart:io';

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
/// chat-like thread per device backed by locally persisted messages.
///
/// Sending files works with unpaired nearby devices (the receiver confirms the
/// offer). Chat requires a paired (trusted) device; unpaired devices keep an
/// inline prompt with both "Send files" and "Pair now". Text and file sends are
/// stored as local messages like a messaging app; several sends can run
/// concurrently.
class ConversationsView extends ConsumerStatefulWidget {
  const ConversationsView({super.key});

  @override
  ConsumerState<ConversationsView> createState() => _ConversationsViewState();
}

class _ConversationsViewState extends ConsumerState<ConversationsView> {
  String? _endingPeerId;
  final Map<String, List<HistoryEntry>> _historyByPeer = {};
  final Map<String, List<ChatMessageInfo>> _messagesByPeer = {};
  final Set<String> _markingRead = <String>{};
  bool _historyLoading = false;
  int _historyGeneration = 0;
  Timer? _historyTimer;
  Timer? _messageTimer;
  int _messagesGeneration = 0;
  StreamSubscription<NodeAlert>? _alerts;

  @override
  void initState() {
    super.initState();
    _alerts = ref.read(nodeProvider.notifier).alerts.listen((alert) {
      _scheduleHistoryRefresh();
      if (alert.chat) _scheduleMessagesRefresh();
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_loadHistory());
      unawaited(_loadMessages());
    });
  }

  @override
  void dispose() {
    _historyTimer?.cancel();
    _messageTimer?.cancel();
    _alerts?.cancel();
    super.dispose();
  }

  void _scheduleHistoryRefresh({int delayMs = 300}) {
    _historyTimer?.cancel();
    _historyTimer = Timer(Duration(milliseconds: delayMs), () {
      if (mounted) unawaited(_loadHistory());
    });
  }

  void _scheduleMessagesRefresh({int delayMs = 80}) {
    _messageTimer?.cancel();
    _messageTimer = Timer(Duration(milliseconds: delayMs), () {
      if (mounted) unawaited(_loadMessages());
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

  Future<void> _loadMessages() async {
    final generation = ++_messagesGeneration;
    try {
      final result = await ref.read(nodeProvider.notifier).chatList(limit: 500);
      if (!mounted || generation != _messagesGeneration) return;
      final grouped = <String, List<ChatMessageInfo>>{};
      for (final message in result.messages) {
        grouped.putIfAbsent(message.peerId, () => []).add(message);
      }
      for (final list in grouped.values) {
        list.sort((a, b) => a.timelineAt.compareTo(b.timelineAt));
      }
      setState(() {
        _messagesByPeer
          ..clear()
          ..addAll(grouped);
      });
    } catch (_) {
      // Keep existing messages; the next revision or alert retries.
    }
  }

  Future<void> _markPeerRead(String peerId) async {
    if (!_markingRead.add(peerId)) return;
    try {
      final changed = await ref
          .read(nodeProvider.notifier)
          .chatMarkRead(peerId);
      if (changed > 0) _scheduleMessagesRefresh(delayMs: 50);
    } catch (_) {
      // Best effort; the badge stays until a later poll retries.
    } finally {
      _markingRead.remove(peerId);
    }
  }

  void _selectPeer(String peerId) {
    if (ref.read(selectedPeerProvider) == peerId) return;
    ref.read(selectedPeerProvider.notifier).select(peerId);
    final unread = ref.read(nodeProvider).snapshot.chatUnread[peerId] ?? 0;
    if (unread > 0) unawaited(_markPeerRead(peerId));
  }

  Future<void> _pairPeer(PeerDevice peer) async {
    await PairDeviceDialog.show(
      context,
      initialMode: PairMode.send,
      initialAddress: peer.address,
    );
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
      setState(() {
        _historyByPeer.remove(peer.id);
        _messagesByPeer.remove(peer.id);
      });
      _scheduleHistoryRefresh(delayMs: 50);
      _scheduleMessagesRefresh(delayMs: 50);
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

  String _attachmentKind(String name) {
    final dot = name.lastIndexOf('.');
    final extension = dot >= 0 ? name.substring(dot + 1).toLowerCase() : '';
    const imageExtensions = {
      'png',
      'jpg',
      'jpeg',
      'gif',
      'webp',
      'bmp',
      'heic',
      'svg',
    };
    const videoExtensions = {'mp4', 'mov', 'mkv', 'webm', 'avi', 'm4v'};
    const audioExtensions = {'mp3', 'wav', 'm4a', 'aac', 'ogg', 'flac'};
    if (imageExtensions.contains(extension)) return 'image';
    if (videoExtensions.contains(extension)) return 'video';
    if (audioExtensions.contains(extension)) return 'audio';
    return 'file';
  }

  Future<Map<String, dynamic>> _attachmentForPath(
    String path, {
    String transferId = '',
  }) async {
    final normalized = path.replaceAll('\\', '/');
    final parts = normalized
        .split('/')
        .where((part) => part.isNotEmpty)
        .toList();
    final name = parts.isEmpty ? 'file' : parts.last;
    var size = 0;
    try {
      final stat = await File(path).stat();
      if (stat.type != FileSystemEntityType.notFound) size = stat.size;
    } catch (_) {
      // Sizes are for display; the Rust node still validates the real path.
    }
    return {
      'name': name,
      'size': size,
      'kind': _attachmentKind(name),
      'transfer_id': transferId,
    };
  }

  Future<void> _sendPaths(PeerDevice peer, List<String> paths) async {
    try {
      final notifier = ref.read(nodeProvider.notifier);
      final transfer = await notifier.send(peer: peer.id, paths: paths);
      // Unpaired receivers get the offer prompt and have no chat thread; only
      // paired peers get a local chat record alongside the transfer. The
      // attachment carries the transfer session so the timeline can update one
      // card from live progress to its final state instead of adding receipts.
      if (peer.trusted) {
        final attachments = <Map<String, dynamic>>[];
        for (final path in paths) {
          attachments.add(
            await _attachmentForPath(path, transferId: transfer.sessionId),
          );
        }
        try {
          await notifier.chatSend(peer: peer.id, attachments: attachments);
        } catch (_) {
          // The transfer is already running; transfer history still records it.
        }
      }
      _scheduleHistoryRefresh(delayMs: 150);
      _scheduleMessagesRefresh(delayMs: 50);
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

  Future<bool> _sendText(PeerDevice peer, String text) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty || !peer.trusted) return false;
    try {
      await ref
          .read(nodeProvider.notifier)
          .chatSend(peer: peer.id, text: trimmed);
      _scheduleMessagesRefresh(delayMs: 50);
      return true;
    } catch (error) {
      if (mounted) {
        showSparkNotice(
          context,
          message: '$error',
          kind: SparkNoticeKind.error,
        );
      }
      return false;
    }
  }

  Future<void> _retryMessage(PeerDevice peer, ChatMessageInfo message) async {
    try {
      await ref
          .read(nodeProvider.notifier)
          .chatSend(
            peer: peer.id,
            text: message.text,
            attachments: [
              for (final attachment in message.attachments)
                {
                  'name': attachment.name,
                  'size': attachment.size,
                  'kind': attachment.kind,
                  'transfer_id': attachment.transferId,
                },
            ],
            messageId: message.messageId,
          );
      _scheduleMessagesRefresh(delayMs: 50);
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

  Future<void> _deleteMessage(ChatMessageInfo message) async {
    try {
      await ref.read(nodeProvider.notifier).chatRemove(message.messageId);
      _scheduleMessagesRefresh(delayMs: 50);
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

  Future<void> _showMessageActions(
    PeerDevice peer,
    ChatMessageInfo message,
  ) async {
    final l10n = AppLocalizations.of(context);
    final action = await showModalBottomSheet<String>(
      context: context,
      useSafeArea: true,
      showDragHandle: true,
      builder: (sheetContext) {
        final palette = SparkPalette.of(sheetContext);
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
                children: [
                  if (message.outgoing && message.failed)
                    ListTile(
                      leading: Icon(
                        Icons.refresh_rounded,
                        color: palette.accentText,
                      ),
                      title: Text(l10n.retryAction),
                      onTap: () => Navigator.of(sheetContext).pop('retry'),
                    ),
                  ListTile(
                    leading: Icon(
                      Icons.delete_outline_rounded,
                      color: palette.danger,
                    ),
                    title: Text(
                      l10n.deleteMessage,
                      style: TextStyle(color: palette.danger),
                    ),
                    onTap: () => Navigator.of(sheetContext).pop('delete'),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
    if (!mounted) return;
    if (action == 'retry') {
      await _retryMessage(peer, message);
    } else if (action == 'delete') {
      await _deleteMessage(message);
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
    await Future.wait([_loadHistory(), _loadMessages()]);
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
    final messages = _messagesByPeer[peer.id];
    if (messages != null && messages.isNotEmpty) {
      final latest = messages.last;
      final body = latest.text.isNotEmpty
          ? latest.text
          : latest.attachments.isNotEmpty
          ? latest.attachments.first.name
          : '';
      if (body.isNotEmpty) {
        return latest.outgoing ? l10n.previewOutgoing(body) : body;
      }
    }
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

    ref.listen<int>(
      nodeProvider.select((state) => state.snapshot.chatRevision),
      (previous, next) {
        if (previous != next) _scheduleMessagesRefresh(delayMs: 60);
      },
    );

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

    final storedSelectedId = ref.watch(selectedPeerProvider);
    return LayoutBuilder(
      builder: (context, constraints) {
        final gutter = SparkSpacing.gutter(constraints.maxWidth);
        final wide = constraints.maxWidth >= SparkBreakpoints.rail;
        // On phones the list and the thread are separate screens: no peer is
        // selected until the user taps a conversation (or arrives from Home).
        final selectedId =
            storedSelectedId != null && peersById.containsKey(storedSelectedId)
            ? storedSelectedId
            : (wide ? peers.first.id : null);
        final selected = selectedId == null ? null : peersById[selectedId];
        if (selected != null && (snapshot.chatUnread[selected.id] ?? 0) > 0) {
          final peerId = selected.id;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) unawaited(_markPeerRead(peerId));
          });
        }

        Widget thread({required bool withBack}) {
          if (selected == null) return const SizedBox.shrink();
          return _ThreadPane(
            key: ValueKey(selected.id),
            peer: selected,
            status: snapshot.status,
            offers: _offersFor(selected, snapshot.offers),
            activeTransfers: _activeFor(selected, snapshot.transfers),
            history: _historyByPeer[selected.id] ?? const [],
            messages: _messagesByPeer[selected.id] ?? const [],
            nodeError: node.error,
            online: selected.online,
            ending: _endingPeerId == selected.id,
            onBack: withBack
                ? () => ref.read(selectedPeerProvider.notifier).select(null)
                : null,
            onRespondOffer: _respondOffer,
            onPause: _pauseTransfer,
            onCancel: _cancelTransfer,
            onCompose: () => _showComposeActions(selected),
            onSendText: (text) => _sendText(selected, text),
            onShowMessageActions: (message) =>
                _showMessageActions(selected, message),
            onRetryMessage: (message) => _retryMessage(selected, message),
            onEndSession: () => _confirmEndSession(selected),
            onPair: () => _pairPeer(selected),
            onProbe: () => PeerProbeSheet.show(context, selected),
            onRetry: _refresh,
          );
        }

        final list = _ConversationList(
          peers: peers,
          selectedId: wide ? selectedId : null,
          gutter: gutter,
          dense: !wide,
          messagePreviewFor: (peer) =>
              _previewFor(context, peer, snapshot.offers, snapshot.transfers),
          pendingFor: (peer) => _offersFor(peer, snapshot.offers).length,
          unreadFor: (peer) => snapshot.chatUnread[peer.id] ?? 0,
          activeFor: (peer) => _activeFor(peer, snapshot.transfers).isNotEmpty,
          onSelect: _selectPeer,
          onPair: () => PairDeviceDialog.show(context),
          onRefresh: _refresh,
        );

        if (!wide) {
          return ColoredBox(
            color: palette.canvas,
            child: selected == null ? list : thread(withBack: true),
          );
        }

        return Row(
          children: [
            SizedBox(
              width: SparkSizes.sidebarWidth,
              child: ColoredBox(color: palette.surface, child: list),
            ),
            VerticalDivider(width: 1, color: palette.border),
            Expanded(child: thread(withBack: false)),
          ],
        );
      },
    );
  }
}

class _ConversationList extends StatelessWidget {
  const _ConversationList({
    required this.peers,
    required this.selectedId,
    required this.gutter,
    required this.dense,
    required this.messagePreviewFor,
    required this.pendingFor,
    required this.unreadFor,
    required this.activeFor,
    required this.onSelect,
    required this.onPair,
    required this.onRefresh,
  });

  final List<PeerDevice> peers;
  final String? selectedId;
  final double gutter;

  /// True on phones where the list fills the screen instead of a sidebar.
  final bool dense;
  final String Function(PeerDevice peer) messagePreviewFor;
  final int Function(PeerDevice peer) pendingFor;
  final int Function(PeerDevice peer) unreadFor;
  final bool Function(PeerDevice peer) activeFor;
  final ValueChanged<String> onSelect;
  final VoidCallback onPair;
  final Future<void> Function() onRefresh;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final palette = SparkPalette.of(context);
    final text = Theme.of(context).textTheme;

    return Column(
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(
            dense ? gutter : SparkSpacing.md,
            SparkSpacing.sm,
            SparkSpacing.sm,
            SparkSpacing.sm,
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  l10n.conversations,
                  style: text.titleMedium,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              IconButton(
                tooltip: l10n.refresh,
                onPressed: onRefresh,
                icon: const Icon(
                  Icons.refresh_rounded,
                  size: SparkSizes.iconMd,
                ),
              ),
              FilledButton.tonalIcon(
                onPressed: onPair,
                icon: const Icon(
                  Icons.person_add_alt_1_rounded,
                  size: SparkSizes.iconMd,
                ),
                label: Text(l10n.pairAction),
              ),
            ],
          ),
        ),
        if (dense) Divider(height: 1, color: palette.border),
        Expanded(
          child: ListView.builder(
            padding: EdgeInsets.fromLTRB(
              dense ? gutter : SparkSpacing.sm,
              dense ? SparkSpacing.sm : 0,
              dense ? gutter : SparkSpacing.sm,
              SparkSpacing.lg,
            ),
            itemCount: peers.length,
            itemBuilder: (context, index) {
              final peer = peers[index];
              return Padding(
                padding: const EdgeInsets.only(bottom: SparkSpacing.sm),
                child: ConversationPeerTile(
                  name: peer.name,
                  icon: peer.icon,
                  online: peer.online,
                  trusted: peer.trusted,
                  selected: peer.id == selectedId,
                  statusLabel: peer.online ? l10n.online : l10n.offline,
                  preview: messagePreviewFor(peer),
                  pendingOffers: pendingFor(peer),
                  unread: unreadFor(peer),
                  active: activeFor(peer),
                  onTap: () => onSelect(peer.id),
                ),
              );
            },
          ),
        ),
      ],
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
    required this.messages,
    required this.nodeError,
    required this.online,
    required this.ending,
    this.onBack,
    required this.onRespondOffer,
    required this.onPause,
    required this.onCancel,
    required this.onCompose,
    required this.onSendText,
    required this.onShowMessageActions,
    required this.onRetryMessage,
    required this.onEndSession,
    required this.onPair,
    required this.onProbe,
    required this.onRetry,
  });

  final PeerDevice peer;
  final NodeStatus? status;
  final List<IncomingOffer> offers;
  final List<ActiveTransfer> activeTransfers;
  final List<HistoryEntry> history;
  final List<ChatMessageInfo> messages;
  final String? nodeError;
  final bool online;
  final bool ending;
  final VoidCallback? onBack;
  final Future<void> Function(IncomingOffer offer, bool accept) onRespondOffer;
  final Future<void> Function(ActiveTransfer transfer) onPause;
  final Future<void> Function(ActiveTransfer transfer) onCancel;
  final VoidCallback onCompose;
  final Future<bool> Function(String text) onSendText;
  final ValueChanged<ChatMessageInfo> onShowMessageActions;
  final ValueChanged<ChatMessageInfo> onRetryMessage;
  final VoidCallback onEndSession;
  final VoidCallback onPair;
  final VoidCallback onProbe;
  final Future<void> Function() onRetry;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final palette = SparkPalette.of(context);
    final text = Theme.of(context).textTheme;

    final activeBySession = <String, ActiveTransfer>{
      for (final transfer in activeTransfers) transfer.sessionId: transfer,
    };
    final historyBySession = <String, HistoryEntry>{
      for (final entry in history) entry.sessionId: entry,
    };
    final chatSessions = <String>{
      for (final message in messages)
        for (final attachment in message.attachments)
          if (attachment.transferId.isNotEmpty) attachment.transferId,
    };

    final timeline = <({int order, Widget child})>[];
    for (final message in messages) {
      final order = message.timelineAt;
      timeline.add((
        order: order,
        child: _MessageBubble(
          message: message,
          activeBySession: activeBySession,
          historyBySession: historyBySession,
          onPause: onPause,
          onCancel: onCancel,
          onLongPress: () => onShowMessageActions(message),
          onRetry: message.outgoing && message.failed
              ? () => onRetryMessage(message)
              : null,
        ),
      ));
    }

    final entries = [...history]
      ..sort((a, b) => a.startedAt.compareTo(b.startedAt));
    for (final entry in entries) {
      if (entry.state != 'completed' &&
          entry.state != 'failed' &&
          entry.state != 'cancelled') {
        continue;
      }
      // A chat attachment already renders this transfer's card and updates it
      // in place; adding a receipt here would duplicate the same send.
      if (chatSessions.contains(entry.sessionId)) continue;
      final receipt = ChatReceipt(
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
      );
      timeline.add((
        order: receipt.at.millisecondsSinceEpoch,
        child: ChatReceiptCard(receipt: receipt),
      ));
    }
    timeline.sort((a, b) => a.order.compareTo(b.order));

    final chronological = <Widget>[
      for (final item in timeline) item.child,
      for (final transfer in activeTransfers)
        if (!chatSessions.contains(transfer.sessionId))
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
          onBack: onBack,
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
          child: chronological.isEmpty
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
                    for (final item in chronological.reversed)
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
        if (!peer.trusted)
          _PairGate(
            peer: peer,
            enabled: !ending,
            online: online,
            onSendFiles: onCompose,
            onPair: onPair,
          )
        else
          _Composer(
            peer: peer,
            online: online,
            enabled: !ending,
            onAttach: onCompose,
            onSendText: onSendText,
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
    required this.onBack,
    required this.onProbe,
    required this.onEndSession,
  });

  final PeerDevice peer;
  final String subtitle;
  final bool autoTrusted;
  final bool ending;
  final bool online;
  final VoidCallback? onBack;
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
            horizontal: compact ? SparkSpacing.md : SparkSpacing.lg,
            vertical: compact ? SparkSpacing.xs : SparkSpacing.md,
          ),
          decoration: BoxDecoration(
            color: palette.canvas,
            border: Border(bottom: BorderSide(color: palette.border)),
          ),
          child: Row(
            children: [
              if (onBack != null) ...[
                IconButton(
                  tooltip: l10n.commonBack,
                  onPressed: onBack,
                  icon: const Icon(
                    Icons.arrow_back_rounded,
                    size: SparkSizes.iconMd,
                  ),
                ),
                const SizedBox(width: SparkSpacing.xs),
              ],
              avatar,
              SizedBox(width: compact ? SparkSpacing.sm : SparkSpacing.md),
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
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: SparkSpacing.xs,
                                vertical: 1,
                              ),
                              decoration: BoxDecoration(
                                color: palette.success.withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(
                                  SparkRadii.pill,
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.verified_user_rounded,
                                    size: SparkSizes.iconXs,
                                    color: palette.success,
                                  ),
                                  const SizedBox(width: 2),
                                  Text(
                                    l10n.trusted,
                                    style: text.labelSmall?.copyWith(
                                      color: palette.success,
                                    ),
                                    maxLines: 1,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ] else ...[
                          const SizedBox(width: SparkSpacing.xs),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: SparkSpacing.xs,
                              vertical: 1,
                            ),
                            decoration: BoxDecoration(
                              color: palette.warning.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(
                                SparkRadii.pill,
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.link_off_rounded,
                                  size: SparkSizes.iconXs,
                                  color: palette.warning,
                                ),
                                const SizedBox(width: 2),
                                Text(
                                  l10n.unpairedLabel,
                                  style: text.labelSmall?.copyWith(
                                    color: palette.warning,
                                  ),
                                  maxLines: 1,
                                ),
                              ],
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

class _MessageBubble extends StatelessWidget {
  const _MessageBubble({
    required this.message,
    required this.activeBySession,
    required this.historyBySession,
    required this.onPause,
    required this.onCancel,
    required this.onLongPress,
    this.onRetry,
  });

  final ChatMessageInfo message;
  final Map<String, ActiveTransfer> activeBySession;
  final Map<String, HistoryEntry> historyBySession;
  final Future<void> Function(ActiveTransfer transfer) onPause;
  final Future<void> Function(ActiveTransfer transfer) onCancel;
  final VoidCallback onLongPress;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final palette = SparkPalette.of(context);
    final text = Theme.of(context).textTheme;
    final outgoing = message.outgoing;
    final time = TimeOfDay.fromDateTime(message.timestamp).format(context);

    final status = message.failed
        ? l10n.messageFailedSend
        : message.sending
        ? l10n.messageSending
        : l10n.messageDelivered;

    return Align(
      alignment: outgoing ? Alignment.centerRight : Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: SparkSizes.bubbleMax),
        child: Material(
          color: outgoing ? palette.accentSoft : palette.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.only(
              topLeft: const Radius.circular(SparkRadii.lg),
              topRight: const Radius.circular(SparkRadii.lg),
              bottomLeft: Radius.circular(
                outgoing ? SparkRadii.lg : SparkRadii.xs,
              ),
              bottomRight: Radius.circular(
                outgoing ? SparkRadii.xs : SparkRadii.lg,
              ),
            ),
            side: BorderSide(color: palette.border),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onLongPress: onLongPress,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                SparkSpacing.md,
                SparkSpacing.sm,
                SparkSpacing.md,
                SparkSpacing.xs,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (message.text.isNotEmpty)
                    Text(
                      message.text,
                      style: text.bodyMedium?.copyWith(
                        color: palette.textPrimary,
                      ),
                    ),
                  for (var i = 0; i < message.attachments.length; i++)
                    Builder(
                      builder: (context) {
                        final attachment = message.attachments[i];
                        final transfer = activeBySession[attachment.transferId];
                        final history = historyBySession[attachment.transferId];
                        return Padding(
                          padding: EdgeInsets.only(
                            top: message.text.isNotEmpty || i > 0
                                ? SparkSpacing.xs
                                : 0,
                          ),
                          child: _ChatAttachmentCard(
                            attachment: attachment,
                            transfer: transfer,
                            history: history,
                            onPause: transfer != null && transfer.active
                                ? () => onPause(transfer)
                                : null,
                            onCancel: transfer != null && transfer.active
                                ? () => onCancel(transfer)
                                : null,
                          ),
                        );
                      },
                    ),
                  const SizedBox(height: SparkSpacing.xs),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        time,
                        style: text.labelSmall?.copyWith(
                          color: palette.textTertiary,
                        ),
                      ),
                      if (outgoing) ...[
                        const SizedBox(width: SparkSpacing.xs),
                        if (message.failed && onRetry != null)
                          Tooltip(
                            message: l10n.retryAction,
                            child: InkWell(
                              onTap: onRetry,
                              borderRadius: BorderRadius.circular(
                                SparkRadii.sm,
                              ),
                              child: Padding(
                                padding: const EdgeInsets.all(2),
                                child: Icon(
                                  Icons.refresh_rounded,
                                  size: SparkSizes.iconSm,
                                  color: palette.danger,
                                ),
                              ),
                            ),
                          )
                        else
                          Icon(
                            message.sending
                                ? Icons.schedule_rounded
                                : Icons.done_all_rounded,
                            size: SparkSizes.iconSm,
                            color: palette.textTertiary,
                          ),
                        const SizedBox(width: 2),
                        Text(
                          status,
                          style: text.labelSmall?.copyWith(
                            color: message.failed
                                ? palette.danger
                                : palette.textTertiary,
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ChatAttachmentCard extends StatelessWidget {
  const _ChatAttachmentCard({
    required this.attachment,
    this.transfer,
    this.history,
    this.onPause,
    this.onCancel,
  });

  final ChatAttachmentInfo attachment;
  final ActiveTransfer? transfer;
  final HistoryEntry? history;
  final VoidCallback? onPause;
  final VoidCallback? onCancel;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final palette = SparkPalette.of(context);
    final text = Theme.of(context).textTheme;
    final kindIcon = switch (attachment.kind) {
      'image' => Icons.image_outlined,
      'video' => Icons.movie_outlined,
      'audio' => Icons.audiotrack_rounded,
      _ => Icons.insert_drive_file_outlined,
    };
    final kindLabel = switch (attachment.kind) {
      'image' => l10n.attachmentKindImage,
      'video' => l10n.attachmentKindVideo,
      'audio' => l10n.attachmentKindAudio,
      _ => l10n.attachmentKindFile,
    };

    final live = transfer != null && transfer!.active;
    final failed = (transfer?.failed ?? false) || (history?.failed ?? false);
    final complete =
        !failed &&
        !live &&
        ((transfer?.complete ?? false) || history?.state == 'completed');
    final paused = transfer?.paused ?? false;
    final error = transfer?.error ?? history?.error;
    final total = live
        ? (transfer!.bytesTotal > 0 ? transfer!.bytesTotal : attachment.size)
        : (history?.totalBytes ?? attachment.size);
    final done = live
        ? transfer!.bytesDone
        : complete
        ? (history?.bytesDone ?? attachment.size)
        : (history?.bytesDone ?? 0);

    final String statusLabel;
    final Color statusColor;
    final IconData? statusIcon;
    if (live) {
      if (paused) {
        statusLabel = l10n.paused;
        statusColor = palette.warning;
      } else if (transfer!.waiting) {
        statusLabel = l10n.transferWaiting;
        statusColor = palette.textSecondary;
      } else if (transfer!.speedBps > 0) {
        statusLabel = formatSpeed(transfer!.speedBps);
        statusColor = palette.primary;
      } else {
        statusLabel = l10n.transferConnecting;
        statusColor = palette.textSecondary;
      }
      statusIcon = paused ? Icons.pause_rounded : Icons.sync_rounded;
    } else if (failed) {
      statusLabel = l10n.messageFailedTitle;
      statusColor = palette.danger;
      statusIcon = Icons.error_outline_rounded;
    } else if (complete) {
      final sent = history?.sent ?? true;
      statusLabel = sent ? l10n.messageSentTitle : l10n.messageReceivedTitle;
      statusColor = palette.success;
      statusIcon = Icons.check_circle_outline_rounded;
    } else {
      statusLabel = '$kindLabel · ${formatBytes(attachment.size)}';
      statusColor = palette.textTertiary;
      statusIcon = null;
    }

    return Container(
      padding: const EdgeInsets.all(SparkSpacing.sm),
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(SparkRadii.sm),
        border: Border.all(color: palette.border),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                kindIcon,
                size: SparkSizes.iconMd,
                color: palette.accentText,
              ),
              const SizedBox(width: SparkSpacing.sm),
              Flexible(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      attachment.name,
                      style: text.bodySmall?.copyWith(
                        color: palette.textPrimary,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    Text(
                      '$kindLabel · ${formatBytes(attachment.size)}',
                      style: text.labelSmall?.copyWith(
                        color: palette.textTertiary,
                      ),
                    ),
                  ],
                ),
              ),
              if (live && onPause != null)
                IconButton(
                  tooltip: paused ? l10n.resume : l10n.pause,
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(
                    minWidth: SparkSizes.iconMd + SparkSpacing.sm,
                    minHeight: SparkSizes.iconMd + SparkSpacing.sm,
                  ),
                  onPressed: onPause,
                  icon: Icon(
                    paused ? Icons.play_arrow_rounded : Icons.pause_rounded,
                    size: SparkSizes.iconMd,
                  ),
                ),
              if (live && onCancel != null)
                IconButton(
                  tooltip: l10n.cancel,
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(
                    minWidth: SparkSizes.iconMd + SparkSpacing.sm,
                    minHeight: SparkSizes.iconMd + SparkSpacing.sm,
                  ),
                  onPressed: onCancel,
                  icon: const Icon(
                    Icons.close_rounded,
                    size: SparkSizes.iconMd,
                  ),
                ),
            ],
          ),
          if (live) ...[
            const SizedBox(height: SparkSpacing.xs),
            ClipRRect(
              borderRadius: BorderRadius.circular(SparkRadii.pill),
              child: LinearProgressIndicator(
                value: transfer!.progress.clamp(0, 1),
                minHeight: 3,
                color: paused ? palette.warning : palette.primary,
                backgroundColor: palette.border,
              ),
            ),
          ],
          if (live || complete || failed) ...[
            const SizedBox(height: SparkSpacing.xs),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Flexible(
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (statusIcon != null) ...[
                        Icon(
                          statusIcon,
                          size: SparkSizes.iconSm,
                          color: statusColor,
                        ),
                        const SizedBox(width: 4),
                      ],
                      Flexible(
                        child: Text(
                          statusLabel,
                          style: text.labelSmall?.copyWith(color: statusColor),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ),
                if (live || complete)
                  Text(
                    '${formatBytes(done)} / ${formatBytes(total)}',
                    style: text.labelSmall?.copyWith(
                      color: palette.textTertiary,
                    ),
                  ),
              ],
            ),
            if (failed && error != null && error.isNotEmpty) ...[
              const SizedBox(height: 2),
              Text(
                error,
                style: text.labelSmall?.copyWith(color: palette.danger),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ],
        ],
      ),
    );
  }
}

class _PairGate extends StatelessWidget {
  const _PairGate({
    required this.peer,
    required this.enabled,
    required this.online,
    required this.onSendFiles,
    required this.onPair,
  });

  final PeerDevice peer;
  final bool enabled;
  final bool online;
  final VoidCallback onSendFiles;
  final VoidCallback onPair;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final palette = SparkPalette.of(context);
    final text = Theme.of(context).textTheme;
    final canSendFiles = enabled && online;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        SparkSpacing.lg,
        SparkSpacing.xs,
        SparkSpacing.lg,
        SparkSpacing.lg,
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: SparkSizes.threadMax),
          child: Container(
            padding: const EdgeInsets.all(SparkSpacing.md),
            decoration: BoxDecoration(
              color: palette.surfaceSunken,
              borderRadius: BorderRadius.circular(SparkRadii.md),
              border: Border.all(color: palette.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.link_rounded,
                      size: SparkSizes.iconMd,
                      color: palette.textTertiary,
                    ),
                    const SizedBox(width: SparkSpacing.sm),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(l10n.pairToChatTitle, style: text.titleSmall),
                          const SizedBox(height: 2),
                          Text(
                            l10n.pairToChatBody(peer.name),
                            style: text.bodySmall?.copyWith(
                              color: palette.textTertiary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: SparkSpacing.sm),
                Wrap(
                  spacing: SparkSpacing.sm,
                  runSpacing: SparkSpacing.xs,
                  alignment: WrapAlignment.end,
                  children: [
                    OutlinedButton(
                      onPressed: enabled ? onPair : null,
                      child: Text(l10n.pairNow),
                    ),
                    FilledButton.icon(
                      onPressed: canSendFiles ? onSendFiles : null,
                      icon: const Icon(
                        Icons.send_rounded,
                        size: SparkSizes.iconSm,
                      ),
                      label: Text(l10n.sendFilesTitle),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Composer extends StatefulWidget {
  const _Composer({
    required this.peer,
    required this.online,
    required this.enabled,
    required this.onAttach,
    required this.onSendText,
  });

  final PeerDevice peer;
  final bool online;
  final bool enabled;
  final VoidCallback onAttach;
  final Future<bool> Function(String text) onSendText;

  @override
  State<_Composer> createState() => _ComposerState();
}

class _ComposerState extends State<_Composer> {
  final TextEditingController _controller = TextEditingController();

  @override
  void initState() {
    super.initState();
    _controller.addListener(_onChanged);
  }

  @override
  void dispose() {
    _controller.removeListener(_onChanged);
    _controller.dispose();
    super.dispose();
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  bool get _canType => widget.online && widget.enabled;
  bool get _hasText => _controller.text.trim().isNotEmpty;

  Future<void> _submit() async {
    if (!_canType || !_hasText) return;
    final text = _controller.text;
    _controller.clear();
    final sent = await widget.onSendText(text);
    if (!sent && mounted && _controller.text.isEmpty) {
      _controller.text = text;
      _controller.selection = TextSelection.collapsed(offset: text.length);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final palette = SparkPalette.of(context);
    final textTheme = Theme.of(context).textTheme;
    final canSend = _canType && _hasText;
    final hint = widget.online
        ? l10n.composerHint(widget.peer.name)
        : l10n.composerOffline(widget.peer.name);

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        SparkSpacing.lg,
        SparkSpacing.xs,
        SparkSpacing.lg,
        SparkSpacing.lg,
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: SparkSizes.threadMax),
          child: Container(
            decoration: BoxDecoration(
              color: _canType ? palette.surface : palette.surfaceSunken,
              borderRadius: BorderRadius.circular(SparkRadii.xl),
              border: Border.all(color: palette.border),
            ),
            padding: const EdgeInsets.fromLTRB(
              SparkSpacing.xs,
              SparkSpacing.xs,
              SparkSpacing.xs,
              SparkSpacing.xs,
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                IconButton(
                  tooltip: l10n.chooseFilesAction,
                  onPressed: _canType ? widget.onAttach : null,
                  icon: Icon(
                    _canType
                        ? Icons.attach_file_rounded
                        : Icons.wifi_off_rounded,
                    size: SparkSizes.iconMd,
                    color: _canType
                        ? palette.textSecondary
                        : palette.textTertiary,
                  ),
                ),
                Expanded(
                  child: TextField(
                    controller: _controller,
                    enabled: _canType,
                    minLines: 1,
                    maxLines: 4,
                    textCapitalization: TextCapitalization.sentences,
                    style: textTheme.bodyMedium?.copyWith(
                      color: palette.textPrimary,
                    ),
                    decoration: InputDecoration(
                      isDense: true,
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      disabledBorder: InputBorder.none,
                      contentPadding: const EdgeInsets.symmetric(
                        vertical: SparkSpacing.md,
                      ),
                      hintText: hint,
                      hintStyle: textTheme.bodyMedium?.copyWith(
                        color: palette.textTertiary,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: SparkSpacing.xs),
                Tooltip(
                  message: l10n.sendAction,
                  child: Material(
                    color: canSend ? palette.primary : palette.surfaceSunken,
                    shape: const CircleBorder(),
                    child: InkWell(
                      customBorder: const CircleBorder(),
                      onTap: canSend ? _submit : null,
                      child: SizedBox(
                        width: SparkSizes.composerButton,
                        height: SparkSizes.composerButton,
                        child: Icon(
                          Icons.arrow_upward_rounded,
                          size: SparkSizes.iconMd,
                          color: canSend
                              ? palette.onPrimary
                              : palette.textTertiary,
                        ),
                      ),
                    ),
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
