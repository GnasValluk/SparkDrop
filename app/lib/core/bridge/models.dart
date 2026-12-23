import 'package:flutter/material.dart';

/// One network path to a peer, as reported by discovery or the trust store.
@immutable
class PeerAddress {
  const PeerAddress({
    required this.host,
    required this.port,
    required this.kind,
    this.interface,
    this.rttMs,
    this.mbps,
    this.source = 'unknown',
    this.score = 0,
    this.measured = false,
    this.recommended = false,
    this.fastest = false,
    this.mostStable = false,
    this.cooling = false,
    this.pinned = false,
    this.note,
  });

  factory PeerAddress.fromJson(Map<String, dynamic> json) {
    return PeerAddress(
      host: json['host'] as String? ?? '',
      port: (json['port'] as num?)?.toInt() ?? 0,
      kind: json['kind'] as String? ?? 'unknown',
      interface: json['interface'] as String?,
      rttMs: (json['rtt_ms'] as num?)?.toInt(),
      mbps: (json['mbps'] as num?)?.toDouble(),
      source: json['source'] as String? ?? 'unknown',
      score: (json['score'] as num?)?.toDouble() ?? 0,
      measured: json['measured'] as bool? ?? false,
      recommended: json['recommended'] as bool? ?? false,
      fastest: json['fastest'] as bool? ?? false,
      mostStable: json['most_stable'] as bool? ?? false,
      cooling: json['cooling'] as bool? ?? false,
      pinned: json['pinned'] as bool? ?? false,
      note: json['note'] as String?,
    );
  }

  final String host;
  final int port;
  final String kind;
  final String? interface;
  final int? rttMs;
  final double? mbps;
  final String source;
  final double score;
  final bool measured;
  final bool recommended;
  final bool fastest;
  final bool mostStable;
  final bool cooling;
  final bool pinned;
  final String? note;

  String get address => host.contains(':') ? '[$host]:$port' : '$host:$port';
}

/// The sender-side recommendation for one peer with several paths.
@immutable
class RouteRecommendation {
  const RouteRecommendation({
    required this.route,
    required this.address,
    required this.kind,
    required this.score,
    required this.reason,
    required this.measured,
    required this.fastest,
    required this.mostStable,
    required this.pinned,
    required this.routeCount,
    this.mbps,
    this.rttMs,
    this.successRate,
    this.slowerFactor,
  });

  factory RouteRecommendation.fromJson(Map<String, dynamic> json) {
    return RouteRecommendation(
      route: json['route'] as String? ?? '',
      address: json['address'] as String? ?? '',
      kind: json['kind'] as String? ?? 'unknown',
      score: (json['score'] as num?)?.toDouble() ?? 0,
      reason: json['reason'] as String? ?? 'cold_start',
      measured: json['measured'] as bool? ?? false,
      fastest: json['fastest'] as bool? ?? false,
      mostStable: json['most_stable'] as bool? ?? false,
      pinned: json['pinned'] as bool? ?? false,
      routeCount: (json['route_count'] as num?)?.toInt() ?? 0,
      mbps: (json['mbps'] as num?)?.toDouble(),
      rttMs: (json['rtt_ms'] as num?)?.toInt(),
      successRate: (json['success_rate'] as num?)?.toDouble(),
      slowerFactor: (json['slower_factor'] as num?)?.toDouble(),
    );
  }

  final String route;
  final String address;
  final String kind;
  final double score;

  /// `pinned`, `cold_start`, `fastest`, `stable`, `best` or `overall`.
  final String reason;
  final bool measured;
  final bool fastest;
  final bool mostStable;
  final bool pinned;
  final int routeCount;
  final double? mbps;
  final int? rttMs;
  final double? successRate;
  final double? slowerFactor;
}

/// Route that carried an active transfer.
@immutable
class TransferRoute {
  const TransferRoute({
    required this.kind,
    required this.address,
    this.interface,
    this.mbps,
    this.rttMs,
  });

  factory TransferRoute.fromJson(Map<String, dynamic> json) {
    return TransferRoute(
      kind: json['kind'] as String? ?? 'unknown',
      address: json['address'] as String? ?? '',
      interface: json['interface'] as String?,
      mbps: (json['mbps'] as num?)?.toDouble(),
      rttMs: (json['rtt_ms'] as num?)?.toInt(),
    );
  }

