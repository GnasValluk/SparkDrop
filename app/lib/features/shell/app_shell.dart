import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:sparkdrop/core/app_info.dart';
import 'package:sparkdrop/core/state/node_state.dart';
import 'package:sparkdrop/core/theme/motion_scope.dart';
import 'package:sparkdrop/core/theme/tokens.dart';
import 'package:sparkdrop/core/widgets/link_badge.dart';
import 'package:sparkdrop/core/widgets/spark_logo.dart';
import 'package:sparkdrop/core/widgets/spark_notice.dart';
import 'package:sparkdrop/core/widgets/status_pill.dart';
import 'package:sparkdrop/core/widgets/user_avatar.dart';
import 'package:sparkdrop/l10n/generated/app_localizations.dart';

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

  @override
  Widget build(BuildContext context) {
    final navigationShell = widget.navigationShell;
    final l10n = AppLocalizations.of(context);
    final palette = SparkPalette.of(context);
    final width = MediaQuery.sizeOf(context).width;
    final showRail = width >= 940;
    final expandedRail = width >= 1180;
    // Watch primitives, not the whole snapshot: the node polls every 500 ms
    // and rebuilding the navigation shell on every tick made the Material
    // NavigationBar ripple flash grey while it was animating.
    final deviceName = ref.watch(
      nodeProvider.select(
        (state) => state.snapshot.status?.name ?? 'SparkDrop',
      ),
    );
    final port = ref.watch(
      nodeProvider.select((state) => state.snapshot.status?.port),
    );
    final online = ref.watch(
      nodeProvider.select((state) => state.snapshot.running),
    );

    final destinations = <_NavDestination>[
      _NavDestination(icon: Icons.radar_rounded, label: l10n.navNearby),
      _NavDestination(icon: Icons.swap_vert_rounded, label: l10n.navTransfers),
      _NavDestination(icon: Icons.history_rounded, label: l10n.navHistory),
      _NavDestination(icon: Icons.devices_rounded, label: l10n.navDevices),
      _NavDestination(icon: Icons.settings_rounded, label: l10n.navSettings),
    ];

    return Scaffold(
      backgroundColor: palette.canvas,
      body: SafeArea(
        bottom: false,
        child: showRail
            ? Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _SideRail(
                    expanded: expandedRail,
                    destinations: destinations,
                    selectedIndex: navigationShell.currentIndex,
                    deviceName: deviceName,
                    port: port,
                    onSelected: _go,
                  ),
                  Expanded(
                    child: Column(
                      children: [
                        _DesktopTopBar(
                          title:
                              destinations[navigationShell.currentIndex].label,
                          showStatus: width >= 760,
                          l10n: l10n,
                          online: online,
                          deviceName: deviceName,
                        ),
                        Expanded(
                          child: _BranchTransition(
                            index: navigationShell.currentIndex,
                            child: navigationShell,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              )
            : Column(
                children: [
                  _MobileTopBar(
                    l10n: l10n,
                    showStatus: width >= 430,
                    online: online,
                    deviceName: deviceName,
                  ),
                  Expanded(
                    child: _BranchTransition(
                      index: navigationShell.currentIndex,
                      child: navigationShell,
                    ),
                  ),
                ],
              ),
      ),
      bottomNavigationBar: showRail
          ? null
          : NavigationBar(
              selectedIndex: navigationShell.currentIndex,
              onDestinationSelected: _go,
              destinations: [
                for (final destination in destinations)
                  NavigationDestination(
                    icon: Icon(destination.icon),
                    selectedIcon: Icon(destination.icon),
                    label: destination.label,
                  ),
              ],
            ),
    );
  }

  void _go(int index) {
    widget.navigationShell.goBranch(
      index,
      initialLocation: index == widget.navigationShell.currentIndex,
    );
  }
}

class _NavDestination {
  const _NavDestination({required this.icon, required this.label});

  final IconData icon;
  final String label;
}

/// Fade and lift the next shell branch in when the destination changes.
///
/// The child is the existing [StatefulNavigationShell], so branch state and
/// scroll positions are preserved; only the entrance animation is new.
class _BranchTransition extends StatefulWidget {
  const _BranchTransition({required this.index, required this.child});

  final int index;
  final Widget child;

  @override
  State<_BranchTransition> createState() => _BranchTransitionState();
}

class _BranchTransitionState extends State<_BranchTransition>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: SparkMotion.page,
    value: 1,
  );
  late final Animation<double> _opacity = CurvedAnimation(
    parent: _controller,
    curve: SparkMotion.emphasized,
  );
  late final Animation<Offset> _offset = Tween<Offset>(
    begin: const Offset(0, 0.018),
    end: Offset.zero,
  ).animate(_opacity);

  @override
  void didUpdateWidget(covariant _BranchTransition oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.index == widget.index) return;
    final motion = SparkMotionScope.of(context);
    final still = MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    if (motion == MotionPreference.off || still) {
      _controller.value = 1;
      return;
    }
    _controller.duration = motion == MotionPreference.reduced
        ? SparkMotion.fast
        : SparkMotion.page;
    _controller.forward(from: 0);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: _opacity,
      child: SlideTransition(position: _offset, child: widget.child),
    );
  }
}

