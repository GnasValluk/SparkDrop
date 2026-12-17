import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:sparkdrop/core/layout/watch_layout.dart';
import 'package:sparkdrop/core/platform/platform_integration.dart';
import 'package:sparkdrop/core/state/app_preferences.dart';
import 'package:sparkdrop/core/theme/motion_scope.dart';
import 'package:sparkdrop/core/theme/tokens.dart';
import 'package:sparkdrop/features/connection/presentation/connection_center_screen.dart';
import 'package:sparkdrop/features/devices/presentation/devices_media_screen.dart';
import 'package:sparkdrop/features/devices/presentation/devices_screen.dart';
import 'package:sparkdrop/features/diagnostics/presentation/diagnostics_screen.dart';
import 'package:sparkdrop/features/history/presentation/history_screen.dart';
import 'package:sparkdrop/features/home/presentation/home_screen.dart';
import 'package:sparkdrop/features/onboarding/presentation/welcome_screen.dart';
import 'package:sparkdrop/features/send/presentation/send_screen.dart';
import 'package:sparkdrop/features/settings/presentation/settings_screen.dart';
import 'package:sparkdrop/features/shell/app_shell.dart';
import 'package:sparkdrop/features/shell/sub_page_scaffold.dart';
import 'package:sparkdrop/features/transfers/presentation/transfers_screen.dart';
import 'package:sparkdrop/features/watch/presentation/watch_shell.dart';
import 'package:sparkdrop/l10n/generated/app_localizations.dart';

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
          _pushedPage(state: state, child: const WelcomeScreen()),
    ),
    // The three primary tabs share one stateful shell. Switching a tab swaps a
    // frame of an [IndexedStack] instead of pushing a route, so the branch keeps
    // its scroll offset, selected device and open thread, and the switch lands
    // in one frame. A page transition here would have to cross-fade two full
    // pages, which is what made the switch look washed out and stutter.
    StatefulShellRoute.indexedStack(
      builder: (context, state, navigationShell) {
        final size = MediaQuery.sizeOf(context);
        if (SparkViewport.isWatchFrame(size)) {
          return WatchShell(
            currentIndex: navigationShell.currentIndex,
            onSelect: (index) => navigationShell.goBranch(
              index,
              initialLocation: index == navigationShell.currentIndex,
            ),
            roundScreen: PlatformIntegration.isRoundScreen,
          );
        }
        return AppShell(navigationShell: navigationShell);
      },
      branches: [
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: '/',
              name: 'home',
              pageBuilder: (context, state) =>
                  _tabPage(state: state, child: const HomeScreen()),
            ),
          ],
        ),
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: '/devices',
              name: 'conversations',
              pageBuilder: (context, state) =>
                  _tabPage(state: state, child: const DevicesMediaScreen()),
            ),
          ],
        ),
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: '/settings',
              name: 'settings',
              pageBuilder: (context, state) =>
                  _tabPage(state: state, child: const SettingsScreen()),
            ),
          ],
        ),
      ],
    ),
    // Secondary surfaces remain reachable from Settings, chats and deep links
    // without becoming primary tabs of their own.
    GoRoute(
      path: '/transfers',
      name: 'transfers',
      pageBuilder: (context, state) => _pushedPage(
        state: state,
        child: SubPageScaffold(
          title: AppLocalizations.of(context).transfersTitle,
          child: const TransfersScreen(),
        ),
      ),
    ),
    GoRoute(
      path: '/history',
      name: 'history',
      pageBuilder: (context, state) => _pushedPage(
        state: state,
        child: SubPageScaffold(
          title: AppLocalizations.of(context).historyTitle,
          child: const HistoryScreen(),
        ),
      ),
    ),
    GoRoute(
      path: '/trusted',
      name: 'trusted',
      pageBuilder: (context, state) => _pushedPage(
        state: state,
        child: SubPageScaffold(
          title: AppLocalizations.of(context).trustedTitle,
          child: const DevicesScreen(),
        ),
      ),
    ),
    GoRoute(
      path: '/send',
      name: 'send',
      pageBuilder: (context, state) => _pushedPage(
        state: state,
        child: SendScreen(
          key: ValueKey(state.uri.toString()),
          deviceIds: _deviceIds(state.uri.queryParameters['device']),
          initialPaths: _paths(state.uri.queryParameters['paths']),
        ),
      ),
    ),
    GoRoute(
      path: '/connection',
      name: 'connection',
      pageBuilder: (context, state) =>
          _pushedPage(state: state, child: const ConnectionCenterScreen()),
    ),
    GoRoute(
      path: '/diagnostics',
      name: 'diagnostics',
      pageBuilder: (context, state) =>
          _pushedPage(state: state, child: const DiagnosticsScreen()),
    ),
  ],
);

List<String> _deviceIds(String? raw) {
  return [
    for (final id in (raw ?? '').split(','))
      if (id.trim().isNotEmpty) id.trim(),
  ];
}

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

/// A primary tab. The shell already swaps branches, so the page itself must not
/// run a route transition: the second fade is what made the switch flash and
/// drop frames. The branch keeps its own subtree alive, which gives every tab
/// its own scroll position without any animation work.
Page<void> _tabPage({required GoRouterState state, required Widget child}) {
  return NoTransitionPage<void>(
    key: state.pageKey,
    child: RepaintBoundary(child: child),
  );
}

/// A surface pushed on top of the tabs. One fade and a 1.4 % rise on a single
/// curve: short enough to feel immediate, and cheap enough to stay at frame
/// rate on a weak GPU.
CustomTransitionPage<void> _pushedPage({
  required GoRouterState state,
  required Widget child,
}) {
  final duration = _pageDuration();
  return CustomTransitionPage<void>(
    key: state.pageKey,
    transitionDuration: duration,
    reverseTransitionDuration: duration,
    child: RepaintBoundary(child: child),
    transitionsBuilder: (context, animation, secondaryAnimation, child) {
      // `drive` composes the curve without allocating a [CurvedAnimation] on
      // every tick. A CurvedAnimation built in this builder adds a status
      // listener to the route animation each frame and never removes it.
      final curved = animation.drive(CurveTween(curve: SparkMotion.standard));
      return FadeTransition(
        opacity: curved,
        child: SlideTransition(
          position: Tween<Offset>(
            begin: const Offset(0, 0.014),
            end: Offset.zero,
          ).animate(curved),
          child: child,
        ),
      );
    },
  );
}

Duration _pageDuration() {
  final systemStill = WidgetsBinding
      .instance
      .platformDispatcher
      .accessibilityFeatures
      .disableAnimations;
  if (systemStill) return Duration.zero;
  return switch (AppPreferences.instance.motion) {
    MotionPreference.full => SparkMotion.page,
    MotionPreference.reduced => SparkMotion.fast,
    MotionPreference.off => Duration.zero,
  };
}
