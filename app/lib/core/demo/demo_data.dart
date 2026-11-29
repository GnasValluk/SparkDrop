import 'package:flutter/material.dart';

/// Placeholder data for the UI skeleton. Replaced by the Rust bridge in M2.
@immutable
class DemoDevice {
  const DemoDevice({
    required this.id,
    required this.name,
    required this.platform,
    required this.ip,
    required this.fingerprint,
    required this.icon,
    this.trusted = false,
    this.online = true,
    this.signal = 3,
  });

  final String id;
  final String name;
  final String platform;
  final String ip;
  final String fingerprint;
  final IconData icon;
  final bool trusted;
  final bool online;
  final int signal;
}

const demoDevices = <DemoDevice>[
  DemoDevice(
    id: 'laptop-01',
    name: 'Laptop-01',
    platform: 'windows',
    ip: '192.168.1.24',
    fingerprint: 'A1B2C3D4E5F60718',
    icon: Icons.laptop_windows_rounded,
    trusted: true,
    signal: 4,
  ),
  DemoDevice(
    id: 'pixel-9',
    name: 'Pixel 9 Pro',
    platform: 'android',
    ip: '192.168.1.31',
    fingerprint: '77F0E1D2C3B4A596',
    icon: Icons.phone_android_rounded,
    signal: 3,
  ),
  DemoDevice(
    id: 'macbook-pro',
    name: 'MacBook Pro',
    platform: 'macos',
    ip: '192.168.1.18',
    fingerprint: '5E4D3C2B1A0F9E8D',
    icon: Icons.laptop_mac_rounded,
    trusted: true,
    signal: 4,
  ),
  DemoDevice(
    id: 'ipad-air',
    name: 'iPad Air',
    platform: 'ios',
    ip: '192.168.1.42',
    fingerprint: '9A8B7C6D5E4F3021',
    icon: Icons.tablet_mac_rounded,
    signal: 2,
  ),
];

@immutable
class DemoTransfer {
  const DemoTransfer({
    required this.id,
    required this.deviceId,
    required this.deviceName,
    required this.bytesDone,
    required this.bytesTotal,
    required this.filesDone,
    required this.filesTotal,
    required this.speed,
    required this.etaSeconds,
    this.paused = false,
    this.failed = false,
  });

  final String id;
  final String deviceId;
  final String deviceName;
  final int bytesDone;
  final int bytesTotal;
  final int filesDone;
  final int filesTotal;
  final int speed;
  final int etaSeconds;
  final bool paused;
  final bool failed;

  double get progress => bytesTotal == 0 ? 0 : bytesDone / bytesTotal;

  DemoTransfer copyWith({
    int? bytesDone,
    int? speed,
    int? etaSeconds,
    bool? paused,
    bool? failed,
  }) {
    return DemoTransfer(
      id: id,
      deviceId: deviceId,
      deviceName: deviceName,
      bytesDone: bytesDone ?? this.bytesDone,
      bytesTotal: bytesTotal,
      filesDone: filesDone,
      filesTotal: filesTotal,
      speed: speed ?? this.speed,
      etaSeconds: etaSeconds ?? this.etaSeconds,
      paused: paused ?? this.paused,
      failed: failed ?? this.failed,
    );
  }
}

const demoTransfers = <DemoTransfer>[
  DemoTransfer(
    id: 's-01',
    deviceId: 'laptop-01',
    deviceName: 'Laptop-01',
    bytesDone: 1240000000,
    bytesTotal: 2800000000,
    filesDone: 214,
    filesTotal: 480,
    speed: 86400000,
    etaSeconds: 18,
  ),
  DemoTransfer(
    id: 's-02',
    deviceId: 'pixel-9',
    deviceName: 'Pixel 9 Pro',
    bytesDone: 380000000,
    bytesTotal: 380000000,
    filesDone: 96,
    filesTotal: 96,
    speed: 0,
    etaSeconds: 0,
  ),
];

@immutable
class DemoHistoryEntry {
  const DemoHistoryEntry({
    required this.deviceName,
    required this.deviceIcon,
    required this.sent,
    required this.bytes,
    required this.items,
    required this.time,
    this.incomplete = false,
    this.failed = false,
  });

  final String deviceName;
  final IconData deviceIcon;
  final bool sent;
  final int bytes;
  final int items;
  final String time;
  final bool incomplete;
  final bool failed;
}

const demoHistory = <DemoHistoryEntry>[
  DemoHistoryEntry(
    deviceName: 'Laptop-01',
    deviceIcon: Icons.laptop_windows_rounded,
    sent: true,
    bytes: 2800000000,
    items: 480,
    time: '19:42',
  ),
  DemoHistoryEntry(
    deviceName: 'MacBook Pro',
    deviceIcon: Icons.laptop_mac_rounded,
    sent: false,
    bytes: 140000000,
    items: 12,
    time: '16:08',
  ),
  DemoHistoryEntry(
    deviceName: 'Pixel 9 Pro',
    deviceIcon: Icons.phone_android_rounded,
    sent: true,
    bytes: 7400000000,
    items: 2,
    time: '11:31',
    incomplete: true,
  ),
  DemoHistoryEntry(
    deviceName: 'iPad Air',
    deviceIcon: Icons.tablet_mac_rounded,
    sent: false,
    bytes: 18400000,
    items: 36,
    time: '09:17',
  ),
  DemoHistoryEntry(
    deviceName: 'MacBook Pro',
    deviceIcon: Icons.laptop_mac_rounded,
    sent: false,
    bytes: 420000000,
    items: 8,
    time: '22:54',
    failed: true,
  ),
];

/// Simple deterministic speed history for the sparkline.
const demoSpeedSamples = <double>[
  18,
  26,
  34,
  31,
  48,
  62,
  58,
  71,
  66,
  78,
  74,
  82,
  79,
  86,
  84,
  91,
  88,
  84,
  90,
  86,
  92,
  89,
  94,
  91,
  96,
  92,
  88,
  93,
  90,
  86,
];
