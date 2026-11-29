import 'dart:math' as math;

/// Human-readable byte size using decimal units (KB/MB/GB), matching the UI
/// copy rules in docs/ui-ux-plan.md.
String formatBytes(num bytes, {int decimals = 1}) {
  if (bytes < 1000) return '${bytes.round()} B';
  const units = ['KB', 'MB', 'GB', 'TB'];
  var value = bytes / 1000;
  var unit = 0;
  while (value >= 1000 && unit < units.length - 1) {
    value /= 1000;
    unit++;
  }
  final digits = value >= 100 ? 0 : decimals;
  return '${value.toStringAsFixed(digits)} ${units[unit]}';
}

String formatSpeed(num bytesPerSecond) {
  if (bytesPerSecond <= 0) return '—';
  return '${formatBytes(bytesPerSecond)}/s';
}

String formatEta(int seconds) {
  if (seconds <= 0) return '—';
  if (seconds < 60) return '${seconds}s';
  final minutes = seconds ~/ 60;
  final rest = seconds % 60;
  if (minutes < 60) return rest == 0 ? '${minutes}m' : '${minutes}m ${rest}s';
  final hours = minutes ~/ 60;
  return '${hours}h ${minutes % 60}m';
}

String formatCount(int value) {
  if (value < 1000) return '$value';
  if (value < 1000000) {
    final k = value / 1000;
    return '${k.toStringAsFixed(k >= 10 ? 0 : 1)}k';
  }
  final m = value / 1000000;
  return '${m.toStringAsFixed(m >= 10 ? 0 : 1)}M';
}

/// Short fingerprint for display: `A1B2 C3D4 …`.
String shortFingerprint(String fingerprint) {
  final clean = fingerprint
      .replaceAll(RegExp(r'[^0-9a-fA-F]'), '')
      .toUpperCase();
  if (clean.length <= 8) return clean;
  return '${clean.substring(0, 4)} ${clean.substring(4, 8)}…';
}

String platformLabel(String platform) {
  switch (platform) {
    case 'windows':
      return 'Windows';
    case 'macos':
      return 'macOS';
    case 'android':
      return 'Android';
    case 'ios':
      return 'iOS';
    default:
      return platform;
  }
}

/// Returns a greeting appropriate for the hour, in the given language.
String greetingFor(DateTime now, {required bool vietnamese}) {
  final hour = now.hour;
  if (vietnamese) {
    if (hour < 11) return 'Chào buổi sáng';
    if (hour < 14) return 'Chào buổi trưa';
    if (hour < 18) return 'Chào buổi chiều';
    return 'Chào buổi tối';
  }
  if (hour < 12) return 'Good morning';
  if (hour < 18) return 'Good afternoon';
  return 'Good evening';
}

double clamp01(double value) => math.min(1, math.max(0, value));
