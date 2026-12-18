// Renders every SparkDrop screen at desktop and mobile sizes and writes the
// PNG files to docs/screenshots. Run it explicitly; it is not part of the
// normal test suite because golden images depend on the host font renderer.
//
//   cd app
//   flutter test tool/screenshots/capture_screenshots_test.dart
//
// The fake node below supplies deterministic devices, transfers and history so
// the images match the real UI without needing a live Rust node.
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sparkdrop/app.dart';
import 'package:sparkdrop/core/bridge/models.dart';
import 'package:sparkdrop/core/platform/platform_integration.dart';
import 'package:sparkdrop/core/routing/app_router.dart';
import 'package:sparkdrop/core/state/app_preferences.dart';
import 'package:sparkdrop/core/state/app_state.dart';
import 'package:sparkdrop/core/state/node_state.dart';
import 'package:sparkdrop/core/state/ui_state.dart';
import 'package:sparkdrop/core/theme/app_theme.dart';
import 'package:sparkdrop/core/widgets/spark_logo.dart';
import 'package:sparkdrop/core/widgets/spark_notice.dart';
import 'package:sparkdrop/features/devices/widgets/pair_dialog.dart';
import 'package:sparkdrop/features/diagnostics/widgets/peer_probe_sheet.dart';
import 'package:sparkdrop/features/transfers/widgets/receive_offer_dialog.dart';

const _captureKey = Key('screenshot-root');
const _desktop = Size(1280, 800);
const _mobile = Size(390, 844);

class _FakeNode extends NodeController {
  _FakeNode(
    this.snapshot,
    this.historyEntries,
    this.pairing,
    this.chatMessages,
  );

  final NodeSnapshot snapshot;
  final List<HistoryEntry> historyEntries;
  final List<ChatMessageInfo> chatMessages;
  PairingState? pairing;

  @override
  NodeState build() => NodeState(
    snapshot: snapshot,
    loading: false,
    bridgeVersion: '0.5.4',
    protocolVersion: 6,
  );

  @override
  Future<void> refresh() async {}

  NodeSnapshot get current => state.snapshot;

  void setSnapshot(NodeSnapshot value) {
    state = state.copyWith(snapshot: value);
  }

  @override
  Future<List<HistoryEntry>> history() async => historyEntries;

  @override
  Future<ChatListResult> chatList({String? peer, int? limit}) async {
    return ChatListResult(
      messages: [
        for (final message in chatMessages)
          if (peer == null || message.peerId == peer) message,
      ],
      revision: 1,
    );
  }

  @override
  Future<List<MediaEntry>> mediaList() async => _media();

  @override
  Future<void> startPairReceive({String? kind}) async => _showPairing();

  @override
  Future<void> startPairSend({
    String? address,
    String? pin,
    String? qr,
    String? fingerprint,
  }) async {}

  @override
  Future<void> confirmPairing(bool accepted) async {}

  @override
  Future<void> cancelPairing() async {}

  @override
  Future<void> respondOffer(IncomingOffer offer, bool accept) async {}

  @override
  Future<ActiveTransfer> send({
    required String peer,
    required List<String> paths,
    int? streams,
    String? resume,
  }) async => ActiveTransfer(
    sessionId: resume ?? 'session-shot',
    direction: 'send',
    peerId: peer,
    peerName: 'DESKTOP-7UN9CGG',
    state: 'active',
    bytesDone: 0,
    bytesTotal: 0,
    filesDone: 0,
    filesTotal: paths.length,
    speedBps: 0,
    startedAt: 1700000000,
  );

  @override
  Future<void> pause(ActiveTransfer transfer) async {}

  @override
  Future<void> cancel(ActiveTransfer transfer) async {}

  @override
  Future<void> netTest({required String peer, int? bytes}) async {}

  @override
  Future<String> exportLogs() async =>
      r'C:\Users\gnasv\Downloads\sparkdrop-logs';

  void _showPairing() {
    state = state.copyWith(snapshot: _withPairing(pairing));
  }

