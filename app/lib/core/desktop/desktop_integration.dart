import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:sparkdrop/core/platform/platform_integration.dart';

/// Native desktop integration that does not require a Flutter plugin.
///
/// The Windows runner answers these calls with a tray icon, balloon
/// notifications and window visibility helpers. macOS notifications fall back
/// to AppleScript, and Linux uses `notify-send`.
class DesktopIntegration {
  DesktopIntegration._();

  static const _channel = MethodChannel('sparkdrop/desktop');
  static final _drops = StreamController<List<String>>.broadcast();
  static final _notificationRoutes = StreamController<String>.broadcast();
  static bool _handlerInstalled = false;

  static bool get supported =>
      !kIsWeb && (Platform.isWindows || Platform.isMacOS || Platform.isLinux);

  /// One handler for the desktop channel: the runner reports dropped paths and
  /// routes requested by a clicked notification through the same channel.
  static void _ensureHandler() {
    if (_handlerInstalled || kIsWeb || !Platform.isWindows) return;
    _handlerInstalled = true;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'dropped') {
        final arguments = call.arguments;
        if (arguments is! List) return null;
        final paths = <String>[
          for (final item in arguments)
            if (item is String && item.isNotEmpty) item,
        ];
        if (paths.isNotEmpty) _drops.add(paths);
      } else if (call.method == 'notificationRoute') {
        final route = call.arguments;
        if (route is String && route.isNotEmpty) {
          _notificationRoutes.add(route);
        }
      }
      return null;
    });
  }

  /// Paths dropped onto the window. Only the Windows runner reports drops.
  static Stream<List<String>> get droppedPaths {
    _ensureHandler();
    return _drops.stream;
  }

  /// Routes requested by clicking a Windows balloon notification.
  static Stream<String> get notificationRoutes {
    _ensureHandler();
    return _notificationRoutes.stream;
  }

  /// Creates or updates the tray icon labels. Windows only.
  static Future<bool> configureTray({
    required String tooltip,
    required String show,
    required String quit,
    required bool minimizeToTray,
  }) async {
    if (kIsWeb || !Platform.isWindows) return false;
    try {
      final result = await _channel.invokeMethod<bool>('tray', {
        'tooltip': tooltip,
        'show': show,
        'quit': quit,
        'minimize_to_tray': minimizeToTray,
      });
      return result ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<void> showWindow() async {
    if (kIsWeb || !Platform.isWindows) return;
    try {
      await _channel.invokeMethod<void>('show');
    } catch (_) {}
  }

  static Future<void> hideToTray() async {
    if (kIsWeb || !Platform.isWindows) return;
    try {
      await _channel.invokeMethod<void>('hide');
    } catch (_) {}
  }

  static Future<void> quit() async {
    if (kIsWeb || !Platform.isWindows) return;
    try {
      await _channel.invokeMethod<void>('quit');
    } catch (_) {}
  }

  /// Creates (or replaces) a Desktop shortcut that launches [targetPath].
  ///
  /// Implemented in the Windows runner with `IShellLink`, so no extra Flutter
  /// plugin or PowerShell process is required. Returns false on other
  /// platforms or when Windows rejects the shortcut.
  static Future<bool> createDesktopShortcut({
    required String targetPath,
    String name = 'SparkDrop',
    String description = 'SparkDrop — local file transfer',
  }) async {
    if (kIsWeb || !Platform.isWindows || targetPath.trim().isEmpty) {
      return false;
    }
    try {
      return await _channel.invokeMethod<bool>('shortcut', {
            'target': targetPath,
            'name': name,
            'description': description,
          }) ??
          false;
    } catch (_) {
      return false;
    }
  }

  /// Shows a desktop notification. Silently does nothing when unavailable.
  static Future<void> notify({
    required String title,
    required String body,
    String type = 'info',
    String? route,
    String? id,
  }) async {
    if (kIsWeb || title.trim().isEmpty && body.trim().isEmpty) return;
    try {
      if (Platform.isWindows) {
        await _channel.invokeMethod<void>('notify', {
          'title': title,
          'body': body,
          'type': type,
          'route': ?route,
          'id': ?id,
        });
      } else if (Platform.isMacOS) {
        await Process.run('osascript', [
          '-e',
          'on run argv',
          '-e',
          'display notification (item 2 of argv) with title (item 1 of argv)',
          '-e',
          'end run',
          title,
          body,
        ]);
      } else if (Platform.isLinux) {
        await Process.run('notify-send', ['--app-name=SparkDrop', title, body]);
      } else if (Platform.isAndroid) {
        await PlatformIntegration.notify(
          title: title,
          body: body,
          type: type,
          route: route,
          id: id,
        );
      }
    } catch (_) {
      // Notifications are best-effort; never block a transfer on them.
    }
  }
}
