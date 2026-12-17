import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sparkdrop/core/bridge/models.dart';
import 'package:sparkdrop/core/state/node_state.dart';
import 'package:sparkdrop/core/theme/app_theme.dart';
import 'package:sparkdrop/features/devices/presentation/conversations_view.dart';
import 'package:sparkdrop/l10n/generated/app_localizations.dart';

import 'support/node_fakes.dart';

Widget _wrap(FakeNodeController controller) => ProviderScope(
  overrides: [nodeProvider.overrideWith(() => controller)],
  child: MaterialApp(
    locale: const Locale('vi'),
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    theme: SparkTheme.dark(),
    home: const Scaffold(body: ConversationsView()),
  ),
);

void main() {
  testWidgets('conversation shows peer, offer consent and send composer', (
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

    expect(find.text('DESKTOP-7UN9CGG'), findsWidgets);
    expect(find.text('photo.jpg'), findsOneWidget);
    expect(find.text('Nhận'), findsOneWidget);
    expect(find.text('Từ chối'), findsOneWidget);
    expect(find.text('Kết thúc phiên'), findsOneWidget);

    await tester.tap(find.text('Nhận'));
    await tester.pump();
    expect(controller.acceptedOffers, ['session-offer']);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('ending the session asks for confirmation and clears it', (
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

    await tester.tap(find.text('Kết thúc phiên'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('Kết thúc phiên này?'), findsOneWidget);

    await tester.tap(find.text('Kết thúc & xoá'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(controller.clearedPeers, ['peer-1']);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'phone layout shows a full-width list then a thread with back navigation',
    (tester) async {
      tester.view.physicalSize = const Size(360, 760);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final controller = FakeNodeController(snapshot: testSnapshot());
      await tester.pumpWidget(_wrap(controller));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(tester.takeException(), isNull);
      expect(find.text('DESKTOP-7UN9CGG'), findsOneWidget);
      expect(find.text('Nhận'), findsNothing);
      expect(find.text('Ghép đôi'), findsOneWidget);

      await tester.tap(find.text('DESKTOP-7UN9CGG'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(tester.takeException(), isNull);
      expect(find.text('Nhận'), findsOneWidget);
      expect(find.byTooltip('Quay lại'), findsOneWidget);

      await tester.tap(find.byTooltip('Quay lại'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('Nhận'), findsNothing);
      expect(find.text('DESKTOP-7UN9CGG'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('history receipts render in the conversation thread', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final controller = FakeNodeController(
      snapshot: testSnapshot(offers: const []),
      historyEntries: [
        HistoryEntry(
          sessionId: 'done-1',
          peerId: 'peer-1',
          peerName: 'DESKTOP-7UN9CGG',
          direction: 'send',
          state: 'completed',
          totalBytes: 2048,
          bytesDone: 2048,
          fileCount: 2,
          filesDone: 2,
          startedAt: 1700000000,
          finishedAt: 1700000005,
        ),
      ],
    );
    await tester.pumpWidget(_wrap(controller));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('Đã gửi'), findsOneWidget);
    expect(find.text('2 tệp · 2.0 KB'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'locally stored chat messages render with attachment and status',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final controller = FakeNodeController(
        snapshot: testSnapshot(offers: const [], chatUnread: {'peer-1': 1}),
        chatMessages: [
          testMessage(
            messageId: 'in-1',
            text: 'Gửi mình ảnh nhé',
            sentAt: 1700000000000,
          ),
          testMessage(
            messageId: 'out-1',
            direction: 'outgoing',
            text: 'Đây nè',
            status: 'delivered',
            sentAt: 1700000005000,
            attachments: const [
              ChatAttachmentInfo(name: 'anh.png', size: 2048, kind: 'image'),
            ],
          ),
        ],
      );
      await tester.pumpWidget(_wrap(controller));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 150));

      expect(find.text('Gửi mình ảnh nhé'), findsOneWidget);
      expect(find.text('Đây nè'), findsOneWidget);
      expect(find.text('anh.png'), findsOneWidget);
      expect(find.textContaining('Ảnh'), findsOneWidget);
      expect(find.text('Đã gửi'), findsOneWidget);
      expect(controller.markedReadPeers, contains('peer-1'));

      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('composer sends a text message into the local thread', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final controller = FakeNodeController(
      snapshot: testSnapshot(offers: const []),
    );
    await tester.pumpWidget(_wrap(controller));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    await tester.enterText(find.byType(TextField), 'Tối nay nhé');
    await tester.pump();
    await tester.tap(find.byIcon(Icons.arrow_upward_rounded));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));

    expect(controller.sentChats, hasLength(1));
    expect(controller.sentChats.single.peer, 'peer-1');
    expect(controller.sentChats.single.text, 'Tối nay nhé');
    expect(find.text('Tối nay nhé'), findsWidgets);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('unpaired device shows pair gate instead of chat composer', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final controller = FakeNodeController(
      snapshot: testSnapshot(
        peers: const [testUntrustedPeer],
        offers: const [],
      ),
    );
    await tester.pumpWidget(_wrap(controller));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('Chưa ghép đôi'), findsWidgets);
    expect(find.text('Ghép đôi để trò chuyện'), findsOneWidget);
    expect(find.text('Ghép đôi ngay'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
  });
}
