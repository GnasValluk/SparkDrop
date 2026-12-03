import 'dart:io';

import 'package:sparkdrop/core/desktop/desktop_integration.dart';
import 'package:sparkdrop/core/state/app_preferences.dart';

/// Copies the running bundle to a user-chosen folder and creates a shortcut.
///
/// The single-file Windows launcher extracts the bundle to
/// `%LOCALAPPDATA%\SparkDrop\app` and starts it. During first-run onboarding the
/// user may pick a different install folder; this helper duplicates the bundle
/// there while the current process keeps running, then writes the shortcut.
class AppInstaller {
  AppInstaller._();

  static String get currentDir => File(Platform.resolvedExecutable).parent.path;

  static String get executableName =>
      Platform.resolvedExecutable.split(Platform.pathSeparator).last;

  static String get installedExecutable =>
      '$currentDir${Platform.pathSeparator}$executableName';

  /// True when [destination] is already the folder the app runs from.
  static bool isCurrentDirectory(String destination) =>
      _normalize(destination) == _normalize(currentDir);

  static Future<void> install({
    required String destination,
    void Function(int copied, int total)? onProgress,
  }) async {
    final target = destination.trim();
    if (target.isEmpty) {
      throw const FileSystemException('Chưa chọn thư mục cài đặt.');
    }
    if (isCurrentDirectory(target)) {
      onProgress?.call(1, 1);
      return;
    }
    final source = Directory(currentDir);
    final destinationDir = Directory(target);
    if (_isInside(destinationDir.path, source.path)) {
      throw FileSystemException(
        'Không thể cài vào thư mục con của ứng dụng đang chạy.',
      );
    }
    if (_isInside(source.path, destinationDir.path)) {
      throw FileSystemException(
        'Thư mục cài đặt không được chứa ứng dụng đang chạy.',
      );
    }

    final entities = <FileSystemEntity>[];
    await for (final entity in source.list(
      recursive: true,
      followLinks: false,
    )) {
      entities.add(entity);
    }
    final total = entities.length;
    if (total == 0) {
      throw const FileSystemException(
        'Không tìm thấy tệp ứng dụng để sao chép.',
      );
    }

    await destinationDir.create(recursive: true);
    var copied = 0;
    for (final entity in entities) {
      final relative = entity.path.substring(source.path.length + 1);
      final targetPath =
          '${destinationDir.path}${Platform.pathSeparator}$relative';
      if (entity is Directory) {
        await Directory(targetPath).create(recursive: true);
      } else if (entity is File) {
        await File(targetPath).parent.create(recursive: true);
        await entity.copy(targetPath);
      } else if (entity is Link) {
        // The release bundle has no symlinks; skip odd cases rather than
        // copying a target outside the app folder.
      }
      copied += 1;
      onProgress?.call(copied, total);
    }
  }

  /// Creates a Desktop shortcut for [destination], or for the recorded install
  /// folder when that copy still exists, falling back to the running bundle.
  static Future<bool> createShortcut({String? destination}) async {
    if (!Platform.isWindows) return false;
    var dir = destination?.trim() ?? '';
    if (dir.isEmpty) {
      final recorded = AppPreferences.instance.installDir.trim();
      if (recorded.isNotEmpty &&
          File(
            '${_clean(recorded)}${Platform.pathSeparator}$executableName',
          ).existsSync()) {
        dir = recorded;
      }
    }
    if (dir.isEmpty) dir = currentDir;
    final target = '${_clean(dir)}${Platform.pathSeparator}$executableName';
    return DesktopIntegration.createDesktopShortcut(targetPath: target);
  }

  static String _clean(String path) {
    var value = path.replaceAll('/', Platform.pathSeparator);
    while (value.length > 1 && value.endsWith(Platform.pathSeparator)) {
      value = value.substring(0, value.length - 1);
    }
    return value;
  }

  static String _normalize(String path) {
    final value = _clean(path);
    return Platform.isWindows ? value.toLowerCase() : value;
  }

  static bool _isInside(String child, String parent) {
    final c = _normalize(child);
    final p = _normalize(parent);
    if (c == p) return false;
    return c.startsWith('$p${Platform.pathSeparator}');
  }
}
