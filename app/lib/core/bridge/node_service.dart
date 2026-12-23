import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart';
import 'package:sparkdrop/core/bridge/models.dart';
import 'package:sparkdrop/core/platform/platform_integration.dart';
import 'package:sparkdrop/src/rust/api.dart';
import 'package:sparkdrop/src/rust/frb_generated.dart';

/// Thrown when the Rust node rejects a command.
class NodeException implements Exception {
  const NodeException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Thin typed wrapper around the JSON command API exposed by `sparkdrop-node`.
///
/// The dynamic library is looked up next to the executable first (packaged
/// builds) and then in the workspace `target` directory (development).
class NodeService {
  NodeService._();

  static final NodeService instance = NodeService._();
  static bool _initialized = false;

  Future<void> ensureInitialized() async {
    if (_initialized) return;
    await RustLib.init(externalLibrary: _externalLibrary());
    _initialized = true;
  }

  /// iOS forbids loading an unsigned dylib from the bundle. The Xcode build
  /// links `libsparkdrop_bridge.a` into Runner instead, so the symbols already
  /// live in the process.
  static ExternalLibrary _externalLibrary() {
    if (Platform.isIOS) {
      return ExternalLibrary.process(
        iKnowHowToUseIt: true,
        debugInfo: 'statically linked into Runner',
      );
    }
    return ExternalLibrary.open(_libraryPath());
  }

  Future<dynamic> call(
    String command, [
    Map<String, dynamic> arguments = const {},
  ]) async {
    final reply = await _callWithRaw(command, arguments);
    return reply.data;
  }

  /// Same as [call] but keeps the raw reply so callers that poll can detect an
  /// unchanged payload without re-encoding it.
  Future<({dynamic data, String raw})> _callWithRaw(
    String command, [
    Map<String, dynamic> arguments = const {},
  ]) async {
    await ensureInitialized();
    final request = jsonEncode({'cmd': command, ...arguments});
    final raw = await sdCall(request: request);
    final decoded = jsonDecode(raw);
    if (decoded is! Map<String, dynamic>) {
      throw const NodeException('bridge returned an invalid reply');
    }
    if (decoded['ok'] != true) {
      throw NodeException(decoded['error'] as String? ?? 'unknown error');
    }
    return (data: decoded['data'], raw: raw);
  }

  Future<NodeSnapshot> start({Map<String, dynamic> config = const {}}) async {
    final data = await call('start', {'config': config});
    return NodeSnapshot.fromJson(_asMap(data));
  }

  Future<NodeSnapshot> poll() async {
    final reply = await _callWithRaw('poll');
    final data = _asMap(reply.data);
    return NodeSnapshot.fromJson(data, signature: reply.raw);
  }

  Future<void> stop() async {
    await call('stop');
  }

  Future<PairingState?> pairStartReceive({String? kind}) async {
    final data = await call('pair_start', {'mode': 'receive', 'kind': ?kind});
    return PairingState.fromJson(_asMap(data));
  }

  Future<PairingState?> pairStartSend({
    String? address,
    String? pin,
    String? qr,
    String? fingerprint,
  }) async {
    final data = await call('pair_start', {
      'mode': 'send',
      'address': ?address,
      'pin': ?pin,
      'qr': ?qr,
      'fingerprint': ?fingerprint,
    });
    return PairingState.fromJson(_asMap(data));
  }

  Future<void> pairConfirm(bool accepted) async {
    await call('pair_confirm', {'sas_ok': accepted});
  }

  Future<void> pairCancel() async {
    await call('pair_cancel');
  }

  Future<void> respondOffer(String session, bool accept) async {
    await call('respond_offer', {'session': session, 'accept': accept});
  }

  Future<ActiveTransfer> send({
    required String peer,
    required List<String> paths,
    int? streams,
    String? resume,
  }) async {
    final data = await call('send', {
      'peer': peer,
      'paths': paths,
      'streams': ?streams,
      'resume': ?resume,
    });
    return ActiveTransfer.fromJson(_asMap(data));
  }

  Future<void> sessionAction(String session, String action) async {
    await call('session', {'id': session, 'action': action});
  }

