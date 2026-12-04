import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:sparkdrop/core/state/app_preferences.dart';
import 'package:sparkdrop/core/theme/motion_scope.dart';
import 'package:sparkdrop/core/theme/tokens.dart';
import 'package:sparkdrop/features/connection/presentation/connection_center_screen.dart';
import 'package:sparkdrop/features/devices/presentation/devices_screen.dart';
import 'package:sparkdrop/features/diagnostics/presentation/diagnostics_screen.dart';
import 'package:sparkdrop/features/history/presentation/history_screen.dart';
import 'package:sparkdrop/features/home/presentation/home_screen.dart';
import 'package:sparkdrop/features/onboarding/presentation/welcome_screen.dart';
import 'package:sparkdrop/features/send/presentation/send_screen.dart';
import 'package:sparkdrop/features/settings/presentation/settings_screen.dart';
import 'package:sparkdrop/features/shell/app_shell.dart';
import 'package:sparkdrop/features/transfers/presentation/transfers_screen.dart';

final GlobalKey<NavigatorState> rootNavigatorKey = GlobalKey<NavigatorState>(
  debugLabel: 'sparkdrop-root',
);

final appRouter = GoRouter(
  navigatorKey: rootNavigatorKey,
  initialLocation: AppPreferences.instance.onboarded ? '/' : '/welcome',
  routes: [
    GoRoute(
      path: '/welcome',
      name: 'welcome',
      pageBuilder: (context, state) =>
          _fadePage(state: state, child: const WelcomeScreen()),
    ),
    StatefulShellRoute.indexedStack(
      builder: (context, state, navigationShell) =>
          AppShell(navigationShell: navigationShell),
      branches: [
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: '/',
              name: 'nearby',
              builder: (context, state) => const HomeScreen(),
            ),
          ],
        ),
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: '/transfers',
              name: 'transfers',
              builder: (context, state) => const TransfersScreen(),
            ),
          ],
        ),
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: '/history',
              name: 'history',
              builder: (context, state) => const HistoryScreen(),
            ),
          ],
        ),
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: '/devices',
              name: 'devices',
              builder: (context, state) => const DevicesScreen(),
            ),
          ],
        ),
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: '/settings',
              name: 'settings',
              builder: (context, state) => const SettingsScreen(),
            ),
          ],
        ),
      ],
    ),
    GoRoute(
      path: '/send',
      name: 'send',
      pageBuilder: (context, state) => _fadePage(
        state: state,
        child: SendScreen(
          key: ValueKey(state.uri.toString()),
          deviceIds: [
            for (final id in (state.uri.queryParameters['device'] ?? '').split(
              ',',
            ))
              if (id.trim().isNotEmpty) id.trim(),
          ],
          initialPaths: _paths(state.uri.queryParameters['paths']),
        ),
      ),
    ),
    GoRoute(
      path: '/connection',
      name: 'connection',
      pageBuilder: (context, state) =>
          _fadePage(state: state, child: const ConnectionCenterScreen()),
    ),
    GoRoute(
      path: '/diagnostics',
      name: 'diagnostics',
      pageBuilder: (context, state) =>
          _fadePage(state: state, child: const DiagnosticsScreen()),
    ),
  ],
);

List<String> _paths(String? raw) {
  if (raw == null || raw.isEmpty) return const [];
  try {
    final decoded = jsonDecode(raw);
    if (decoded is List) {
      return [
        for (final item in decoded)
          if (item is String) item,
      ];
    }
  } on FormatException {
    return const [];
  }
  return const [];
}

CustomTransitionPage<void> _fadePage({
  required GoRouterState state,
  required Widget child,
}) {
  final motion = AppPreferences.instance.motion;
  final systemStill = WidgetsBinding
      .instance
      .platformDispatcher
      .accessibilityFeatures
      .disableAnimations;
  final duration = systemStill
      ? Duration.zero
      : switch (motion) {
          MotionPreference.full => SparkMotion.page,
          MotionPreference.reduced => SparkMotion.fast,
          MotionPreference.off => Duration.zero,
        };
  return CustomTransitionPage<void>(
    key: state.pageKey,
    transitionDuration: duration,
    reverseTransitionDuration: duration,
    child: child,
    transitionsBuilder: (context, animation, secondaryAnimation, child) {
      final curved = CurvedAnimation(
        parent: animation,
        curve: SparkMotion.emphasized,
        reverseCurve: SparkMotion.accelerate,
      );
      return FadeTransition(
        opacity: curved,
        child: SlideTransition(
          position: Tween<Offset>(
            begin: const Offset(0, 0.02),
            end: Offset.zero,
          ).animate(curved),
          child: child,
        ),
      );
    },
  );
}
