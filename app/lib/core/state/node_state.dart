import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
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

  /// `completed`, `failed`, `chat` or `publish`.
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

  /// A completed receive could not be copied to visible storage yet.
  bool get publish => kind == 'publish';
}

class NodeState {
  const NodeState({
    required this.snapshot,
    this.loading = true,
    this.error,
    this.bridgeVersion,
    this.protocolVersion,
    this.platformLinks = const [],
    this.pendingPublishCount = 0,
    this.publishError,
  });

  const NodeState.loading()
    : snapshot = NodeSnapshot.empty,
      loading = true,
      error = null,
      bridgeVersion = null,
      protocolVersion = null,
      platformLinks = const [],
      pendingPublishCount = 0,
      publishError = null;

  final NodeSnapshot snapshot;
  final bool loading;
  final String? error;
  final String? bridgeVersion;
  final int? protocolVersion;

  /// SSID/band/link-rate details reported by the Android or Windows shell.
  /// Rust remains the source of truth for which interfaces exist.
  final List<LocalLinkInfo> platformLinks;

  /// Completed Android receives still waiting to be copied out of app storage.
  final int pendingPublishCount;

  /// Shell error code for the pending publish (e.g. `permission_denied`).
  final String? publishError;

  NodeState copyWith({
    NodeSnapshot? snapshot,
    bool? loading,
    String? error,
    String? bridgeVersion,
    int? protocolVersion,
    List<LocalLinkInfo>? platformLinks,
    int? pendingPublishCount,
    String? publishError,
    bool clearError = false,
    bool clearPublishError = false,
  }) {
    return NodeState(
      snapshot: snapshot ?? this.snapshot,
      loading: loading ?? this.loading,
      error: clearError ? null : error ?? this.error,
      bridgeVersion: bridgeVersion ?? this.bridgeVersion,
      protocolVersion: protocolVersion ?? this.protocolVersion,
      platformLinks: platformLinks ?? this.platformLinks,
      pendingPublishCount: pendingPublishCount ?? this.pendingPublishCount,
      publishError: clearPublishError
          ? null
          : publishError ?? this.publishError,
    );
  }
}

/// A completed receive whose staging files have not yet been confirmed in the
/// visible destination. Persisted in SharedPreferences on Android so a failed
/// SAF copy or denied legacy permission is retried across restarts instead of
/// silently leaving the files under `Android/data/...`.
class _PendingReceivePublish {
  _PendingReceivePublish(this.sessionId, this.sources);

  final String sessionId;
  List<String> sources;

  Map<String, dynamic> toJson() => {
    'session_id': sessionId,
    'sources': sources,
  };

  static _PendingReceivePublish? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final sessionId = raw['session_id'];
    if (sessionId is! String || sessionId.isEmpty) return null;
    final sources = <String>[
      if (raw['sources'] is List)
        for (final item in raw['sources'] as List)
          if (item is String && item.isNotEmpty) item,
    ];
    if (sources.isEmpty) return null;
    return _PendingReceivePublish(sessionId, sources);
  }
}

/// Completed receives whose item paths are still under app-private Android
/// staging were never confirmed published — for example when the process died
/// between Rust recording completion and Dart persisting the publish queue.
/// History rows without item metadata are legacy rows and are left alone.
/// Keep only source paths that still live under app-private staging. On legacy
/// Android with storage permission Rust receives straight into the visible
/// folder, so those files must not be copied again by the publish queue.
@visibleForTesting
List<String> stagedPublishSources(List<String> sources, String stagingRoot) {
  if (stagingRoot.isEmpty) return const [];
  final separator = Platform.pathSeparator;
  final root = stagingRoot.endsWith(separator)
      ? stagingRoot
      : '$stagingRoot$separator';
  return [
    for (final source in sources)
      if (source.startsWith(root)) source,
  ];
}

@visibleForTesting
List<String> recoverablePublishSources(HistoryEntry entry, String stagingRoot) {
  if (entry.sent || entry.active || entry.state != 'completed') {
    return const [];
  }
  if (stagingRoot.isEmpty || entry.items.isEmpty) return const [];
  final separator = Platform.pathSeparator;
  final root = stagingRoot.endsWith(separator)
      ? stagingRoot
      : '$stagingRoot$separator';
  return [
    for (final item in entry.items)
      if (!item.external && item.path.startsWith(root)) item.path,
  ];
}