  NodeSnapshot _withPairing(PairingState? value) => NodeSnapshot(
    running: snapshot.running,
    status: snapshot.status,
    peers: snapshot.peers,
    transfers: snapshot.transfers,
    offers: snapshot.offers,
    warnings: snapshot.warnings,
    pairing: value,
    probe: snapshot.probe,
    chatRevision: snapshot.chatRevision,
    chatUnread: snapshot.chatUnread,
  );

  void setProbe(ProbeInfo? value) {
    final current = state.snapshot;
    state = state.copyWith(
      snapshot: NodeSnapshot(
        running: current.running,
        status: current.status,
        peers: current.peers,
        transfers: current.transfers,
        offers: current.offers,
        warnings: current.warnings,
        pairing: current.pairing,
        probe: value,
        chatRevision: current.chatRevision,
        chatUnread: current.chatUnread,
      ),
    );
  }
}

PairingState _pairingWaiting() => const PairingState(
  mode: 'receive',
  state: 'waiting',
  pin: '418203',
  qr:
      'sparkdrop://pair?v=6&id=8f3c1a7d9e2b4056&fp='
      '8f3c1a7d9e2b4056a1b2c3d4e5f60718293a4b5c6d7e8f90a1b2c3d4e5f60718'
      '&ip=192.168.1.10&port=47200&name=Gnas-PC&secret='
      'b7c1e9f0a2d34c56e7f8091a2b3c4d5e',
  address: '192.168.1.10:47200',
);

