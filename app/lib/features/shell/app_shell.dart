import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:sparkdrop/core/state/node_state.dart';
import 'package:sparkdrop/core/theme/tokens.dart';
import 'package:sparkdrop/core/widgets/aurora_background.dart';
import 'package:sparkdrop/core/widgets/spark_logo.dart';
import 'package:sparkdrop/core/widgets/status_pill.dart';
import 'package:sparkdrop/core/widgets/user_avatar.dart';
import 'package:sparkdrop/l10n/generated/app_localizations.dart';

class AppShell extends ConsumerWidget {
  const AppShell({super.key, required this.navigationShell});

  final StatefulNavigationShell navigationShell;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final palette = SparkPalette.of(context);
    final width = MediaQuery.sizeOf(context).width;
    final showRail = width >= 1000;
    final expandedRail = width >= 1240;
    final node = ref.watch(nodeProvider);
    final status = node.snapshot.status;
    final deviceName = status?.name ?? 'SparkDrop';
    final online = node.snapshot.running;

    final destinations = <_NavDestination>[
      _NavDestination(icon: Icons.radar_rounded, label: l10n.navNearby),
      _NavDestination(icon: Icons.swap_vert_rounded, label: l10n.navTransfers),
      _NavDestination(icon: Icons.history_rounded, label: l10n.navHistory),
      _NavDestination(icon: Icons.devices_rounded, label: l10n.navDevices),
      _NavDestination(icon: Icons.settings_rounded, label: l10n.navSettings),
    ];

    return Scaffold(
      backgroundColor: palette.canvas,
      body: AuroraBackground(
        child: SafeArea(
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
                      port: status?.port,
                      onSelected: (index) => _go(index),
                    ),
                    Expanded(
                      child: Column(
                        children: [
                          _DesktopTopBar(
                            title: destinations[navigationShell.currentIndex]
                                .label,
                            showStatus: width >= 1180,
                            l10n: l10n,
                            online: online,
                            deviceName: deviceName,
                          ),
                          Expanded(child: navigationShell),
                        ],
                      ),
                    ),
                  ],
                )
              : Column(
                  children: [
                    _MobileTopBar(
                      l10n: l10n,
                      showStatus: width >= 520,
                      online: online,
                      deviceName: deviceName,
                    ),
                    Expanded(child: navigationShell),
                  ],
                ),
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
    navigationShell.goBranch(
      index,
      initialLocation: index == navigationShell.currentIndex,
    );
  }
}

class _NavDestination {
  const _NavDestination({required this.icon, required this.label});