class _SideRail extends StatelessWidget {
  const _SideRail({
    required this.expanded,
    required this.destinations,
    required this.selectedIndex,
    required this.deviceName,
    required this.port,
    required this.onSelected,
  });

  final bool expanded;
  final List<_NavDestination> destinations;
  final int selectedIndex;
  final String deviceName;
  final int? port;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    final palette = SparkPalette.of(context);
    final text = Theme.of(context).textTheme;
    final width = expanded ? SparkSpacing.rail : SparkSpacing.railCompact;

    return AnimatedContainer(
      duration: SparkMotion.base,
      curve: SparkMotion.standard,
      width: width,
      decoration: BoxDecoration(
        color: palette.surface,
        border: Border(right: BorderSide(color: palette.border)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(
              expanded ? SparkSpacing.lg : 0,
              SparkSpacing.xl,
              expanded ? SparkSpacing.lg : 0,
              SparkSpacing.xxl,
            ),
            child: expanded
                ? const Align(
                    alignment: Alignment.centerLeft,
                    child: SparkWordmark(markSize: 28, fontSize: 19),
                  )
                : const Center(child: SparkLogo(size: 28)),
          ),
          for (var i = 0; i < destinations.length; i++)
            Padding(
              padding: EdgeInsets.symmetric(
                horizontal: expanded ? SparkSpacing.md : SparkSpacing.sm,
                vertical: 1,
              ),
              child: _RailItem(
                destination: destinations[i],
                selected: selectedIndex == i,
                expanded: expanded,
                onTap: () => onSelected(i),
              ),
            ),
          const Spacer(),
          if (expanded)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                SparkSpacing.lg,
                SparkSpacing.lg,
                SparkSpacing.lg,
                SparkSpacing.sm,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      PulseDot(color: palette.success, size: 6),
                      const SizedBox(width: SparkSpacing.sm),
                      Expanded(
                        child: Text(
                          deviceName,
                          style: text.labelMedium?.copyWith(
                            color: palette.textSecondary,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'TLS 1.3 · :${port ?? 47200}',
                    style: SparkType.mono(
                      size: 10,
                      color: palette.textTertiary,
                    ),
                  ),
                ],
              ),
            )
          else
            Padding(
              padding: const EdgeInsets.symmetric(vertical: SparkSpacing.lg),
              child: Tooltip(
                message: '$deviceName · TLS 1.3',
                child: Icon(
                  Icons.shield_outlined,
                  color: palette.textTertiary,
                  size: 18,
                ),
              ),
            ),
          Padding(
            padding: EdgeInsets.fromLTRB(
              expanded ? SparkSpacing.lg : 0,
              0,
              expanded ? SparkSpacing.lg : 0,
              SparkSpacing.lg,
            ),
            child: Text(
              'v$appVersion',
              textAlign: expanded ? TextAlign.left : TextAlign.center,
              style: SparkType.mono(size: 10, color: palette.textTertiary),
            ),
          ),
        ],
      ),
    );
  }
}

class _RailItem extends StatefulWidget {
  const _RailItem({
    required this.destination,
    required this.selected,
    required this.expanded,
    required this.onTap,
  });

  final _NavDestination destination;
  final bool selected;
  final bool expanded;
  final VoidCallback onTap;

  @override
  State<_RailItem> createState() => _RailItemState();
}

class _RailItemState extends State<_RailItem> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final palette = SparkPalette.of(context);
    final text = Theme.of(context).textTheme;
    final selected = widget.selected;

    final content = AnimatedContainer(
      duration: SparkMotion.fast,
      curve: SparkMotion.standard,
      height: 40,
      decoration: BoxDecoration(
        // Fade the fill through its own alpha instead of `Colors.transparent`:
        // lerping to transparent black darkened the row mid-animation, so a
        // hover or tab switch flashed grey before settling.
        color: selected
            ? palette.brandSoft
            : _hovered
            ? palette.surfaceSunken
            : palette.surfaceSunken.withValues(alpha: 0),
        borderRadius: BorderRadius.circular(SparkRadii.sm),
      ),
      child: Row(
        mainAxisAlignment: widget.expanded
            ? MainAxisAlignment.start
            : MainAxisAlignment.center,
        children: [
          if (widget.expanded)
            AnimatedContainer(
              duration: SparkMotion.fast,
              width: 2,
              height: selected ? 18 : 0,
              margin: const EdgeInsets.only(left: 8, right: 10),
              decoration: BoxDecoration(
                color: palette.primary,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          Icon(
            widget.destination.icon,
            size: 20,
            color: selected
                ? palette.textPrimary
                : _hovered
                ? palette.textSecondary
                : palette.textTertiary,
          ),
          if (widget.expanded) ...[
            const SizedBox(width: 10),
            Flexible(
              child: Text(
                widget.destination.label,
                overflow: TextOverflow.ellipsis,
                style: text.labelLarge?.copyWith(
                  color: selected ? palette.textPrimary : palette.textSecondary,
                  fontVariations: [FontVariation('wght', selected ? 600 : 500)],
                ),
              ),
            ),
            const SizedBox(width: 10),
          ],
        ],
      ),
    );

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: widget.expanded
            ? content
            : Tooltip(message: widget.destination.label, child: content),
      ),
    );
  }
}

