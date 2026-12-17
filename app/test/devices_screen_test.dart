import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sparkdrop/core/state/node_state.dart';
import 'package:sparkdrop/core/theme/app_theme.dart';
import 'package:sparkdrop/features/devices/presentation/devices_screen.dart';
import 'package:sparkdrop/l10n/generated/app_localizations.dart';

import 'support/node_fakes.dart';

Widget _wrap(FakeNodeController controller) => ProviderScope(
  overrides: [nodeProvider.overrideWith(() => controller)],
  child: MaterialApp(
    locale: const Locale('vi'),
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    theme: SparkTheme.dark(),
    home: const Scaffold(body: DevicesScreen()),
  ),
);

void main() {
  testWidgets('trusted devices carry a tag and unpaired ones pair inline', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final controller = FakeNodeController(
      snapshot: testSnapshot(
        peers: const [testPeer, testUntrustedPeer],
        offers: const [],
      ),
    );
    await tester.pumpWidget(_wrap(controller));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(tester.takeException(), isNull);
    expect(find.text('Tin cậy'), findsOneWidget);
    expect(find.text('Chưa ghép đôi'), findsOneWidget);
    expect(find.text('Ghép đôi ngay'), findsOneWidget);

    await tester.tap(find.text('Ghép đôi ngay'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Ghép đôi thiết bị mới'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
  });
}
