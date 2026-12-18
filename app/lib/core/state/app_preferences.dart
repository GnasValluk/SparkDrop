import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:sparkdrop/core/platform/platform_integration.dart';
import 'package:sparkdrop/core/platform/receive_folders.dart';
import 'package:sparkdrop/core/theme/motion_scope.dart';

/// Small, dependency-free preference store for shell-level choices.
///
/// The Rust node already persists transfer settings in SQLite. Theme, locale
/// and first-run state belong to the Flutter shell, so they live in a tiny JSON
/// file next to the node identity (`%APPDATA%\SparkDrop` on Windows). Keeping it
/// in Dart avoids adding a plugin and works before the Rust bridge is loaded.
class AppPreferences {
  AppPreferences._();

  static final AppPreferences instance = AppPreferences._();

  static const _fileName = 'preferences.json';
  static const _installMarker = 'install.txt';

  /// Defaults keep widget tests and headless shells on the normal home route.
  /// [load] flips this to false when a real first run has no marker yet.
  bool onboarded = true;
  ThemeMode themeMode = ThemeMode.dark;
  Locale locale = const Locale('vi');
  MotionPreference motion = MotionPreference.full;
  bool notifications = true;
  bool notifyOffers = true;
  bool notifyStarted = true;
  bool notifyResults = true;
  bool notifyPairing = true;
  bool notifyChat = true;
  bool notifyOnlyBackground = true;
  String installDir = '';
  bool createShortcut = true;

  /// Android receive destination label (`Download/SparkDrop` by default).
  /// Rust writes to app-private staging; this is where completed receives are
  /// published so file managers can see them.
  String receiveFolderLabel = kAndroidReceiveFolderLabel;

  bool _loaded = false;
  bool get loaded => _loaded;

  /// Widget tests set this to false so they never touch the real profile.
  bool persist = true;

  String get configDir => _configDir();
  String get configPath => '${_configDir()}${Platform.pathSeparator}$_fileName';
  String get installMarkerPath =>
      '${_configDir()}${Platform.pathSeparator}$_installMarker';

  Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    if (Platform.isAndroid) {
      // Android keeps its first-run marker and shell choices in
      // SharedPreferences so a reset can wipe both cleanly.
      try {
        final theme = await PlatformIntegration.readPreference('theme');
        themeMode = switch (theme) {
          'light' => ThemeMode.light,
          'system' => ThemeMode.system,
          _ => ThemeMode.dark,
        };
        final code = await PlatformIntegration.readPreference('locale');
        if (code != null && (code == 'vi' || code == 'en')) {
          locale = Locale(code);
        }
        motion = _parseMotion(
          await PlatformIntegration.readPreference('motion'),
        );
        notifications = _parseBool(
          await PlatformIntegration.readPreference('notifications'),
          fallback: true,
        );
        notifyOffers = _parseBool(
          await PlatformIntegration.readPreference('notifyOffers'),
          fallback: true,
        );
        notifyStarted = _parseBool(
          await PlatformIntegration.readPreference('notifyStarted'),
          fallback: true,
        );
        notifyResults = _parseBool(
          await PlatformIntegration.readPreference('notifyResults'),
          fallback: true,
        );
        notifyPairing = _parseBool(
          await PlatformIntegration.readPreference('notifyPairing'),
          fallback: true,
        );
        notifyChat = _parseBool(
          await PlatformIntegration.readPreference('notifyChat'),
          fallback: true,
        );
        notifyOnlyBackground = _parseBool(
          await PlatformIntegration.readPreference('notifyOnlyBackground'),
          fallback: true,
        );
        // Ask the shell rather than reading the raw preference: it validates
        // that a chosen SAF tree still has a live write grant and drops a
        // stale selection (common after Android 7 restarts) so the label
        // always matches the folder publishReceived actually writes into.
        final folderName = await PlatformIntegration.receiveFolderName();
        receiveFolderLabel = folderName.isEmpty
            ? kAndroidReceiveFolderLabel
            : folderName;
      } catch (_) {}
      try {
        var state = await PlatformIntegration.onboardingState();
        if (state == 0) {
          final paths = await PlatformIntegration.paths();
          final hasIdentity =
              paths != null &&
              (await File(paths.identityPath).exists() ||
                  await File(paths.storePath).exists());
          state = hasIdentity ? 1 : -1;
          await PlatformIntegration.setOnboardingState(state);
        }
        onboarded = state == 1;
      } catch (_) {
        onboarded = true;
      }
      return;
    }
    if (Platform.isIOS) {
      onboarded = true;
      return;
    }
    final file = File(configPath);
    if (await file.exists()) {
      try {
        final decoded = jsonDecode(await file.readAsString());
        if (decoded is Map<String, dynamic>) _apply(decoded);
        return;
      } on FormatException {
        // A broken file should not lock the user out of the app.
      } on FileSystemException {
        // Fall through to the legacy/first-run detection below.
      }
    }

