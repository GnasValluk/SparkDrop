import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:meshgate/core/routing/app_router.dart';
import 'package:meshgate/core/state/app_state.dart';
import 'package:meshgate/core/theme/app_theme.dart';
import 'package:meshgate/features/shell/desktop_lifecycle.dart';
import 'package:meshgate/l10n/generated/app_localizations.dart';

class MeshgateApp extends ConsumerWidget {
  const MeshgateApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final themeMode = ref.watch(themeModeProvider);
    final locale = ref.watch(localeProvider);
    final settings = ref.watch(appSettingsProvider);

    return MaterialApp.router(
      title: 'Meshgate',
      debugShowCheckedModeBanner: false,
      theme: MeshTheme.light(),
      darkTheme: MeshTheme.dark(),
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
          child: DesktopLifecycle(
            child: child ?? const SizedBox.shrink(),
          ),
        );
      },
    );
  }
}
