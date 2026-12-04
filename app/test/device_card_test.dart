import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sparkdrop/core/bridge/models.dart';
import 'package:sparkdrop/core/theme/app_theme.dart';
import 'package:sparkdrop/features/home/widgets/device_card.dart';

PeerDevice _peer({required bool online, int lastSeen = 0}) => PeerDevice(
  id: 'a1b2c3d4e5f60718',
  name: online ? 'Laptop-01' : 'Office NAS',
  platform: 'windows',
  address: '192.168.1.20:47200',
  fingerprint: 'a1b2c3d4e5f60718',
  trusted: online,
  online: online,
  lastSeen: lastSeen,
  source: 'udp',
);

Widget _wrap(Widget child) => MaterialApp(
  theme: SparkTheme.dark(),
  home: Scaffold(body: child),
);

void main() {
  testWidgets('online card shows the status pill and sends on tap', (
    tester,
  ) async {
    var sends = 0;
    var probes = 0;
    await tester.pumpWidget(
      _wrap(
        DeviceCard(
          device: _peer(online: true),
          onSend: () => sends++,
          onProbe: () => probes++,
        ),
      ),
    );

    expect(find.text('Online'), findsOneWidget);
    expect(find.text('Offline'), findsNothing);

    await tester.tap(find.byIcon(Icons.arrow_outward_rounded));
    await tester.tap(find.byIcon(Icons.speed_rounded));
    await tester.pump();

    expect(sends, 1);
    expect(probes, 1);
  });

  testWidgets('offline card disables send and probe and shows last seen', (
    tester,
  ) async {
    var sends = 0;
    var probes = 0;
    await tester.pumpWidget(
      _wrap(
        DeviceCard(
          device: _peer(online: false, lastSeen: 1700000000),
          onSend: () => sends++,
          onProbe: () => probes++,
          lastSeenLabel: 'Seen 2 hours ago',
        ),
      ),
    );

    expect(find.text('Offline'), findsOneWidget);
    expect(find.text('Online'), findsNothing);
    expect(find.text('Seen 2 hours ago'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.arrow_outward_rounded));
    await tester.tap(find.byIcon(Icons.speed_rounded));
    await tester.pump();

    expect(sends, 0);
    expect(probes, 0);
  });
}
