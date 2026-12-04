import 'package:flutter/material.dart';

/// One device announced on the local network or remembered in the trust store.
@immutable
class PeerDevice {
  const PeerDevice({
    required this.id,
    required this.name,
    required this.platform,
    required this.trusted,
    required this.online,
    required this.source,
    this.address,
    this.fingerprint,
    this.lastSeen,
  });

  factory PeerDevice.fromJson(Map<String, dynamic> json) {
    return PeerDevice(
      id: json['id'] as String? ?? '',
      name: json['name'] as String? ?? 'Unknown',
      platform: json['platform'] as String? ?? 'unknown',
      address: json['address'] as String?,
      fingerprint: json['fingerprint'] as String?,
      trusted: json['trusted'] as bool? ?? false,
      online: json['online'] as bool? ?? false,
      lastSeen: (json['last_seen'] as num?)?.toInt(),
      source: json['source'] as String? ?? 'unknown',
    );
  }

  final String id;
  final String name;
  final String platform;
  final String? address;
  final String? fingerprint;
  final bool trusted;
  final bool online;

  /// Unix seconds, or null when the device has never been seen.
  final int? lastSeen;
  final String source;

  String get ip => address ?? '—';

  IconData get icon => switch (platform) {
    'windows' => Icons.laptop_windows_rounded,
    'macos' => Icons.laptop_mac_rounded,
    'android' => Icons.phone_android_rounded,
    'ios' => Icons.tablet_mac_rounded,
    _ => Icons.devices_other_rounded,
  };
}

@immutable
class FileEntryInfo {
  const FileEntryInfo({
    required this.fileId,
    required this.path,
    required this.size,
    required this.status,
  });

  factory FileEntryInfo.fromJson(Map<String, dynamic> json) {
    return FileEntryInfo(
      fileId: (json['file_id'] as num?)?.toInt() ?? 0,
      path: json['path'] as String? ?? '',
      size: (json['size'] as num?)?.toInt() ?? 0,
      status: json['status'] as String? ?? 'pending',
    );
  }

  final int fileId;
  final String path;
  final int size;
  final String status;

  bool get completed => status == 'completed';
  bool get skipped => status == 'skipped';
  bool get failed => status == 'failed';
}

@immutable
class ActiveTransfer {
  const ActiveTransfer({
    required this.sessionId,
    required this.direction,
    required this.peerId,
    required this.peerName,
    required this.state,
    required this.bytesDone,
    required this.bytesTotal,
    required this.filesDone,
    required this.filesTotal,
    required this.speedBps,
    this.etaSeconds,
    this.savePath,
    this.error,
    this.files = const [],
  });

  factory ActiveTransfer.fromJson(Map<String, dynamic> json) {
    return ActiveTransfer(
      sessionId: json['session_id'] as String? ?? '',
      direction: json['direction'] as String? ?? 'send',
      peerId: json['peer_id'] as String? ?? '',
      peerName: json['peer_name'] as String? ?? 'Unknown',
      state: json['state'] as String? ?? 'active',
      bytesDone: (json['bytes_done'] as num?)?.toInt() ?? 0,
      bytesTotal: (json['bytes_total'] as num?)?.toInt() ?? 0,
      filesDone: (json['files_done'] as num?)?.toInt() ?? 0,
      filesTotal: (json['files_total'] as num?)?.toInt() ?? 0,
      speedBps: (json['speed_bps'] as num?)?.toInt() ?? 0,
      etaSeconds: (json['eta_seconds'] as num?)?.toInt(),
      savePath: json['save_path'] as String?,
      error: json['error'] as String?,
      files: [
        for (final file in (json['files'] as List<dynamic>? ?? const []))
          if (file is Map<String, dynamic>) FileEntryInfo.fromJson(file),
      ],
    );
  }

