import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:meshgate/app.dart';
import 'package:meshgate/core/theme/tokens.dart';

void main() {
  testWidgets('shell renders the nearby screen', (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const ProviderScope(child: MeshgateApp()));
    await tester.pump();

    expect(find.text('Meshgate'), findsWidgets);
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

    await tester.pumpWidget(const ProviderScope(child: MeshgateApp()));
    await tester.pump();

    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.byType(NavigationDestination), findsNWidgets(5));

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });

  test('brand palette exposes the two anchor colours', () {
    expect(MeshColors.indigo700, const Color(0xFF2B2D6E));
    expect(MeshColors.teal400, const Color(0xFF35E0C5));
  });
}