NodeSnapshot _snapshot() {
  const fingerprint =
      '8f3c1a7d9e2b4056a1b2c3d4e5f60718293a4b5c6d7e8f90a1b2c3d4e5f60718';
  final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
  return NodeSnapshot(
    running: true,
    status: NodeStatus(
      deviceId: '8f3c1a7d9e2b4056',
      fingerprint: fingerprint,
      name: 'Gnas-PC',
      platform: 'windows',
      port: 47200,
      receiveDir: r'C:\Users\gnasv\Downloads\SparkDrop',
      autoAccept: false,
      maxThreads: 6,
      conflict: 'rename',
      startedAt: now - 3600,
      interfaces: const ['192.168.1.10', '192.168.42.10'],
      links: const [
        LocalLinkInfo(
          kind: 'wifi',
          interface: 'Wi-Fi',
          address: '192.168.1.10',
          prefixLen: 24,
          linkMbps: 144,
          ssid: 'Home 5G',
          bandGhz: 5,
          channel: 44,
        ),
        LocalLinkInfo(
          kind: 'usb',
          interface: 'USB tethering',
          address: '192.168.42.10',
          prefixLen: 24,
          linkMbps: 480,
        ),
        LocalLinkInfo(
          kind: 'ethernet',
          interface: 'Ethernet',
          address: '10.0.0.10',
          prefixLen: 24,
          linkMbps: 1000,
        ),
      ],
    ),
    peers: [
      PeerDevice(
        id: '3d5e7f9012345678',
        name: 'Laptop-01',
        platform: 'windows',
        address: '192.168.1.24:47200',
        fingerprint:
            '3d5e7f9012345678a1b2c3d4e5f60718293a4b5c6d7e8f90a1b2c3d4e5f60718',
        trusted: true,
        online: true,
        source: 'udp+mdns',
        addresses: const [
          PeerAddress(
            host: '192.168.1.24',
            port: 47200,
            kind: 'wifi',
            interface: 'Wi-Fi',
            rttMs: 6,
            mbps: 9.4,
            source: 'udp+mdns',
            score: 0.92,
            measured: true,
            recommended: true,
            fastest: true,
          ),
          PeerAddress(
            host: '192.168.42.24',
            port: 47200,
            kind: 'usb',
            interface: 'USB tethering',
            rttMs: 2,
            mbps: 38.4,
            source: 'stored',
            score: 0.84,
            measured: true,
            mostStable: true,
          ),
        ],
        recommendation: const RouteRecommendation(
          route: 'wifi',
          address: '192.168.1.24:47200',
          kind: 'wifi',
          score: 0.92,
          reason: 'best',
          measured: true,
          fastest: true,
          mostStable: false,
          pinned: false,
          routeCount: 2,
          mbps: 9.4,
          rttMs: 6,
          successRate: 0.98,
        ),
      ),
      PeerDevice(
        id: '77f0e1d2c3b4a596',
        name: 'MacBook Pro',
        platform: 'macos',
        address: '192.168.1.18:47200',
        fingerprint:
            '77f0e1d2c3b4a596a1b2c3d4e5f60718293a4b5c6d7e8f90a1b2c3d4e5f60718',
        trusted: true,
        online: true,
        source: 'mdns',
      ),
      PeerDevice(
        id: '9a8b7c6d5e4f3021',
        name: 'Pixel 9 Pro',
        platform: 'android',
        address: '192.168.1.31:47200',
        fingerprint:
            '9a8b7c6d5e4f3021a1b2c3d4e5f60718293a4b5c6d7e8f90a1b2c3d4e5f60718',
        trusted: false,
        online: true,
        source: 'udp',
      ),
      PeerDevice(
        id: '5e4d3c2b1a0f9e8d',
        name: 'iPad Air',
        platform: 'ios',
        address: '192.168.1.42:47200',
        fingerprint:
            '5e4d3c2b1a0f9e8da1b2c3d4e5f60718293a4b5c6d7e8f90a1b2c3d4e5f60718',
        trusted: false,
        online: false,
        lastSeen: now - 7200,
        source: 'mdns',
      ),
      PeerDevice(
        id: '1f2e3d4c5b6a7988',
        name: 'Office NAS',
        platform: 'linux',
        address: '192.168.1.8:47200',
        fingerprint:
            '1f2e3d4c5b6a7988a1b2c3d4e5f60718293a4b5c6d7e8f90a1b2c3d4e5f60718',
        trusted: true,
        online: false,
        lastSeen: now - 184000,
        source: 'udp',
      ),
    ],
    transfers: [
      ActiveTransfer(
        sessionId: 'b1a4c9d2e3f40516',
        direction: 'send',
        peerId: '3d5e7f9012345678',
        peerName: 'Laptop-01',
        state: 'active',
        bytesDone: 1240000000,
        bytesTotal: 2800000000,
        filesDone: 214,
        filesTotal: 480,
        speedBps: 86400000,
        etaSeconds: 18,
        route: const TransferRoute(
          kind: 'usb',
          address: '192.168.42.24:47200',
          interface: 'USB tethering',
          mbps: 38.4,
          rttMs: 2,
        ),
        files: const [
          FileEntryInfo(
            fileId: 1,
            path: r'Photos\2026\IMG_4821.jpg',
            size: 8421376,
            status: 'completed',
          ),
          FileEntryInfo(
            fileId: 2,
            path: r'Photos\2026\IMG_4822.jpg',
            size: 9134080,
            status: 'completed',
          ),
          FileEntryInfo(
            fileId: 3,
            path: r'Photos\2026\IMG_4823.jpg',
            size: 7864320,
            status: 'pending',
          ),
        ],
      ),
      ActiveTransfer(
        sessionId: 'c2b5d0e3f4a51627',
        direction: 'receive',
        peerId: '9a8b7c6d5e4f3021',
        peerName: 'Pixel 9 Pro',
        state: 'completed',
        bytesDone: 380000000,
        bytesTotal: 380000000,
        filesDone: 96,
        filesTotal: 96,
        speedBps: 0,
        etaSeconds: 0,
        savePath: r'C:\Users\gnasv\Downloads\SparkDrop\Camera',
      ),
    ],
    offers: const [],
    warnings: const [],
    chatRevision: 1,
    chatUnread: const {'77f0e1d2c3b4a596': 2},
    probe: const ProbeInfo(
      state: 'done',
      peerId: '3d5e7f9012345678',
      peerName: 'Laptop-01',
      bytes: 33554432,
      elapsedMs: 420,
      bytesPerSecond: 79891504,
    ),
  );
}