  final String sessionId;
  final String direction;
  final String peerId;
  final String peerName;
  final String state;
  final int bytesDone;
  final int bytesTotal;
  final int filesDone;
  final int filesTotal;
  final int speedBps;
  final int? etaSeconds;
  final String? savePath;
  final String? error;
  final List<FileEntryInfo> files;

  bool get paused => state == 'paused';
  bool get failed => state == 'failed' || state == 'cancelled';
  bool get complete => state == 'completed';
  bool get active => !complete && !failed;

  double get progress =>
      bytesTotal <= 0 ? (complete ? 1 : 0) : bytesDone / bytesTotal;
}

@immutable
class IncomingOffer {
  const IncomingOffer({
    required this.sessionId,
    required this.name,
    required this.peerName,
    required this.bytes,
    required this.items,
    required this.scanning,
  });

  factory IncomingOffer.fromJson(Map<String, dynamic> json) {
    return IncomingOffer(
      sessionId: json['session_id'] as String? ?? '',
      name: json['name'] as String? ?? 'Incoming transfer',
      peerName: json['peer_name'] as String? ?? '',
      bytes: (json['bytes'] as num?)?.toInt() ?? 0,
      items: (json['items'] as num?)?.toInt() ?? 0,
      scanning: json['scanning'] as bool? ?? false,
    );
  }

  final String sessionId;
  final String name;
  final String peerName;
  final int bytes;
  final int items;
  final bool scanning;
}

@immutable
class PairingState {
  const PairingState({
    required this.mode,
    required this.state,
    this.pin,
    this.qr,
    this.address,
    this.sas,
    this.peerId,
    this.peerName,
    this.peerFingerprint,
    this.error,
    this.expiresAt,
  });

  factory PairingState.fromJson(Map<String, dynamic> json) {
    return PairingState(
      mode: json['mode'] as String? ?? 'receive',
      state: json['state'] as String? ?? 'waiting',
      pin: json['pin'] as String?,
      qr: json['qr'] as String?,
      address: json['address'] as String?,
      sas: json['sas'] as String?,
      peerId: json['peer_id'] as String?,
      peerName: json['peer_name'] as String?,
      peerFingerprint: json['peer_fingerprint'] as String?,
      error: json['error'] as String?,
      expiresAt: (json['expires_at'] as num?)?.toInt(),
    );
  }

  final String mode;
  final String state;
  final String? pin;
  final String? qr;
  final String? address;
  final String? sas;
  final String? peerId;
  final String? peerName;
  final String? peerFingerprint;
  final String? error;
  final int? expiresAt;

  bool get waiting => state == 'waiting' || state == 'confirming';
  bool get needsSas => state == 'sas';
  bool get succeeded => state == 'success';
  bool get failed => state == 'error' || state == 'rejected';
}

@immutable
class NodeStatus {
  const NodeStatus({
    required this.deviceId,
    required this.fingerprint,
    required this.name,
    required this.platform,
    required this.port,
    required this.receiveDir,
    required this.autoAccept,
    required this.maxThreads,
    required this.conflict,
    required this.startedAt,
    required this.interfaces,
  });

  factory NodeStatus.fromJson(Map<String, dynamic> json) {
    return NodeStatus(
      deviceId: json['device_id'] as String? ?? '',
      fingerprint: json['fingerprint'] as String? ?? '',
      name: json['name'] as String? ?? 'SparkDrop',
      platform: json['platform'] as String? ?? 'unknown',
      port: (json['port'] as num?)?.toInt() ?? 0,
      receiveDir: json['receive_dir'] as String? ?? '',
      autoAccept: json['auto_accept'] as bool? ?? false,
      maxThreads: (json['max_threads'] as num?)?.toInt() ?? 0,
      conflict: json['conflict'] as String? ?? 'rename',
      startedAt: (json['started_at'] as num?)?.toInt() ?? 0,
      interfaces: [
        for (final address
            in (json['interfaces'] as List<dynamic>? ?? const []))
          address.toString(),
      ],
    );
  }