    // Existing beta installs already have an identity in APPDATA. Do not send
    // those users back through onboarding just because this file is new.
    final dir = Directory(configDir);
    onboarded =
        await File('${dir.path}/identity.bin').exists() ||
        await File('${dir.path}/sparkdrop.sqlite3').exists();
    if (!onboarded) {
      installDir = _suggestedInstallDir;
      await _write();
    }
  }

  Future<void> saveThemeMode(ThemeMode mode) async {
    themeMode = mode;
    await _write();
  }

  Future<void> saveReceiveFolderLabel(String value) async {
    receiveFolderLabel = value.trim().isEmpty
        ? kAndroidReceiveFolderLabel
        : value;
    if (Platform.isAndroid) {
      await PlatformIntegration.writePreference(
        'receive_folder_name',
        receiveFolderLabel,
      );
      return;
    }
    await _write();
  }

  Future<void> saveLocale(Locale value) async {
    locale = value;
    await _write();
  }

  Future<void> saveShortcut(bool value) async {
    createShortcut = value;
    await _write();
  }

  Future<void> saveMotion(MotionPreference value) async {
    motion = value;
    await _write();
  }

  Future<void> saveNotifications({
    bool? enabled,
    bool? offers,
    bool? started,
    bool? results,
    bool? pairing,
    bool? chat,
    bool? onlyBackground,
  }) async {
    notifications = enabled ?? notifications;
    notifyOffers = offers ?? notifyOffers;
    notifyStarted = started ?? notifyStarted;
    notifyResults = results ?? notifyResults;
    notifyPairing = pairing ?? notifyPairing;
    notifyChat = chat ?? notifyChat;
    notifyOnlyBackground = onlyBackground ?? notifyOnlyBackground;
    await _write();
  }

  Future<void> completeOnboarding({
    required String installDir,
    required bool createShortcut,
  }) async {
    onboarded = true;
    this.installDir = installDir;
    this.createShortcut = createShortcut;
    await _write();
    if (!persist) return;
    try {
      await File(installMarkerPath).writeAsString(installDir, flush: true);
    } on FileSystemException {
      // The shortcut still works; the marker is only a convenience.
    }
  }

  void _apply(Map<String, dynamic> data) {
    if (data['onboarded'] is bool) onboarded = data['onboarded'] as bool;
    if (data['theme'] is String) {
      themeMode = switch (data['theme']) {
        'light' => ThemeMode.light,
        'system' => ThemeMode.system,
        _ => ThemeMode.dark,
      };
    }
    if (data['locale'] is String) {
      final code = data['locale'] as String;
      if (code == 'vi' || code == 'en') locale = Locale(code);
    }
    if (data['motion'] is String) {
      motion = _parseMotion(data['motion']);
    } else if (data['reduceMotion'] == true) {
      // Migrate the pre-0.1.3 boolean, which only ever meant "short fades".
      motion = MotionPreference.reduced;
    }
    if (data['installDir'] is String) installDir = data['installDir'] as String;
    if (data['notifications'] is bool) {
      notifications = data['notifications'] as bool;
    }
    if (data['notifyOffers'] is bool) {
      notifyOffers = data['notifyOffers'] as bool;
    }
    if (data['notifyStarted'] is bool) {
      notifyStarted = data['notifyStarted'] as bool;
    }
    if (data['notifyResults'] is bool) {
      notifyResults = data['notifyResults'] as bool;
    }
    if (data['notifyPairing'] is bool) {
      notifyPairing = data['notifyPairing'] as bool;
    }
    if (data['notifyChat'] is bool) {
      notifyChat = data['notifyChat'] as bool;
    }
    if (data['notifyOnlyBackground'] is bool) {
      notifyOnlyBackground = data['notifyOnlyBackground'] as bool;
    }
    if (data['createShortcut'] is bool) {
      createShortcut = data['createShortcut'] as bool;
    }
    if (installDir.isEmpty) installDir = _suggestedInstallDir;
  }

  Future<void> _write() async {
    if (!persist) return;
    if (Platform.isAndroid) {
      await PlatformIntegration.writePreference('theme', switch (themeMode) {
        ThemeMode.light => 'light',
        ThemeMode.system => 'system',
        ThemeMode.dark => 'dark',
      });
      await PlatformIntegration.writePreference('locale', locale.languageCode);
      await PlatformIntegration.writePreference('motion', motion.name);
      await PlatformIntegration.writePreference(
        'notifications',
        '$notifications',
      );
      await PlatformIntegration.writePreference(
        'notifyOffers',
        '$notifyOffers',
      );
      await PlatformIntegration.writePreference(
        'notifyStarted',
        '$notifyStarted',
      );
      await PlatformIntegration.writePreference(
        'notifyResults',
        '$notifyResults',
      );
      await PlatformIntegration.writePreference(
        'notifyPairing',
        '$notifyPairing',
      );
      await PlatformIntegration.writePreference('notifyChat', '$notifyChat');
      await PlatformIntegration.writePreference(
        'notifyOnlyBackground',
        '$notifyOnlyBackground',
      );
      return;
    }
    if (Platform.isIOS) return;
    try {
      await Directory(configDir).create(recursive: true);
      final payload = const JsonEncoder.withIndent('  ').convert({
        'version': 1,
        'onboarded': onboarded,
        'theme': switch (themeMode) {
          ThemeMode.light => 'light',
          ThemeMode.system => 'system',
          ThemeMode.dark => 'dark',
        },
        'locale': locale.languageCode,
        'motion': motion.name,
        'notifications': notifications,
        'notifyOffers': notifyOffers,
        'notifyStarted': notifyStarted,
        'notifyResults': notifyResults,
        'notifyPairing': notifyPairing,
        'notifyChat': notifyChat,
        'notifyOnlyBackground': notifyOnlyBackground,
        'installDir': installDir,
        'createShortcut': createShortcut,
      });
      await File(configPath).writeAsString(payload, flush: true);
    } on FileSystemException {
      // Preferences are best-effort; a read-only profile must not crash the UI.
    }
  }

  static bool _parseBool(Object? raw, {required bool fallback}) {
    return switch (raw) {
      'true' => true,
      'false' => false,
      _ => fallback,
    };
  }

  static MotionPreference _parseMotion(Object? raw) {
    return switch (raw) {
      'reduced' => MotionPreference.reduced,
      'off' => MotionPreference.off,
      _ => MotionPreference.full,
    };
  }

  static String get _suggestedInstallDir {
    if (Platform.isWindows) {
      final executable = Platform.resolvedExecutable;
      if (executable.isNotEmpty) {
        final dir = File(executable).parent.path;
        if (dir.isNotEmpty) return dir;
      }
    }
    return defaultInstallDir;
  }

  static String get defaultInstallDir {
    if (Platform.isWindows) {
      final local = Platform.environment['LOCALAPPDATA'];
      if (local != null && local.isNotEmpty) {
        return '$local${Platform.pathSeparator}SparkDrop'
            '${Platform.pathSeparator}app';
      }
    }
    if (Platform.isMacOS) {
      final home = Platform.environment['HOME'];
      if (home != null && home.isNotEmpty) {
        return '$home/Applications/SparkDrop';
      }
    }
    final home = Platform.environment['HOME'];
    if (home != null && home.isNotEmpty) {
      return '$home/.local/share/SparkDrop/app';
    }
    return Directory.current.path;
  }

  static String _configDir() {
    if (Platform.isWindows) {
      final appData = Platform.environment['APPDATA'];
      if (appData != null && appData.isNotEmpty) {
        return '$appData${Platform.pathSeparator}SparkDrop';
      }
    }
    if (Platform.isMacOS) {
      final home = Platform.environment['HOME'];
      if (home != null && home.isNotEmpty) {
        return '$home/Library/Application Support/SparkDrop';
      }
    }
    final xdg = Platform.environment['XDG_CONFIG_HOME'];
    if (xdg != null && xdg.isNotEmpty) {
      return '$xdg/sparkdrop';
    }
    final home = Platform.environment['HOME'];
    if (home != null && home.isNotEmpty) {
      return '$home/.config/sparkdrop';
    }
    return Directory.current.path;
  }
}
