import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sparkdrop/core/bridge/models.dart';
import 'package:sparkdrop/core/bridge/node_service.dart';
import 'package:sparkdrop/core/notifications/notification_service.dart';
import 'package:sparkdrop/core/platform/platform_integration.dart';
import 'package:sparkdrop/core/state/app_state.dart';
import 'package:sparkdrop/core/utils/formatters.dart';

/// A user-facing transfer event raised by the polling controller.
///
/// The shell listens to this stream so a finished or failed transfer is
/// announced in-app even when the OS notification is muted or the app is in
/// the foreground.
class NodeAlert {
  const NodeAlert({
    required this.kind,
    required this.sessionId,
    required this.peerName,
    required this.direction,
    required this.bytes,
    this.error,
    this.text = '',
    this.peerId = '',
  });

  /// `completed`, `failed` or `chat`.
  final String kind;
  final String sessionId;
  final String peerName;

  /// Peer id for chat alerts, empty for transfer alerts.
  final String peerId;

  /// `send` or `receive`.
  final String direction;
  final int bytes;
  final String? error;

  /// Message preview for `chat` alerts.
  final String text;

  bool get failed => kind == 'failed';
  bool get chat => kind == 'chat';
}

class NodeState {
  const NodeState({
    required this.snapshot,
    this.loading = true,
    this.error,
    this.bridgeVersion,
    this.protocolVersion,
    this.platformLinks = const [],
  });

  const NodeState.loading()
    : snapshot = NodeSnapshot.empty,
      loading = true,
      error = null,
      bridgeVersion = null,
      protocolVersion = null,
      platformLinks = const [];

  final NodeSnapshot snapshot;
  final bool loading;
  final String? error;
  final String? bridgeVersion;
  final int? protocolVersion;

  /// SSID/band/link-rate details reported by the Android or Windows shell.
  /// Rust remains the source of truth for which interfaces exist.
  final List<LocalLinkInfo> platformLinks;

  NodeState copyWith({
    NodeSnapshot? snapshot,
    bool? loading,
    String? error,
    String? bridgeVersion,
    int? protocolVersion,
    List<LocalLinkInfo>? platformLinks,
    bool clearError = false,
  }) {
    return NodeState(
      snapshot: snapshot ?? this.snapshot,
      loading: loading ?? this.loading,
      error: clearError ? null : error ?? this.error,
      bridgeVersion: bridgeVersion ?? this.bridgeVersion,
      protocolVersion: protocolVersion ?? this.protocolVersion,
      platformLinks: platformLinks ?? this.platformLinks,
    );
  }
}

final nodeProvider = NotifierProvider<NodeController, NodeState>(
  NodeController.new,
);

class NodeController extends Notifier<NodeState> {
  static const _pollInterval = Duration(milliseconds: 500);

  Timer? _timer;
  bool _polling = false;
  bool _bootstrapped = false;
  int _pollTick = 0;
  bool _disposed = false;
  final Map<String, String> _transferStates = <String, String>{};
  final Map<String, String> _transferRouteKinds = <String, String>{};
  final Set<String> _publishedReceives = <String>{};
  final StreamController<String> _routeSwitches =
      StreamController<String>.broadcast();
  final StreamController<NodeAlert> _alerts =
      StreamController<NodeAlert>.broadcast();
  bool _pairingWasSuccessful = false;
  String? _pairingState;
  DateTime? _lastForegroundAt;
  String? _lastForegroundText;
  int _lastChatRevision = -1;
  bool _chatSeenPrimed = false;
  bool _chatNotifyRunning = false;
  final Set<String> _seenChatIds = <String>{};

  /// Link kinds that a live transfer switched to after a failover.
  Stream<String> get routeSwitches => _routeSwitches.stream;

  /// Completed and failed transfers, emitted once per state change.
  Stream<NodeAlert> get alerts => _alerts.stream;

  @override
  NodeState build() {
    ref.onDispose(() {
      _disposed = true;
      _timer?.cancel();
      _timer = null;
      _routeSwitches.close();
      _alerts.close();
    });
    try {
      NotificationService.instance.attach();
    } catch (_) {
      // Unit tests may build the controller without a widget binding.
    }
    Future<void>.microtask(_bootstrap);
    return const NodeState.loading();
  }