  final String deviceId;
  final String fingerprint;
  final String name;
  final String platform;
  final int port;
  final String receiveDir;
  final bool autoAccept;
  final int maxThreads;
  final String conflict;
  final int startedAt;
  final List<String> interfaces;
}

@immutable
class ProbeInfo {
  const ProbeInfo({
    required this.state,
    required this.peerId,
    required this.peerName,
    required this.bytes,
    required this.elapsedMs,
    required this.bytesPerSecond,
    this.error,
  });

  factory ProbeInfo.fromJson(Map<String, dynamic> json) {
    return ProbeInfo(
      state: json['state'] as String? ?? 'running',
      peerId: json['peer_id'] as String? ?? '',
      peerName: json['peer_name'] as String? ?? '',
      bytes: (json['bytes'] as num?)?.toInt() ?? 0,
      elapsedMs: (json['elapsed_ms'] as num?)?.toInt() ?? 0,
      bytesPerSecond: (json['bytes_per_second'] as num?)?.toInt() ?? 0,
      error: json['error'] as String?,
    );
  }

  final String state;
  final String peerId;
  final String peerName;
  final int bytes;
  final int elapsedMs;
  final int bytesPerSecond;
  final String? error;

  bool get running => state == 'running';
  bool get failed => state == 'failed';
}

@immutable
class NodeSnapshot {
  const NodeSnapshot({
    required this.running,
    required this.status,
    required this.peers,
    required this.transfers,
    required this.offers,
    required this.warnings,
    this.pairing,
    this.probe,
  });

  factory NodeSnapshot.fromJson(Map<String, dynamic> json) {
    final status = json['status'];
    return NodeSnapshot(
      running: json['running'] as bool? ?? false,
      status: status is Map<String, dynamic>
          ? NodeStatus.fromJson(status)
          : null,
      peers: [
        for (final peer in (json['peers'] as List<dynamic>? ?? const []))
          if (peer is Map<String, dynamic>) PeerDevice.fromJson(peer),
      ],
      transfers: [
        for (final transfer
            in (json['transfers'] as List<dynamic>? ?? const []))
          if (transfer is Map<String, dynamic>)
            ActiveTransfer.fromJson(transfer),
      ],
      offers: [
        for (final offer in (json['offers'] as List<dynamic>? ?? const []))
          if (offer is Map<String, dynamic>) IncomingOffer.fromJson(offer),
      ],
      warnings: [
        for (final warning in (json['warnings'] as List<dynamic>? ?? const []))
          warning.toString(),
      ],
      pairing: json['pairing'] is Map<String, dynamic>
          ? PairingState.fromJson(json['pairing'] as Map<String, dynamic>)
          : null,
      probe: json['probe'] is Map<String, dynamic>
          ? ProbeInfo.fromJson(json['probe'] as Map<String, dynamic>)
          : null,
    );
  }

  static const empty = NodeSnapshot(
    running: false,
    status: null,
    peers: [],
    transfers: [],
    offers: [],
    warnings: [],
  );

  final bool running;
  final NodeStatus? status;
  final List<PeerDevice> peers;
  final List<ActiveTransfer> transfers;
  final List<IncomingOffer> offers;
  final List<String> warnings;
  final PairingState? pairing;
  final ProbeInfo? probe;

  List<PeerDevice> get trustedPeers =>
      peers.where((peer) => peer.trusted).toList();
  List<PeerDevice> get recentPeers =>
      peers.where((peer) => !peer.trusted).toList();
}

@immutable
class TrustedDeviceInfo {
  const TrustedDeviceInfo({
    required this.id,
    required this.name,
    required this.platform,
    required this.fingerprint,
    required this.pairedAt,
    required this.autoAccept,
    this.lastSeen,
  });