  Future<void> netTest({required String peer, int? bytes}) async {
    await call('net_test', {'peer': peer, 'bytes': ?bytes});
  }

  /// Run the local network self-test. `host` is a local interface address;
  /// omitting it uses loopback. No peer is required.
  Future<void> netBench({String? host, int? bytes}) async {
    await call('net_bench', {'host': ?host, 'bytes': ?bytes});
  }

  Future<String> exportLogs() async {
    final data = await call('export_logs');
    return _asMap(data)['path'] as String? ?? '';
  }

  /// Relocates a completed receive's history/media record to the visible
  /// files it was published to. Returns the source paths that were matched and
  /// updated; callers may delete only those staging sources.
  Future<List<String>> relocateReceive({
    required String session,
    required List<PublishedSource> items,
    String? target,
  }) async {
    if (items.isEmpty) return const [];
    final data = _asMap(
      await call('receive_relocate', {
        'session': session,
        'target': ?target,
        'items': [for (final item in items) item.toJson()],
      }),
    );
    final sources = data['sources'];
    if (sources is! List) return const [];
    return [
      for (final source in sources)
        if (source is String && source.isNotEmpty) source,
    ];
  }

  Future<List<TrustedDeviceInfo>> trustedList() async {
    final data = await call('trusted_list');
    if (data is! List) return const [];
    return [
      for (final item in data)
        if (item is Map<String, dynamic>) TrustedDeviceInfo.fromJson(item),
    ];
  }

  Future<bool> trustedRemove(String id) async {
    final data = await call('trusted_remove', {'id': id});
    return _asMap(data)['removed'] as bool? ?? false;
  }

  Future<bool> trustedAuto(String id, bool enabled) async {
    final data = await call('trusted_auto', {'id': id, 'enabled': enabled});
    return _asMap(data)['changed'] as bool? ?? false;
  }

  Future<NodeSettingsInfo> settings() async {
    final data = await call('settings_get');
    return NodeSettingsInfo.fromJson(_asMap(data));
  }

  Future<NodeSettingsInfo> updateSettings(Map<String, dynamic> values) async {
    final data = await call('settings_set', values);
    return NodeSettingsInfo.fromJson(_asMap(data));
  }

  /// Change the global auto-route switch or pin one peer to a route key.
  ///
  /// `pin` is a route key from the snapshot (`kind|host|port`); pass `auto`
  /// (or null) to clear the override.
  Future<NodeSettingsInfo> routeSet({
    bool? autoSelect,
    String? peer,
    String? pin,
  }) async {
    final data = await call('route_set', {
      'auto_select': ?autoSelect,
      'peer': ?peer,
      'pin': ?pin,
    });
    return NodeSettingsInfo.fromJson(_asMap(data));
  }

  Future<List<HistoryEntry>> history() async {
    final data = await call('history');
    if (data is! List) return const [];
    return [
      for (final item in data)
        if (item is Map<String, dynamic>) HistoryEntry.fromJson(item),
    ];
  }

  /// Delete persisted history rows for one peer, or everything when omitted.
  Future<int> clearHistory({String? peer}) async {
    final data = await call('history_clear', {'peer': ?peer});
    return (_asMap(data)['cleared'] as num?)?.toInt() ?? 0;
  }

  /// Completed receives with the current on-disk status of every saved item.
  Future<List<MediaEntry>> mediaList() async {
    final data = await call('media_list');
    if (data is! List) return const [];
    return [
      for (final item in data)
        if (item is Map<String, dynamic>) MediaEntry.fromJson(item),
    ];
  }

  /// Remove one history row without deleting the saved file.
  Future<bool> removeHistory(String session) async {
    final data = await call('history_remove', {'session': session});
    return _asMap(data)['removed'] as bool? ?? false;
  }

  /// Send a chat message (with optional attachment descriptors) to a paired
  /// peer and return the locally stored outgoing row.
  Future<ChatMessageInfo> chatSend({
    required String peer,
    String text = '',
    List<Map<String, dynamic>> attachments = const [],
    String? messageId,
  }) async {
    final data = await call('chat_send', {
      'peer': peer,
      'text': text,
      'attachments': attachments,
      'message_id': ?messageId,
    });
    return ChatMessageInfo.fromJson(_asMap(data));
  }

