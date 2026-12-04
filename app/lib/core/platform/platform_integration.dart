import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Paths the Android shell provides to the Rust node.
class PlatformPaths {
  const PlatformPaths({
    required this.dataDir,
    required this.cacheDir,
    required this.receiveDir,
    required this.downloadsDir,
    this.deviceName = 'Android',
  });

  final String dataDir;
  final String cacheDir;
  final String receiveDir;
  final String downloadsDir;
  final String deviceName;

  String get identityPath => '$dataDir/identity.bin';
  String get storePath => '$dataDir/sparkdrop.sqlite3';

  static PlatformPaths fromMap(Map<dynamic, dynamic> map) => PlatformPaths(
    dataDir: map['dataDir'] as String? ?? '',
    cacheDir: map['cacheDir'] as String? ?? '',
    receiveDir: map['receiveDir'] as String? ?? '',
    downloadsDir: map['downloadsDir'] as String? ?? '',
    deviceName: map['deviceName'] as String? ?? 'Android',
  );
}

/// Small bridge to the Android shell.
///
/// Android needs a few things a pure Dart app cannot do by itself: SAF file
/// picking, app-private storage paths, a multicast lock for discovery, and a
/// foreground service that keeps transfers alive with the screen off. Desktop
/// keeps using [DesktopIntegration] for tray and notifications.
class PlatformIntegration {
  PlatformIntegration._();

  static const _channel = MethodChannel('sparkdrop/platform');

  static bool get isAndroid => !kIsWeb && Platform.isAndroid;

  static Future<PlatformPaths?> paths() async {
    if (!isAndroid) return null;
    try {
      final result = await _channel.invokeMethod<Map<dynamic, dynamic>>(
        'paths',
      );
      if (result == null) return null;
      return PlatformPaths.fromMap(result);
    } catch (error) {
      debugPrint('sparkdrop: platform paths unavailable: $error');
      return null;
    }
  }

  static Future<void> acquireMulticast() async {
    if (!isAndroid) return;
    try {
      await _channel.invokeMethod<void>('acquireMulticast');
    } catch (error) {
      debugPrint('sparkdrop: multicast lock failed: $error');
    }
  }

  static Future<void> releaseMulticast() async {
    if (!isAndroid) return;
    try {
      await _channel.invokeMethod<void>('releaseMulticast');
    } catch (_) {}
  }

  static Future<List<String>> pickFiles({
    bool folders = false,
    bool multiple = true,
  }) async {
    if (!isAndroid) return const [];
    try {
      final result = await _channel.invokeMethod<List<dynamic>>('pickFiles', {
        'folders': folders,
        'multiple': multiple,
      });
      return [
        for (final item in result ?? const [])
          if (item is String && item.isNotEmpty) item,
      ];
    } catch (error) {
      debugPrint('sparkdrop: picker failed: $error');
      return const [];
    }
  }

  static Future<bool> openPath(String path) async {
    if (!isAndroid) return false;
    try {
      return await _channel.invokeMethod<bool>('openPath', {'path': path}) ??
          false;
    } catch (_) {
      return false;
    }
  }

  /// Copies received files or folders into the public Downloads folder.
  ///
  /// Returns the destination paths that were written. An empty list means the
  /// copy failed or the platform does not expose a public Downloads folder.
  static Future<List<String>> saveToDownloads(List<String> paths) async {
    if (!isAndroid || paths.isEmpty) return const [];
    try {
      final result = await _channel.invokeMethod<List<dynamic>>(
        'saveToDownloads',
        {'paths': paths},
      );
      return [
        for (final item in result ?? const [])
          if (item is String && item.isNotEmpty) item,
      ];
    } catch (error) {
      debugPrint('sparkdrop: save to downloads failed: $error');
      return const [];
    }
  }

  static Future<void> startForeground({
    required String title,
    required String text,
  }) async {
    if (!isAndroid) return;
    try {
      await _channel.invokeMethod<void>('startForeground', {
        'title': title,
        'text': text,
      });
    } catch (error) {
      debugPrint('sparkdrop: foreground service failed: $error');
    }
  }

  static Future<void> updateForeground({
    required String title,
    required String text,
  }) async {
    if (!isAndroid) return;
    try {
      await _channel.invokeMethod<void>('updateForeground', {
        'title': title,
        'text': text,
      });
    } catch (_) {}
  }

  static Future<void> stopForeground() async {
    if (!isAndroid) return;
    try {
      await _channel.invokeMethod<void>('stopForeground');
    } catch (_) {}
  }

  static Future<void> notify({
    required String title,
    required String body,
    String type = 'info',
    String? route,
  }) async {
    if (!isAndroid) return;
    try {
      await _channel.invokeMethod<void>('notify', {
        'title': title,
        'body': body,
        'type': type,
        'route': ?route,
      });
    } catch (_) {}
  }

  static final StreamController<String> _notificationRoutes =
      StreamController<String>.broadcast();
  static bool _listening = false;

  /// Route strings requested by tapped Android notifications.
  static Stream<String> get notificationRoutes => _notificationRoutes.stream;

  /// Installs the platform-to-Dart handler once. Safe to call repeatedly.
  static void listenForNotificationRoutes() {
    if (_listening) return;
    _listening = true;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'notificationRoute') {
        final route = call.arguments;
        if (route is String && route.isNotEmpty) {
          _notificationRoutes.add(route);
        }
      }
      return null;
    });
  }

  /// Route carried by the intent that launched the app, if any.
  static Future<String?> initialNotificationRoute() async {
    if (!isAndroid) return null;
    try {
      final route = await _channel.invokeMethod<String>(
        'initialNotificationRoute',
      );
      return route == null || route.isEmpty ? null : route;
    } catch (_) {
      return null;
    }
  }

  static Future<void> requestNotificationPermission() async {
    if (!isAndroid) return;
    try {
      await _channel.invokeMethod<void>('requestNotificationPermission');
    } catch (_) {}
  }

  /// 1 = onboarding complete, -1 = welcome pending, 0 = no marker yet.
  static Future<int> onboardingState() async {
    if (!isAndroid) return 1;
    try {
      return await _channel.invokeMethod<int>('onboardingState') ?? 0;
    } catch (_) {
      return 0;
    }
  }

  static Future<void> setOnboardingState(int state) async {
    if (!isAndroid) return;
    try {
      await _channel.invokeMethod<void>('setOnboardingState', {'state': state});
    } catch (_) {}
  }

  /// Clears app-private data and restarts the Android activity.
  static Future<void> resetApp() async {
    if (!isAndroid) return;
    try {
      await _channel.invokeMethod<void>('resetApp');
    } catch (_) {}
  }

  /// Opens the system uninstall confirmation for SparkDrop.
  static Future<void> uninstallApp() async {
    if (!isAndroid) return;
    try {
      await _channel.invokeMethod<void>('uninstallApp');
    } catch (_) {}
  }

  /// Shell preferences that must survive an app restart on Android.
  static Future<String?> readPreference(String key) async {
    if (!isAndroid) return null;
    try {
      return await _channel.invokeMethod<String>('readPreference', {
        'key': key,
      });
    } catch (_) {
      return null;
    }
  }

  static Future<void> writePreference(String key, String value) async {
    if (!isAndroid) return;
    try {
      await _channel.invokeMethod<void>('writePreference', {
        'key': key,
        'value': value,
      });
    } catch (_) {}
  }
}