  factory TrustedDeviceInfo.fromJson(Map<String, dynamic> json) {
    return TrustedDeviceInfo(
      id: json['id'] as String? ?? '',
      name: json['name'] as String? ?? 'Unknown',
      platform: json['platform'] as String? ?? 'unknown',
      fingerprint: json['fingerprint'] as String? ?? '',
      pairedAt: (json['paired_at'] as num?)?.toInt() ?? 0,
      lastSeen: (json['last_seen'] as num?)?.toInt(),
      autoAccept: json['auto_accept'] as bool? ?? false,
    );
  }

  final String id;
  final String name;
  final String platform;
  final String fingerprint;
  final int pairedAt;
  final int? lastSeen;
  final bool autoAccept;
}

@immutable
class HistoryEntry {
  const HistoryEntry({
    required this.sessionId,
    required this.peerId,
    required this.peerName,
    required this.direction,
    required this.state,
    required this.totalBytes,
    required this.bytesDone,
    required this.fileCount,
    required this.filesDone,
    required this.startedAt,
    this.savePath,
    this.finishedAt,
    this.error,
    this.sourcePaths = const [],
    this.active = false,
  });

  factory HistoryEntry.fromJson(Map<String, dynamic> json) {
    return HistoryEntry(
      sessionId: json['session_id'] as String? ?? '',
      peerId: json['peer_id'] as String? ?? '',
      peerName: json['peer_name'] as String? ?? 'Unknown',
      direction: json['direction'] as String? ?? 'send',
      state: json['state'] as String? ?? 'completed',
      totalBytes: (json['total_bytes'] as num?)?.toInt() ?? 0,
      bytesDone: (json['bytes_done'] as num?)?.toInt() ?? 0,
      fileCount: (json['file_count'] as num?)?.toInt() ?? 0,
      filesDone: (json['files_done'] as num?)?.toInt() ?? 0,
      savePath: json['save_path'] as String?,
      startedAt: (json['started_at'] as num?)?.toInt() ?? 0,
      finishedAt: (json['finished_at'] as num?)?.toInt(),
      error: json['error'] as String?,
      sourcePaths: [
        for (final path in (json['source_paths'] as List<dynamic>? ?? const []))
          path.toString(),
      ],
      active: json['active'] as bool? ?? false,
    );
  }

  final String sessionId;
  final String peerId;
  final String peerName;
  final String direction;
  final String state;
  final int totalBytes;
  final int bytesDone;
  final int fileCount;
  final int filesDone;
  final String? savePath;
  final int startedAt;
  final int? finishedAt;
  final String? error;
  final List<String> sourcePaths;
  final bool active;

  bool get sent => direction == 'send';
  bool get failed => state == 'failed' || state == 'cancelled';
  bool get incomplete => state != 'completed';
  bool get resumable =>
      sent && !active && sourcePaths.length == 1 && incomplete;
}

@immutable
class NodeSettingsInfo {
  const NodeSettingsInfo({
    required this.deviceName,
    required this.port,
    required this.receiveDir,
    required this.autoAccept,
    required this.maxThreads,
    required this.conflict,
    required this.identity,
    required this.store,
  });

  factory NodeSettingsInfo.fromJson(Map<String, dynamic> json) {
    return NodeSettingsInfo(
      deviceName: json['device_name'] as String? ?? 'SparkDrop',
      port: (json['port'] as num?)?.toInt() ?? 0,
      receiveDir: json['receive_dir'] as String? ?? '',
      autoAccept: json['auto_accept'] as bool? ?? false,
      maxThreads: (json['max_threads'] as num?)?.toInt() ?? 0,
      conflict: json['conflict'] as String? ?? 'rename',
      identity: json['identity'] as String? ?? '',
      store: json['store'] as String? ?? '',
    );
  }

  final String deviceName;
  final int port;
  final String receiveDir;
  final bool autoAccept;
  final int maxThreads;
  final String conflict;
  final String identity;
  final String store;
}