/// Resolve the staged source paths a completed receive wrote.
///
/// Rust stores the single-root path already joined into `savePath`; for
/// multi-root transfers `savePath` is the shared receive root and `roots`
/// names the top-level entries. Joining a single root a second time yields
/// `<root>/<root>` (nonexistent), which used to leave every single-file or
/// single-folder receive stuck in app-private staging.
@visibleForTesting
List<String> publishSourcesFor(ActiveTransfer transfer) {
  final path = transfer.savePath;
  if (path == null || path.isEmpty) return const [];
  final separator = Platform.pathSeparator;
  final roots = transfer.roots;
  if (roots.length == 1) {
    final root = roots.first;
    final alreadyJoined =
        path == root ||
        path.endsWith('$separator$root') ||
        path.endsWith('/$root') ||
        path.endsWith('\\$root');
    return [alreadyJoined ? path : '$path$separator$root'];
  }
  if (roots.length > 1) {
    return [for (final root in roots) '$path$separator$root'];
  }
  return [path];
}

final nodeProvider = NotifierProvider<NodeController, NodeState>(
  NodeController.new,
);

class NodeController extends Notifier<NodeState> {
  static const _pollInterval = Duration(milliseconds: 500);
  static const _pendingPublishesKey = 'pending_receives';
  static const _publishedReceivesKey = 'published_receives';
  static const _maxPublishedReceives = 500;

