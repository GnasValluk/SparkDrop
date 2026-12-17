import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sparkdrop/core/state/node_state.dart';
import 'package:sparkdrop/core/theme/app_theme.dart';
import 'package:sparkdrop/features/devices/widgets/pair_dialog.dart';
import 'package:sparkdrop/l10n/generated/app_localizations.dart';

import 'support/node_fakes.dart';

Widget _wrap(FakeNodeController controller) => ProviderScope(
  overrides: [nodeProvider.overrideWith(() => controller)],
  child: MaterialApp(
    locale: const Locale('vi'),
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    theme: SparkTheme.dark(),
    home: Builder(
      builder: (context) => Scaffold(
        body: Center(
          child: ElevatedButton(
            onPressed: () => PairDeviceDialog.show(
              context,
              initialMode: PairMode.send,
              initialAddress: testUntrustedPeer.address,
            ),
            child: const Text('open'),
          ),
        ),
      ),
    ),
  ),
);

void main() {
  testWidgets(
    'pair dialog switches direction and sends nearby address + code',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final controller = FakeNodeController(
        snapshot: testSnapshot(
          offers: const [],
          peers: const [testUntrustedPeer],
        ),
      );
      await tester.pumpWidget(_wrap(controller));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('Máy này hiện mã'), findsOneWidget);
      expect(find.text('Nhập mã máy kia'), findsOneWidget);
      expect(find.byType(TextField), findsNWidgets(2));
      expect(find.text('PIXEL-8'), findsOneWidget);

      await tester.tap(find.text('Máy này hiện mã'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(controller.pairReceives, isNotEmpty);

      await tester.tap(find.text('Nhập mã máy kia'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(TextField), findsNWidgets(2));

      await tester.tap(find.text('PIXEL-8'));
      await tester.pump();
      await tester.enterText(find.byType(TextField).last, '123456');
      await tester.pump();
      final addressField = tester.widget<TextField>(
        find.byType(TextField).first,
      );
      expect(addressField.controller?.text, testUntrustedPeer.address);

      await tester.tap(find.text('Ghép đôi'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(controller.pairSends, hasLength(1));
      expect(controller.pairSends.single.address, testUntrustedPeer.address);
      expect(controller.pairSends.single.pin, '123456');

      await tester.tap(find.text('Hủy'));
      await tester.pumpAndSettle();
      expect(controller.pairCancels, greaterThan(0));

      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
