import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:sparkdrop/core/bridge/models.dart';
import 'package:sparkdrop/core/platform/receive_folders.dart';

/// Paths the Android shell provides to the Rust node.
class PlatformPaths {
  const PlatformPaths({
    required this.dataDir,
    required this.cacheDir,
    required this.receiveDir,
    required this.downloadsDir,
    this.stagingDir = '',
    this.deviceName = 'Android',
  });

  final String dataDir;
  final String cacheDir;

  /// Folder Rust writes received files into. On legacy Android with storage
  /// permission this is already the visible destination; otherwise it is app
  /// private staging that is published afterwards.
  final String receiveDir;

  /// App-private folder used before publishing, kept separate from
  /// [receiveDir] so publishing only runs for files that really came from
  /// staging and direct receives are never copied twice.
  final String stagingDir;
  final String downloadsDir;
  final String deviceName;

  String get identityPath => '$dataDir/identity.bin';
  String get storePath => '$dataDir/sparkdrop.sqlite3';

  static PlatformPaths fromMap(Map<dynamic, dynamic> map) => PlatformPaths(
    dataDir: map['dataDir'] as String? ?? '',
    cacheDir: map['cacheDir'] as String? ?? '',
    receiveDir: map['receiveDir'] as String? ?? '',
    downloadsDir: map['downloadsDir'] as String? ?? '',
    stagingDir: map['stagingDir'] as String? ?? '',
    deviceName: map['deviceName'] as String? ?? 'Android',
  );
}

/// Outcome of opening the Android receive-folder picker.
class ReceiveFolderPick {
  const ReceiveFolderPick._({
    this.name,
    this.unavailable = false,
    this.persisted = true,
  });

  const ReceiveFolderPick.chosen(String name, {bool persisted = true})
    : this._(name: name, persisted: persisted);

  const ReceiveFolderPick.cancelled() : this._();

  const ReceiveFolderPick.unavailable() : this._(unavailable: true);

  /// Folder label when the user picked one.
  final String? name;

  /// True when the device has no document-tree picker at all.
  final bool unavailable;

  /// False when the provider rejected a persistable grant (some Android 7
  /// OEMs); the folder still works for this process but must be re-picked
  /// after the app is restarted.
  final bool persisted;
}

/// Raised when a visible-storage publish fails; [code] is the shell error
/// (`permission_denied`, `folder_permission_lost`, `source_missing`, ...).
class PublishException implements Exception {
  const PublishException(this.code, {this.warning});

  final String code;
  final String? warning;

  @override
  String toString() => code;
}

/// Structured result of publishing a completed receive into a visible folder.
class ReceivePublishResult {
  const ReceivePublishResult({
    this.saved = const [],
    this.failed = const [],
    this.error,
    this.permissionDenied = false,
    this.warning,
    this.published = const [],
    this.target = '',
  });

  /// Destination labels/paths that were written.
  final List<String> saved;

  /// Source paths that are still not in the destination and must be retried.
  final List<String> failed;

  final String? error;

  /// The legacy storage permission was denied or a SAF grant was revoked.
  final bool permissionDenied;

  /// Non-fatal note, e.g. `folder_permission_lost` when the chosen SAF folder
  /// could not be opened and the public Downloads fallback was used instead.
  final String? warning;

  /// Per-source destination mappings for sources that were copied.
  final List<PublishedSource> published;

  /// Shared destination folder/root recorded for multi-item receives.
  final String target;

  bool get complete => failed.isEmpty && error == null;

  bool get ok => complete && saved.isNotEmpty;
}