  Future<void> _bootstrap() async {
    if (_bootstrapped) return;
    _bootstrapped = true;
    try {
      final service = NodeService.instance;
      await service.ensureInitialized();
      final config = <String, dynamic>{};
      if (PlatformIntegration.isAndroid) {
        await PlatformIntegration.requestNotificationPermission();
        final paths = await PlatformIntegration.paths();
        if (paths != null) {
          config['receive_dir'] = paths.receiveDir;
          config['identity'] = paths.identityPath;
          config['store'] = paths.storePath;
          config['name'] = paths.deviceName;
        }
      } else if (Platform.isIOS) {
        // iOS has no shell channel: keep identity and history inside the app
        // container and put received files where the Files app can see them.
        final home = Platform.environment['HOME'] ?? '';
        if (home.isNotEmpty) {
          final support = '$home/Library/Application Support/SparkDrop';
          config['receive_dir'] = '$home/Documents/SparkDrop';
          config['identity'] = '$support/identity.bin';
          config['store'] = '$support/sparkdrop.sqlite3';
        }
      } else if (Platform.isMacOS) {
        final home = Platform.environment['HOME'] ?? '';
        if (home.isNotEmpty) {
          final support = '$home/Library/Application Support/SparkDrop';
          config['identity'] = '$support/identity.bin';
          config['store'] = '$support/sparkdrop.sqlite3';
        }
      }
      final snapshot = await service.start(config: config);
      final version = await service.bridgeVersion();
      final protocol = await service.protocolVersion();
      _prime(snapshot);
      state = NodeState(
        snapshot: snapshot,
        loading: false,
        bridgeVersion: version,
        protocolVersion: protocol,
      );
      if (PlatformIntegration.isAndroid) {
        await PlatformIntegration.acquireMulticast();
        _lastForegroundText = _foregroundText(snapshot);
        await PlatformIntegration.startForeground(
          title: 'SparkDrop',
          text: _lastForegroundText!,
        );
      }
      _timer?.cancel();
      _timer = Timer.periodic(_pollInterval, (_) => _poll());
      unawaited(_refreshPlatformLinks());
    } catch (error) {
      _bootstrapped = false;
      state = state.copyWith(loading: false, error: error.toString());
    }
  }

  Future<void> _poll() async {
    if (_polling) return;
    _polling = true;
    try {
      final snapshot = await NodeService.instance.poll();
      _maybeNotify(snapshot);
      // The node answers twice a second. Re-publishing an identical payload
      // rebuilds every screen that watches the node and steals frames from
      // whatever animation is running, so keep the previous state object when
      // there is nothing new to draw.
      final unchanged =
          snapshot == state.snapshot && !state.loading && state.error == null;
      if (!unchanged) {
        state = state.copyWith(
          snapshot: snapshot,
          loading: false,
          clearError: true,
        );
      }
      if (PlatformIntegration.isAndroid) _updateForeground(snapshot);
      _pollTick += 1;
      if (_pollTick % 4 == 0) unawaited(_refreshPlatformLinks());
    } catch (error) {
      state = state.copyWith(error: error.toString());
    } finally {
      _polling = false;
    }
  }

  /// Platform link metadata is display-only and best effort: a failure keeps
  /// the previous values instead of showing an error banner.
  Future<void> _refreshPlatformLinks() async {
    if (!PlatformIntegration.supportsNetworkLinks) return;
    try {
      final links = await PlatformIntegration.networkLinks();
      if (!_disposed && links.isNotEmpty) {
        state = state.copyWith(platformLinks: links);
      }
    } catch (_) {
      // Keep the last known values.
    }
  }

  String _foregroundText(NodeSnapshot snapshot) {
    final vi = ref.read(localeProvider).languageCode == 'vi';
    final active = snapshot.transfers
        .where(
          (transfer) =>
              !transfer.complete && !transfer.failed && !transfer.paused,
        )
        .toList(growable: false);
    if (active.isEmpty) {
      return vi ? 'Đang chạy nền · sẵn sàng nhận' : 'Running in the background';
    }
    final transfer = active.first;
    final percent = transfer.bytesTotal > 0
        ? ' · ${(transfer.bytesDone * 100 / transfer.bytesTotal).clamp(0, 100).toStringAsFixed(0)}%'
        : '';
    final verb = transfer.direction == 'send'
        ? (vi ? 'Đang gửi' : 'Sending')
        : (vi ? 'Đang nhận' : 'Receiving');
    final extra = active.length > 1 ? ' (+${active.length - 1})' : '';
    return '$verb ${transfer.peerName}$percent$extra';
  }

