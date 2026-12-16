import 'package:sparkdrop/core/bridge/models.dart';
import 'package:sparkdrop/core/state/node_state.dart';

/// Node controller stand-in for widget tests: no polling, no FFI.
class FakeNodeController extends NodeController {
  FakeNodeController({
    this.snapshot = const NodeSnapshot(
      running: true,
      status: null,
      peers: [],
      transfers: [],
      offers: [],
      warnings: [],
    ),
    this.historyEntries = const [],
    this.mediaEntries = const [],
  });

  final NodeSnapshot snapshot;
  final List<HistoryEntry> historyEntries;
  final List<MediaEntry> mediaEntries;

  final List<String> clearedPeers = <String>[];
  final List<String> acceptedOffers = <String>[];
  final List<String> rejectedOffers = <String>[];
  final List<String> removedMedia = <String>[];

  @override
  NodeState build() => NodeState(snapshot: snapshot, loading: false);

  @override
  Future<List<HistoryEntry>> history() async => historyEntries;

  @override
  Future<List<MediaEntry>> mediaList() async => mediaEntries;

  @override
  Future<void> clearSession(String peerId) async {
    clearedPeers.add(peerId);
  }

  @override
  Future<void> respondOffer(IncomingOffer offer, bool accept) async {
    if (accept) {
      acceptedOffers.add(offer.sessionId);
    } else {
      rejectedOffers.add(offer.sessionId);
    }
  }

  @override
  Future<bool> removeMedia(String session) async {
    removedMedia.add(session);
    return true;
  }
}

const testPeer = PeerDevice(
  id: 'peer-1',
  name: 'DESKTOP-7UN9CGG',
  platform: 'windows',
  trusted: true,
  online: true,
  source: 'mdns',
  address: '192.168.2.186:47200',
);

const testOffer = IncomingOffer(
  sessionId: 'session-offer',
  name: 'photo.jpg',
  peerId: 'peer-1',
  peerName: 'DESKTOP-7UN9CGG',
  bytes: 1024,
  items: 1,
  scanning: false,
);

const testStatus = NodeStatus(
  deviceId: 'me',
  fingerprint: 'fp',
  name: 'Laptop',
  platform: 'windows',
  port: 47200,
  receiveDir: '/Users/me/Downloads/SparkDrop',
  autoAccept: true,
  maxThreads: 6,
  conflict: 'rename',
  startedAt: 1,
  interfaces: [],
);

NodeSnapshot testSnapshot({List<IncomingOffer> offers = const [testOffer]}) =>
    NodeSnapshot(
      running: true,
      status: testStatus,
      peers: const [testPeer],
      transfers: const [],
      offers: offers,
      warnings: const [],
    );