  final String kind;
  final String address;
  final String? interface;
  final double? mbps;
  final int? rttMs;
}

/// One local interface that can carry a transfer.
@immutable
class LocalLinkInfo {
  const LocalLinkInfo({
    required this.kind,
    required this.interface,
    required this.address,
    required this.prefixLen,
    this.linkMbps,
    this.ssid,
    this.bandGhz,
    this.channel,
  });

  factory LocalLinkInfo.fromJson(Map<String, dynamic> json) {
    return LocalLinkInfo(
      kind: json['kind'] as String? ?? 'unknown',
      interface: json['interface'] as String? ?? '',
      address: json['address'] as String? ?? '',
      prefixLen: (json['prefix_len'] as num?)?.toInt() ?? 0,
      linkMbps: (json['link_mbps'] as num?)?.toInt(),
      ssid: json['ssid'] as String?,
      bandGhz: (json['band_ghz'] as num?)?.toDouble(),
      channel: (json['channel'] as num?)?.toInt(),
    );
  }

  final String kind;
  final String interface;
  final String address;
  final int prefixLen;
  final int? linkMbps;
  final String? ssid;
  final double? bandGhz;
  final int? channel;

  /// Fills the display-only fields from a platform report while keeping the
  /// address/interface identity from the Rust snapshot.
  LocalLinkInfo mergePlatform(LocalLinkInfo platform) {
    return LocalLinkInfo(
      kind: kind == 'unknown' ? platform.kind : kind,
      interface: interface.isEmpty ? platform.interface : interface,
      address: address.isEmpty ? platform.address : address,
      prefixLen: prefixLen == 0 ? platform.prefixLen : prefixLen,
      linkMbps: platform.linkMbps ?? linkMbps,
      ssid: platform.ssid ?? ssid,
      bandGhz: platform.bandGhz ?? bandGhz,
      channel: platform.channel ?? channel,
    );
  }

  /// A compact chip label such as `Wi-Fi · 2.4 GHz · 144 Mbps · ch 6`.
  String get detail {
    final parts = <String>[];
    if (ssid != null && ssid!.isNotEmpty) parts.add(ssid!);
    if (bandGhz != null) {
      final band = bandGhz! == bandGhz!.roundToDouble()
          ? bandGhz!.toStringAsFixed(0)
          : bandGhz!.toStringAsFixed(1);
      parts.add('$band GHz');
    }
    if (linkMbps != null && linkMbps! > 0) parts.add('$linkMbps Mbps');
    if (channel != null) parts.add('ch $channel');
    return parts.join(' · ');
  }
}

/// Combine the Rust interface list with the platform's link metadata.
///
/// Rust is authoritative for which interfaces exist; the platform report only
/// adds information that `if_addrs` cannot see (SSID, band, link rate).
List<LocalLinkInfo> mergeLocalLinks(
  List<LocalLinkInfo> base,
  List<LocalLinkInfo> platform,
) {
  if (platform.isEmpty) return base;
  final merged = <LocalLinkInfo>[];
  for (final link in base) {
    final extra = _findPlatformLink(platform, link);
    merged.add(extra == null ? link : link.mergePlatform(extra));
  }
  for (final link in platform) {
    if (!merged.any(
      (item) =>
          (item.interface.isNotEmpty && item.interface == link.interface) ||
          (item.address.isNotEmpty && item.address == link.address),
    )) {
      merged.add(link);
    }
  }
  return merged;
}

