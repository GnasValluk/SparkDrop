import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sparkdrop/core/bridge/models.dart';
import 'package:sparkdrop/core/theme/app_theme.dart';
import 'package:sparkdrop/features/transfers/widgets/transfer_card.dart';
import 'package:sparkdrop/l10n/generated/app_localizations.dart';

ActiveTransfer _transfer({
  required int speedBps,
  bool stalled = false,
  bool complete = false,
  int? lastProgressAt,
  int? etaSeconds,
  String? notice,
}) {
  final now = DateTime.now().millisecondsSinceEpoch;
  return ActiveTransfer(
    sessionId: 's1',
    direction: 'send',
    peerId: 'peer',
    peerName: 'Laptop-01',
    state: complete ? 'completed' : 'active',
    bytesDone: 50,
    bytesTotal: 100,
    filesDone: 1,
    filesTotal: 2,
    speedBps: speedBps,
    etaSeconds: etaSeconds,
    stalled: stalled,
    lastProgressAt: lastProgressAt ?? now,
    startedAt: now - 10000,
    notice: notice,
  );
}

Widget _wrap(Widget child) => MaterialApp(
  locale: const Locale('vi'),
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  theme: SparkTheme.dark(),
  home: Scaffold(body: child),
);

Future<void> _settle(WidgetTester tester, Widget child) async {
  await tester.pumpWidget(_wrap(child));
  await tester.pump();
}

void main() {
  testWidgets('active transfer shows connecting instead of a dash', (
    tester,
  ) async {
    await _settle(tester, TransferCard(transfer: _transfer(speedBps: 0)));

    expect(find.text('Đang kết nối'), findsOneWidget);
    expect(find.text('—'), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('stalled transfer keeps the card alive with waiting copy', (
    tester,
  ) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    await _settle(
      tester,
      TransferCard(
        transfer: _transfer(
          speedBps: 0,
          stalled: true,
          lastProgressAt: now - 3000,
        ),
      ),
    );

    expect(find.text('Đang chờ dữ liệu'), findsOneWidget);
    expect(find.text('Kết nối có vẻ chậm'), findsNothing);
    expect(find.text('—'), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('long stall switches to the slow hint', (tester) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    await _settle(
      tester,
      TransferCard(
        transfer: _transfer(
          speedBps: 0,
          stalled: true,
          lastProgressAt: now - 6000,
        ),
      ),
    );

    expect(find.text('Kết nối có vẻ chậm'), findsOneWidget);
    expect(find.text('—'), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('active transfer shows the smoothed speed and ETA', (
    tester,
  ) async {
    await _settle(
      tester,
      TransferCard(
        transfer: _transfer(speedBps: 9000000, etaSeconds: 42),
        etaLabel: 'Còn lại',
      ),
    );

    expect(find.text('9.0 MB/s'), findsOneWidget);
    expect(find.text('Còn lại 42s'), findsOneWidget);
    expect(find.text('—'), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('waiting transfer hides ETA and keeps the dash out', (
    tester,
  ) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    await _settle(
      tester,
      TransferCard(
        transfer: _transfer(
          speedBps: 0,
          stalled: true,
          etaSeconds: 30,
          lastProgressAt: now - 3000,
        ),
        etaLabel: 'Còn lại',
      ),
    );

    expect(find.text('Đang chờ dữ liệu'), findsOneWidget);
    expect(find.text('Còn lại 30s'), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('completed transfer shows completed, not a dash', (tester) async {
    await _settle(
      tester,
      TransferCard(
        transfer: _transfer(speedBps: 0, complete: true, etaSeconds: null),
      ),
    );

    expect(find.text('Hoàn tất'), findsOneWidget);
    expect(find.text('—'), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('a resume that restarted from scratch explains itself', (
    tester,
  ) async {
    await _settle(
      tester,
      TransferCard(
        transfer: _transfer(
          speedBps: 0,
          complete: true,
          notice: 'resume_unavailable',
        ),
      ),
    );

    expect(
      find.text(
        'Thiết bị kia không còn dữ liệu của phiên này nên đã gửi lại từ đầu.',
      ),
      findsOneWidget,
    );

    await tester.pumpWidget(const SizedBox.shrink());
  });
}