  void _updateForeground(NodeSnapshot snapshot) {
    final text = _foregroundText(snapshot);
    if (text == _lastForegroundText) return;
    final now = DateTime.now();
    if (_lastForegroundAt != null &&
        now.difference(_lastForegroundAt!) < const Duration(seconds: 2)) {
      return;
    }
    _lastForegroundAt = now;
    _lastForegroundText = text;
    unawaited(
      PlatformIntegration.updateForeground(title: 'SparkDrop', text: text),
    );
  }

  void _prime(NodeSnapshot snapshot) {
    for (final offer in snapshot.offers) {
      NotificationService.instance.markSeen('offer:${offer.sessionId}');
    }
    _pairingWasSuccessful = snapshot.pairing?.succeeded ?? false;
    _pairingState = snapshot.pairing?.state;
    _lastChatRevision = snapshot.chatRevision;
    // Remember messages already stored at launch so they only show unread
    // badges and never raise a notification burst.
    unawaited(_primeChatSeen());
    _transferRouteKinds
      ..clear()
      ..addEntries(
        snapshot.transfers
            .where((transfer) => transfer.route?.kind != null)
            .map(
              (transfer) => MapEntry(transfer.sessionId, transfer.route!.kind),
            ),
      );
    _track(snapshot);
  }

  void _track(NodeSnapshot snapshot) {
    final previous = Map<String, String>.of(_transferRouteKinds);
    _transferStates
      ..clear()
      ..addEntries(
        snapshot.transfers.map(
          (transfer) => MapEntry(transfer.sessionId, transfer.state),
        ),
      );
    _transferRouteKinds.clear();
    for (final transfer in snapshot.transfers) {
      final kind = transfer.route?.kind;
      if (kind == null || kind.isEmpty) continue;
      _transferRouteKinds[transfer.sessionId] = kind;
      final before = previous[transfer.sessionId];
      if (before != null && before != kind && !_routeSwitches.isClosed) {
        _routeSwitches.add(kind);
      }
    }
  }

