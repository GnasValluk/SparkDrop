import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sparkdrop/core/bridge/models.dart';
import 'package:sparkdrop/core/state/node_state.dart';
import 'package:sparkdrop/core/theme/app_theme.dart';
import 'package:sparkdrop/features/home/presentation/home_screen.dart';
import 'package:sparkdrop/l10n/generated/app_localizations.dart';

import 'support/node_fakes.dart';

Widget _wrap(
  FakeNodeController controller, {
  Locale locale = const Locale('vi'),
}) => ProviderScope(
  overrides: [nodeProvider.overrideWith(() => controller)],
  child: MaterialApp(
    locale: locale,
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    theme: SparkTheme.dark(),
    home: const Scaffold(body: HomeScreen()),
  ),
);

void main() {
  testWidgets('dashboard shows status, live offers and empty media', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final controller = FakeNodeController(snapshot: testSnapshot());
    await tester.pumpWidget(_wrap(controller));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    final hour = DateTime.now().hour;
    final greeting = hour < 11
        ? 'Chào buổi sáng'
        : hour < 14
        ? 'Chào buổi trưa'
        : hour < 18
        ? 'Chào buổi chiều'
        : 'Chào buổi tối';
    expect(find.text('$greeting, Laptop'), findsOneWidget);
    expect(find.text('Trang chủ'), findsNothing);
    expect(find.text('Laptop'), findsOneWidget);
    expect(find.text('photo.jpg'), findsOneWidget);
    expect(find.text('Nhận'), findsOneWidget);
    expect(find.text('Từ chối'), findsOneWidget);
    expect(find.text('Nhận gần đây'), findsOneWidget);

    await tester.tap(find.text('Nhận'));
    await tester.pump();
    expect(controller.acceptedOffers, ['session-offer']);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('dashboard lists recently received media with its status', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final controller = FakeNodeController(
      snapshot: testSnapshot(offers: const []),
      mediaEntries: [
        MediaEntry(
          sessionId: 'recv-1',
          peerId: 'peer-1',
          peerName: 'DESKTOP-7UN9CGG',
          startedAt: 1700000000,
          finishedAt: 1700000005,
          savePath: '/Users/me/Downloads/SparkDrop',
          bytes: 4096,
          fileCount: 1,
          items: const [
            MediaItem(
              name: 'clip.mp4',
              path: '/Users/me/Downloads/SparkDrop/clip.mp4',
              size: 4096,
              dir: false,
              status: 'ok',
            ),
          ],
          status: 'ok',
          missingCount: 0,
          changedCount: 0,
        ),
      ],
    );
    await tester.pumpWidget(_wrap(controller));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('clip.mp4'), findsOneWidget);
    expect(find.text('Còn nguyên'), findsOneWidget);
    expect(find.text('Nhận gần đây'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('pending publish failure is surfaced on the dashboard', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final controller = FakeNodeController(
      state: const NodeState(
        snapshot: NodeSnapshot(
          running: true,
          status: null,
          peers: [],
          transfers: [],
          offers: [],
          warnings: [],
        ),
        loading: false,
        pendingPublishCount: 1,
        publishError: 'permission_denied',
      ),
    );
    await tester.pumpWidget(_wrap(controller, locale: const Locale('en')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(
      find.text(
        'Storage access or a receive folder is needed to copy completed '
        'files out of app storage.',
      ),
      findsOneWidget,
    );
    expect(find.text('Choose folder'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('phone dashboard does not overflow', (tester) async {
    tester.view.physicalSize = const Size(360, 760);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final controller = FakeNodeController(snapshot: testSnapshot());
    await tester.pumpWidget(_wrap(controller));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(tester.takeException(), isNull);
    expect(find.text('photo.jpg'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
  });
}