/// Resolve the location shown to the user after a visible-storage publish.
///
/// MediaStore and legacy public-Downloads results already carry a visible
/// relative or absolute path. SAF tree results return only the name created
/// inside the selected folder, so join that name with [folderLabel] instead of
/// ever exposing the app-private source path.
String resolvePublishedLocation({
  required List<String> saved,
  required String folderLabel,
}) {
  final first = saved.isNotEmpty ? saved.first : '';
  if (first.isEmpty) return '';
  if (first.startsWith('/') || first.startsWith(r'\')) return first;
  if (first.startsWith('Download/') || first.contains('/')) return first;
  final folder = folderLabel.trim().replaceAll(RegExp(r'[\\/]+$'), '');
  final base = folder.isEmpty ? 'Download/SparkDrop' : folder;
  return '$base/$first';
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
  static const _desktopChannel = MethodChannel('sparkdrop/desktop');

  static bool get isAndroid => !kIsWeb && Platform.isAndroid;

  static bool _roundScreen = false;

  /// True when the Android configuration reports a round display (`isScreenRound`).
  ///
  /// Set once by [detectScreenShape] before the first frame so the shell can
  /// inset the watch layout away from the round bezel.
  static bool get isRoundScreen => _roundScreen;

  /// Reads the display shape once at startup. Pure Dart platforms stay square.
  static Future<void> detectScreenShape() async {
    if (!isAndroid) return;
    try {
      _roundScreen =
          await _channel.invokeMethod<bool>('isScreenRound') ?? false;
    } catch (error) {
      debugPrint('sparkdrop: screen shape unavailable: $error');
      _roundScreen = false;
    }
  }

  /// Test hook for the round-display inset; production reads the platform.
  @visibleForTesting
  static set debugRoundScreen(bool value) => _roundScreen = value;

  /// Whether this platform can report SSID/band/link rate metadata.
  static bool get supportsNetworkLinks =>
      isAndroid || (!kIsWeb && Platform.isWindows);

  /// Interfaces with the extra metadata Rust cannot read (`if_addrs` has no
  /// SSID or link rate). Returns an empty list when the shell is unavailable.
  static Future<List<LocalLinkInfo>> networkLinks() async {
    if (!supportsNetworkLinks) return const [];
    try {
      final result = isAndroid
          ? await _channel.invokeMethod<List<dynamic>>('networkLinks')
          : await _desktopChannel.invokeMethod<List<dynamic>>('networkLinks');
      return [
        for (final item in result ?? const [])
          if (item is Map)
            LocalLinkInfo.fromJson(Map<String, dynamic>.from(item)),
      ];
    } catch (error) {
      debugPrint('sparkdrop: network links unavailable: $error');
      return const [];
    }
  }

  /// Opens an http(s) URL in the platform browser.
  static Future<bool> openUrl(String url) async {
    if (kIsWeb) return false;
    final uri = Uri.tryParse(url);
    if (uri == null || (uri.scheme != 'https' && uri.scheme != 'http')) {
      return false;
    }
    if (isAndroid) {
      try {
        return await _channel.invokeMethod<bool>('openUrl', {'url': url}) ??
            false;
      } catch (error) {
        debugPrint('sparkdrop: open url failed: $error');
        return false;
      }
    }
    if (Platform.isWindows) {
      try {
        return await _desktopChannel.invokeMethod<bool>('openUrl', {
              'url': url,
            }) ??
            false;
      } catch (error) {
        debugPrint('sparkdrop: open url failed: $error');
        return false;
      }
    }
    if (Platform.isMacOS || Platform.isLinux) {
      try {
        final result = await Process.run(
          Platform.isMacOS ? 'open' : 'xdg-open',
          [url],
        );
        return result.exitCode == 0;
      } catch (error) {
        debugPrint('sparkdrop: open url failed: $error');
        return false;
      }
    }
    return false;
  }

  /// Opens the system network panel. `target` is `internet`, `wifi`,
  /// `hotspot` or `usb`.
  static Future<bool> openNetworkSettings({String target = 'internet'}) async {
    if (kIsWeb) return false;
    try {
      final result = isAndroid
          ? await _channel.invokeMethod<bool>('openNetworkSettings', {
              'target': target,
            })
          : Platform.isWindows
          ? await _desktopChannel.invokeMethod<bool>('openNetworkSettings', {
              'target': target,
            })
          : false;
      return result ?? false;
    } catch (error) {
      debugPrint('sparkdrop: network settings failed: $error');
      return false;
    }
  }

  // ---------------------------------------------------------------------
  // Android Wi-Fi Direct (peer-to-peer groups). These calls are no-ops on
  // other platforms; the UI hides the controls there.
  // ---------------------------------------------------------------------

  static bool get wifiDirectSupported => isAndroid;

  static Future<bool> requestWifiDirectPermissions() async {
    if (!isAndroid) return false;
    try {
      return await _channel.invokeMethod<bool>(
            'requestWifiDirectPermissions',
          ) ??
          false;
    } catch (_) {
      return false;
    }
  }

  static Future<Map<String, dynamic>> wifiDirectStatus() async {
    if (!isAndroid) return const {'supported': false};
    try {
      final result = await _channel.invokeMethod<Map<dynamic, dynamic>>(
        'wifiDirectStatus',
      );
      return result == null ? const {} : Map<String, dynamic>.from(result);
    } catch (error) {
      return {'error': error.toString()};
    }
  }

  static Future<Map<String, dynamic>> wifiDirectCreate() async {
    if (!isAndroid) return const {'ok': false, 'error': 'unsupported'};
    try {
      final result = await _channel.invokeMethod<Map<dynamic, dynamic>>(
        'wifiDirectCreate',
      );
      return result == null ? const {} : Map<String, dynamic>.from(result);
    } catch (error) {
      return {'ok': false, 'error': error.toString()};
    }
  }

  static Future<List<Map<String, dynamic>>> wifiDirectDiscover({
    int timeoutMs = 8000,
  }) async {
    if (!isAndroid) return const [];
    try {
      final result = await _channel.invokeMethod<List<dynamic>>(
        'wifiDirectDiscover',
        {'timeoutMs': timeoutMs},
      );
      return [
        for (final item in result ?? const [])
          if (item is Map) Map<String, dynamic>.from(item),
      ];
    } catch (error) {
      debugPrint('sparkdrop: wifi direct discovery failed: $error');
      return const [];
    }
  }

  static Future<Map<String, dynamic>> wifiDirectConnect(
    String deviceAddress,
  ) async {
    if (!isAndroid) return const {'ok': false, 'error': 'unsupported'};
    try {
      final result = await _channel.invokeMethod<Map<dynamic, dynamic>>(
        'wifiDirectConnect',
        {'address': deviceAddress},
      );
      return result == null ? const {} : Map<String, dynamic>.from(result);
    } catch (error) {
      return {'ok': false, 'error': error.toString()};
    }
  }

  static Future<void> wifiDirectRemove() async {
    if (!isAndroid) return;
    try {
      await _channel.invokeMethod<void>('wifiDirectRemove');
    } catch (_) {}
  }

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

  /// Opens the system folder picker for the receive destination.
  ///
  /// Cancelling returns [ReceiveFolderPick.cancelled], while a missing picker
  /// (some Wear OS builds) returns [ReceiveFolderPick.unavailable] so the UI
  /// can avoid showing the fallback notice on a normal cancel.
  static Future<ReceiveFolderPick> pickReceiveFolder() async {
    if (!isAndroid) return const ReceiveFolderPick.cancelled();
    try {
      final result = await _channel.invokeMethod<Map<dynamic, dynamic>>(
        'pickReceiveFolder',
      );
      final name = result?['name'];
      return name is String && name.isNotEmpty
          ? ReceiveFolderPick.chosen(
              name,
              persisted: result?['persisted'] as bool? ?? true,
            )
          : const ReceiveFolderPick.cancelled();
    } on PlatformException catch (error) {
      debugPrint('sparkdrop: receive folder picker failed: $error');
      return error.code == 'unavailable'
          ? const ReceiveFolderPick.unavailable()
          : const ReceiveFolderPick.cancelled();
    } catch (error) {
      debugPrint('sparkdrop: receive folder picker failed: $error');
      return const ReceiveFolderPick.unavailable();
    }
  }

  /// Opens the chosen receive folder (or public `Download/SparkDrop`).
  static Future<bool> openReceiveFolder() async {
    if (!isAndroid) return false;
    try {
      return await _channel.invokeMethod<bool>('openReceiveFolder') ?? false;
    } catch (error) {
      debugPrint('sparkdrop: open receive folder failed: $error');
      return false;
    }
  }

  /// Current receive destination label, e.g. `Download/SparkDrop`.
  static Future<String> receiveFolderName() async {
    if (!isAndroid) return '';
    try {
      return await _channel.invokeMethod<String>('receiveFolderName') ??
          kAndroidReceiveFolderLabel;
    } catch (_) {
      return kAndroidReceiveFolderLabel;
    }
  }

  /// Restores the default public Downloads receive destination.
  static Future<String> clearReceiveFolder() async {
    if (!isAndroid) return '';
    try {
      return await _channel.invokeMethod<String>('clearReceiveFolder') ??
          kAndroidReceiveFolderLabel;
    } catch (_) {
      return kAndroidReceiveFolderLabel;
    }
  }

  /// Requests legacy storage access early on Android 7-9. Completes after the
  /// system prompt is answered so callers can re-read [paths] and switch the
  /// node to the direct visible receive folder when access was granted.
  ///
  /// Pass [force] after the user explicitly picks a receive folder or retries
  /// a failed publish, so an earlier denial can be asked again.
  static Future<void> prepareReceiveDestination({bool force = false}) async {
    if (!isAndroid) return;
    try {
      await _channel.invokeMethod<void>('prepareReceiveDestination', {
        'force': force,
      });
    } catch (error) {
      debugPrint('sparkdrop: prepare receive destination failed: $error');
    }
  }

  /// Publishes completed receive output into the chosen destination.
  ///
  /// The structured result distinguishes a real copy from a denied legacy
  /// permission or a revoked SAF grant, and reports which source paths still
  /// need retrying.
  static Future<ReceivePublishResult> publishReceived(
    List<String> paths, {
    bool manual = false,
  }) async {
    if (!isAndroid || paths.isEmpty) {
      return const ReceivePublishResult();
    }
    try {
      final raw = await _channel.invokeMethod<Map<dynamic, dynamic>>(
        'publishReceived',
        {'paths': paths, 'manual': manual},
      );
      final map = raw ?? const <dynamic, dynamic>{};
      List<String> strings(Object? value) => [
        if (value is List)
          for (final item in value)
            if (item is String && item.isNotEmpty) item,
      ];
      return ReceivePublishResult(
        saved: strings(map['saved']),
        failed: strings(map['failed']),
        error: map['error'] as String?,
        permissionDenied: map['permissionDenied'] as bool? ?? false,
        warning: map['warning'] as String?,
        published: [
          if (map['published'] is List)
            for (final item in map['published'] as List)
              if (item is Map)
                if (PublishedSource.fromMap(item) case final published
                    when published.source.isNotEmpty &&
                        published.path.isNotEmpty)
                  published,
        ],
        target: map['target'] as String? ?? '',
      );
    } catch (error) {
      debugPrint('sparkdrop: publish receive failed: $error');
      return ReceivePublishResult(
        failed: List<String>.of(paths),
        error: error.toString(),
      );
    }
  }

  /// Deletes Android staging sources already verified copied and relocated.
  ///
  /// The shell restricts cleanup to paths strictly inside its receive staging
  /// root that this process itself published successfully.
  static Future<int> cleanupPublished(List<String> paths) async {
    if (!isAndroid || paths.isEmpty) return 0;
    try {
      return await _channel.invokeMethod<int>('cleanupPublished', {
            'paths': paths,
          }) ??
          0;
    } catch (error) {
      debugPrint('sparkdrop: cleanup published failed: $error');
      return 0;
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
    String? id,
  }) async {
    if (!isAndroid) return;
    try {
      await _channel.invokeMethod<void>('notify', {
        'title': title,
        'body': body,
        'type': type,
        'route': ?route,
        'id': ?id,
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