  Future<ChatListResult> chatList({String? peer, int? limit}) async {
    final data = await call('chat_list', {'peer': ?peer, 'limit': ?limit});
    return ChatListResult.fromJson(_asMap(data));
  }

  Future<Map<String, int>> chatUnread() async {
    final data = await call('chat_unread');
    final map = _asMap(data);
    return {
      for (final entry in map.entries)
        if (entry.value is num) entry.key: (entry.value as num).toInt(),
    };
  }

  Future<int> chatMarkRead(String peer) async {
    final data = await call('chat_mark_read', {'peer': peer});
    return (_asMap(data)['changed'] as num?)?.toInt() ?? 0;
  }

  Future<int> chatClear({String? peer}) async {
    final data = await call('chat_clear', {'peer': ?peer});
    return (_asMap(data)['cleared'] as num?)?.toInt() ?? 0;
  }

  Future<bool> chatRemove(String messageId) async {
    final data = await call('chat_remove', {'message_id': messageId});
    return _asMap(data)['removed'] as bool? ?? false;
  }

  Future<String> bridgeVersion() => sdVersion();

  Future<int> protocolVersion() => sdProtocolVersion();

  Future<List<String>> pickPaths({
    bool folders = false,
    bool multiple = true,
  }) async {
    if (PlatformIntegration.isAndroid) {
      return PlatformIntegration.pickFiles(
        folders: folders,
        multiple: multiple,
      );
    }
    await ensureInitialized();
    return sdPickPaths(folders: folders, multiple: multiple);
  }

  Future<bool> openPath(String path) async {
    if (PlatformIntegration.isAndroid) {
      return PlatformIntegration.openPath(path);
    }
    await ensureInitialized();
    final error = await sdOpenPath(path: path);
    if (error.isNotEmpty) throw NodeException(error);
    return true;
  }

  static Map<String, dynamic> _asMap(dynamic value) =>
      value is Map<String, dynamic> ? value : const {};

  static String _libraryPath() {
    if (PlatformIntegration.isAndroid) {
      // Android loads native libraries from the APK's lib directory by name.
      return 'libsparkdrop_bridge.so';
    }
    final extension = Platform.isWindows
        ? '.dll'
        : Platform.isMacOS
        ? '.dylib'
        : '.so';
    final fileName = Platform.isWindows || Platform.isMacOS
        ? 'sparkdrop_bridge$extension'
        : 'libsparkdrop_bridge$extension';
    final executable = File(Platform.resolvedExecutable).parent.path;
    final cwd = Directory.current.path;
    final development = <String>[
      '$cwd${Platform.pathSeparator}..${Platform.pathSeparator}core${Platform.pathSeparator}target${Platform.pathSeparator}debug${Platform.pathSeparator}$fileName',
      '$cwd${Platform.pathSeparator}core${Platform.pathSeparator}target${Platform.pathSeparator}debug${Platform.pathSeparator}$fileName',
      '$cwd${Platform.pathSeparator}..${Platform.pathSeparator}core${Platform.pathSeparator}target${Platform.pathSeparator}release${Platform.pathSeparator}$fileName',
      '$cwd${Platform.pathSeparator}core${Platform.pathSeparator}target${Platform.pathSeparator}release${Platform.pathSeparator}$fileName',
    ];
    final packaged = <String>[
      '$executable${Platform.pathSeparator}$fileName',
      '$executable${Platform.pathSeparator}data${Platform.pathSeparator}flutter_assets${Platform.pathSeparator}$fileName',
    ];
    final candidates = kDebugMode
        ? [...packaged, ...development]
        : [...packaged, ...development.reversed];
    for (final candidate in candidates) {
      if (File(candidate).existsSync()) return candidate;
    }
    throw NodeException(
      'Rust bridge not found. Build it with '
      '`cargo build -p sparkdrop-bridge --release`.\n'
      'Looked in:\n${candidates.join('\n')}',
    );
  }
}
