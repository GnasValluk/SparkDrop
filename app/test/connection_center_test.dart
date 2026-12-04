import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sparkdrop/core/bridge/models.dart';
import 'package:sparkdrop/core/state/node_state.dart';
import 'package:sparkdrop/core/theme/app_theme.dart';
import 'package:sparkdrop/features/connection/presentation/connection_center_screen.dart';
import 'package:sparkdrop/l10n/generated/app_localizations.dart';

class _FixedNodeController extends NodeController {
  @override
  NodeState build() {
    return const NodeState(snapshot: NodeSnapshot.empty, loading: false);
  }
}

Widget _wrap() => ProviderScope(
  overrides: [nodeProvider.overrideWith(_FixedNodeController.new)],
  child: MaterialApp(
    locale: const Locale('vi'),
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    theme: SparkTheme.dark(),
    home: const ConnectionCenterScreen(),
  ),
);

void main() {
  testWidgets('empty connection center explains what to do next', (
    tester,
  ) async {
    await tester.pumpWidget(_wrap());
    await tester.pump();

    expect(find.text('Trung tâm kết nối'), findsOneWidget);
    expect(
      find.text('Bật Wi-Fi, cắm cáp Ethernet hoặc bật hotspot rồi làm mới.'),
      findsOneWidget,
    );
    expect(
      find.text('Ghép đôi hoặc nhập IP thủ công để thấy đường tới thiết bị.'),
      findsOneWidget,
    );
    expect(find.text('—'), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
  });
}