  final IconData icon;
  final String label;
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
        color: palette.surface.withValues(alpha: palette.isDark ? 0.55 : 0.72),
        border: Border(right: BorderSide(color: palette.border)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(
              expanded ? SparkSpacing.xxl : 0,
              SparkSpacing.xxl,
              expanded ? SparkSpacing.lg : 0,
              SparkSpacing.xxl,
            ),
            child: expanded
                ? const FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: SparkWordmark(markSize: 36, fontSize: 23),
                  )
                : const Center(child: SparkLogo(size: 40)),
          ),
          for (var i = 0; i < destinations.length; i++)
            Padding(
              padding: EdgeInsets.symmetric(
                horizontal: expanded ? SparkSpacing.md : SparkSpacing.md,
                vertical: 2,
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
              padding: const EdgeInsets.all(SparkSpacing.lg),
              child: Container(
                padding: const EdgeInsets.all(SparkSpacing.md),
                decoration: BoxDecoration(
                  color: palette.brandSoft,
                  borderRadius: BorderRadius.circular(SparkRadii.md),
                  border: Border.all(
                    color: palette.accent.withValues(alpha: 0.18),
                  ),
                ),
                child: Row(
                  children: [
                    PulseDot(color: palette.success, size: 7),
                    const SizedBox(width: SparkSpacing.sm),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            deviceName,
                            style: text.labelLarge?.copyWith(
                              color: palette.textPrimary,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: 1),
                          Text(
                            'TLS 1.3 · :${port ?? 47200}',
                            style: SparkType.mono(
                              size: 10,
                              color: palette.textTertiary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Icon(
                      Icons.shield_outlined,
                      size: 16,
                      color: palette.accentText,
                    ),
                  ],
                ),
              ),
            )
          else
            Padding(
              padding: const EdgeInsets.symmetric(vertical: SparkSpacing.lg),
              child: Tooltip(
                message: '$deviceName · TLS 1.3',
                child: Icon(
                  Icons.shield_outlined,
                  color: palette.accentText,
                  size: 20,
                ),
              ),
            ),
          if (expanded)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                SparkSpacing.lg,
                0,
                SparkSpacing.lg,
                SparkSpacing.lg,
              ),
              child: Text(
                'v0.1.0 · M6',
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
      height: 46,
      decoration: BoxDecoration(
        color: selected
            ? palette.brandSoft
            : _hovered
            ? palette.surfaceSunken
            : Colors.transparent,
        borderRadius: BorderRadius.circular(SparkRadii.md),
        border: Border.all(
          color: selected
              ? palette.accent.withValues(alpha: 0.18)
              : Colors.transparent,
        ),
      ),
      child: Stack(
        children: [
          if (selected)
            Positioned(
              left: 0,
              top: 12,
              bottom: 12,
              child: Container(
                width: 3,
                decoration: BoxDecoration(
                  color: palette.accent,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
          Row(
            mainAxisAlignment: widget.expanded
                ? MainAxisAlignment.start
                : MainAxisAlignment.center,
            children: [
              if (widget.expanded) const SizedBox(width: 14),
              Icon(
                widget.destination.icon,
                size: 21,
                color: selected
                    ? palette.brand
                    : _hovered
                    ? palette.textSecondary
                    : palette.textTertiary,
              ),
              if (widget.expanded) ...[
                const SizedBox(width: 12),
                Flexible(
                  child: Text(
                    widget.destination.label,
                    overflow: TextOverflow.ellipsis,
                    style: text.labelLarge?.copyWith(
                      color: selected ? palette.brand : palette.textSecondary,
                      fontVariations: [
                        FontVariation('wght', selected ? 600 : 500),
                      ],
                    ),
                  ),
                ),
              ],
            ],
          ),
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
      height: 68,
      padding: const EdgeInsets.symmetric(horizontal: SparkSpacing.xxxl),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: palette.border)),
      ),
      child: Row(
        children: [
          Text(
            'SparkDrop',
            style: text.bodySmall?.copyWith(color: palette.textTertiary),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Text(
              '/',
              style: text.bodySmall?.copyWith(color: palette.borderStrong),
            ),
          ),
          Text(title, style: text.labelLarge),
          const Spacer(),
          if (showStatus) ...[
            StatusPill(
              label: online ? deviceName : l10n.networkScanning,
              icon: online ? Icons.shield_outlined : Icons.sync_problem_rounded,
              color: online ? palette.success : palette.warning,
              dense: true,
            ),
            const SizedBox(width: SparkSpacing.sm),
            StatusPill(label: l10n.networkScanning, pulse: true, dense: true),
            const SizedBox(width: SparkSpacing.md),
          ],
          _TopBarIcon(
            tooltip: l10n.diagnostics,
            icon: Icons.monitor_heart_outlined,
            onTap: () => context.push('/diagnostics'),
          ),
          const SizedBox(width: SparkSpacing.sm),
          InkWell(
            borderRadius: BorderRadius.circular(SparkRadii.pill),
            onTap: () => context.go('/settings'),
            child: const UserAvatar(size: 34),
          ),
        ],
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
    return Container(
      height: 60,
      padding: const EdgeInsets.symmetric(horizontal: SparkSpacing.lg),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: palette.border)),
        color: palette.canvas.withValues(alpha: 0.8),
      ),
      child: Row(
        children: [
          const SparkLogo(size: 30),
          const SizedBox(width: 10),
          Text(
            'SparkDrop',
            style: Theme.of(
              context,
            ).textTheme.titleMedium?.copyWith(letterSpacing: -0.4),
          ),
          const Spacer(),
          if (showStatus) ...[
            StatusPill(
              label: online ? deviceName : l10n.networkScanning,
              icon: online ? Icons.shield_outlined : Icons.sync_problem_rounded,
              color: online ? palette.success : palette.warning,
              dense: true,
            ),
            const SizedBox(width: SparkSpacing.sm),
            StatusPill(label: l10n.networkScanning, pulse: true, dense: true),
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
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: _hovered ? palette.surfaceSunken : Colors.transparent,
              borderRadius: BorderRadius.circular(SparkRadii.sm),
            ),
            child: Icon(
              widget.icon,
              size: 20,
              color: _hovered ? palette.textPrimary : palette.textSecondary,
            ),
          ),
        ),
      ),
    );
  }
}
