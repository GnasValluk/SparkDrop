import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:sparkdrop/core/state/node_state.dart';
import 'package:sparkdrop/core/theme/tokens.dart';
import 'package:sparkdrop/core/widgets/link_badge.dart';
import 'package:sparkdrop/core/widgets/status_pill.dart';
import 'package:sparkdrop/core/widgets/spark_logo.dart';
import 'package:sparkdrop/core/widgets/spark_notice.dart';
import 'package:sparkdrop/l10n/generated/app_localizations.dart';

/// App frame with three tabs: Home, Devices/Media and Settings.
///
/// Wide windows get a slim rail so the conversation list and the thread keep
/// the full width; phones get a bottom bar. Settings is a tab of its own, so
/// neither layout repeats a settings button in the top bar.
///
/// The tabs are branches of a [StatefulNavigationShell]: selecting a tab swaps
/// the branch [IndexedStack], so the switch costs one frame and the branch that
/// is left behind keeps its state instead of rebuilding on the way back.
class AppShell extends ConsumerStatefulWidget {
  const AppShell({super.key, required this.navigationShell});

  final StatefulNavigationShell navigationShell;

  @override
  ConsumerState<AppShell> createState() => _AppShellState();
}

class _AppShellState extends ConsumerState<AppShell> {
  StreamSubscription<String>? _routeSwitches;

  @override
  void initState() {
    super.initState();
    _routeSwitches = ref
        .read(nodeProvider.notifier)
        .routeSwitches
        .listen(_announceSwitch);
  }

  @override
  void dispose() {
    _routeSwitches?.cancel();
    super.dispose();
  }

  void _announceSwitch(String kind) {
    if (!mounted) return;
    final l10n = AppLocalizations.of(context);
    showSparkNotice(
      context,
      message: l10n.failoverSwitched(linkKindLabel(l10n, kind)),
      kind: SparkNoticeKind.info,
    );
  }

  void _go(int index) {
    final shell = widget.navigationShell;
    // Re-selecting the active tab returns it to its root without rebuilding the
    // branch; a different index keeps the branch exactly where the user left it.
    final sameTab = index == shell.currentIndex;
    shell.goBranch(index, initialLocation: sameTab);
  }

  @override
  Widget build(BuildContext context) {
    final palette = SparkPalette.of(context);
    final width = MediaQuery.sizeOf(context).width;
    final compact = width < SparkBreakpoints.rail;
    final index = widget.navigationShell.currentIndex;
    final l10n = AppLocalizations.of(context);

    final destinations = [
      (
        icon: Icons.home_outlined,
        selectedIcon: Icons.home_rounded,
        label: l10n.tabHome,
      ),
      (
        icon: Icons.devices_outlined,
        selectedIcon: Icons.devices_rounded,
        label: l10n.tabDevices,
      ),
      (
        icon: Icons.settings_outlined,
        selectedIcon: Icons.settings_rounded,
        label: l10n.tabSettings,
      ),
    ];

    final surface = Column(
      children: [
        const _TopBar(),
        // Keep the scrolling page in its own layer: a tab repainting must not
        // repaint the shell chrome, and the top bar must not repaint the page.
        Expanded(child: RepaintBoundary(child: widget.navigationShell)),
      ],
    );

    if (!compact) {
      return Scaffold(
        backgroundColor: palette.canvas,
        body: SafeArea(
          child: Row(
            children: [
              NavigationRail(
                selectedIndex: index,
                onDestinationSelected: _go,
                labelType: NavigationRailLabelType.all,
                minWidth: 88,
                groupAlignment: -0.85,
                leading: const Padding(
                  padding: EdgeInsets.only(top: SparkSpacing.md),
                  child: SparkLogo(size: 26),
                ),
                destinations: [
                  for (final destination in destinations)
                    NavigationRailDestination(
                      icon: Icon(destination.icon),
                      selectedIcon: Icon(destination.selectedIcon),
                      label: Text(destination.label),
                    ),
                ],
              ),
              VerticalDivider(width: 1, color: palette.border),
              Expanded(child: surface),
            ],
          ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: palette.canvas,
      body: SafeArea(bottom: false, child: surface),
      bottomNavigationBar: NavigationBar(
        selectedIndex: index,
        onDestinationSelected: _go,
        destinations: [
          for (final destination in destinations)
            NavigationDestination(
              icon: Icon(destination.icon),
              selectedIcon: Icon(destination.selectedIcon),
              label: destination.label,
            ),
        ],
      ),
    );
  }
}

class _TopBar extends ConsumerWidget {
  const _TopBar();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final palette = SparkPalette.of(context);
    final text = Theme.of(context).textTheme;
    final width = MediaQuery.sizeOf(context).width;
    final gutter = SparkSpacing.gutter(width);
    // Watch primitives, not the whole snapshot: the node polls twice a second.
    final deviceName = ref.watch(
      nodeProvider.select(
        (state) => state.snapshot.status?.name ?? 'SparkDrop',
      ),
    );
    final online = ref.watch(
      nodeProvider.select((state) => state.snapshot.running),
    );
    final showName = width >= SparkBreakpoints.compact;

    return Container(
      height: 56,
      decoration: BoxDecoration(
        color: palette.canvas,
        border: Border(bottom: BorderSide(color: palette.border)),
      ),
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: gutter),
        child: Row(
          children: [
            if (width < SparkBreakpoints.rail) ...[
              const SparkLogo(size: 24),
              const SizedBox(width: 9),
            ],
            Text(
              'SparkDrop',
              style: text.titleMedium?.copyWith(letterSpacing: -0.3),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            const Spacer(),
            if (showName) ...[
              PulseDot(
                color: online ? palette.success : palette.warning,
                size: 6,
              ),
              const SizedBox(width: 6),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 210),
                child: Text(
                  online ? deviceName : l10n.networkScanning,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: text.labelSmall?.copyWith(
                    color: palette.textSecondary,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
