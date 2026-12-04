import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sparkdrop/core/notifications/notification_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('master switch disables every kind', () {
    const settings = NotificationSettings(enabled: false);
    for (final kind in NotificationKind.values) {
      expect(settings.allows(kind), isFalse, reason: kind.name);
    }
  });

  test('offer, start, result and pairing switches are independent', () {
    const offersOnly = NotificationSettings(
      started: false,
      results: false,
      pairing: false,
    );
    expect(offersOnly.allows(NotificationKind.offer), isTrue);
    expect(offersOnly.allows(NotificationKind.started), isFalse);
    expect(offersOnly.allows(NotificationKind.completed), isFalse);
    expect(offersOnly.allows(NotificationKind.failed), isFalse);
    expect(offersOnly.allows(NotificationKind.paired), isFalse);
    expect(offersOnly.allows(NotificationKind.pairingRequest), isFalse);

    const startedOnly = NotificationSettings(
      offers: false,
      results: false,
      pairing: false,
    );
    expect(startedOnly.allows(NotificationKind.offer), isFalse);
    expect(startedOnly.allows(NotificationKind.started), isTrue);

    const resultsOnly = NotificationSettings(
      offers: false,
      started: false,
      pairing: false,
    );
    expect(resultsOnly.allows(NotificationKind.offer), isFalse);
    expect(resultsOnly.allows(NotificationKind.started), isFalse);
    expect(resultsOnly.allows(NotificationKind.completed), isTrue);
    expect(resultsOnly.allows(NotificationKind.paired), isTrue);

    const pairingOnly = NotificationSettings(
      offers: false,
      started: false,
      results: false,
    );
    expect(pairingOnly.allows(NotificationKind.pairingRequest), isTrue);
    expect(pairingOnly.allows(NotificationKind.paired), isFalse);
  });

  testWidgets('onlyWhenBackground blocks notifications while focused', (
    tester,
  ) async {
    final service = NotificationService.instance..attach();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    expect(service.isBackground, isFalse);

    final sent = await service.notify(
      kind: NotificationKind.completed,
      key: 'foreground:test',
      title: 'Done',
      body: 'Transfer complete',
      settings: const NotificationSettings(),
    );

    expect(sent, isFalse);
    service.forget('foreground:test');
  });

  test('markSeen deduplicates without dispatching', () async {
    final service = NotificationService.instance;
    service.markSeen('seeded:test');

    final sent = await service.notify(
      kind: NotificationKind.offer,
      key: 'seeded:test',
      title: 'Incoming',
      body: 'Already seen at launch',
      settings: const NotificationSettings(onlyWhenBackground: false),
    );

    expect(sent, isFalse);
    service.forget('seeded:test');
  });
}