/// Local conversation history shown in the Devices tab and chat bubbles.
List<ChatMessageInfo> _chatMessages() {
  final now = DateTime.now().millisecondsSinceEpoch;
  final nowSeconds = now ~/ 1000;
  return [
    ChatMessageInfo(
      messageId: 'a1b2c3d4e5f607180000000000000001',
      peerId: '3d5e7f9012345678',
      direction: 'incoming',
      sentAt: now - 360000,
      receivedAt: nowSeconds - 360,
      text: 'Bộ ảnh chuyến đi đã có chưa? Gửi mình với nhé.',
      status: 'read',
    ),
    ChatMessageInfo(
      messageId: 'a1b2c3d4e5f607180000000000000002',
      peerId: '3d5e7f9012345678',
      direction: 'outgoing',
      sentAt: now - 300000,
      receivedAt: nowSeconds - 300,
      text: 'Có ngay! Mình gửi cả thư mục Holiday Photos.',
      status: 'delivered',
    ),
    ChatMessageInfo(
      messageId: 'a1b2c3d4e5f607180000000000000003',
      peerId: '3d5e7f9012345678',
      direction: 'outgoing',
      sentAt: now - 240000,
      receivedAt: nowSeconds - 240,
      text: '',
      status: 'delivered',
      attachments: const [
        ChatAttachmentInfo(name: 'IMG_4821.jpg', size: 8421376, kind: 'image'),
      ],
    ),
    ChatMessageInfo(
      messageId: 'a1b2c3d4e5f607180000000000000004',
      peerId: '3d5e7f9012345678',
      direction: 'incoming',
      sentAt: now - 90000,
      receivedAt: nowSeconds - 90,
      text: 'Nhận rồi, ảnh nét lắm. Cảm ơn bạn!',
      status: 'delivered',
    ),
    ChatMessageInfo(
      messageId: 'a1b2c3d4e5f607180000000000000011',
      peerId: '77f0e1d2c3b4a596',
      direction: 'incoming',
      sentAt: now - 60000,
      receivedAt: nowSeconds - 60,
      text: 'Bản thiết kế mới đã xong chưa?',
      status: 'delivered',
    ),
    ChatMessageInfo(
      messageId: 'a1b2c3d4e5f607180000000000000021',
      peerId: '9a8b7c6d5e4f3021',
      direction: 'incoming',
      sentAt: now - 1200000,
      receivedAt: nowSeconds - 1200,
      text: 'Đã nhận ảnh, cảm ơn!',
      status: 'delivered',
    ),
  ];
}