LocalLinkInfo? _findPlatformLink(
  List<LocalLinkInfo> platform,
  LocalLinkInfo link,
) {
  for (final item in platform) {
    if (link.interface.isNotEmpty && item.interface == link.interface) {
      return item;
    }
  }
  for (final item in platform) {
    if (link.address.isNotEmpty && item.address == link.address) return item;
  }
  return null;
}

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
    this.version = '',
    this.address,
    this.addresses = const [],
    this.fingerprint,
    this.lastSeen,
    this.recommendation,
  });

  factory PeerDevice.fromJson(Map<String, dynamic> json) {
    return PeerDevice(
      id: json['id'] as String? ?? '',
      name: json['name'] as String? ?? 'Unknown',
      platform: json['platform'] as String? ?? 'unknown',
      version: json['version'] as String? ?? '',
      address: json['address'] as String?,
      addresses: [
        for (final address in (json['addresses'] as List<dynamic>? ?? const []))
          if (address is Map<String, dynamic>) PeerAddress.fromJson(address),
      ],
      fingerprint: json['fingerprint'] as String?,
      trusted: json['trusted'] as bool? ?? false,
      online: json['online'] as bool? ?? false,
      lastSeen: (json['last_seen'] as num?)?.toInt(),
      source: json['source'] as String? ?? 'unknown',
      recommendation: json['recommendation'] is Map<String, dynamic>
          ? RouteRecommendation.fromJson(
              json['recommendation'] as Map<String, dynamic>,
            )
          : null,
    );
  }

  final String id;
  final String name;
  final String platform;

  /// Application version advertised by the peer (`0.5.5`), or empty when the
  /// peer predates the version trailer.
  final String version;
  final String? address;
  final List<PeerAddress> addresses;
  final String? fingerprint;
  final bool trusted;
  final bool online;

  /// Unix seconds, or null when the device has never been seen.
  final int? lastSeen;
  final String source;

  /// Only present when the peer has at least two known paths.
  final RouteRecommendation? recommendation;

  /// Whether the route picker is useful for this peer.
  bool get hasRoutes => addresses.length >= 2;

  String get ip =>
      address ?? (addresses.isEmpty ? '—' : addresses.first.address);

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
    this.stalled = false,
    this.lastProgressAt,
    this.startedAt,
    this.savePath,
    this.error,
    this.notice,
    this.files = const [],
    this.roots = const [],
    this.route,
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
      stalled: json['stalled'] as bool? ?? false,
      lastProgressAt: (json['last_progress_at'] as num?)?.toInt(),
      startedAt: (json['started_at'] as num?)?.toInt(),
      savePath: json['save_path'] as String?,
      error: json['error'] as String?,
      notice: json['notice'] as String?,
      files: [
        for (final file in (json['files'] as List<dynamic>? ?? const []))
          if (file is Map<String, dynamic>) FileEntryInfo.fromJson(file),
      ],
      roots: [
        for (final root in (json['roots'] as List<dynamic>? ?? const []))
          if (root is String && root.isNotEmpty) root,
      ],
      route: json['route'] is Map<String, dynamic>
          ? TransferRoute.fromJson(json['route'] as Map<String, dynamic>)
          : null,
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

  /// The backend saw no byte progress for at least two seconds.
  final bool stalled;

  /// Unix milliseconds of the last byte increase.
  final int? lastProgressAt;

  /// Unix milliseconds when the transfer started.
  final int? startedAt;
  final String? savePath;
  final String? error;

  /// Non-fatal note from the node as a stable code the UI localises. Today the
  /// only code is `resume_unavailable`: "Continue" had no partial transfer to
  /// resume on the receiving device and restarted from byte zero.
  final String? notice;
  final List<FileEntryInfo> files;

  /// Top-level names this receive wrote under [savePath]. Empty for sends or
  /// when the node could not report them yet.
  final List<String> roots;

  /// Path that actually carried the connection, once the node knows it.
  final TransferRoute? route;

  bool get paused => state == 'paused';
  bool get failed => state == 'failed' || state == 'cancelled';
  bool get complete => state == 'completed';
  bool get active => !complete && !failed;

  /// Connected but temporarily receiving no data. This is not an error and the
  /// UI must keep the card alive instead of showing a dash.
  bool get waiting => active && !paused && stalled;

  /// Waiting long enough to tell the user the link looks slow.
  bool get slow {
    if (!waiting) return false;
    final last = lastProgressAt;
    if (last == null) return false;
    return DateTime.now().millisecondsSinceEpoch - last >= 5000;
  }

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
    this.peerId = '',
  });

  factory IncomingOffer.fromJson(Map<String, dynamic> json) {
    return IncomingOffer(
      sessionId: json['session_id'] as String? ?? '',
      name: json['name'] as String? ?? 'Incoming transfer',
      peerId: json['peer_id'] as String? ?? '',
      peerName: json['peer_name'] as String? ?? '',
      bytes: (json['bytes'] as num?)?.toInt() ?? 0,
      items: (json['items'] as num?)?.toInt() ?? 0,
      scanning: json['scanning'] as bool? ?? false,
    );
  }

  final String sessionId;
  final String name;
  final String peerId;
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
    this.transferProfile = 'auto',
    this.autoSelectRoutes = true,
    this.links = const [],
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
      transferProfile: json['transfer_profile'] as String? ?? 'auto',
      autoSelectRoutes: json['auto_select_routes'] as bool? ?? true,
      conflict: json['conflict'] as String? ?? 'rename',
      startedAt: (json['started_at'] as num?)?.toInt() ?? 0,
      interfaces: [
        for (final address
            in (json['interfaces'] as List<dynamic>? ?? const []))
          address.toString(),
      ],
      links: [
        for (final link in (json['links'] as List<dynamic>? ?? const []))
          if (link is Map<String, dynamic>) LocalLinkInfo.fromJson(link),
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
  final String transferProfile;
  final bool autoSelectRoutes;
  final String conflict;
  final int startedAt;
  final List<String> interfaces;
  final List<LocalLinkInfo> links;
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
    this.routeKind,
    this.routeAddress,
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
      routeKind: json['route_kind'] as String?,
      routeAddress: json['route_address'] as String?,
    );
  }

  final String state;
  final String peerId;
  final String peerName;
  final int bytes;
  final int elapsedMs;
  final int bytesPerSecond;
  final String? error;

  /// Link kind that carried the measured route (`wifi`, `ethernet`, …).
  final String? routeKind;
  final String? routeAddress;

  bool get running => state == 'running';
  bool get failed => state == 'failed';
}

