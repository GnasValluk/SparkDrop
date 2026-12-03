import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sparkdrop/core/routing/app_router.dart';
import 'package:sparkdrop/core/state/app_state.dart';
import 'package:sparkdrop/core/theme/app_theme.dart';
import 'package:sparkdrop/features/shell/desktop_lifecycle.dart';
import 'package:sparkdrop/l10n/generated/app_localizations.dart';

class SparkDropApp extends ConsumerWidget {
  const SparkDropApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final themeMode = ref.watch(themeModeProvider);
    final locale = ref.watch(localeProvider);
    final settings = ref.watch(appSettingsProvider);

    return MaterialApp.router(
      title: 'SparkDrop',
      debugShowCheckedModeBanner: false,
      theme: SparkTheme.light(),
      darkTheme: SparkTheme.dark(),
      themeMode: themeMode,
      locale: locale,
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      routerConfig: appRouter,
      builder: (context, child) {
        final media = MediaQuery.of(context);
        return MediaQuery(
          data: media.copyWith(
            disableAnimations: media.disableAnimations || settings.reduceMotion,
          ),
          child: DesktopLifecycle(child: child ?? const SizedBox.shrink()),
        );
      },
    );
  }
}
