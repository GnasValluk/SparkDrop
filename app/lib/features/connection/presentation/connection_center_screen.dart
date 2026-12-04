import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:sparkdrop/core/bridge/models.dart';
import 'package:sparkdrop/core/platform/platform_integration.dart';
import 'package:sparkdrop/core/state/node_state.dart';
import 'package:sparkdrop/core/theme/tokens.dart';
import 'package:sparkdrop/core/utils/formatters.dart';
import 'package:sparkdrop/core/widgets/link_badge.dart';
import 'package:sparkdrop/core/widgets/page_scroll.dart';
import 'package:sparkdrop/core/widgets/section_header.dart';
import 'package:sparkdrop/core/widgets/spark_card.dart';
import 'package:sparkdrop/core/widgets/spark_notice.dart';
import 'package:sparkdrop/features/connection/widgets/route_picker_sheet.dart';
import 'package:sparkdrop/features/devices/widgets/pair_dialog.dart';
import 'package:sparkdrop/features/diagnostics/widgets/peer_probe_sheet.dart';
import 'package:sparkdrop/l10n/generated/app_localizations.dart';

/// One screen that answers "which links do I have?" and "how will this device
/// be reached?".
///
/// It only reads platform metadata for display; Rust still owns discovery,
/// scoring and the actual connection.
class ConnectionCenterScreen extends ConsumerStatefulWidget {
  const ConnectionCenterScreen({super.key});

  @override
  ConsumerState<ConnectionCenterScreen> createState() =>
      _ConnectionCenterScreenState();
}

