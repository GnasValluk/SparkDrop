import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sparkdrop/core/desktop/desktop_integration.dart';
import 'package:sparkdrop/core/platform/platform_integration.dart';
import 'package:sparkdrop/core/routing/app_router.dart';
import 'package:sparkdrop/core/state/app_preferences.dart';
import 'package:sparkdrop/core/state/app_state.dart';
import 'package:sparkdrop/core/theme/app_theme.dart';
import 'package:sparkdrop/core/theme/motion_scope.dart';
import 'package:sparkdrop/features/shell/desktop_lifecycle.dart';
import 'package:sparkdrop/l10n/generated/app_localizations.dart';

class SparkDropApp extends ConsumerStatefulWidget {
  const SparkDropApp({super.key});

  @override
  ConsumerState<SparkDropApp> createState() => _SparkDropAppState();
}

class _SparkDropAppState extends ConsumerState<SparkDropApp> {
  StreamSubscription<String>? _routeSubscription;
  StreamSubscription<String>? _desktopRouteSubscription;

  @override
  void initState() {
    super.initState();
    PlatformIntegration.listenForNotificationRoutes();
    _routeSubscription = PlatformIntegration.notificationRoutes.listen(
      _openNotificationRoute,
    );
    _desktopRouteSubscription = DesktopIntegration.notificationRoutes.listen(
      _openNotificationRoute,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final initial = await PlatformIntegration.initialNotificationRoute();
      if (initial != null) _openNotificationRoute(initial);
    });
  }

  void _openNotificationRoute(String route) {
    if (!mounted || route.isEmpty) return;
    if (!AppPreferences.instance.onboarded) {
      // Finish onboarding first; the user can reopen the notification later.
      return;
    }
    appRouter.go(route);
  }

  @override
  void dispose() {
    _routeSubscription?.cancel();
    _desktopRouteSubscription?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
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
        return SparkMotionScope(
          motion: settings.motion,
          child: MediaQuery(
            data: media.copyWith(
              disableAnimations:
                  media.disableAnimations ||
                  settings.motion == MotionPreference.off,
            ),
            child: DesktopLifecycle(child: child ?? const SizedBox.shrink()),
          ),
        );
      },
    );
  }
}
