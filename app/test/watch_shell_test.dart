import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sparkdrop/app.dart';
import 'package:sparkdrop/core/bridge/models.dart';
import 'package:sparkdrop/core/layout/watch_layout.dart';
import 'package:sparkdrop/core/routing/app_router.dart';
import 'package:sparkdrop/core/state/node_state.dart';
import 'package:sparkdrop/core/theme/app_theme.dart';
import 'package:sparkdrop/features/devices/widgets/pair_dialog.dart';
import 'package:sparkdrop/features/home/presentation/home_screen.dart';
import 'package:sparkdrop/features/watch/presentation/watch_shell.dart';
import 'package:sparkdrop/features/watch/widgets/watch_pair_sheet.dart';
import 'package:sparkdrop/l10n/generated/app_localizations.dart';

import 'support/node_fakes.dart';

Widget _wrapWatch(FakeNodeController controller, {bool round = false}) {
  return ProviderScope(
    overrides: [nodeProvider.overrideWith(() => controller)],
    child: MaterialApp(
      locale: const Locale('vi'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      theme: SparkTheme.dark(),
      home: WatchShell(roundScreen: round),
    ),
  );
}

void main() {
  test('watch frame detection covers watches and special aspect ratios', () {
    expect(SparkViewport.isWatchFrame(const Size(200, 200)), isTrue);
    expect(SparkViewport.isWatchFrame(const Size(240, 240)), isTrue);
    expect(SparkViewport.isWatchFrame(const Size(300, 300)), isTrue);
    expect(SparkViewport.isWatchFrame(const Size(200, 400)), isTrue);
    expect(SparkViewport.isWatchFrame(const Size(400, 200)), isTrue);
    expect(SparkViewport.isWatchFrame(const Size(360, 760)), isFalse);
    expect(SparkViewport.isWatchFrame(const Size(412, 915)), isFalse);
    expect(SparkViewport.isWatchFrame(const Size(600, 800)), isFalse);
    expect(SparkViewport.isWatchFrame(const Size(1440, 900)), isFalse);
    expect(SparkViewport.isWideFrame(const Size(400, 200)), isTrue);
    expect(SparkViewport.isWideFrame(const Size(200, 400)), isFalse);
    expect(SparkViewport.isRoundDisplay(const Size(200, 200), true), isTrue);
    expect(SparkViewport.isRoundDisplay(const Size(200, 400), true), isFalse);
    expect(SparkViewport.roundInset(const Size(200, 200)), closeTo(29.2, 0.01));
  });

  testWidgets('round 200 px watch shows Now page and accepts an offer', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(200, 200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final controller = FakeNodeController(snapshot: testSnapshot());
    await tester.pumpWidget(_wrapWatch(controller, round: true));
    await tester.pump();

    expect(find.byType(WatchShell), findsOneWidget);
    expect(find.text('photo.jpg'), findsOneWidget);
    expect(tester.takeException(), isNull);

    final accept = find.text('Nhận');
    await tester.ensureVisible(accept);
    await tester.pump();
    await tester.tap(accept);
    await tester.pump();
    expect(controller.acceptedOffers, contains(testOffer.sessionId));
    expect(tester.takeException(), isNull);
  });

  testWidgets('watch pages switch on square, tall and wide special frames', (
    tester,
  ) async {
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final vi = lookupAppLocalizations(const Locale('vi'));

    for (final size in const [Size(200, 200), Size(200, 400), Size(400, 200)]) {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;

      final controller = FakeNodeController(
        snapshot: testSnapshot(
          offers: const [],
          peers: const [testPeer, testUntrustedPeer],
        ),
      );
      await tester.pumpWidget(_wrapWatch(controller));
      await tester.pump();
      expect(
        tester.takeException(),
        isNull,
        reason: 'Now page overflowed at ${size.width}x${size.height}',
      );

      await tester.tap(find.byKey(const ValueKey('watch-nav-1')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.text(testPeer.name), findsOneWidget);
      expect(
        tester.takeException(),
        isNull,
        reason: 'Devices page overflowed at ${size.width}x${size.height}',
      );

      await tester.tap(find.byKey(const ValueKey('watch-nav-2')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.text(vi.appearance), findsOneWidget);
      expect(
        tester.takeException(),
        isNull,
        reason: 'Settings page overflowed at ${size.width}x${size.height}',
      );

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    }
  });

  testWidgets('router selects the watch shell on a tiny frame only', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    tester.view.physicalSize = const Size(200, 200);
    appRouter.go('/');
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          nodeProvider.overrideWith(
            () => FakeNodeController(snapshot: testSnapshot()),
          ),
        ],
        child: const SparkDropApp(),
      ),
    );
    await tester.pump();
    expect(find.byType(WatchShell), findsOneWidget);
    expect(find.byType(HomeScreen), findsNothing);
    expect(tester.takeException(), isNull);

    final vi = lookupAppLocalizations(const Locale('vi'));
    appRouter.go('/settings');
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text(vi.appearance), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));

    tester.view.physicalSize = const Size(360, 760);
    appRouter.go('/');
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          nodeProvider.overrideWith(
            () => FakeNodeController(snapshot: testSnapshot()),
          ),
        ],
        child: const SparkDropApp(),
      ),
    );
    await tester.pump();
    expect(find.byType(WatchShell), findsNothing);
    expect(find.byType(HomeScreen), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('watch pairing keypad sends a nearby device PIN', (tester) async {
    tester.view.physicalSize = const Size(200, 200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final controller = FakeNodeController(
      snapshot: testSnapshot(offers: const []),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [nodeProvider.overrideWith(() => controller)],
        child: MaterialApp(
          locale: const Locale('vi'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: SparkTheme.dark(),
          home: const Scaffold(
            body: WatchPairSheet(
              initialMode: PairMode.send,
              initialAddress: '192.168.2.186:47200',
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(tester.takeException(), isNull);

    for (final digit in ['1', '2', '3', '4', '5', '6']) {
      final key = find.byKey(ValueKey('watch-pin-$digit'));
      await tester.ensureVisible(key);
      await tester.tap(key);
      await tester.pump();
    }
    final vi = lookupAppLocalizations(const Locale('vi'));
    final pair = find.text(vi.pairAction);
    await tester.ensureVisible(pair);
    await tester.tap(pair);
    await tester.pump();

    expect(controller.pairSends, hasLength(1));
    expect(controller.pairSends.single.address, '192.168.2.186:47200');
    expect(controller.pairSends.single.pin, '123456');
    expect(tester.takeException(), isNull);
  });

  test('test snapshot still carries a peer', () {
    const List<PeerDevice> peers = [testPeer];
    expect(peers.single.online, isTrue);
  });
}