class _ConnectionCenterScreenState
    extends ConsumerState<ConnectionCenterScreen> {
  Map<String, dynamic> _wifiStatus = const {};
  List<Map<String, dynamic>> _wifiPeers = const [];
  bool _wifiBusy = false;

  @override
  void initState() {
    super.initState();
    if (PlatformIntegration.wifiDirectSupported) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _refreshWifiDirect());
    }
  }

  Future<void> _refreshWifiDirect() async {
    final status = await PlatformIntegration.wifiDirectStatus();
    if (mounted) setState(() => _wifiStatus = status);
  }

  Future<void> _shareVia(String? kind) async {
    await PairDeviceDialog.show(
      context,
      initialMode: PairMode.receive,
      initialKind: kind,
    );
  }

  Future<void> _createGroup() async {
    final l10n = AppLocalizations.of(context);
    final granted = await PlatformIntegration.requestWifiDirectPermissions();
    if (!granted) {
      if (mounted) {
        showSparkNotice(
          context,
          message: l10n.wifiDirectPermission,
          kind: SparkNoticeKind.info,
        );
      }
      return;
    }
    setState(() => _wifiBusy = true);
    try {
      final result = await PlatformIntegration.wifiDirectCreate();
      await _refreshWifiDirect();
      if (!mounted) return;
      if (result['ok'] == true) {
        final address = result['group_owner_address']?.toString();
        showSparkNotice(
          context,
          message: address == null || address.isEmpty
              ? l10n.wifiDirectTitle
              : l10n.wifiDirectGroupReady(address),
          kind: SparkNoticeKind.success,
        );
      } else {
        showSparkNotice(
          context,
          message: result['error']?.toString() ?? l10n.probeFailed,
          kind: SparkNoticeKind.error,
        );
      }
    } finally {
      if (mounted) setState(() => _wifiBusy = false);
    }
  }

  Future<void> _discover() async {
    final l10n = AppLocalizations.of(context);
    final granted = await PlatformIntegration.requestWifiDirectPermissions();
    if (!granted) {
      if (mounted) {
        showSparkNotice(
          context,
          message: l10n.wifiDirectPermission,
          kind: SparkNoticeKind.info,
        );
      }
      return;
    }
    setState(() => _wifiBusy = true);
    try {
      final peers = await PlatformIntegration.wifiDirectDiscover();
      if (mounted) setState(() => _wifiPeers = peers);
      if (!mounted) return;
      if (peers.isEmpty) {
        showSparkNotice(
          context,
          message: l10n.wifiDirectNoPeers,
          kind: SparkNoticeKind.info,
        );
      }
    } finally {
      if (mounted) setState(() => _wifiBusy = false);
    }
  }

  Future<void> _join(String address) async {
    final l10n = AppLocalizations.of(context);
    setState(() => _wifiBusy = true);
    try {
      final result = await PlatformIntegration.wifiDirectConnect(address);
      await _refreshWifiDirect();
      if (!mounted) return;
      final ok = result['ok'] == true;
      showSparkNotice(
        context,
        message: ok
            ? l10n.wifiDirectTitle
            : result['error']?.toString() ?? l10n.wifiDirectError(''),
        kind: ok ? SparkNoticeKind.success : SparkNoticeKind.error,
      );
    } finally {
      if (mounted) setState(() => _wifiBusy = false);
    }
  }

  Future<void> _leave() async {
    setState(() => _wifiBusy = true);
    try {
      await PlatformIntegration.wifiDirectRemove();
      if (mounted) setState(() => _wifiPeers = const []);
      await _refreshWifiDirect();
    } finally {
      if (mounted) setState(() => _wifiBusy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final palette = SparkPalette.of(context);
    final node = ref.watch(nodeProvider);
    final snapshot = node.snapshot;
    final links = mergeLocalLinks(
      snapshot.status?.links ?? const [],
      node.platformLinks,
    );
    final peers = snapshot.peers;
    final active = snapshot.transfers
        .where((transfer) => transfer.active && transfer.route != null)
        .toList(growable: false);

    return Scaffold(
      backgroundColor: palette.canvas,
      body: SafeArea(
        child: Column(
          children: [
            _TopBar(l10n: l10n),
            Expanded(
              child: PageScroll(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    PageHeader(
                      title: l10n.connectionCenter,
                      subtitle: l10n.connectionCenterSubtitle,
                      trailing: OutlinedButton.icon(
                        onPressed: () =>
                            ref.read(nodeProvider.notifier).refresh(),
                        icon: const Icon(Icons.refresh_rounded, size: 18),
                        label: Text(l10n.connectionRefreshLinks),
                      ),
                    ),
                    const SizedBox(height: SparkSpacing.xxxl),
                    SectionHeader(
                      title: l10n.connectionLinks,
                      subtitle: l10n.connectionLinksHint,
                    ),
                    const SizedBox(height: SparkSpacing.md),
                    if (links.isEmpty)
                      SparkCard(
                        liftOnHover: false,
                        padding: const EdgeInsets.all(SparkSpacing.lg),
                        child: Text(
                          l10n.connectionNoLinksBody,
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(color: palette.textTertiary),
                        ),
                      )
                    else
                      SparkCard(
                        liftOnHover: false,
                        padding: const EdgeInsets.symmetric(
                          horizontal: SparkSpacing.lg,
                        ),
                        child: Column(
                          children: [
                            for (var i = 0; i < links.length; i++) ...[
                              _LinkRow(
                                link: links[i],
                                onShare: () => _shareVia(links[i].kind),
                              ),
                              if (i != links.length - 1)
                                const Divider(height: 1),
                            ],
                          ],
                        ),
                      ),
                    const SizedBox(height: SparkSpacing.xxxl),
                    SectionHeader(
                      title: l10n.connectionPeers,
                      subtitle: l10n.connectionPeersHint,
                    ),
                    const SizedBox(height: SparkSpacing.md),
                    if (peers.isEmpty)
                      SparkCard(
                        liftOnHover: false,
                        padding: const EdgeInsets.all(SparkSpacing.lg),
                        child: Text(
                          l10n.connectionNoPeersBody,
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(color: palette.textTertiary),
                        ),
                      )
                    else
                      Column(
                        children: [
                          for (final peer in peers) ...[
                            _PeerCard(peer: peer),
                            const SizedBox(height: SparkSpacing.md),
                          ],
                        ],
                      ),
                    if (active.isNotEmpty) ...[
                      const SizedBox(height: SparkSpacing.xxxl),
                      SectionHeader(
                        title: l10n.activeSessions(active.length),
                        subtitle: l10n.connectionCenterSubtitle,
                      ),
                      const SizedBox(height: SparkSpacing.md),
                      for (final transfer in active)
                        Padding(
                          padding: const EdgeInsets.only(
                            bottom: SparkSpacing.sm,
                          ),
                          child: _TransferRouteRow(transfer: transfer),
                        ),
                    ],
                    const SizedBox(height: SparkSpacing.xxxl),
                    SectionHeader(
                      title: l10n.connectionActions,
                      subtitle: l10n.connectionLinksHint,
                    ),
                    const SizedBox(height: SparkSpacing.md),
                    _ActionsCard(
                      l10n: l10n,
                      wifiDirectSupported:
                          PlatformIntegration.wifiDirectSupported,
                      wifiStatus: _wifiStatus,
                      wifiPeers: _wifiPeers,
                      busy: _wifiBusy,
                      onRefresh: _refreshWifiDirect,
                      onCreate: _createGroup,
                      onDiscover: _discover,
                      onJoin: _join,
                      onLeave: _leave,
                      onManual: () => _shareVia(null),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar({required this.l10n});

  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context) {
    final palette = SparkPalette.of(context);
    return Container(
      height: 56,
      padding: const EdgeInsets.symmetric(horizontal: SparkSpacing.lg),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: palette.border)),
      ),
      child: Row(
        children: [
          IconButton(
            tooltip: l10n.commonBack,
            onPressed: () => context.canPop() ? context.pop() : context.go('/'),
            icon: const Icon(Icons.arrow_back_rounded),
          ),
          const SizedBox(width: SparkSpacing.xs),
          Expanded(
            child: Text(
              'SparkDrop / ${l10n.connectionCenter}',
              style: Theme.of(context).textTheme.labelLarge,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}

class _LinkRow extends StatelessWidget {
  const _LinkRow({required this.link, required this.onShare});

  final LocalLinkInfo link;
  final VoidCallback onShare;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final palette = SparkPalette.of(context);
    final text = Theme.of(context).textTheme;
    final compact = MediaQuery.sizeOf(context).width < 600;
    final kindLabel = linkKindLabel(l10n, link.kind);
    final details = <String>[
      if (link.interface.isNotEmpty && link.interface != kindLabel)
        link.interface,
      if (link.address.isNotEmpty) link.address,
      if (link.detail.isNotEmpty) link.detail,
    ].join(' · ');
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: SparkSpacing.md),
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: palette.brandSoft,
              borderRadius: BorderRadius.circular(SparkRadii.sm),
            ),
            child: Icon(
              linkKindIcon(link.kind),
              size: 19,
              color: palette.brand,
            ),
          ),
          const SizedBox(width: SparkSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  kindLabel,
                  style: text.titleSmall,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 2),
                Text(
                  details,
                  style: SparkType.mono(
                    size: 10.5,
                    color: palette.textSecondary,
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          const SizedBox(width: SparkSpacing.sm),
          if (compact)
            IconButton(
              tooltip: l10n.connectionShareVia,
              onPressed: onShare,
              icon: const Icon(Icons.ios_share_rounded, size: 19),
            )
          else
            TextButton(
              onPressed: onShare,
              child: Text(l10n.connectionShareVia),
            ),
        ],
      ),
    );
  }
}

class _PeerCard extends ConsumerWidget {
  const _PeerCard({required this.peer});

  final PeerDevice peer;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final palette = SparkPalette.of(context);
    final text = Theme.of(context).textTheme;
    final rec = peer.recommendation;
    return SparkCard(
      liftOnHover: false,
      padding: const EdgeInsets.all(SparkSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(peer.icon, size: 20, color: palette.textSecondary),
              const SizedBox(width: SparkSpacing.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      peer.name,
                      style: text.titleSmall,
                      overflow: TextOverflow.ellipsis,
                    ),
                    Text(
                      '${platformLabel(peer.platform)} · ${peer.ip}',
                      style: text.labelSmall?.copyWith(
                        color: palette.textTertiary,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              TextButton.icon(
                onPressed: peer.hasRoutes
                    ? () => RoutePickerSheet.show(context, peer)
                    : null,
                icon: const Icon(Icons.alt_route_rounded, size: 16),
                label: Text(l10n.routeChange),
              ),
            ],
          ),
          const SizedBox(height: SparkSpacing.sm),
          Wrap(
            spacing: SparkSpacing.xs,
            runSpacing: SparkSpacing.xs,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              for (final address in peer.addresses)
                LinkChip(
                  kind: address.kind,
                  mbps: address.mbps,
                  rttMs: address.rttMs,
                  highlighted: address.recommended || address.pinned,
                  trailing: address.pinned
                      ? Icon(
                          Icons.push_pin_rounded,
                          size: 11,
                          color: palette.brand,
                        )
                      : null,
                ),
              if (peer.addresses.isEmpty)
                Text(
                  l10n.connectionLinkEmpty,
                  style: text.labelSmall?.copyWith(color: palette.textTertiary),
                ),
              if (rec != null)
                RecommendationBadge(recommendation: rec, showReason: true),
            ],
          ),
          const SizedBox(height: SparkSpacing.sm),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: SparkSpacing.sm,
            runSpacing: SparkSpacing.xs,
            children: [
              if (peer.online)
                TextButton.icon(
                  onPressed: () => PeerProbeSheet.show(context, peer),
                  icon: const Icon(Icons.speed_rounded, size: 16),
                  label: Text(l10n.routeProbeAgain),
                ),
              if (peer.online)
                FilledButton.tonalIcon(
                  onPressed: () => context.push(
                    '/send?device=${Uri.encodeComponent(peer.id)}',
                  ),
                  icon: const Icon(Icons.send_rounded, size: 16),
                  label: Text(l10n.sendTitle(peer.name)),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _TransferRouteRow extends StatelessWidget {
  const _TransferRouteRow({required this.transfer});

  final ActiveTransfer transfer;

  @override
  Widget build(BuildContext context) {
    final palette = SparkPalette.of(context);
    final route = transfer.route!;
    return SparkCard(
      liftOnHover: false,
      padding: const EdgeInsets.symmetric(
        horizontal: SparkSpacing.lg,
        vertical: SparkSpacing.md,
      ),
      child: Row(
        children: [
          Icon(
            transfer.direction == 'send'
                ? Icons.upload_rounded
                : Icons.download_rounded,
            size: 17,
            color: palette.textSecondary,
          ),
          const SizedBox(width: SparkSpacing.sm),
          Expanded(
            child: Text(
              transfer.peerName,
              style: Theme.of(context).textTheme.titleSmall,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          LinkChip(
            kind: route.kind,
            mbps: route.mbps,
            rttMs: route.rttMs,
            highlighted: true,
          ),
        ],
      ),
    );
  }
}

class _ActionsCard extends StatelessWidget {
  const _ActionsCard({
    required this.l10n,
    required this.wifiDirectSupported,
    required this.wifiStatus,
    required this.wifiPeers,
    required this.busy,
    required this.onRefresh,
    required this.onCreate,
    required this.onDiscover,
    required this.onJoin,
    required this.onLeave,
    required this.onManual,
  });

  final AppLocalizations l10n;
  final bool wifiDirectSupported;
  final Map<String, dynamic> wifiStatus;
  final List<Map<String, dynamic>> wifiPeers;
  final bool busy;
  final VoidCallback onRefresh;
  final VoidCallback onCreate;
  final VoidCallback onDiscover;
  final ValueChanged<String> onJoin;
  final VoidCallback onLeave;
  final VoidCallback onManual;

  @override
  Widget build(BuildContext context) {
    final palette = SparkPalette.of(context);
    final text = Theme.of(context).textTheme;
    final connected = wifiStatus['connected'] == true;
    final ownerAddress = wifiStatus['group_owner_address']?.toString();
    final supported = wifiStatus['supported'] != false;
    return SparkCard(
      liftOnHover: false,
      padding: const EdgeInsets.all(SparkSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: SparkSpacing.sm,
            runSpacing: SparkSpacing.sm,
            children: [
              OutlinedButton.icon(
                onPressed: () =>
                    PlatformIntegration.openNetworkSettings(target: 'wifi'),
                icon: const Icon(Icons.wifi_rounded, size: 17),
                label: Text(l10n.openWifiSettings),
              ),
              OutlinedButton.icon(
                onPressed: () =>
                    PlatformIntegration.openNetworkSettings(target: 'hotspot'),
                icon: const Icon(Icons.wifi_tethering_rounded, size: 17),
                label: Text(l10n.openHotspotSettings),
              ),
              OutlinedButton.icon(
                onPressed: () =>
                    PlatformIntegration.openNetworkSettings(target: 'usb'),
                icon: const Icon(Icons.usb_rounded, size: 17),
                label: Text(l10n.linkUsb),
              ),
              OutlinedButton.icon(
                onPressed: onRefresh,
                icon: const Icon(Icons.refresh_rounded, size: 17),
                label: Text(l10n.connectionRefreshLinks),
              ),
              FilledButton.tonalIcon(
                onPressed: onManual,
                icon: const Icon(Icons.qr_code_2_rounded, size: 17),
                label: Text(l10n.connectionManualIp),
              ),
            ],
          ),
          const SizedBox(height: SparkSpacing.md),
          Text(
            '${l10n.usbHint} ${l10n.hotspotHint}',
            style: text.labelSmall?.copyWith(color: palette.textTertiary),
          ),
          if (wifiDirectSupported) ...[
            const SizedBox(height: SparkSpacing.lg),
            Divider(height: 1, color: palette.border),
            const SizedBox(height: SparkSpacing.md),
            Row(
              children: [
                Icon(
                  Icons.swap_horiz_rounded,
                  size: 18,
                  color: palette.textSecondary,
                ),
                const SizedBox(width: SparkSpacing.sm),
                Expanded(
                  child: Text(l10n.wifiDirectTitle, style: text.titleSmall),
                ),
                if (!supported)
                  Text(
                    l10n.wifiDirectUnsupported,
                    style: text.labelSmall?.copyWith(
                      color: palette.textTertiary,
                    ),
                  ),
              ],
            ),
            if (supported) ...[
              const SizedBox(height: SparkSpacing.sm),
              if (connected && ownerAddress != null && ownerAddress.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: SparkSpacing.sm),
                  child: Text(
                    l10n.wifiDirectGroupReady(ownerAddress),
                    style: text.labelSmall?.copyWith(color: palette.success),
                  ),
                ),
              Wrap(
                spacing: SparkSpacing.sm,
                runSpacing: SparkSpacing.sm,
                children: [
                  FilledButton.tonalIcon(
                    onPressed: busy ? null : onCreate,
                    icon: const Icon(Icons.add_link_rounded, size: 17),
                    label: Text(l10n.wifiDirectCreate),
                  ),
                  OutlinedButton.icon(
                    onPressed: busy ? null : onDiscover,
                    icon: const Icon(Icons.search_rounded, size: 17),
                    label: Text(l10n.wifiDirectJoin),
                  ),
                  if (connected)
                    TextButton.icon(
                      onPressed: busy ? null : onLeave,
                      icon: const Icon(Icons.link_off_rounded, size: 17),
                      label: Text(l10n.wifiDirectLeave),
                    ),
                ],
              ),
              if (busy)
                const Padding(
                  padding: EdgeInsets.only(top: SparkSpacing.sm),
                  child: LinearProgressIndicator(minHeight: 2),
                ),
              for (final peer in wifiPeers)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.phone_android_rounded, size: 18),
                  title: Text(peer['name']?.toString() ?? 'Android'),
                  subtitle: Text(
                    peer['address']?.toString() ?? '',
                    style: SparkType.mono(
                      size: 10,
                      color: palette.textTertiary,
                    ),
                  ),
                  trailing: TextButton(
                    onPressed: busy
                        ? null
                        : () => onJoin(peer['address']?.toString() ?? ''),
                    child: Text(l10n.wifiDirectJoin),
                  ),
                ),
            ],
          ],
        ],
      ),
    );
  }
}
