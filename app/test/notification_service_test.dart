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

  test('offer and result switches are independent', () {
    const offersOnly = NotificationSettings(results: false);
    expect(offersOnly.allows(NotificationKind.offer), isTrue);
    expect(offersOnly.allows(NotificationKind.completed), isFalse);
    expect(offersOnly.allows(NotificationKind.failed), isFalse);
    expect(offersOnly.allows(NotificationKind.paired), isFalse);

    const resultsOnly = NotificationSettings(offers: false);
    expect(resultsOnly.allows(NotificationKind.offer), isFalse);
    expect(resultsOnly.allows(NotificationKind.completed), isTrue);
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