  void _maybeNotify(NodeSnapshot snapshot) {
    final settings = ref.read(appSettingsProvider);
    final notificationSettings = NotificationSettings(
      enabled: settings.notifications,
      offers: settings.notifyOffers,
      started: settings.notifyStarted,
      results: settings.notifyResults,
      pairing: settings.notifyPairing,
      chat: settings.notifyChat,
      onlyWhenBackground: settings.notifyOnlyBackground,
    );
    final vietnamese = ref.read(localeProvider).languageCode == 'vi';
    if (snapshot.chatRevision != _lastChatRevision) {
      _lastChatRevision = snapshot.chatRevision;
      unawaited(
        _notifyChatChanges(
          snapshot,
          notificationSettings,
          vietnamese: vietnamese,
        ),
      );
    }

    for (final offer in snapshot.offers) {
      unawaited(
        NotificationService.instance.notify(
          kind: NotificationKind.offer,
          key: 'offer:${offer.sessionId}',
          title: vietnamese ? 'Yêu cầu nhận tệp' : 'Incoming transfer request',
          body:
              '${offer.peerName} · ${offer.name} · ${offer.items} '
              '${vietnamese ? 'mục' : 'items'} · ${formatBytes(offer.bytes)}',
          settings: notificationSettings,
          route: '/',
        ),
      );
    }

    for (final transfer in snapshot.transfers) {
      final previous = _transferStates[transfer.sessionId];
      if (previous == transfer.state) continue;
      // A short transfer can start and finish between two polls. `previous`
      // is then null, so terminal states still need to raise an alert once;
      // `_prime` seeds sessions that already existed at launch.
      if (previous == null && transfer.state == 'active') {
        final receiving = transfer.direction != 'send';
        final title = receiving
            ? (vietnamese ? 'Có dữ liệu đang tới' : 'Incoming data')
            : (vietnamese ? 'Đang gửi tệp' : 'Sending files');
        final size = transfer.bytesTotal > 0
            ? ' · ${formatBytes(transfer.bytesTotal)}'
            : '';
        unawaited(
          NotificationService.instance.notify(
            kind: NotificationKind.started,
            key: 'start:${transfer.sessionId}',
            title: title,
            body: '${transfer.peerName}$size',
            settings: notificationSettings,
            route: '/',
          ),
        );
      }
      if (transfer.complete) {
        if (transfer.direction != 'send') {
          unawaited(_publishReceive(transfer));
        }
        final title = transfer.direction == 'send'
            ? (vietnamese ? 'Đã gửi xong' : 'Transfer sent')
            : (vietnamese ? 'Đã nhận xong' : 'Transfer received');
        unawaited(
          NotificationService.instance.notify(
            kind: NotificationKind.completed,
            key: 'done:${transfer.sessionId}',
            title: title,
            body: '${transfer.peerName} · ${formatBytes(transfer.bytesDone)}',
            settings: notificationSettings,
            route: '/',
          ),
        );
        _emitAlert(
          NodeAlert(
            kind: 'completed',
            sessionId: transfer.sessionId,
            peerName: transfer.peerName,
            direction: transfer.direction,
            bytes: transfer.bytesDone,
          ),
        );
      } else if (transfer.failed) {
        unawaited(
          NotificationService.instance.notify(
            kind: NotificationKind.failed,
            key: 'fail:${transfer.sessionId}',
            title: vietnamese ? 'Truyền thất bại' : 'Transfer failed',
            body: transfer.error == null
                ? transfer.peerName
                : '${transfer.peerName} · ${transfer.error}',
            settings: notificationSettings,
            route: '/',
          ),
        );
        _emitAlert(
          NodeAlert(
            kind: 'failed',
            sessionId: transfer.sessionId,
            peerName: transfer.peerName,
            direction: transfer.direction,
            bytes: transfer.bytesDone,
            error: transfer.error,
          ),
        );
      }
    }

    final pairing = snapshot.pairing;
    final pairingState = pairing?.state;
    if (pairing != null && pairing.needsSas && _pairingState != 'sas') {
      final peer =
          pairing.peerName ?? (vietnamese ? 'thiết bị mới' : 'the new device');
      unawaited(
        NotificationService.instance.notify(
          kind: NotificationKind.pairingRequest,
          key: 'pair:sas:${pairing.peerId ?? pairing.peerName ?? ''}',
          title: vietnamese ? 'Xác nhận ghép đôi' : 'Confirm pairing',
          body: vietnamese
              ? 'Mở SparkDrop để so sánh mã với $peer'
              : 'Open SparkDrop to compare the code with $peer',
          settings: notificationSettings,
          route: '/trusted',
        ),
      );
    }
    if (pairing != null &&
        pairing.state == 'error' &&
        _pairingState != null &&
        _pairingState != 'error') {
      unawaited(
        NotificationService.instance.notify(
          kind: NotificationKind.failed,
          key: 'pair:error:${pairing.peerId ?? pairing.peerName ?? ''}',
          title: vietnamese ? 'Ghép đôi thất bại' : 'Pairing failed',
          body: pairing.error ?? pairing.peerName ?? '',
          settings: notificationSettings,
          route: '/trusted',
        ),
      );
    }
    final succeeded = pairing?.succeeded ?? false;
    if (succeeded && !_pairingWasSuccessful) {
      unawaited(
        NotificationService.instance.notify(
          kind: NotificationKind.paired,
          key: 'paired:${pairing?.peerName ?? ''}',
          title: vietnamese ? 'Đã ghép đôi' : 'Paired',
          body:
              pairing?.peerName ?? (vietnamese ? 'Thiết bị mới' : 'New device'),
          settings: notificationSettings,
          route: '/trusted',
        ),
      );
    }
    _pairingWasSuccessful = succeeded;
    _pairingState = pairingState;
    _track(snapshot);
  }

  Future<void> _primeChatSeen() async {
    try {
      final list = await NodeService.instance.chatList(limit: 500);
      _seenChatIds.addAll(
        list.messages
            .where((message) => !message.outgoing)
            .map((message) => message.messageId),
      );
      _chatSeenPrimed = true;
    } catch (_) {
      // The poll loop retries the chat revision notification next time.
    }
  }