/// Local network self-test result. It never involves a peer, so it works when
/// this device is the only one online.
@immutable
class BenchInfo {
  const BenchInfo({
    required this.state,
    required this.host,
    required this.bytes,
    required this.elapsedMs,
    required this.bytesPerSecond,
    this.kind,
    this.error,
  });

  factory BenchInfo.fromJson(Map<String, dynamic> json) {
    return BenchInfo(
      state: json['state'] as String? ?? 'running',
      host: json['host'] as String? ?? '',
      kind: json['kind'] as String?,
      bytes: (json['bytes'] as num?)?.toInt() ?? 0,
      elapsedMs: (json['elapsed_ms'] as num?)?.toInt() ?? 0,
      bytesPerSecond: (json['bytes_per_second'] as num?)?.toInt() ?? 0,
      error: json['error'] as String?,
    );
  }

  final String state;
  final String host;
  final String? kind;
  final int bytes;
  final int elapsedMs;
  final int bytesPerSecond;
  final String? error;

  bool get running => state == 'running';
  bool get done => state == 'done';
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
    this.bench,
    this.chatRevision = 0,
    this.chatUnread = const {},
    this.signature,
  });

  factory NodeSnapshot.fromJson(
    Map<String, dynamic> json, {
    String? signature,
  }) {
    final status = json['status'];
    final unread = json['chat_unread'];
    return NodeSnapshot(
      signature: signature,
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
      bench: json['bench'] is Map<String, dynamic>
          ? BenchInfo.fromJson(json['bench'] as Map<String, dynamic>)
          : null,
      chatRevision: (json['chat_revision'] as num?)?.toInt() ?? 0,
      chatUnread: unread is Map<String, dynamic>
          ? {
              for (final entry in unread.entries)
                if (entry.value is num) entry.key: (entry.value as num).toInt(),
            }
          : const {},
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
  final BenchInfo? bench;

  /// Monotonic counter bumped by the node whenever stored chat changes.
  final int chatRevision;

  /// Unread incoming message count keyed by peer id (32 hex chars).
  final Map<String, int> chatUnread;

  /// Raw reply this snapshot was parsed from, set by [NodeService.poll].
  ///
  /// Two snapshots parsed from the same payload are interchangeable for the UI,
  /// so the polling controller compares this to skip publishing a state update
  /// that cannot change a single pixel. Snapshots built any other way carry no
  /// signature and compare by identity.
  final String? signature;

  List<PeerDevice> get trustedPeers =>
      peers.where((peer) => peer.trusted).toList();
  List<PeerDevice> get recentPeers =>
      peers.where((peer) => !peer.trusted).toList();

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! NodeSnapshot) return false;
    final mine = signature;
    return mine != null && mine == other.signature;
  }

  @override
  int get hashCode => signature?.hashCode ?? identityHashCode(this);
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
    this.items = const [],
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
      items: [
        for (final item in (json['items'] as List<dynamic>? ?? const []))
          if (item is Map) MediaItem.fromJson(Map<String, dynamic>.from(item)),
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
  final List<MediaItem> items;
  final bool active;

  bool get sent => direction == 'send';
  bool get failed => state == 'failed' || state == 'cancelled';
  bool get incomplete => state != 'completed';
  bool get resumable =>
      sent && !active && sourcePaths.length == 1 && incomplete;
}