class _DesktopTopBar extends StatelessWidget {
  const _DesktopTopBar({
    required this.title,
    required this.showStatus,
    required this.l10n,
    required this.online,
    required this.deviceName,
  });

  final String title;
  final bool showStatus;
  final AppLocalizations l10n;
  final bool online;
  final String deviceName;

  @override
  Widget build(BuildContext context) {
    final palette = SparkPalette.of(context);
    final text = Theme.of(context).textTheme;
    return Container(
      height: 56,
      decoration: BoxDecoration(
        color: palette.canvas,
        border: Border(bottom: BorderSide(color: palette.border)),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          // Match the page frame so the bar title lines up with PageHeader.
          final gutter = SparkSpacing.gutter(constraints.maxWidth);
          return Padding(
            padding: EdgeInsets.symmetric(horizontal: gutter),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  maxWidth: SparkSpacing.maxContent,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        title,
                        style: text.titleMedium,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (showStatus) ...[
                      StatusPill(
                        label: online ? deviceName : l10n.networkScanning,
                        icon: online
                            ? Icons.shield_outlined
                            : Icons.sync_problem_rounded,
                        color: online ? palette.success : palette.warning,
                        dense: true,
                      ),
                      const SizedBox(width: SparkSpacing.sm),
                    ],
                    _TopBarIcon(
                      tooltip: l10n.diagnostics,
                      icon: Icons.monitor_heart_outlined,
                      onTap: () => context.push('/diagnostics'),
                    ),
                    const SizedBox(width: SparkSpacing.xs),
                    InkWell(
                      borderRadius: BorderRadius.circular(SparkRadii.pill),
                      onTap: () => context.go('/settings'),
                      child: const UserAvatar(size: 30),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _MobileTopBar extends StatelessWidget {
  const _MobileTopBar({
    required this.l10n,
    required this.showStatus,
    required this.online,
    required this.deviceName,
  });

  final AppLocalizations l10n;
  final bool showStatus;
  final bool online;
  final String deviceName;

  @override
  Widget build(BuildContext context) {
    final palette = SparkPalette.of(context);
    final text = Theme.of(context).textTheme;
    return Container(
      height: 56,
      padding: EdgeInsets.symmetric(
        horizontal: SparkSpacing.gutter(MediaQuery.sizeOf(context).width),
      ),
      decoration: BoxDecoration(
        color: palette.canvas,
        border: Border(bottom: BorderSide(color: palette.border)),
      ),
      child: Row(
        children: [
          const SparkLogo(size: 26),
          const SizedBox(width: 9),
          Text(
            'SparkDrop',
            style: text.titleMedium?.copyWith(letterSpacing: -0.3),
          ),
          const Spacer(),
          if (showStatus) ...[
            PulseDot(
              color: online ? palette.success : palette.warning,
              size: 6,
            ),
            const SizedBox(width: 6),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 160),
              child: Text(
                online ? deviceName : l10n.networkScanning,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: text.labelSmall?.copyWith(color: palette.textSecondary),
              ),
            ),
            const SizedBox(width: SparkSpacing.sm),
          ],
          _TopBarIcon(
            tooltip: l10n.diagnostics,
            icon: Icons.monitor_heart_outlined,
            onTap: () => context.push('/diagnostics'),
          ),
        ],
      ),
    );
  }
}

class _TopBarIcon extends StatefulWidget {
  const _TopBarIcon({
    required this.tooltip,
    required this.icon,
    required this.onTap,
  });

  final String tooltip;
  final IconData icon;
  final VoidCallback onTap;

  @override
  State<_TopBarIcon> createState() => _TopBarIconState();
}

class _TopBarIconState extends State<_TopBarIcon> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final palette = SparkPalette.of(context);
    return Tooltip(
      message: widget.tooltip,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          onTap: widget.onTap,
          child: AnimatedContainer(
            duration: SparkMotion.fast,
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: _hovered
                  ? palette.surfaceSunken
                  : palette.surfaceSunken.withValues(alpha: 0),
              borderRadius: BorderRadius.circular(SparkRadii.sm),
            ),
            child: Icon(
              widget.icon,
              size: 19,
              color: _hovered ? palette.textPrimary : palette.textSecondary,
            ),
          ),
        ),
      ),
    );
  }
}