List<HistoryEntry> _history() {
  final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
  return [
    HistoryEntry(
      sessionId: 'a1b2c3d4e5f60718',
      peerId: '3d5e7f9012345678',
      peerName: 'Laptop-01',
      direction: 'send',
      state: 'completed',
      totalBytes: 2800000000,
      bytesDone: 2800000000,
      fileCount: 480,
      filesDone: 480,
      startedAt: now - 480,
      finishedAt: now - 420,
      sourcePaths: const [r'C:\Users\gnasv\Pictures\2026'],
    ),
    HistoryEntry(
      sessionId: 'b2c3d4e5f6071829',
      peerId: '77f0e1d2c3b4a596',
      peerName: 'MacBook Pro',
      direction: 'receive',
      state: 'completed',
      totalBytes: 140000000,
      bytesDone: 140000000,
      fileCount: 12,
      filesDone: 12,
      startedAt: now - 5400,
      finishedAt: now - 5380,
      savePath: r'C:\Users\gnasv\Downloads\SparkDrop\Designs',
    ),
    HistoryEntry(
      sessionId: 'c3d4e5f60718293a',
      peerId: '9a8b7c6d5e4f3021',
      peerName: 'Pixel 9 Pro',
      direction: 'receive',
      state: 'completed',
      totalBytes: 740000000,
      bytesDone: 740000000,
      fileCount: 2,
      filesDone: 2,
      startedAt: now - 7200,
      finishedAt: now - 7000,
      savePath: r'C:\Users\gnasv\Downloads\SparkDrop\Camera',
    ),
    HistoryEntry(
      sessionId: 'd4e5f60718293a4b',
      peerId: '5e4d3c2b1a0f9e8d',
      peerName: 'iPad Air',
      direction: 'send',
      state: 'completed',
      totalBytes: 18400000,
      bytesDone: 18400000,
      fileCount: 36,
      filesDone: 36,
      startedAt: now - 106400,
      finishedAt: now - 106300,
      sourcePaths: const [r'C:\Users\gnasv\Documents\Notes'],
    ),
    HistoryEntry(
      sessionId: 'e5f60718293a4b5c',
      peerId: '77f0e1d2c3b4a596',
      peerName: 'MacBook Pro',
      direction: 'send',
      state: 'failed',
      totalBytes: 420000000,
      bytesDone: 173000000,
      fileCount: 8,
      filesDone: 3,
      startedAt: now - 172800,
      finishedAt: now - 172700,
      error: 'connection lost',
      sourcePaths: const [r'C:\Users\gnasv\Videos\Clip.mkv'],
    ),
  ];
}

/// Completed receives with the on-disk status Rust would return: one intact
/// session, one with a deleted and a changed file.
List<MediaEntry> _media() {
  final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
  return [
    MediaEntry(
      sessionId: 'c2b5d0e3f4a51627',
      peerId: '9a8b7c6d5e4f3021',
      peerName: 'Pixel 9 Pro',
      startedAt: now - 1800,
      finishedAt: now - 1700,
      savePath: r'C:\Users\gnasv\Downloads\SparkDrop\Camera',
      bytes: 380000000,
      fileCount: 96,
      items: const [
        MediaItem(
          name: 'Camera',
          path: r'C:\Users\gnasv\Downloads\SparkDrop\Camera',
          size: 380000000,
          modifiedAt: 1763000000,
          dir: true,
          status: 'ok',
        ),
      ],
      status: 'ok',
      missingCount: 0,
      changedCount: 0,
    ),
    MediaEntry(
      sessionId: 'b2c3d4e5f6071829',
      peerId: '77f0e1d2c3b4a596',
      peerName: 'MacBook Pro',
      startedAt: now - 5400,
      finishedAt: now - 5380,
      savePath: r'C:\Users\gnasv\Downloads\SparkDrop\Designs',
      bytes: 140000000,
      fileCount: 3,
      items: const [
        MediaItem(
          name: 'homepage.sketch',
          path: r'C:\Users\gnasv\Downloads\SparkDrop\Designs\homepage.sketch',
          size: 96000000,
          modifiedAt: 1763000000,
          dir: false,
          status: 'ok',
        ),
        MediaItem(
          name: 'old-logo.svg',
          path: r'C:\Users\gnasv\Downloads\SparkDrop\Designs\old-logo.svg',
          size: 12000000,
          modifiedAt: 1763000000,
          dir: false,
          status: 'missing',
        ),
        MediaItem(
          name: 'tokens.json',
          path: r'C:\Users\gnasv\Downloads\SparkDrop\Designs\tokens.json',
          size: 32000000,
          modifiedAt: 1763000000,
          dir: false,
          status: 'modified',
        ),
      ],
      status: 'missing',
      missingCount: 1,
      changedCount: 1,
    ),
  ];
}

