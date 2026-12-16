import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sparkdrop/app.dart';
import 'package:sparkdrop/core/routing/app_router.dart';
import 'package:sparkdrop/core/state/node_state.dart';
import 'package:sparkdrop/core/state/ui_state.dart';
import 'package:sparkdrop/core/theme/tokens.dart';
import 'package:sparkdrop/features/devices/presentation/conversations_view.dart';
import 'package:sparkdrop/features/devices/presentation/devices_media_screen.dart';
import 'package:sparkdrop/features/home/presentation/home_screen.dart';
import 'package:sparkdrop/features/media/presentation/media_view.dart';
import 'package:sparkdrop/features/settings/presentation/settings_screen.dart';

import 'support/node_fakes.dart';

void main() {
  testWidgets('wide shell uses a rail with the three tabs', (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    appRouter.go('/');
    await tester.pumpWidget(const ProviderScope(child: SparkDropApp()));
    await tester.pump();

    expect(find.text('SparkDrop'), findsWidgets);
    expect(find.byType(HomeScreen), findsOneWidget);
    expect(find.byType(NavigationRail), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);

    // Tear the tree down so repeating animations release their timers.
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('compact shell uses a bottom bar with the three tabs', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 760);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    appRouter.go('/');
    await tester.pumpWidget(const ProviderScope(child: SparkDropApp()));
    await tester.pump();

    expect(find.byType(HomeScreen), findsOneWidget);
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.byType(NavigationRail), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('rail switches between home, devices/media and settings', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    appRouter.go('/');
    await tester.pumpWidget(const ProviderScope(child: SparkDropApp()));
    await tester.pump();

    await tester.tap(
      find.descendant(
        of: find.byType(NavigationRail),
        matching: find.byIcon(Icons.devices_outlined),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.byType(DevicesMediaScreen), findsOneWidget);
    expect(find.byType(ConversationsView), findsOneWidget);
    expect(_segmentIndex(tester), DevicesView.devices.index);
    // The tab is a kept-alive branch: it stays mounted (offstage) instead of
    // being rebuilt every time the user comes back to it.
    expect(find.byType(HomeScreen, skipOffstage: false), findsOneWidget);

    await tester.tap(find.byIcon(Icons.perm_media_outlined));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(_segmentIndex(tester), DevicesView.media.index);
    expect(find.byType(MediaView), findsOneWidget);

    await tester.tap(
      find.descendant(
        of: find.byType(NavigationRail),
        matching: find.byIcon(Icons.settings_outlined),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.byType(SettingsScreen), findsOneWidget);

    // Coming back keeps the segment the user had selected: no remount, no
    // replayed entrance animation.
    await tester.tap(
      find.descendant(
        of: find.byType(NavigationRail),
        matching: find.byIcon(Icons.devices_outlined),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(_segmentIndex(tester), DevicesView.media.index);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('shell adapts across breakpoints without overflowing', (
    tester,
  ) async {
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    for (final size in const [
      Size(320, 720),
      Size(600, 800),
      Size(940, 900),
      Size(1024, 576),
      Size(1180, 900),
      Size(1280, 720),
    ]) {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;

      appRouter.go('/');
      await tester.pumpWidget(const ProviderScope(child: SparkDropApp()));
      await tester.pump();

      expect(
        tester.takeException(),
        isNull,
        reason: 'layout overflowed at ${size.width.toInt()} px',
      );
      expect(find.byType(HomeScreen), findsOneWidget);
      if (size.width < SparkBreakpoints.rail) {
        expect(find.byType(NavigationBar), findsOneWidget);
        expect(find.byType(NavigationRail), findsNothing);
      } else {
        expect(find.byType(NavigationRail), findsOneWidget);
        expect(find.byType(NavigationBar), findsNothing);
      }

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 1));
    }
  });

  testWidgets('devices tab keeps its segments inside a phone width', (
    tester,
  ) async {
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    for (final size in const [Size(320, 720), Size(390, 844)]) {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;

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

      // Live peers and an offer widen the segment labels; the bar must still
      // fit instead of overflowing on a small phone.
      appRouter.go('/devices');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(
        tester.takeException(),
        isNull,
        reason: 'devices tab overflowed at ${size.width.toInt()} px',
      );

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 1));
    }
  });

  test('brand palette exposes the two anchor colours', () {
    expect(SparkColors.orange500, const Color(0xFFFF6A1A));
    expect(SparkColors.orange700, const Color(0xFFD64000));
  });

  test('dark theme uses white for primary actions and the mark', () {
    expect(SparkPalette.dark.primary, SparkColors.inkDark);
    expect(SparkPalette.dark.onPrimary, SparkColors.canvasDark);
    expect(SparkPalette.dark.brand, SparkColors.inkDark);
  });

  test('light primary action keeps AA contrast with its label', () {
    const light = SparkPalette.light;
    expect(light.primary, SparkColors.orange500);
    expect(light.brand, SparkColors.orange500);
    expect(light.onPrimary, const Color(0xFF241200));
    expect(
      _contrast(light.onPrimary, light.primary),
      greaterThanOrEqualTo(4.5),
    );
    expect(
      _contrast(light.accentText, light.surface),
      greaterThanOrEqualTo(4.5),
    );
  });
}

int _segmentIndex(WidgetTester tester) {
  final stack = find.descendant(
    of: find.byType(DevicesMediaScreen),
    matching: find.byType(IndexedStack),
  );
  return tester.widget<IndexedStack>(stack).index ?? 0;
}

double _contrast(Color foreground, Color background) {
  final a = foreground.computeLuminance();
  final b = background.computeLuminance();
  final lighter = a > b ? a : b;
  final darker = a > b ? b : a;
  return (lighter + 0.05) / (darker + 0.05);
}