  /// Notify and alert once for every newly arrived incoming message.
  Future<void> _notifyChatChanges(
    NodeSnapshot snapshot,
    NotificationSettings notificationSettings, {
    required bool vietnamese,
  }) async {
    if (_chatNotifyRunning || _disposed) return;
    _chatNotifyRunning = true;
    try {
      if (!_chatSeenPrimed) {
        await _primeChatSeen();
        return;
      }
      final list = await NodeService.instance.chatList(limit: 100);
      final names = <String, String>{
        for (final peer in snapshot.peers) peer.id: peer.name,
      };
      for (final message in list.messages) {
        if (message.outgoing) continue;
        if (!_seenChatIds.add(message.messageId)) continue;
        final preview = message.text.isNotEmpty
            ? message.text
            : message.attachments.isNotEmpty
            ? message.attachments.first.name
            : '';
        final peerName =
            names[message.peerId] ??
            (vietnamese ? 'Thiết bị đã ghép đôi' : 'Paired device');
        unawaited(
          NotificationService.instance.notify(
            kind: NotificationKind.chat,
            key: 'chat:${message.messageId}',
            title: peerName,
            body: preview,
            settings: notificationSettings,
            route: '/devices',
          ),
        );
        _emitAlert(
          NodeAlert(
            kind: 'chat',
            sessionId: message.messageId,
            peerName: peerName,
            peerId: message.peerId,
            direction: 'receive',
            bytes: 0,
            text: preview,
          ),
        );
      }
      if (_seenChatIds.length > 2000) {
        final keep = _seenChatIds.skip(_seenChatIds.length - 1000).toSet();
        _seenChatIds
          ..clear()
          ..addAll(keep);
      }
    } catch (_) {
      // Chat alerting is best-effort; the persisted unread badge still works.
    } finally {
      _chatNotifyRunning = false;
    }
  }

  /// Publish a completed receive into the folder the user chose.
  ///
  /// Rust always receives into app-private external storage. Without this copy
  /// the files live under `Android/data/...`, which most file managers hide.
  /// Only the entries this session wrote are copied: `savePath` is the shared
  /// receive root, so publishing it wholesale would duplicate older sessions.
  Future<void> _publishReceive(ActiveTransfer transfer) async {
    if (!PlatformIntegration.isAndroid) return;
    final path = transfer.savePath;
    if (path == null || path.isEmpty) return;
    if (!_publishedReceives.add(transfer.sessionId)) return;
    final sources = transfer.roots.isEmpty
        ? <String>[path]
        : [
            for (final root in transfer.roots)
              '$path${Platform.pathSeparator}$root',
          ];
    // Best effort: History keeps the manual "Save to Downloads" action as a
    // fallback when a legacy permission prompt was declined.
    await PlatformIntegration.publishReceived(sources);
  }

  void _emitAlert(NodeAlert alert) {
    if (!_alerts.isClosed) _alerts.add(alert);
  }

  Future<void> refresh() async {
    if (_timer == null) {
      _bootstrapped = false;
      await _bootstrap();
      return;
    }
    await _poll();
  }

  Future<void> send({
    required String peer,
    required List<String> paths,
    int? streams,
    String? resume,
  }) async {
    await NodeService.instance.send(
      peer: peer,
      paths: paths,
      streams: streams,
      resume: resume,
    );
    await _poll();
  }

  Future<void> netTest({required String peer, int? bytes}) async {
    await NodeService.instance.netTest(peer: peer, bytes: bytes);
    await _poll();
  }

  /// Local network self-test; works with no other device online.
  Future<void> netBench({String? host, int? bytes}) async {
    await NodeService.instance.netBench(host: host, bytes: bytes);
    await _poll();
  }

  Future<String> exportLogs() => NodeService.instance.exportLogs();

  Future<void> pause(ActiveTransfer transfer) async {
    await NodeService.instance.sessionAction(
      transfer.sessionId,
      transfer.paused ? 'resume' : 'pause',
    );
    await _poll();
  }

  Future<void> cancel(ActiveTransfer transfer) async {
    await NodeService.instance.sessionAction(transfer.sessionId, 'cancel');
    await _poll();
  }

