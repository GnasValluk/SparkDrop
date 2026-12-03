import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sparkdrop/app.dart';
import 'package:sparkdrop/core/theme/tokens.dart';

void main() {
  testWidgets('shell renders the nearby screen', (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const ProviderScope(child: SparkDropApp()));
    await tester.pump();

    expect(find.text('SparkDrop'), findsWidgets);
    expect(find.byType(NavigationBar), findsNothing);
    expect(find.byIcon(Icons.radar_rounded), findsWidgets);

    // Tear the tree down so repeating animations release their timers.
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('compact layout uses bottom navigation', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const ProviderScope(child: SparkDropApp()));
    await tester.pump();

    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.byType(NavigationDestination), findsNWidgets(5));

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

      await tester.pumpWidget(const ProviderScope(child: SparkDropApp()));
      await tester.pump();

      expect(
        tester.takeException(),
        isNull,
        reason: 'layout overflowed at ${size.width.toInt()} px',
      );
      expect(
        find.byType(NavigationBar),
        size.width < 940 ? findsOneWidget : findsNothing,
        reason: 'navigation mode is wrong at ${size.width.toInt()} px',
      );

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 1));
    }
  });

  testWidgets('every tab renders on a phone without overflowing', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const ProviderScope(child: SparkDropApp()));
    await tester.pump();

    const labels = ['Gần đây', 'Truyền', 'Lịch sử', 'Thiết bị', 'Cài đặt'];
    for (final index in [1, 2, 3, 4, 0]) {
      await tester.tap(find.text(labels[index]).last);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));

      expect(
        tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
        index,
        reason: '${labels[index]} did not become the active page',
      );
      expect(
        tester.takeException(),
        isNull,
        reason: 'layout overflowed on the ${labels[index]} tab',
      );
    }

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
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

double _contrast(Color foreground, Color background) {
  final a = foreground.computeLuminance();
  final b = background.computeLuminance();
  final lighter = a > b ? a : b;
  final darker = a > b ? b : a;
  return (lighter + 0.05) / (darker + 0.05);
}
