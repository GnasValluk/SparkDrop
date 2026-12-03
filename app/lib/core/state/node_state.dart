import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sparkdrop/core/bridge/models.dart';
import 'package:sparkdrop/core/bridge/node_service.dart';
import 'package:sparkdrop/core/desktop/desktop_integration.dart';
import 'package:sparkdrop/core/state/app_state.dart';
import 'package:sparkdrop/core/utils/formatters.dart';

class NodeState {
  const NodeState({
    required this.snapshot,
    this.loading = true,
    this.error,
    this.bridgeVersion,
    this.protocolVersion,
  });

  const NodeState.loading()
    : snapshot = NodeSnapshot.empty,
      loading = true,
      error = null,
      bridgeVersion = null,
      protocolVersion = null;

  final NodeSnapshot snapshot;
  final bool loading;
  final String? error;
  final String? bridgeVersion;
  final int? protocolVersion;

  NodeState copyWith({
    NodeSnapshot? snapshot,
    bool? loading,
    String? error,
    String? bridgeVersion,
    int? protocolVersion,
    bool clearError = false,
  }) {
    return NodeState(
      snapshot: snapshot ?? this.snapshot,
      loading: loading ?? this.loading,
      error: clearError ? null : error ?? this.error,
      bridgeVersion: bridgeVersion ?? this.bridgeVersion,
      protocolVersion: protocolVersion ?? this.protocolVersion,
    );
  }
}

final nodeProvider = NotifierProvider<NodeController, NodeState>(
  NodeController.new,
);

class NodeController extends Notifier<NodeState> {
  static const _pollInterval = Duration(milliseconds: 600);

  Timer? _timer;
  bool _polling = false;
  bool _bootstrapped = false;
  final Set<String> _notifiedOffers = <String>{};
  final Map<String, String> _transferStates = <String, String>{};
  bool _pairingWasSuccessful = false;

  @override
  NodeState build() {
    ref.onDispose(() {
      _timer?.cancel();
      _timer = null;
    });
    Future<void>.microtask(_bootstrap);
    return const NodeState.loading();
  }

  Future<void> _bootstrap() async {
    if (_bootstrapped) return;
    _bootstrapped = true;
    try {
      final service = NodeService.instance;
      await service.ensureInitialized();
      final snapshot = await service.start();
      final version = await service.bridgeVersion();
      final protocol = await service.protocolVersion();
      _prime(snapshot);
      state = NodeState(
        snapshot: snapshot,
        loading: false,
        bridgeVersion: version,
        protocolVersion: protocol,
      );
      _timer?.cancel();
      _timer = Timer.periodic(_pollInterval, (_) => _poll());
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
      state = state.copyWith(
        snapshot: snapshot,
        loading: false,
        clearError: true,
      );
    } catch (error) {
      state = state.copyWith(error: error.toString());
    } finally {
      _polling = false;
    }
  }

  void _prime(NodeSnapshot snapshot) {
    _notifiedOffers.addAll(snapshot.offers.map((offer) => offer.sessionId));
    _pairingWasSuccessful = snapshot.pairing?.succeeded ?? false;
    _track(snapshot);
  }

  void _track(NodeSnapshot snapshot) {
    _transferStates
      ..clear()
      ..addEntries(
        snapshot.transfers.map(
          (transfer) => MapEntry(transfer.sessionId, transfer.state),
        ),
      );
  }

  void _maybeNotify(NodeSnapshot snapshot) {
    if (!ref.read(appSettingsProvider).notifications) {
      _track(snapshot);
      return;
    }
    final vietnamese = ref.read(localeProvider).languageCode == 'vi';

    for (final offer in snapshot.offers) {
      if (!_notifiedOffers.add(offer.sessionId)) continue;
      unawaited(
        DesktopIntegration.notify(
          title: vietnamese ? 'Có bản gửi đến' : 'Incoming transfer',
          body:
              '${offer.name} · ${offer.items} '
              '${vietnamese ? 'mục' : 'items'} · ${formatBytes(offer.bytes)}',
        ),
      );
    }

    for (final transfer in snapshot.transfers) {
      final previous = _transferStates[transfer.sessionId];
      if (previous == null || previous == transfer.state) continue;
      if (transfer.complete) {
        final title = transfer.direction == 'send'
            ? (vietnamese ? 'Đã gửi xong' : 'Transfer sent')
            : (vietnamese ? 'Đã nhận xong' : 'Transfer received');
        unawaited(
          DesktopIntegration.notify(
            title: title,
            body: '${transfer.peerName} · ${formatBytes(transfer.bytesDone)}',
          ),
        );
      } else if (transfer.failed) {
        unawaited(
          DesktopIntegration.notify(
            title: vietnamese ? 'Truyền thất bại' : 'Transfer failed',
            body: transfer.error == null
                ? transfer.peerName
                : '${transfer.peerName} · ${transfer.error}',
          ),
        );
      }
    }

    final pairing = snapshot.pairing;
    final succeeded = pairing?.succeeded ?? false;
    if (succeeded && !_pairingWasSuccessful) {
      unawaited(
        DesktopIntegration.notify(
          title: vietnamese ? 'Đã ghép đôi' : 'Paired',
          body:
              pairing?.peerName ?? (vietnamese ? 'Thiết bị mới' : 'New device'),
        ),
      );
    }
    _pairingWasSuccessful = succeeded;
    _track(snapshot);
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

  Future<void> respondOffer(IncomingOffer offer, bool accept) async {
    await NodeService.instance.respondOffer(offer.sessionId, accept);
    await _poll();
  }

  Future<void> startPairReceive() async {
    await NodeService.instance.pairStartReceive();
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

  Future<void> setPort(int value) async {
    await NodeService.instance.updateSettings({'port': value});
    await _poll();
  }

  Future<List<HistoryEntry>> history() => NodeService.instance.history();

  Future<List<TrustedDeviceInfo>> trustedDevices() =>
      NodeService.instance.trustedList();

  Future<NodeSettingsInfo> settings() => NodeService.instance.settings();
}