  /// End a temporary conversation: cancel its live transfers, reject its
  /// pending offers and delete its persisted history rows.
  Future<void> clearSession(String peerId) async {
    final snapshot = state.snapshot;
    for (final offer in snapshot.offers) {
      if (offer.peerId != peerId) continue;
      try {
        await NodeService.instance.respondOffer(offer.sessionId, false);
      } catch (_) {
        // Already answered or timed out.
      }
    }
    for (final transfer in snapshot.transfers) {
      if (transfer.peerId != peerId) continue;
      if (!transfer.active || transfer.complete) continue;
      try {
        await NodeService.instance.sessionAction(transfer.sessionId, 'cancel');
      } catch (_) {
        // Receive sessions are cancelled by the peer side; nothing to send.
      }
    }
    await NodeService.instance.chatClear(peer: peerId);
    await NodeService.instance.clearHistory(peer: peerId);
    await _poll();
  }

  Future<ChatListResult> chatList({String? peer, int? limit}) =>
      NodeService.instance.chatList(peer: peer, limit: limit);

  Future<ChatMessageInfo> chatSend({
    required String peer,
    String text = '',
    List<Map<String, dynamic>> attachments = const [],
    String? messageId,
  }) async {
    final message = await NodeService.instance.chatSend(
      peer: peer,
      text: text,
      attachments: attachments,
      messageId: messageId,
    );
    await _poll();
    return message;
  }

  Future<int> chatMarkRead(String peer) async {
    final changed = await NodeService.instance.chatMarkRead(peer);
    if (changed > 0) await _poll();
    return changed;
  }

  Future<int> chatClear({String? peer}) async {
    final cleared = await NodeService.instance.chatClear(peer: peer);
    if (cleared > 0) await _poll();
    return cleared;
  }

  Future<bool> chatRemove(String messageId) async {
    final removed = await NodeService.instance.chatRemove(messageId);
    if (removed) await _poll();
    return removed;
  }

  Future<void> respondOffer(IncomingOffer offer, bool accept) async {
    await NodeService.instance.respondOffer(offer.sessionId, accept);
    await _poll();
  }

  Future<void> startPairReceive({String? kind}) async {
    await NodeService.instance.pairStartReceive(kind: kind);
    await _poll();
  }

  Future<void> startPairSend({
    String? address,
    String? pin,
    String? qr,
    String? fingerprint,
  }) async {
    await NodeService.instance.pairStartSend(
      address: address,
      pin: pin,
      qr: qr,
      fingerprint: fingerprint,
    );
    await _poll();
  }

  Future<void> confirmPairing(bool accepted) async {
    await NodeService.instance.pairConfirm(accepted);
    await _poll();
  }

  Future<void> cancelPairing() async {
    await NodeService.instance.pairCancel();
    await _poll();
  }

  Future<void> forget(String id) async {
    await NodeService.instance.trustedRemove(id);
    await _poll();
  }

  Future<void> setAutoAcceptDevice(String id, bool enabled) async {
    await NodeService.instance.trustedAuto(id, enabled);
  }

  Future<void> setDeviceName(String name) async {
    await NodeService.instance.updateSettings({'device_name': name});
    await _poll();
  }

  Future<void> setReceiveDir(String path) async {
    await NodeService.instance.updateSettings({'receive_dir': path});
    await _poll();
  }

  Future<void> setAutoAccept(bool value) async {
    await NodeService.instance.updateSettings({'auto_accept': value});
    await _poll();
  }

  Future<void> setMaxThreads(int value) async {
    await NodeService.instance.updateSettings({'max_threads': value});
    await _poll();
  }

  Future<void> setTransferProfile(String value) async {
    await NodeService.instance.updateSettings({'transfer_profile': value});
    await _poll();
  }

  Future<void> setAutoSelectRoutes(bool value) async {
    await NodeService.instance.routeSet(autoSelect: value);
    await _poll();
  }

  /// Pin a peer to one route key, or clear the override with `null`/`auto`.
  Future<void> setRoutePin(String peer, String? route) async {
    await NodeService.instance.routeSet(peer: peer, pin: route ?? 'auto');
    await _poll();
  }

  Future<void> setPort(int value) async {
    await NodeService.instance.updateSettings({'port': value});
    await _poll();
  }

  Future<List<HistoryEntry>> history() => NodeService.instance.history();

  Future<List<MediaEntry>> mediaList() => NodeService.instance.mediaList();

  Future<bool> removeMedia(String session) =>
      NodeService.instance.removeHistory(session);

  Future<List<TrustedDeviceInfo>> trustedDevices() =>
      NodeService.instance.trustedList();

  Future<NodeSettingsInfo> settings() => NodeService.instance.settings();
}
