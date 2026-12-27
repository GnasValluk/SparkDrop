import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sparkdrop/core/app_info.dart';
import 'package:sparkdrop/core/bridge/models.dart';
import 'package:sparkdrop/core/platform/platform_integration.dart';
import 'package:sparkdrop/core/state/node_state.dart';

ActiveTransfer _receive({
  required String? savePath,
  List<String> roots = const [],
}) {
  return ActiveTransfer(
    sessionId: 'session-1',
    direction: 'receive',
    peerId: 'peer-1',
    peerName: 'Laptop',
    state: 'completed',
    bytesDone: 10,
    bytesTotal: 10,
    filesDone: 1,
    filesTotal: 1,
    speedBps: 0,
    savePath: savePath,
    roots: roots,
  );
}

void main() {
  final separator = Platform.pathSeparator;

  test('single-root receive uses the joined savePath without doubling', () {
    final transfer = _receive(
      savePath: ['stage', 'SparkDrop', 'photo.jpg'].join(separator),
      roots: const ['photo.jpg'],
    );
    expect(publishSourcesFor(transfer), [
      ['stage', 'SparkDrop', 'photo.jpg'].join(separator),
    ]);
  });

  test('single-root receive joined to a base directory resolves the root', () {
    final base = ['stage', 'SparkDrop'].join(separator);
    final transfer = _receive(savePath: base, roots: const ['photos']);
    expect(publishSourcesFor(transfer), ['$base${separator}photos']);
  });

  test('multi-root receive joins each root under the shared receive root', () {
    final base = ['stage', 'SparkDrop'].join(separator);
    final transfer = _receive(savePath: base, roots: const ['a.txt', 'b.txt']);
    expect(publishSourcesFor(transfer), [
      '$base${separator}a.txt',
      '$base${separator}b.txt',
    ]);
  });

  test('receive without root metadata publishes its saved path', () {
    final path = ['stage', 'SparkDrop', 'file.bin'].join(separator);
    expect(publishSourcesFor(_receive(savePath: path)), [path]);
    expect(publishSourcesFor(_receive(savePath: null)), isEmpty);
  });

  test(
    'structured publish result distinguishes success and partial failure',
    () {
      const empty = ReceivePublishResult();
      expect(empty.complete, isTrue);
      expect(empty.ok, isFalse);

      const success = ReceivePublishResult(saved: ['Download/SparkDrop/a.txt']);
      expect(success.complete, isTrue);
      expect(success.ok, isTrue);

      const denied = ReceivePublishResult(
        failed: ['/stage/a.txt'],
        error: 'permission_denied',
        permissionDenied: true,
        warning: 'folder_permission_lost',
      );
      expect(denied.complete, isFalse);
      expect(denied.ok, isFalse);
      expect(denied.permissionDenied, isTrue);
      expect(denied.warning, 'folder_permission_lost');
    },
  );

  test('published location never returns the app-private source path', () {
    expect(
      resolvePublishedLocation(
        saved: const ['sparkdrop-diagnostics-1.json'],
        folderLabel: 'MyFolder',
      ),
      'MyFolder/sparkdrop-diagnostics-1.json',
    );
    expect(
      resolvePublishedLocation(
        saved: const ['sparkdrop-diagnostics-1.json'],
        folderLabel: '',
      ),
      'Download/SparkDrop/sparkdrop-diagnostics-1.json',
    );
    expect(
      resolvePublishedLocation(
        saved: const ['Download/SparkDrop/sparkdrop-diagnostics-1.json'],
        folderLabel: 'Ignored',
      ),
      'Download/SparkDrop/sparkdrop-diagnostics-1.json',
    );
    expect(
      resolvePublishedLocation(
        saved: const ['/storage/emulated/0/Download/SparkDrop/log.json'],
        folderLabel: 'Ignored',
      ),
      '/storage/emulated/0/Download/SparkDrop/log.json',
    );
    expect(
      resolvePublishedLocation(saved: const [], folderLabel: 'Ignored'),
      isEmpty,
    );
  });

  test('publish exception exposes the shell error code', () {
    const error = PublishException('permission_denied');
    expect(error.toString(), 'permission_denied');
  });

  test('structured publish carries per-source mappings and target', () {
    const result = ReceivePublishResult(
      saved: ['photo.jpg'],
      published: [
        PublishedSource(
          source: '/stage/photo.jpg',
          path: 'content://doc/photo.jpg',
          name: 'photo.jpg',
          size: 42,
          external: true,
        ),
      ],
      target: 'content://tree/root',
    );
    expect(result.complete, isTrue);
    expect(result.ok, isTrue);
    expect(result.target, 'content://tree/root');
    expect(result.published, hasLength(1));
    expect(result.published.single.source, '/stage/photo.jpg');
    expect(result.published.single.external, isTrue);
  });

  test('published source round-trips through its map form', () {
    final source = PublishedSource.fromMap({
      'source': '/stage/dir',
      'path': 'Download/SparkDrop/dir',
      'name': 'dir',
      'size': 0,
      'modified_at': 1234,
      'dir': true,
      'external': true,
    });
    expect(source.source, '/stage/dir');
    expect(source.path, 'Download/SparkDrop/dir');
    expect(source.dir, isTrue);
    expect(source.external, isTrue);
    expect(source.toJson()['modified_at'], 1234);
  });

  test('history entries carry items so save copies session roots only', () {
    final entry = HistoryEntry.fromJson({
      'session_id': 's-1',
      'peer_id': 'p-1',
      'peer_name': 'Laptop',
      'direction': 'receive',
      'state': 'completed',
      'total_bytes': 10,
      'bytes_done': 10,
      'file_count': 2,
      'files_done': 2,
      'save_path': '/storage/emulated/0/Download/SparkDrop',
      'started_at': 10,
      'items': [
        {
          'name': 'a.txt',
          'path': '/storage/emulated/0/Download/SparkDrop/a.txt',
          'size': 4,
          'dir': false,
        },
        {
          'name': 'b.txt',
          'path': 'content://doc/b.txt',
          'size': 6,
          'dir': false,
          'external': true,
        },
      ],
    });
    expect(entry.items, hasLength(2));
    expect(entry.items.first.path, endsWith('a.txt'));
    expect(entry.items.first.external, isFalse);
    expect(entry.items.last.external, isTrue);
  });

  test('recovery finds completed receives still in Android staging only', () {
    final root = [
      '/storage',
      'emulated',
      '0',
      'Android',
      'data',
      'app',
    ].join(separator);
    final staging = '$root${separator}Download${separator}SparkDrop';
    final staged = MediaItem(
      name: 'photo.jpg',
      path: '$staging${separator}photo.jpg',
      size: 10,
      dir: false,
      status: 'ok',
    );
    final moved = MediaItem(
      name: 'note.txt',
      path: 'content://doc/note.txt',
      size: 5,
      dir: false,
      status: 'ok',
      external: true,
    );
    HistoryEntry entry({
      String state = 'completed',
      String direction = 'receive',
      bool active = false,
      List<MediaItem> items = const [],
    }) {
      return HistoryEntry(
        sessionId: 's-1',
        peerId: 'p-1',
        peerName: 'Laptop',
        direction: direction,
        state: state,
        totalBytes: 10,
        bytesDone: 10,
        fileCount: items.length,
        filesDone: items.length,
        startedAt: 1,
        items: items,
        active: active,
      );
    }

    expect(recoverablePublishSources(entry(items: [staged, moved]), staging), [
      staged.path,
    ]);
    expect(
      recoverablePublishSources(entry(items: [staged]), '$staging$separator'),
      [staged.path],
    );
    expect(recoverablePublishSources(entry(items: [moved]), staging), isEmpty);
    expect(recoverablePublishSources(entry(), staging), isEmpty);
    expect(
      recoverablePublishSources(
        entry(state: 'failed', items: [staged]),
        staging,
      ),
      isEmpty,
    );
    expect(
      recoverablePublishSources(
        entry(direction: 'send', items: [staged]),
        staging,
      ),
      isEmpty,
    );
    expect(
      recoverablePublishSources(entry(active: true, items: [staged]), staging),
      isEmpty,
    );
    expect(recoverablePublishSources(entry(items: [staged]), ''), isEmpty);
  });

  test('direct receives outside staging are not published a second time', () {
    final staging = ['stage', 'SparkDrop'].join(separator);
    final staged = ['stage', 'SparkDrop', 'photo.jpg'].join(separator);
    final direct = [
      'storage',
      'emulated',
      '0',
      'Download',
      'SparkDrop',
      'photo.jpg',
    ].join(separator);
    expect(stagedPublishSources([staged, direct], staging), [staged]);
    expect(stagedPublishSources([direct], staging), isEmpty);
    expect(stagedPublishSources([direct], '$staging$separator'), isEmpty);
    expect(stagedPublishSources([staged], ''), isEmpty);
  });

  test('unknown legacy media is not treated as deleted', () {
    const item = MediaItem(
      name: 'legacy.bin',
      path: '/old/legacy.bin',
      size: 1,
      dir: false,
      status: 'unknown',
    );
    const entry = MediaEntry(
      sessionId: 's-legacy',
      peerId: 'p',
      peerName: 'Laptop',
      startedAt: 1,
      bytes: 1,
      fileCount: 1,
      items: [item],
      status: 'unknown',
      missingCount: 0,
      changedCount: 0,
    );
    expect(item.unavailable, isFalse);
    expect(entry.hasIssues, isFalse);
  });

  test('repository link and URL scheme are validated', () async {
    expect(githubRepoUrl, 'https://github.com/GnasValluk/SparkDrop');
    expect(await PlatformIntegration.openUrl('file:///etc/passwd'), isFalse);
    expect(await PlatformIntegration.openUrl('javascript:alert(1)'), isFalse);
  });
}