/// File or media descriptor attached to a chat message.
@immutable
class ChatAttachmentInfo {
  const ChatAttachmentInfo({
    required this.name,
    required this.size,
    required this.kind,
    this.transferId = '',
  });

  factory ChatAttachmentInfo.fromJson(Map<String, dynamic> json) {
    return ChatAttachmentInfo(
      name: json['name'] as String? ?? '',
      size: (json['size'] as num?)?.toInt() ?? 0,
      kind: json['kind'] as String? ?? 'file',
      transferId: json['transfer_id'] as String? ?? '',
    );
  }

  final String name;
  final int size;

  /// `image`, `video`, `audio` or `file`.
  final String kind;
  final String transferId;

  bool get isImage => kind == 'image';
}

/// One locally persisted chat message between this device and a paired peer.
@immutable
class ChatMessageInfo {
  const ChatMessageInfo({
    required this.messageId,
    required this.peerId,
    required this.direction,
    required this.sentAt,
    required this.receivedAt,
    this.localAt = 0,
    required this.text,
    required this.status,
    this.attachments = const [],
  });

  factory ChatMessageInfo.fromJson(Map<String, dynamic> json) {
    return ChatMessageInfo(
      messageId: json['message_id'] as String? ?? '',
      peerId: json['peer_id'] as String? ?? '',
      direction: json['direction'] as String? ?? 'incoming',
      sentAt: (json['sent_at'] as num?)?.toInt() ?? 0,
      receivedAt: (json['received_at'] as num?)?.toInt() ?? 0,
      localAt: (json['local_at'] as num?)?.toInt() ?? 0,
      text: json['text'] as String? ?? '',
      status: json['status'] as String? ?? 'delivered',
      attachments: [
        for (final item in (json['attachments'] as List<dynamic>? ?? const []))
          if (item is Map<String, dynamic>) ChatAttachmentInfo.fromJson(item),
      ],
    );
  }

  final String messageId;
  final String peerId;

  /// `incoming` or `outgoing`.
  final String direction;

  /// Unix milliseconds chosen by the sender.
  final int sentAt;

  /// Unix seconds when the local node stored the row.
  final int receivedAt;

  /// Unix milliseconds on the local clock used for timeline ordering. Incoming
  /// messages record local arrival time so peer clock skew cannot reorder them.
  final int localAt;
  final String text;

  /// `sending`, `sent`, `delivered`, `read` or `failed`.
  final String status;
  final List<ChatAttachmentInfo> attachments;

  bool get outgoing => direction == 'outgoing';
  bool get failed => status == 'failed';
  bool get sending => status == 'sending';

  /// Local timeline position in Unix milliseconds.
  int get timelineAt {
    if (localAt > 0) return localAt;
    if (receivedAt > 0) return receivedAt * 1000;
    return sentAt;
  }

  DateTime get timestamp => DateTime.fromMillisecondsSinceEpoch(
    sentAt > 0 ? sentAt : receivedAt * 1000,
  );
}

/// One page of locally stored messages plus the node's chat revision.
@immutable
class ChatListResult {
  const ChatListResult({required this.messages, required this.revision});

  factory ChatListResult.fromJson(Map<String, dynamic> json) {
    return ChatListResult(
      revision: (json['revision'] as num?)?.toInt() ?? 0,
      messages: [
        for (final item in (json['messages'] as List<dynamic>? ?? const []))
          if (item is Map<String, dynamic>) ChatMessageInfo.fromJson(item),
      ],
    );
  }

  final List<ChatMessageInfo> messages;
  final int revision;
}

/// One top-level file or folder that a completed receive saved.
@immutable
class MediaItem {
  const MediaItem({
    required this.name,
    required this.path,
    required this.size,
    required this.dir,
    required this.status,
    this.modifiedAt,
    this.external = false,
  });

  factory MediaItem.fromJson(Map<String, dynamic> json) {
    return MediaItem(
      name: json['name'] as String? ?? '',
      path: json['path'] as String? ?? '',
      size: (json['size'] as num?)?.toInt() ?? 0,
      modifiedAt: (json['modified_at'] as num?)?.toInt(),
      dir: json['dir'] as bool? ?? false,
      status: json['status'] as String? ?? 'unknown',
      external: json['external'] as bool? ?? false,
    );
  }