const _offer = IncomingOffer(
  sessionId: 'f60718293a4b5c6d',
  name: 'Holiday photos',
  peerName: 'Pixel 9 Pro',
  bytes: 1240000000,
  items: 84,
  scanning: false,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    AppPreferences.instance.persist = false;
    await (FontLoader(
      'Inter',
    )..addFont(rootBundle.load('assets/fonts/InterVariable.ttf'))).load();
    await (FontLoader('JetBrainsMono')
          ..addFont(rootBundle.load('assets/fonts/JetBrainsMono-Variable.ttf')))
        .load();
    await _loadMaterialIcons();
    await Directory('../docs/screenshots').create(recursive: true);
  });

  testWidgets('capture every screen on desktop and mobile', (tester) async {
    final fake = _FakeNode(
      _snapshot(),
      _history(),
      _pairingWaiting(),
      _chatMessages(),
    );
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(() => debugDefaultTargetPlatformOverride = null);

    await _boot(tester, fake);
    await _shootShell(tester, fake);
    await _shootLightTheme(tester);
    await _shootDialogs(tester, fake);
    await _shootWatch(tester);
    await _shootLogos(tester);
    debugDefaultTargetPlatformOverride = null;

    await tester.pumpWidget(const SizedBox.shrink());
  });
}

/// Loads the real Material icon font so the captures show icons instead of the
/// square placeholders the test font (Ahem) draws.
Future<void> _loadMaterialIcons() async {
  final root = Platform.environment['FLUTTER_ROOT'];
  final cache = root != null && root.isNotEmpty
      ? Directory('$root/bin/cache')
      : _cacheDirFromExecutable();
  if (cache == null) return;
  final file = File(
    '${cache.path}${Platform.pathSeparator}artifacts'
    '${Platform.pathSeparator}material_fonts'
    '${Platform.pathSeparator}MaterialIcons-Regular.otf',
  );
  if (!file.existsSync()) return;
  final bytes = ByteData.sublistView(file.readAsBytesSync());
  await (FontLoader('MaterialIcons')..addFont(Future.value(bytes))).load();
}

