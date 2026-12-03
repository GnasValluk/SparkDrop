import 'dart:io';

import 'package:sparkdrop/core/bridge/node_service.dart';
import 'package:sparkdrop/core/platform/platform_integration.dart';
import 'package:sparkdrop/core/state/app_preferences.dart';

/// Destructive maintenance actions exposed from Settings.
///
/// Windows cannot delete a running executable or an open SQLite database, so
/// reset/uninstall hand the work to a PowerShell helper that waits for this
/// process to exit. Android delegates to the native shell, which clears
/// app-private storage and restarts the activity.
class AppMaintenance {
  AppMaintenance._();

  static bool get supported => Platform.isWindows || Platform.isAndroid;

  /// Deletes app identity, history, trusted devices and shell settings, then
  /// reopens the first-run welcome.
  static Future<void> resetApp() async {
    if (Platform.isAndroid) {
      await _stopNode();
      await PlatformIntegration.stopForeground();
      await PlatformIntegration.resetApp();
      return;
    }
    if (Platform.isWindows) {
      await _stopNode();
      await _runWindowsHelper(
        removePaths: <String>{AppPreferences.instance.configDir},
        restart: true,
      );
      exit(0);
    }
    throw UnsupportedError('Reset is not available on this platform.');
  }

  /// Removes the installed copy and its shortcuts. Downloaded installers and
  /// files the user saved to Downloads are left alone.
  static Future<void> uninstallApp() async {
    if (Platform.isAndroid) {
      await PlatformIntegration.uninstallApp();
      return;
    }
    if (Platform.isWindows) {
      await _stopNode();
      await _runWindowsHelper(
        removePaths: _windowsInstallPaths(),
        restart: false,
        removeShortcut: true,
      );
      exit(0);
    }
    throw UnsupportedError('Uninstall is not available on this platform.');
  }

  static Future<void> _stopNode() async {
    try {
      await NodeService.instance.stop();
    } catch (_) {
      // The node may not have reached the running state yet.
    }
  }

  static Set<String> _windowsInstallPaths() {
    final paths = <String>{AppPreferences.instance.configDir};
    final executableDir = File(Platform.resolvedExecutable).parent.path;
    final defaultRoot = Directory(AppPreferences.defaultInstallDir).parent.path;

    // The launcher always owns %LOCALAPPDATA%\SparkDrop, even when the user
    // later installed a copy somewhere else.
    if (Directory(defaultRoot).existsSync()) paths.add(defaultRoot);

    void addAppDir(String value) {
      final dir = _clean(value);
      if (dir.isEmpty) return;
      if (!Directory(dir).existsSync()) return;
      if (_isInside(dir, defaultRoot) ||
          _normalize(dir) == _normalize(defaultRoot)) {
        paths.add(defaultRoot);
        return;
      }
      if (_isSafeAppDir(dir)) {
        paths.add(dir);
      }
      // A shared folder (Desktop, Documents, a drive root) may contain user
      // files. Leave its contents in place rather than guessing which entries
      // belong to SparkDrop.
    }

    addAppDir(executableDir);
    addAppDir(AppPreferences.instance.installDir);
    return paths;
  }

  /// Top-level entries a dedicated SparkDrop install folder may contain.
  static const _bundleEntries = <String>{
    'data',
    'flutter_windows.dll',
    'native_assets.json',
    'sparkdrop.exe',
    'sparkdrop_bridge.dll',
    'version.txt',
  };

