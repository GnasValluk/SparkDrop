import 'package:sparkdrop/core/bridge/models.dart';
import 'package:sparkdrop/core/state/node_state.dart';

/// Node controller stand-in for widget tests: no polling, no FFI.
class FakeNodeController extends NodeController {
  FakeNodeController({
    NodeSnapshot? snapshot,
    NodeState? state,
    List<HistoryEntry> historyEntries = const [],
    List<MediaEntry> mediaEntries = const [],
    List<ChatMessageInfo> chatMessages = const [],
  }) : initialState = state,
       snapshot =
           snapshot ??
           const NodeSnapshot(
             running: true,
             status: null,
             peers: [],
             transfers: [],
             offers: [],
             warnings: [],
           ),
       historyEntries = [...historyEntries],
       mediaEntries = [...mediaEntries],
       chatMessages = [...chatMessages];

  final NodeState? initialState;
  final NodeSnapshot snapshot;
  final List<HistoryEntry> historyEntries;
  final List<MediaEntry> mediaEntries;
  final List<ChatMessageInfo> chatMessages;

  final List<String> clearedPeers = <String>[];
  final List<String> acceptedOffers = <String>[];
  final List<String> rejectedOffers = <String>[];
  final List<String> removedMedia = <String>[];
  final List<String> markedReadPeers = <String>[];
  final List<String> removedMessages = <String>[];
  final List<String?> pairReceives = <String?>[];
  final List<({String? address, String? pin, String? qr})> pairSends = [];
  int pairCancels = 0;
  final List<({String peer, List<String> paths})> sentTransfers = [];
  final List<
    ({
      String peer,
      String text,
      List<Map<String, dynamic>> attachments,
      String? messageId,
    })
  >
  sentChats = [];
  int _nextMessageId = 1;
  int _nextSessionId = 1;

  @override
  NodeState build() =>
      initialState ?? NodeState(snapshot: snapshot, loading: false);

  @override
  Future<List<HistoryEntry>> history() async => historyEntries;

  @override
  Future<List<MediaEntry>> mediaList() async => mediaEntries;

  @override
  Future<ActiveTransfer> send({
    required String peer,
    required List<String> paths,
    int? streams,
    String? resume,
  }) async {
    sentTransfers.add((peer: peer, paths: [...paths]));
    final sessionId = resume ?? 'session-${_nextSessionId++}';
    final matches = snapshot.peers.where((item) => item.id == peer).toList();
    final peerName = matches.isEmpty ? null : matches.first.name;
    return ActiveTransfer(
      sessionId: sessionId,
      direction: 'send',
      peerId: peer,
      peerName: peerName ?? 'Unknown',
      state: 'active',
      bytesDone: 0,
      bytesTotal: 0,
      filesDone: 0,
      filesTotal: paths.length,
      speedBps: 0,
      startedAt: DateTime.now().millisecondsSinceEpoch,
    );
  }

  @override
  Future<ChatListResult> chatList({String? peer, int? limit}) async {
    final list =
        chatMessages
            .where((message) => peer == null || message.peerId == peer)
            .toList()
          ..sort((a, b) => a.timelineAt.compareTo(b.timelineAt));
    final trimmed = limit != null && list.length > limit
        ? list.sublist(list.length - limit)
        : list;
    return ChatListResult(messages: trimmed, revision: chatMessages.length);
  }

  @override
  Future<ChatMessageInfo> chatSend({
    required String peer,
    String text = '',
    List<Map<String, dynamic>> attachments = const [],
    String? messageId,
  }) async {
    sentChats.add((
      peer: peer,
      text: text,
      attachments: attachments,
      messageId: messageId,
    ));
    final sentAt = DateTime.now().millisecondsSinceEpoch;
    final message = ChatMessageInfo(
      messageId: messageId ?? 'msg-${_nextMessageId++}',
      peerId: peer,
      direction: 'outgoing',
      sentAt: sentAt,
      receivedAt: sentAt ~/ 1000,
      text: text,
      status: 'sending',
      attachments: [
        for (final attachment in attachments)
          ChatAttachmentInfo(
            name: attachment['name'] as String? ?? '',
            size: (attachment['size'] as num?)?.toInt() ?? 0,
            kind: attachment['kind'] as String? ?? 'file',
            transferId: attachment['transfer_id'] as String? ?? '',
          ),
      ],
    );
    chatMessages.add(message);
    return message;
  }

  @override
  Future<int> chatMarkRead(String peer) async {
    markedReadPeers.add(peer);
    var changed = 0;
    for (var index = 0; index < chatMessages.length; index++) {
      final message = chatMessages[index];
      if (message.peerId != peer || message.outgoing) continue;
      if (message.status == 'read') continue;
      chatMessages[index] = ChatMessageInfo(
        messageId: message.messageId,
        peerId: message.peerId,
        direction: message.direction,
        sentAt: message.sentAt,
        receivedAt: message.receivedAt,
        localAt: message.localAt,
        text: message.text,
        status: 'read',
        attachments: message.attachments,
      );
      changed++;
    }
    return changed;
  }

  @override
  Future<int> chatClear({String? peer}) async {
    final before = chatMessages.length;
    chatMessages.removeWhere(
      (message) => peer == null || message.peerId == peer,
    );
    return before - chatMessages.length;
  }

  @override
  Future<bool> chatRemove(String messageId) async {
    final before = chatMessages.length;
    chatMessages.removeWhere((message) => message.messageId == messageId);
    final removed = chatMessages.length != before;
    if (removed) removedMessages.add(messageId);
    return removed;
  }

  @override
  Future<void> clearSession(String peerId) async {
    clearedPeers.add(peerId);
  }

  @override
  Future<void> startPairReceive({String? kind}) async {
    pairReceives.add(kind);
  }

  @override
  Future<void> startPairSend({
    String? address,
    String? pin,
    String? qr,
    String? fingerprint,
  }) async {
    pairSends.add((address: address, pin: pin, qr: qr));
  }

  @override
  Future<void> confirmPairing(bool accepted) async {}

  @override
  Future<void> cancelPairing() async {
    pairCancels++;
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

const testUntrustedPeer = PeerDevice(
  id: 'peer-2',
  name: 'PIXEL-8',
  platform: 'android',
  trusted: false,
  online: true,
  source: 'mdns',
  address: '192.168.2.190:47200',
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

NodeSnapshot testSnapshot({
  List<IncomingOffer> offers = const [testOffer],
  List<PeerDevice> peers = const [testPeer],
  List<ActiveTransfer> transfers = const [],
  Map<String, int> chatUnread = const {},
  int chatRevision = 0,
}) => NodeSnapshot(
  running: true,
  status: testStatus,
  peers: peers,
  transfers: transfers,
  offers: offers,
  warnings: const [],
  chatRevision: chatRevision,
  chatUnread: chatUnread,
);

ChatMessageInfo testMessage({
  String messageId = 'msg-1',
  String peerId = 'peer-1',
  String direction = 'incoming',
  String text = 'Xin chào',
  String status = 'delivered',
  int sentAt = 1700000000000,
  int localAt = 0,
  List<ChatAttachmentInfo> attachments = const [],
}) => ChatMessageInfo(
  messageId: messageId,
  peerId: peerId,
  direction: direction,
  sentAt: sentAt,
  receivedAt: sentAt ~/ 1000,
  localAt: localAt,
  text: text,
  status: status,
  attachments: attachments,
);
