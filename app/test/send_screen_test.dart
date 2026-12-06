import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sparkdrop/core/bridge/models.dart';
import 'package:sparkdrop/core/state/node_state.dart';
import 'package:sparkdrop/core/theme/app_theme.dart';
import 'package:sparkdrop/features/send/presentation/send_screen.dart';
import 'package:sparkdrop/l10n/generated/app_localizations.dart';

class _FixedNodeController extends NodeController {
  @override
  NodeState build() {
    return const NodeState(
      snapshot: NodeSnapshot(
        running: true,
        status: null,
        peers: [
          PeerDevice(
            id: 'peer-1',
            name: 'DESKTOP-7UN9CGG',
            platform: 'windows',
            trusted: false,
            online: true,
            source: 'mdns',
            address: '192.168.2.186:47200',
          ),
        ],
        transfers: [],
        offers: [],
        warnings: [],
      ),
      loading: false,
    );
  }
}

Widget _wrap() => ProviderScope(
  overrides: [nodeProvider.overrideWith(_FixedNodeController.new)],
  child: MaterialApp(
    locale: const Locale('vi'),
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    theme: SparkTheme.light(),
    home: const SendScreen(deviceIds: ['peer-1']),
  ),
);

void main() {
  testWidgets('send bar sits at the bottom instead of covering the page', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1568, 888);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(_wrap());
    await tester.pump();

    expect(tester.takeException(), isNull);

    // Regression: the bottom bar used to expand to the full window height,
    // which collapsed the Scaffold body to zero and left a blank page.
    final sendButton = find.widgetWithText(FilledButton, 'Gửi (1)');
    expect(sendButton, findsOneWidget);
    final buttonRect = tester.getRect(sendButton);
    expect(buttonRect.bottom, greaterThan(888 - 96));
    expect(buttonRect.bottom, lessThanOrEqualTo(888));

    // The page body still renders its header and the preselected device.
    expect(find.text('Gửi tệp'), findsOneWidget);
    expect(find.text('DESKTOP-7UN9CGG'), findsOneWidget);
    expect(tester.getRect(find.text('Gửi tệp')).top, lessThan(200));

    await tester.pumpWidget(const SizedBox.shrink());
  });
}