/// In `flutter test` the tester binary lives at
/// `<flutter>/bin/cache/artifacts/engine/<platform>/flutter_tester`.
Directory? _cacheDirFromExecutable() {
  var dir = File(Platform.resolvedExecutable).parent;
  for (var i = 0; i < 6; i++) {
    if (dir.path.replaceAll(r'\', '/').endsWith('/bin/cache')) return dir;
    final parent = dir.parent;
    if (parent.path == dir.path) break;
    dir = parent;
  }
  return null;
}

/// Small sparse files so the send screen can show a realistic item list.
List<String> _demoPaths() {
  final folder = Directory(
    '${Directory.systemTemp.path}${Platform.pathSeparator}sparkdrop-demo'
    '${Platform.pathSeparator}Holiday Photos',
  )..createSync(recursive: true);
  const sizes = {
    'IMG_4821.jpg': 8421376,
    'IMG_4822.jpg': 9134080,
    'IMG_4823.jpg': 7864320,
  };
  for (final entry in sizes.entries) {
    final file = File('${folder.path}${Platform.pathSeparator}${entry.key}');
    if (file.existsSync()) continue;
    final raf = file.openSync(mode: FileMode.write);
    raf.truncateSync(entry.value);
    raf.closeSync();
  }
  return [folder.path];
}

Future<void> _boot(WidgetTester tester, _FakeNode fake) async {
  tester.view.devicePixelRatio = 2;
  tester.view.physicalSize = _desktop * 2;
  await tester.pumpWidget(
    ProviderScope(
      overrides: [nodeProvider.overrideWith(() => fake)],
      child: const RepaintBoundary(key: _captureKey, child: SparkDropApp()),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 900));
  appRouter.go('/');
  await _settle(tester);
}

Future<void> _shootShell(WidgetTester tester, _FakeNode fake) async {
  final sendRoute = Uri(
    path: '/send',
    queryParameters: {
      'device': '3d5e7f9012345678',
      'paths': jsonEncode(_demoPaths()),
    },
  ).toString();
  final multiSendRoute = Uri(
    path: '/send',
    queryParameters: {
      'device': '3d5e7f9012345678,9a8b7c6d5e4f3021',
      'paths': jsonEncode(_demoPaths()),
    },
  ).toString();
  final routes = [
    ('/', 'home'),
    ('/welcome', 'welcome'),
    ('/transfers', 'transfers'),
    ('/history', 'history'),
    ('/devices', 'conversations'),
    ('/trusted', 'devices'),
    ('/settings', 'settings'),
    ('/connection', 'connection'),
    ('/diagnostics', 'diagnostics'),
    (sendRoute, 'send'),
    (multiSendRoute, 'send-multi'),
  ];

  final container = ProviderScope.containerOf(
    tester.element(find.byType(SparkDropApp)),
  );

  for (final size in const [
    ('desktop', _desktop, TargetPlatform.windows),
    ('mobile', _mobile, TargetPlatform.android),
  ]) {
    debugDefaultTargetPlatformOverride = size.$3;
    await _resize(tester, size.$2, pixelRatio: 2);
    // Open the thread with bubbles and a file message on both form factors.
    container.read(selectedPeerProvider.notifier).select('3d5e7f9012345678');
    for (final route in routes) {
      appRouter.go(route.$1);
      await _settle(tester);
      await _capture(tester, '${size.$1}-${route.$2}');
    }

    // Also keep the phone's full-width conversation list.
    if (size.$1 == 'mobile') {
      container.read(selectedPeerProvider.notifier).select(null);
      appRouter.go('/devices');
      await _settle(tester);
      await _capture(tester, 'mobile-conversation-list');
      container.read(selectedPeerProvider.notifier).select('3d5e7f9012345678');
    }

    // The Devices tab keeps two segments; capture the media one too.
    appRouter.go('/devices');
    await _settle(tester);
    container.read(devicesViewProvider.notifier).show(DevicesView.media);
    await _settle(tester);
    await _capture(tester, '${size.$1}-media');
    container.read(devicesViewProvider.notifier).show(DevicesView.devices);
    await _settle(tester);
  }
}

Future<void> _shootLightTheme(WidgetTester tester) async {
  final context = tester.element(find.byType(SparkDropApp));
  final container = ProviderScope.containerOf(context);
  container.read(themeModeProvider.notifier).set(ThemeMode.light);
  try {
    await _settle(tester);
    await tester.pump(const Duration(seconds: 1));
    for (final size in const [('desktop', _desktop), ('mobile', _mobile)]) {
      await _resize(tester, size.$2, pixelRatio: 2);
      appRouter.go('/');
      await _settle(tester);
      await tester.pump(const Duration(seconds: 1));
      await _capture(tester, '${size.$1}-home-light');
    }
  } finally {
    container.read(themeModeProvider.notifier).set(ThemeMode.dark);
    await _settle(tester);
    await tester.pump(const Duration(seconds: 1));
  }
}

Future<void> _shootDialogs(WidgetTester tester, _FakeNode fake) async {
  for (final size in const [
    ('desktop', _desktop, TargetPlatform.windows),
    ('mobile', _mobile, TargetPlatform.android),
  ]) {
    debugDefaultTargetPlatformOverride = size.$3;
    await _resize(tester, size.$2, pixelRatio: 2);
    appRouter.go('/');
    await _settle(tester);

    final context = tester.element(find.byType(Scaffold).first);
    unawaitedPairDialog(context);
    await _settle(tester);
    await _capture(tester, '${size.$1}-pair');
    Navigator.of(context).pop();
    await _settle(tester);

    unawaitedOfferDialog(context);
    await _settle(tester);
    await _capture(tester, '${size.$1}-offer');
    Navigator.of(context).pop();
    await _settle(tester);

    showSparkNotice(
      context,
      title: 'Transfer complete',
      message: 'Holiday photos · 1.24 GB received from Pixel 9 Pro',
      kind: SparkNoticeKind.success,
    );
    await _settle(tester);
    await _capture(tester, '${size.$1}-notice-success');
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    await _settle(tester);

    showSparkNotice(
      context,
      title: 'Transfer failed',
      message: 'MacBook Pro · connection lost',
      kind: SparkNoticeKind.error,
    );
    await _settle(tester);
    await _capture(tester, '${size.$1}-notice-error');
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    await _settle(tester);

    final peer = fake.current.peers.firstWhere((item) => item.online);
    fake.setProbe(
      ProbeInfo(
        state: 'running',
        peerId: peer.id,
        peerName: peer.name,
        bytes: 32 * 1024 * 1024,
        elapsedMs: 0,
        bytesPerSecond: 0,
      ),
    );
    PeerProbeSheet.show(context, peer);
    await _settle(tester);
    await _capture(tester, '${size.$1}-probe-running');
    fake.setProbe(
      ProbeInfo(
        state: 'done',
        peerId: peer.id,
        peerName: peer.name,
        bytes: 32 * 1024 * 1024,
        elapsedMs: 420,
        bytesPerSecond: 79891504,
      ),
    );
    await _settle(tester);
    await _capture(tester, '${size.$1}-probe-done');
    Navigator.of(context).pop();
    await _settle(tester);
  }
}

Future<void> _shootWatch(WidgetTester tester) async {
  debugDefaultTargetPlatformOverride = TargetPlatform.android;
  // ignore: invalid_use_of_visible_for_testing_member
  PlatformIntegration.debugRoundScreen = true;
  try {
    await _resize(tester, const Size(300, 300), pixelRatio: 3);
    appRouter.go('/');
    await _settle(tester);
    await tester.pump(const Duration(milliseconds: 350));
    await _capture(tester, 'watch-now');

    await tester.tap(find.byKey(const ValueKey('watch-nav-1')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 450));
    await _capture(tester, 'watch-devices');

    await tester.tap(find.byKey(const ValueKey('watch-nav-2')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 450));
    await _capture(tester, 'watch-settings');

    // A wide special frame moves the nav strip to the leading edge.
    await _resize(tester, const Size(400, 200), pixelRatio: 3);
    appRouter.go('/');
    await _settle(tester);
    await tester.pump(const Duration(milliseconds: 350));
    await _capture(tester, 'watch-wide');
  } finally {
    // ignore: invalid_use_of_visible_for_testing_member
    PlatformIntegration.debugRoundScreen = false;
  }
}

void unawaitedPairDialog(BuildContext context) {
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => const PairDeviceDialog(initialMode: PairMode.receive),
  );
}

void unawaitedOfferDialog(BuildContext context) {
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => const ReceiveOfferDialog(offer: _offer),
  );
}