  Timer? _timer;
  bool _polling = false;
  bool _bootstrapped = false;
  int _pollTick = 0;
  bool _disposed = false;
  final Map<String, String> _transferStates = <String, String>{};
  final Map<String, String> _transferRouteKinds = <String, String>{};
  final Set<String> _publishedReceives = <String>{};
  final List<String> _publishedOrder = <String>[];
  final Map<String, _PendingReceivePublish> _pendingPublishes =
      <String, _PendingReceivePublish>{};
  bool _publishesLoaded = false;
  bool _publishPumpRunning = false;
  String _androidStagingRoot = '';
  String _androidReceiveDir = '';
  bool _promptOnNextPublish = false;
  int _publishNextAttemptAt = 0;
  int _publishFailures = 0;
  String? _lastPublishError;
  final Set<String> _warnedPublishSessions = <String>{};
  Future<void> _publishWriteChain = Future<void>.value();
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
        // Take the multicast lock before starting the Rust node so its first
        // discovery packets are not filtered while Wi-Fi power save is active.
        await PlatformIntegration.acquireMulticast();
        final paths = await PlatformIntegration.paths();
        if (paths != null) {
          _androidReceiveDir = paths.receiveDir;
          _androidStagingRoot = paths.stagingDir.isNotEmpty
              ? paths.stagingDir
              : paths.receiveDir;
          config['receive_dir'] = paths.receiveDir;
          config['force_receive_dir'] = true;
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
      if (PlatformIntegration.isAndroid) {
        await _loadPublishState();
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
        _lastForegroundText = _foregroundText(snapshot);
        await PlatformIntegration.startForeground(
          title: 'SparkDrop',
          text: _lastForegroundText!,
        );
        _syncPublishState();
        unawaited(_recoverPendingReceives());
        unawaited(
          PlatformIntegration.prepareReceiveDestination().then((_) {
            if (!_disposed) return refreshReceiveDestination();
          }),
        );
        unawaited(_pumpPublishes());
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
      if (PlatformIntegration.isAndroid) {
        _updateForeground(snapshot);
        unawaited(_pumpPublishes());
      }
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
    final previousStates = Map<String, String>.of(_transferStates);
    _transferStates
      ..clear()
      ..addEntries(
        snapshot.transfers.map(
          (transfer) => MapEntry(transfer.sessionId, transfer.state),
        ),
      );
    // A receive that completed while Flutter was detached from the activity
    // (or between polls during launch) is already in "completed" state here;
    // enqueue it explicitly instead of relying on a state transition. Do not
    // enqueue the same completed row on every later poll: the process keeps
    // live transfer rows for its whole lifetime, so re-queuing an old session
    // after its id ages out of the bounded published-id cache would duplicate
    // it in the visible destination.
    for (final transfer in snapshot.transfers) {
      if (transfer.complete &&
          transfer.direction != 'send' &&
          previousStates[transfer.sessionId] != 'completed') {
        _queuePublish(transfer);
      }
    }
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
          _queuePublish(transfer);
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

  /// Re-queue completed receives that still have item paths in Android staging
  /// but never made it into the persisted publish queue (the process can die
  /// between Rust completing the receive and Dart's next poll).
  Future<void> _recoverPendingReceives() async {
    if (!PlatformIntegration.isAndroid ||
        _disposed ||
        _androidStagingRoot.isEmpty) {
      return;
    }
    try {
      final history = await NodeService.instance.history();
      if (_disposed) return;
      var added = false;
      for (final entry in history) {
        if (_pendingPublishes.containsKey(entry.sessionId) ||
            _publishedReceives.contains(entry.sessionId)) {
          continue;
        }
        final sources = recoverablePublishSources(entry, _androidStagingRoot);
        if (sources.isEmpty) continue;
        _pendingPublishes[entry.sessionId] = _PendingReceivePublish(
          entry.sessionId,
          sources,
        );
        added = true;
      }
      if (!added) return;
      _publishNextAttemptAt = 0;
      _syncPublishState();
      _persistPublishState();
      unawaited(_pumpPublishes());
    } catch (error) {
      debugPrint('sparkdrop: recover pending receives failed: $error');
    }
  }

  /// Queue a completed receive for publishing into the visible destination.
  ///
  /// Rust always receives into app-private external storage. Without this copy
  /// the files live under `Android/data/...`, which most file managers hide.
  /// Only the entries this session wrote are copied: `savePath` is the shared
  /// receive root, so publishing it wholesale would duplicate older sessions.
  /// A session is only marked published after the shell confirms the copy;
  /// failures stay queued (and persisted) for retry.
  void _queuePublish(ActiveTransfer transfer) {
    if (!PlatformIntegration.isAndroid) return;
    final path = transfer.savePath;
    if (path == null || path.isEmpty) return;
    final sessionId = transfer.sessionId;
    if (sessionId.isEmpty) return;
    if (_publishedReceives.contains(sessionId)) return;
    if (_pendingPublishes.containsKey(sessionId)) return;
    final sources = stagedPublishSources(
      publishSourcesFor(transfer),
      _androidStagingRoot,
    );
    if (sources.isEmpty) return;
    _pendingPublishes[sessionId] = _PendingReceivePublish(sessionId, sources);
    _publishNextAttemptAt = 0;
    _syncPublishState();
    _persistPublishState();
    unawaited(_pumpPublishes());
  }

  /// Re-read the shell's current receive destination and point Rust at it.
  /// Picking a filesystem-backed folder on legacy Android (or granting storage
  /// permission after startup) switches receiving from app-private staging to
  /// the visible folder, so each file is written once instead of copied twice.
  ///
  /// With [ensureStorageAccess] the shell first asks for legacy storage access
  /// (including after an earlier denial) so a newly picked folder can be
  /// written directly instead of failing in the publish queue.
  Future<void> refreshReceiveDestination({
    bool ensureStorageAccess = false,
  }) async {
    if (!PlatformIntegration.isAndroid || _disposed) return;
    try {
      if (ensureStorageAccess) {
        await PlatformIntegration.prepareReceiveDestination(force: true);
        if (_disposed) return;
      }
      final paths = await PlatformIntegration.paths();
      if (paths == null || _disposed) return;
      if (paths.stagingDir.isNotEmpty) {
        _androidStagingRoot = paths.stagingDir;
      }
      final next = paths.receiveDir;
      if (next.isEmpty || next == _androidReceiveDir) return;
      await NodeService.instance.updateSettings({'receive_dir': next});
      _androidReceiveDir = next;
      if (!_disposed) await _poll();
    } catch (error) {
      debugPrint('sparkdrop: refresh receive destination failed: $error');
    }
  }

  /// Retry pending publishes immediately, e.g. after the user picks a folder
  /// or explicitly asks to grant storage access again.
  void retryPublishes({bool prompt = false}) {
    if (!PlatformIntegration.isAndroid) return;
    _publishFailures = 0;
    _publishNextAttemptAt = 0;
    if (prompt) _promptOnNextPublish = true;
    unawaited(_pumpPublishes());
  }

  void _syncPublishState() {
    if (_disposed) return;
    final pending = _pendingPublishes.length;
    final error = pending == 0 ? null : _lastPublishError;
    if (state.pendingPublishCount == pending && state.publishError == error) {
      return;
    }
    state = state.copyWith(
      pendingPublishCount: pending,
      publishError: error,
      clearPublishError: error == null,
    );
  }

  String? _publishMessage(String? error) {
    if (error == null || error.isEmpty) return null;
    if (error == 'permission_denied' || error == 'folder_permission_lost') {
      return error;
    }
    return 'write_failed';
  }

  Future<void> _loadPublishState() async {
    if (_publishesLoaded) return;
    _publishesLoaded = true;
    try {
      final published = await PlatformIntegration.readPreference(
        _publishedReceivesKey,
      );
      if (published != null && published.isNotEmpty) {
        final decoded = jsonDecode(published);
        if (decoded is List) {
          for (final item in decoded) {
            if (item is String && item.isNotEmpty) {
              if (_publishedReceives.add(item)) {
                _publishedOrder.add(item);
              }
            }
          }
        }
      }
      final pending = await PlatformIntegration.readPreference(
        _pendingPublishesKey,
      );
      if (pending != null && pending.isNotEmpty) {
        final decoded = jsonDecode(pending);
        if (decoded is List) {
          for (final item in decoded) {
            final entry = _PendingReceivePublish.fromJson(item);
            if (entry != null &&
                !_publishedReceives.contains(entry.sessionId)) {
              _pendingPublishes[entry.sessionId] = entry;
            }
          }
        }
      }
    } catch (error) {
      debugPrint('sparkdrop: publish state unavailable: $error');
    }
  }

  void _markPublished(String sessionId) {
    if (!_publishedReceives.add(sessionId)) return;
    _publishedOrder.add(sessionId);
    final overflow = _publishedOrder.length - _maxPublishedReceives;
    if (overflow > 0) {
      for (final old in _publishedOrder.take(overflow)) {
        _publishedReceives.remove(old);
      }
      _publishedOrder.removeRange(0, overflow);
    }
  }

  void _persistPublishState() {
    if (!PlatformIntegration.isAndroid) return;
    final pending = jsonEncode([
      for (final entry in _pendingPublishes.values) entry.toJson(),
    ]);
    final published = jsonEncode(_publishedOrder);
    _publishWriteChain = _publishWriteChain
        .then((_) async {
          await PlatformIntegration.writePreference(
            _pendingPublishesKey,
            pending,
          );
          await PlatformIntegration.writePreference(
            _publishedReceivesKey,
            published,
          );
        })
        .catchError((Object error) {
          debugPrint('sparkdrop: publish state save failed: $error');
        });
  }

  /// Update history/media paths for the sources that were just copied, then
  /// remove only those verified staging roots strictly inside Android staging.
  ///
  /// Cleanup runs only after relocation succeeded, so a crash or database
  /// failure can never leave a history row pointing at a deleted file.
  Future<void> _relocateAndCleanup(
    String sessionId,
    ReceivePublishResult result,
  ) async {
    final published = result.published;
    if (published.isEmpty) return;
    try {
      final relocated = await NodeService.instance.relocateReceive(
        session: sessionId,
        items: published,
        target: result.target.isEmpty ? null : result.target,
      );
      if (relocated.isEmpty) return;
      await PlatformIntegration.cleanupPublished(relocated);
    } catch (error) {
      debugPrint('sparkdrop: relocate published receive failed: $error');
    }
  }

  /// Publish queued receives one at a time, retrying failures with backoff.
  ///
  /// The shell returns which source roots still failed, so a partial copy is
  /// retried without duplicating the roots that already landed.
  Future<void> _pumpPublishes() async {
    if (!PlatformIntegration.isAndroid) return;
    if (_publishPumpRunning || _pendingPublishes.isEmpty || _disposed) return;
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    if (nowMs < _publishNextAttemptAt) return;
    _publishPumpRunning = true;
    try {
      while (!_disposed && _pendingPublishes.isNotEmpty) {
        if (DateTime.now().millisecondsSinceEpoch < _publishNextAttemptAt) {
          break;
        }
        final pending = _pendingPublishes.values.first;
        final manual = _promptOnNextPublish;
        _promptOnNextPublish = false;
        final result = await PlatformIntegration.publishReceived(
          pending.sources,
          manual: manual,
        );
        if (_disposed) return;
        if (result.warning == 'folder_permission_lost') {
          // The shell could not open the stale SAF selection and fell back to
          // public Downloads; refresh the label so settings matches reality.
          // Label sync is best-effort and must not turn a completed publish
          // into a retry that copies the files twice.
          try {
            final label = await PlatformIntegration.receiveFolderName();
            if (!_disposed && label.isNotEmpty) {
              await ref.read(receiveFolderProvider.notifier).set(label);
            }
          } catch (error) {
            debugPrint('sparkdrop: receive folder label sync failed: $error');
          }
          if (_warnedPublishSessions.add(pending.sessionId)) {
            _emitAlert(
              NodeAlert(
                kind: 'publish',
                sessionId: pending.sessionId,
                peerName: '',
                direction: 'receive',
                bytes: 0,
                error: 'folder_permission_lost',
              ),
            );
          }
        }
        await _relocateAndCleanup(pending.sessionId, result);
        if (result.complete) {
          _pendingPublishes.remove(pending.sessionId);
          _markPublished(pending.sessionId);
          _publishFailures = 0;
          _publishNextAttemptAt = 0;
          _lastPublishError = null;
          _syncPublishState();
          _persistPublishState();
          // Publishing may have just obtained legacy storage permission, so
          // future receives can write straight to the visible folder.
          unawaited(refreshReceiveDestination());
          continue;
        }
        // Only retry the roots the shell could not write. If it reported no
        // specific failure (unexpected empty result), retry the whole set.
        if (result.failed.isNotEmpty) {
          pending.sources = List<String>.of(result.failed);
        }
        _publishFailures += 1;
        final error = _publishMessage(result.error) ?? 'write_failed';
        if (result.permissionDenied && error == 'write_failed') {
          _lastPublishError = 'permission_denied';
        } else {
          _lastPublishError = error;
        }
        if (_lastPublishError != null &&
            _warnedPublishSessions.add(
              'error:${pending.sessionId}:$_lastPublishError',
            )) {
          _emitAlert(
            NodeAlert(
              kind: 'publish',
              sessionId: pending.sessionId,
              peerName: '',
              direction: 'receive',
              bytes: 0,
              error: _lastPublishError,
            ),
          );
        }
        debugPrint('sparkdrop: receive publish pending: $_lastPublishError');
        _syncPublishState();
        final baseSeconds = result.permissionDenied ? 30 : 3;
        final shift = (_publishFailures - 1).clamp(0, 3);
        final delaySeconds = (baseSeconds * (1 << shift)).clamp(1, 120);
        _publishNextAttemptAt =
            DateTime.now().millisecondsSinceEpoch + delaySeconds * 1000;
        _persistPublishState();
        break;
      }
    } catch (error) {
      _publishFailures += 1;
      _lastPublishError = 'publish_failed';
      _publishNextAttemptAt = DateTime.now().millisecondsSinceEpoch + 15000;
      debugPrint('sparkdrop: publish pump failed: $error');
      _syncPublishState();
    } finally {
      _publishPumpRunning = false;
    }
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

  Future<ActiveTransfer> send({
    required String peer,
    required List<String> paths,
    int? streams,
    String? resume,
  }) async {
    final transfer = await NodeService.instance.send(
      peer: peer,
      paths: paths,
      streams: streams,
      resume: resume,
    );
    await _poll();
    return transfer;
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

  /// Write diagnostics and, on Android, copy the file out of app-private
  /// storage into the chosen receive folder or public `Download/SparkDrop`.
  /// The returned path is the real visible destination, not the internal one.
  Future<String> exportLogs() async {
    final internal = await NodeService.instance.exportLogs();
    if (!PlatformIntegration.isAndroid) return internal;
    final result = await PlatformIntegration.publishReceived([
      internal,
    ], manual: true);
    if (!result.ok) {
      throw PublishException(
        result.permissionDenied
            ? 'permission_denied'
            : (result.error ?? 'write_failed'),
        warning: result.warning,
      );
    }
    final saved = result.saved;
    if (saved.isEmpty) {
      throw const PublishException('write_failed');
    }
    final first = saved.first;
    var label = '';
    if (!first.startsWith('/') &&
        !first.startsWith(r'\') &&
        !first.startsWith('Download/') &&
        !first.contains('/')) {
      // SAF tree results only contain the document name; fetch the folder
      // label so the confirmation points at the visible destination.
      try {
        label = await PlatformIntegration.receiveFolderName();
        if (label.isNotEmpty) {
          await ref.read(receiveFolderProvider.notifier).set(label);
        }
      } catch (_) {
        // Label sync is best-effort; the result below is still accurate.
      }
    }
    final resolved = resolvePublishedLocation(saved: saved, folderLabel: label);
    if (resolved.isEmpty) {
      throw const PublishException('write_failed');
    }
    return resolved;
  }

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
