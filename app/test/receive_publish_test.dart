import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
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
}
