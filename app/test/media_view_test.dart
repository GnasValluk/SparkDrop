import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sparkdrop/core/bridge/models.dart';
import 'package:sparkdrop/core/state/node_state.dart';
import 'package:sparkdrop/core/theme/app_theme.dart';
import 'package:sparkdrop/features/media/presentation/media_view.dart';
import 'package:sparkdrop/l10n/generated/app_localizations.dart';

import 'support/node_fakes.dart';

Widget _wrap(FakeNodeController controller) => ProviderScope(
  overrides: [nodeProvider.overrideWith(() => controller)],
  child: MaterialApp(
    locale: const Locale('vi'),
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    theme: SparkTheme.dark(),
    home: const Scaffold(body: MediaView()),
  ),
);

const _intact = MediaEntry(
  sessionId: 'recv-1',
  peerId: 'peer-1',
  peerName: 'DESKTOP-7UN9CGG',
  startedAt: 1700000000,
  finishedAt: 1700000005,
  savePath: '/Users/me/Downloads/SparkDrop',
  bytes: 2048,
  fileCount: 1,
  items: [
    MediaItem(
      name: 'report.pdf',
      path: '/Users/me/Downloads/SparkDrop/report.pdf',
      size: 2048,
      dir: false,
      status: 'ok',
    ),
  ],
  status: 'ok',
  missingCount: 0,
  changedCount: 0,
);

const _damaged = MediaEntry(
  sessionId: 'recv-2',
  peerId: 'peer-1',
  peerName: 'DESKTOP-7UN9CGG',
  startedAt: 1700000100,
  finishedAt: 1700000105,
  savePath: '/Users/me/Downloads/SparkDrop',
  bytes: 9000,
  fileCount: 2,
  items: [
    MediaItem(
      name: 'gone.jpg',
      path: '/Users/me/Downloads/SparkDrop/gone.jpg',
      size: 4000,
      dir: false,
      status: 'missing',
    ),
    MediaItem(
      name: 'edited.mp4',
      path: '/Users/me/Downloads/SparkDrop/edited.mp4',
      size: 5000,
      dir: false,
      status: 'modified',
    ),
  ],
  status: 'missing',
  missingCount: 1,
  changedCount: 1,
);

void main() {
  testWidgets('media view lists saved files and disables unavailable entries', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final controller = FakeNodeController(
      mediaEntries: const [_intact, _damaged],
    );
    await tester.pumpWidget(_wrap(controller));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('report.pdf'), findsOneWidget);
    expect(find.text('Tệp đã nhận'), findsOneWidget);
    expect(find.text('/Users/me/Downloads/SparkDrop'), findsNWidgets(2));
    expect(find.text('Còn trên máy'), findsNothing);
    expect(find.text('Một số tệp không còn khả dụng'), findsNothing);
    expect(find.textContaining('Đã xoá'), findsNothing);

    final gone = tester.widget<Text>(find.text('gone.jpg'));
    expect(gone.style?.decoration, TextDecoration.lineThrough);
    final openButtons = tester
        .widgetList<TextButton>(find.widgetWithText(TextButton, 'Mở'))
        .toList();
    expect(openButtons, hasLength(2));
    expect(openButtons[0].onPressed, isNotNull);
    expect(openButtons[1].onPressed, isNull);
    final revealButtons = tester
        .widgetList<TextButton>(find.widgetWithText(TextButton, 'Mở thư mục'))
        .toList();
    expect(revealButtons, hasLength(2));
    expect(revealButtons[0].onPressed, isNotNull);
    expect(revealButtons[1].onPressed, isNull);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('empty media view explains where receives land', (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final controller = FakeNodeController();
    await tester.pumpWidget(_wrap(controller));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('Chưa nhận được gì'), findsOneWidget);
    expect(find.text('Mở thư mục'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('removing an entry asks first and never deletes the file', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final controller = FakeNodeController(mediaEntries: const [_damaged]);
    await tester.pumpWidget(_wrap(controller));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    await tester.tap(find.widgetWithText(TextButton, 'Xoá'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.text('Xoá mục này?'), findsOneWidget);
    expect(
      find.text('Chỉ xoá bản ghi lịch sử. Tệp vẫn còn trên máy.'),
      findsOneWidget,
    );

    await tester.tap(find.widgetWithText(FilledButton, 'Xoá'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    expect(controller.removedMedia, ['recv-2']);
    expect(find.text('Đã xoá khỏi danh sách'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
  });
}