/// Renders the three brand phases on a brand surface for README/docs.
Future<void> _shootLogos(WidgetTester tester) async {
  await _resize(tester, const Size(512, 512), pixelRatio: 1);
  const frames = [
    (SparkLogoPhase.start, 500, 'start'),
    (SparkLogoPhase.loop, 1200, 'loop'),
    (SparkLogoPhase.end, 400, 'end'),
  ];
  for (final frame in frames) {
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: SparkTheme.dark(),
        home: RepaintBoundary(
          key: _captureKey,
          child: ColoredBox(
            color: const Color(0xFF141312),
            child: Center(
              child: SparkLogo(size: 360, phase: frame.$1, showGlow: true),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(Duration(milliseconds: frame.$2));
    await _capture(tester, 'desktop-logo-${frame.$3}');
  }
}

Future<void> _resize(
  WidgetTester tester,
  Size logical, {
  required double pixelRatio,
}) async {
  tester.view.devicePixelRatio = pixelRatio;
  tester.view.physicalSize = logical * pixelRatio;
  await tester.pump();
}

Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 150));
  await tester.pump(const Duration(milliseconds: 400));
}

Future<void> _capture(WidgetTester tester, String name) async {
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(_captureKey),
  );
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 2);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    if (data == null) throw StateError('could not encode $name');
    await File(
      '../docs/screenshots/$name.png',
    ).writeAsBytes(data.buffer.asUint8List(), flush: true);
    image.dispose();
  });
}
