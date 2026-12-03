import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sparkdrop/core/state/app_preferences.dart';
import 'package:sparkdrop/core/state/app_state.dart';
import 'package:sparkdrop/core/theme/app_theme.dart';
import 'package:sparkdrop/features/onboarding/presentation/welcome_screen.dart';
import 'package:sparkdrop/l10n/generated/app_localizations.dart';

class _TestApp extends ConsumerWidget {
  const _TestApp({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final locale = ref.watch(localeProvider);
    final themeMode = ref.watch(themeModeProvider);
    return MaterialApp(
      theme: SparkTheme.light(),
      darkTheme: SparkTheme.dark(),
      themeMode: themeMode,
      locale: locale,
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      home: child,
    );
  }
}

Widget _wrap(Widget child) {
  return ProviderScope(child: _TestApp(child: child));
}

void main() {
  setUp(() {
    final prefs = AppPreferences.instance;
    // Keep the suite from writing to the developer's real profile.
    prefs.persist = false;
    prefs.onboarded = true;
    prefs.themeMode = ThemeMode.light;
    prefs.locale = const Locale('vi');
    prefs.installDir = '';
    prefs.createShortcut = true;
  });

  tearDown(() {
    AppPreferences.instance.persist = true;
  });

  testWidgets('welcome screen shows setup choices without overflow (desktop)', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(_wrap(const WelcomeScreen()));
    await tester.pump();

    expect(find.text('Chào mừng đến với SparkDrop'), findsOneWidget);
    expect(find.text('Thiết lập ban đầu'), findsOneWidget);
    expect(find.text('Bắt đầu sử dụng'), findsOneWidget);
    expect(find.text('Ngôn ngữ'), findsOneWidget);
    expect(find.text('Chủ đề'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('welcome screen fits a phone', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(_wrap(const WelcomeScreen()));
    await tester.pump();

    expect(find.text('Bắt đầu sử dụng'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('language choice switches the copy immediately', (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(_wrap(const WelcomeScreen()));
    await tester.pump();

    await tester.tap(find.text('English'));
    // The logo animates forever, so settle on a fixed number of frames.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('Welcome to SparkDrop'), findsOneWidget);
    expect(find.text('First-time setup'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });
}