  /// True when [dir] is a dedicated SparkDrop folder that can be removed whole.
  static bool _isSafeAppDir(String dir) {
    final path = _normalize(dir);
    if (path.isEmpty) return false;
    if (path.length <= 3 && path.endsWith(Platform.pathSeparator)) return false;

    final protected = <String>{
      Platform.environment['USERPROFILE'] ?? '',
      Platform.environment['APPDATA'] ?? '',
      Platform.environment['LOCALAPPDATA'] ?? '',
      Platform.environment['ProgramFiles'] ?? '',
      Platform.environment['ProgramFiles(x86)'] ?? '',
      Platform.environment['ProgramData'] ?? '',
      Platform.environment['SystemRoot'] ?? '',
      Platform.environment['TEMP'] ?? '',
    };
    for (final root in protected) {
      final normalized = _normalize(root);
      if (normalized.isNotEmpty &&
          (path == normalized ||
              path == '$normalized${Platform.pathSeparator}desktop' ||
              path == '$normalized${Platform.pathSeparator}documents' ||
              path == '$normalized${Platform.pathSeparator}downloads')) {
        return false;
      }
    }

    final segments = dir
        .split(Platform.pathSeparator)
        .where((segment) => segment.isNotEmpty)
        .length;
    if (segments < 2) return false;

    final List<FileSystemEntity> entries;
    try {
      entries = Directory(dir).listSync(followLinks: false);
    } on FileSystemException {
      return false;
    }
    if (entries.isEmpty) return false;
    var hasExecutable = false;
    for (final entity in entries) {
      final name = entity.path.split(Platform.pathSeparator).last.toLowerCase();
      if (name == 'sparkdrop.exe') hasExecutable = true;
      if (!_bundleEntries.contains(name)) return false;
    }
    return hasExecutable;
  }

  static Future<void> _runWindowsHelper({
    required Set<String> removePaths,
    required bool restart,
    bool removeShortcut = false,
  }) async {
    final executable = Platform.resolvedExecutable;
    final executableDir = File(executable).parent.path;
    final appPid = pid;
    final script = StringBuffer()
      ..writeln(r"$ErrorActionPreference = 'SilentlyContinue'")
      ..writeln(r'function Remove-AppPath($target) {')
      ..writeln(r'  for ($i = 0; $i -lt 24; $i++) {')
      ..writeln(
        r'    Remove-Item -LiteralPath $target -Recurse -Force '
        r'-ErrorAction SilentlyContinue',
      )
      ..writeln(r'    if (-not (Test-Path -LiteralPath $target)) { return }')
      ..writeln(r'    Start-Sleep -Milliseconds 250')
      ..writeln(r'  }')
      ..writeln(r'}')
      ..writeln('try { Wait-Process -Id $appPid -Timeout 20 } catch {}')
      ..writeln('Start-Sleep -Milliseconds 400');

    for (final path in removePaths) {
      if (path.trim().isEmpty) continue;
      script.writeln('Remove-AppPath ${_powerShellString(path)}');
    }
    if (removeShortcut) {
      script.writeln(
        r"Remove-Item -LiteralPath (Join-Path "
        r"([Environment]::GetFolderPath('Desktop')) 'SparkDrop.lnk') "
        r'-Force',
      );
    }
    if (restart) {
      script.writeln(
        'Start-Process -FilePath ${_powerShellString(executable)} '
        '-WorkingDirectory ${_powerShellString(executableDir)}',
      );
    }
    script.writeln(
      r'Remove-Item -LiteralPath (Split-Path $PSCommandPath) -Recurse '
      r'-Force',
    );

    final dir = await Directory.systemTemp.createTemp('sparkdrop-maintenance');
    final file = File('${dir.path}${Platform.pathSeparator}maintenance.ps1');
    await file.writeAsString(script.toString(), flush: true);
    // Detached children do not start reliably here: the parent exits right
    // after spawning and the helper never runs. A normal child is reparented
    // when this process exits, so it keeps going without blocking us.
    await Process.start('powershell.exe', <String>[
      '-NoProfile',
      '-NonInteractive',
      '-WindowStyle',
      'Hidden',
      '-ExecutionPolicy',
      'Bypass',
      '-File',
      file.path,
    ], mode: ProcessStartMode.normal);
  }

  static String _powerShellString(String value) =>
      "'${value.replaceAll("'", "''")}'";

  static String _clean(String value) {
    var path = value.replaceAll('/', Platform.pathSeparator);
    while (path.length > 1 && path.endsWith(Platform.pathSeparator)) {
      path = path.substring(0, path.length - 1);
    }
    return path;
  }

  static bool _isInside(String child, String parent) {
    final c = _normalize(child);
    final p = _normalize(parent);
    return c != p && c.startsWith('$p${Platform.pathSeparator}');
  }

  static String _normalize(String value) {
    final path = _clean(value);
    return Platform.isWindows ? path.toLowerCase() : path;
  }
}
