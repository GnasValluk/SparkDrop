import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sparkdrop/core/bridge/models.dart';
import 'package:sparkdrop/core/theme/app_theme.dart';
import 'package:sparkdrop/core/widgets/link_badge.dart';
import 'package:sparkdrop/l10n/generated/app_localizations.dart';

RouteRecommendation _recommendation({
  String reason = 'cold_start',
  bool fastest = false,
  bool mostStable = false,
  bool pinned = false,
  double? mbps,
  int? rttMs,
}) {
  return RouteRecommendation(
    route: 'wifi|192.168.1.20|47200',
    address: '192.168.1.20:47200',
    kind: 'wifi',
    score: 72,
    reason: reason,
    measured: true,
    fastest: fastest,
    mostStable: mostStable,
    pinned: pinned,
    routeCount: 3,
    mbps: mbps,
    rttMs: rttMs,
    successRate: 0.9,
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
  testWidgets('recommendation shows the fastest and most stable labels', (
    tester,
  ) async {
    await _settle(
      tester,
      RecommendationBadge(
        recommendation: _recommendation(fastest: true, mostStable: true),
      ),
    );

    expect(find.text('Tự động'), findsOneWidget);
    expect(find.text('Nhanh nhất'), findsOneWidget);
    expect(find.text('Ổn định nhất'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('a pinned recommendation replaces the automatic label', (
    tester,
  ) async {
    await _settle(
      tester,
      RecommendationBadge(
        recommendation: _recommendation(
          reason: 'pinned',
          pinned: true,
          mbps: 38.4,
          rttMs: 2,
        ),
        showReason: true,
      ),
    );

    expect(find.text('Đã ghim'), findsOneWidget);
    expect(find.text('Tự động'), findsNothing);
    expect(find.text('Bạn đã chọn đường này'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('fastest reason includes the route count and measurement', (
    tester,
  ) async {
    await _settle(
      tester,
      RecommendationBadge(
        recommendation: _recommendation(
          reason: 'fastest',
          fastest: true,
          mbps: 38.4,
          rttMs: 2,
        ),
        showReason: true,
      ),
    );

    expect(
      find.text('Nhanh nhất trong 3 đường · 38.4 MB/s · RTT 2 ms'),
      findsOneWidget,
    );

    await tester.pumpWidget(const SizedBox.shrink());
  });

  test('link kinds map to their localised names', () {
    final l10n = lookupAppLocalizations(const Locale('vi'));
    expect(linkKindLabel(l10n, 'wifi'), 'Wi-Fi');
    expect(linkKindLabel(l10n, 'ethernet'), 'Ethernet');
    expect(linkKindLabel(l10n, 'usb'), 'USB');
    expect(linkKindLabel(l10n, 'hotspot'), 'Hotspot');
    expect(linkKindLabel(l10n, 'wifi_direct'), 'Wi-Fi Direct');
    expect(linkKindLabel(l10n, 'manual'), 'Thủ công');
    expect(linkKindLabel(l10n, 'future'), 'Không rõ');
  });

  test('platform metadata fills gaps without inventing links', () {
    const base = [
      LocalLinkInfo(
        kind: 'wifi',
        interface: 'WLAN',
        address: '192.168.1.5',
        prefixLen: 24,
      ),
    ];
    const platform = [
      LocalLinkInfo(
        kind: 'wifi',
        interface: 'WLAN',
        address: '192.168.1.5',
        prefixLen: 24,
        linkMbps: 866,
        ssid: 'Home 5G',
        bandGhz: 5,
        channel: 36,
      ),
      LocalLinkInfo(
        kind: 'usb',
        interface: 'rndis0',
        address: '192.168.42.5',
        prefixLen: 24,
      ),
    ];

    final merged = mergeLocalLinks(base, platform);

    expect(merged, hasLength(2));
    expect(merged.first.interface, 'WLAN');
    expect(merged.first.linkMbps, 866);
    expect(merged.first.ssid, 'Home 5G');
    expect(merged.last.kind, 'usb');
  });

  test('an empty platform report leaves the Rust link list untouched', () {
    const base = [
      LocalLinkInfo(
        kind: 'ethernet',
        interface: 'Ethernet',
        address: '10.0.0.2',
        prefixLen: 24,
      ),
    ];
    expect(mergeLocalLinks(base, const []), same(base));
  });
}