  final String name;
  final String path;
  final int size;
  final int? modifiedAt;
  final bool dir;
  final bool external;

  /// `ok`, `missing`, `modified` or `unknown`.
  final String status;

  bool get missing => status == 'missing';
  bool get modified => status == 'modified';
  bool get unavailable => missing || modified;
  bool get intact => status == 'ok';
}

/// A completed receive shown in the Media tab, with a live file check.
@immutable
class MediaEntry {
  const MediaEntry({
    required this.sessionId,
    required this.peerId,
    required this.peerName,
    required this.startedAt,
    required this.bytes,
    required this.fileCount,
    required this.items,
    required this.status,
    required this.missingCount,
    required this.changedCount,
    this.finishedAt,
    this.savePath,
  });

  factory MediaEntry.fromJson(Map<String, dynamic> json) {
    return MediaEntry(
      sessionId: json['session_id'] as String? ?? '',
      peerId: json['peer_id'] as String? ?? '',
      peerName: json['peer_name'] as String? ?? 'Unknown',
      startedAt: (json['started_at'] as num?)?.toInt() ?? 0,
      finishedAt: (json['finished_at'] as num?)?.toInt(),
      savePath: json['save_path'] as String?,
      bytes: (json['bytes'] as num?)?.toInt() ?? 0,
      fileCount: (json['file_count'] as num?)?.toInt() ?? 0,
      items: [
        for (final item in (json['items'] as List<dynamic>? ?? const []))
          if (item is Map<String, dynamic>) MediaItem.fromJson(item),
      ],
      status: json['status'] as String? ?? 'unknown',
      missingCount: (json['missing_count'] as num?)?.toInt() ?? 0,
      changedCount: (json['changed_count'] as num?)?.toInt() ?? 0,
    );
  }

  final String sessionId;
  final String peerId;
  final String peerName;
  final int startedAt;
  final int? finishedAt;
  final String? savePath;
  final int bytes;
  final int fileCount;
  final List<MediaItem> items;

  /// `ok`, `missing`, `modified` or `unknown`.
  final String status;
  final int missingCount;
  final int changedCount;

  DateTime get receivedAt =>
      DateTime.fromMillisecondsSinceEpoch((finishedAt ?? startedAt) * 1000);

  bool get hasIssues => missingCount > 0 || changedCount > 0;
}

/// One top-level source that Android copied from app-private staging into a
/// visible destination. Rust relocates the history/media record to [path]
/// before the staging copy is deleted.
@immutable
class PublishedSource {
  const PublishedSource({
    required this.source,
    required this.path,
    this.name = '',
    this.size = 0,
    this.modifiedAt,
    this.dir = false,
    this.external = false,
  });

  factory PublishedSource.fromMap(Map<dynamic, dynamic> map) {
    return PublishedSource(
      source: map['source'] as String? ?? '',
      path: map['path'] as String? ?? '',
      name: map['name'] as String? ?? '',
      size: (map['size'] as num?)?.toInt() ?? 0,
      modifiedAt: (map['modified_at'] as num?)?.toInt(),
      dir: map['dir'] as bool? ?? false,
      external: map['external'] as bool? ?? false,
    );
  }

  final String source;
  final String path;
  final String name;
  final int size;
  final int? modifiedAt;
  final bool dir;

  /// True when [path] is a SAF content URI, MediaStore URI or visible relative
  /// path that Rust cannot stat directly.
  final bool external;

  Map<String, dynamic> toJson() => {
    'source': source,
    'path': path,
    'name': name,
    'size': size,
    'modified_at': ?modifiedAt,
    'dir': dir,
    'external': external,
  };
}

@immutable
class NodeSettingsInfo {
  const NodeSettingsInfo({
    required this.deviceName,
    required this.port,
    required this.receiveDir,
    required this.autoAccept,
    required this.maxThreads,
    this.transferProfile = 'auto',
    this.autoSelectRoutes = true,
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
      transferProfile: json['transfer_profile'] as String? ?? 'auto',
      autoSelectRoutes: json['auto_select_routes'] as bool? ?? true,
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
  final String transferProfile;
  final bool autoSelectRoutes;
  final String conflict;
  final String identity;
  final String store;
}
