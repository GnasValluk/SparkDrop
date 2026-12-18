import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:sparkdrop/core/app_info.dart';
import 'package:sparkdrop/core/bridge/models.dart';
import 'package:sparkdrop/core/platform/platform_integration.dart';
import 'package:sparkdrop/core/state/node_state.dart';
import 'package:sparkdrop/core/theme/tokens.dart';
import 'package:sparkdrop/core/utils/formatters.dart';
import 'package:sparkdrop/core/widgets/link_badge.dart';
import 'package:sparkdrop/core/widgets/section_header.dart';
import 'package:sparkdrop/core/widgets/spark_card.dart';
import 'package:sparkdrop/core/widgets/spark_notice.dart';
import 'package:sparkdrop/core/widgets/sparkline.dart';
import 'package:sparkdrop/core/widgets/status_pill.dart';
import 'package:sparkdrop/l10n/generated/app_localizations.dart';

/// One fixed payload keeps the test simple: the user never has to decide how
/// much data to send. 32 MiB is about 0.3 s on gigabit and 2.7 s on 100 Mbps.
const int _probeBytes = 32 * 1024 * 1024;

String _exportError(AppLocalizations l10n, Object error) {
  if (error is PublishException) {
    return error.code == 'permission_denied'
        ? l10n.logsExportPermissionDenied
        : l10n.logsExportFailed(error.code);
  }
  return l10n.logsExportFailed('$error');
}

class DiagnosticsScreen extends ConsumerStatefulWidget {
  const DiagnosticsScreen({super.key});

  @override
  ConsumerState<DiagnosticsScreen> createState() => _DiagnosticsScreenState();
}

class _DiagnosticsScreenState extends ConsumerState<DiagnosticsScreen> {
  bool _exporting = false;

  /// Peak throughput observed while this screen stayed mounted, in bytes/s.
  double _peakBps = 0;

  /// Roughly one sample per second for the last minute.
  final List<double> _samples = <double>[];
  Timer? _sampler;

  /// `0` is loopback, `1..n` are local links in snapshot order.
  int _benchChoice = 0;

  @override
  void initState() {
    super.initState();
    _sampler = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      final snapshot = ref.read(nodeProvider).snapshot;
      final bps = snapshot.transfers
          .where((item) => item.active && !item.paused)
          .fold<int>(0, (sum, item) => sum + item.speedBps)
          .toDouble();
      setState(() {
        _samples.add(bps);
        if (_samples.length > 60) _samples.removeAt(0);
      });
    });
  }

  @override
  void dispose() {
    _sampler?.cancel();
    super.dispose();
  }

  Future<void> _runBench(String? host) async {
    try {
      await ref.read(nodeProvider.notifier).netBench(host: host);
    } catch (error) {
      if (!mounted) return;
      showSparkNotice(
        context,
        message: error.toString(),
        kind: SparkNoticeKind.error,
      );
    }
  }

  Future<void> _export() async {
    final l10n = AppLocalizations.of(context);
    setState(() => _exporting = true);
    try {
      final path = await ref.read(nodeProvider.notifier).exportLogs();
      if (mounted) {
        showSparkNotice(
          context,
          message: l10n.logsExported(path),
          kind: SparkNoticeKind.success,
        );
      }
    } catch (error) {
      if (mounted) {
        showSparkNotice(
          context,
          message: _exportError(l10n, error),
          kind: SparkNoticeKind.error,
        );
      }
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final palette = SparkPalette.of(context);
    final node = ref.watch(nodeProvider);
    final status = node.snapshot.status;
    final snapshot = node.snapshot;
    final warnings = snapshot.warnings;
    final interfaces = status?.interfaces ?? const <String>[];
    final links = mergeLocalLinks(
      status?.links ?? const [],
      node.platformLinks,
    );
    final benchHosts = <String?>[null, for (final link in links) link.address];
    final benchChoice = _benchChoice.clamp(0, benchHosts.length - 1);
    final active = snapshot.transfers
        .where((item) => item.active && !item.paused)
        .toList();
    final totalBps = active.fold<int>(0, (sum, item) => sum + item.speedBps);
    final sentBps = active
        .where((item) => item.direction == 'send')
        .fold<int>(0, (sum, item) => sum + item.speedBps);
    final receivedBps = active
        .where((item) => item.direction != 'send')
        .fold<int>(0, (sum, item) => sum + item.speedBps);
    final sendingActive = active.any((item) => item.direction == 'send');
    final receivingActive = active.any((item) => item.direction != 'send');
    final onlinePeers = snapshot.peers.where((peer) => peer.online).toList();
    if (totalBps > _peakBps) _peakBps = totalBps.toDouble();
    final totalMBps = totalBps / 1000000;
    // Scale to what this machine actually does; a fixed 1200 MB/s ceiling made
    // every real link look empty.
    final gaugeMax = math.max(100.0, (_peakBps / 1000000) * 1.2);
    final probeBusy = snapshot.probe?.running ?? false;

    return Scaffold(
      backgroundColor: palette.canvas,
      body: SafeArea(
        child: Column(
          children: [
            _TopBar(l10n: l10n),
            Expanded(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final gutter = SparkSpacing.gutter(constraints.maxWidth);
                  return SingleChildScrollView(
                    padding: EdgeInsets.fromLTRB(
                      gutter,
                      gutter,
                      gutter,
                      SparkSpacing.huge,
                    ),
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 1000),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            PageHeader(
                              title: l10n.speedTestTitle,
                              subtitle: l10n.speedTestSubtitle,
                            ),
                            const SizedBox(height: SparkSpacing.xxl),
                            _LocalBenchCard(
                              l10n: l10n,
                              palette: palette,
                              links: links,
                              bench: snapshot.bench,
                              choice: benchChoice,
                              onSelect: (value) =>
                                  setState(() => _benchChoice = value),
                              onRun: () => _runBench(benchHosts[benchChoice]),
                            ),
                            const SizedBox(height: SparkSpacing.xxl),
                            _Overview(
                              palette: palette,
                              totalMBps: totalMBps,
                              gaugeMax: gaugeMax,
                              samples: _samples,
                              activeCount: active.length,
                              sendingSpeed: sendingActive && sentBps <= 0
                                  ? l10n.transferConnecting
                                  : formatSpeed(sentBps),
                              receivingSpeed:
                                  receivingActive && receivedBps <= 0
                                  ? l10n.transferConnecting
                                  : formatSpeed(receivedBps),
                              peakSpeed: formatSpeed(_peakBps),
                              l10n: l10n,
                            ),
                            const SizedBox(height: SparkSpacing.xxxl),
                            SectionHeader(
                              title: l10n.speedTestSection,
                              subtitle: l10n.speedTestHint,
                            ),
                            const SizedBox(height: SparkSpacing.md),
                            if (onlinePeers.isEmpty)
                              SparkCard(
                                padding: const EdgeInsets.all(SparkSpacing.xl),
                                liftOnHover: false,
                                child: Row(
                                  children: [
                                    Icon(
                                      Icons.wifi_tethering_off_rounded,
                                      color: palette.textTertiary,
                                      size: 22,
                                    ),
                                    const SizedBox(width: SparkSpacing.md),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            l10n.speedTestNoPeerTitle,
                                            style: Theme.of(
                                              context,
                                            ).textTheme.titleSmall,
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            l10n.speedTestNoPeerBody,
                                            style: Theme.of(context)
                                                .textTheme
                                                .bodySmall
                                                ?.copyWith(
                                                  color: palette.textTertiary,
                                                ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              )
                            else
                              SparkCard(
                                padding: EdgeInsets.zero,
                                liftOnHover: false,
                                child: Column(
                                  children: [
                                    for (
                                      var i = 0;
                                      i < onlinePeers.length;
                                      i++
                                    ) ...[
                                      _PeerTestRow(
                                        peer: onlinePeers[i],
                                        probe: snapshot.probe,
                                        probeBusy: probeBusy,
                                      ),
                                      if (i != onlinePeers.length - 1)
                                        const Divider(height: 1),
                                    ],
                                  ],
                                ),
                              ),
                            const SizedBox(height: SparkSpacing.md),
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Icon(
                                  Icons.shield_outlined,
                                  size: 15,
                                  color: palette.textTertiary,
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(
                                    '${l10n.speedTestPayload(formatBytes(_probeBytes))} · '
                                    '${l10n.speedTestNoFiles}',
                                    style: Theme.of(context)
                                        .textTheme
                                        .labelSmall
                                        ?.copyWith(color: palette.textTertiary),
                                  ),
                                ),
                              ],
                            ),
                            if (warnings.isNotEmpty) ...[
                              const SizedBox(height: SparkSpacing.xxxl),
                              SectionHeader(
                                title: l10n.warningsTitle,
                                subtitle: l10n.itemsCount(warnings.length),
                              ),
                              const SizedBox(height: SparkSpacing.md),
                              SparkCard(
                                padding: const EdgeInsets.all(SparkSpacing.lg),
                                liftOnHover: false,
                                borderColor: palette.warning.withValues(
                                  alpha: 0.35,
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    for (final line in warnings.reversed.take(
                                      6,
                                    ))
                                      Padding(
                                        padding: const EdgeInsets.symmetric(
                                          vertical: 3,
                                        ),
                                        child: Text(
                                          line,
                                          style: SparkType.mono(
                                            size: 11,
                                            color: palette.textSecondary,
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ],
                            const SizedBox(height: SparkSpacing.xxxl),
                            _TechnicalDetails(
                              l10n: l10n,
                              links: links,
                              interfaces: interfaces,
                              status: status,
                              warnings: warnings,
                              exporting: _exporting,
                              onExport: _export,
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Single-device throughput test.
///
/// The Rust node binds a TCP listener to the selected local address (loopback
/// by default) and moves a fixed payload through it. A peer is never required,
/// and the path can be switched between Wi-Fi, Ethernet, USB and hotspot
/// addresses reported by the node.
class _LocalBenchCard extends StatelessWidget {
  const _LocalBenchCard({
    required this.l10n,
    required this.palette,
    required this.links,
    required this.bench,
    required this.choice,
    required this.onSelect,
    required this.onRun,
  });

  final AppLocalizations l10n;
  final SparkPalette palette;
  final List<LocalLinkInfo> links;
  final BenchInfo? bench;
  final int choice;
  final ValueChanged<int> onSelect;
  final VoidCallback onRun;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final running = bench?.running ?? false;
    final done = bench?.done ?? false;
    final failed = bench?.failed ?? false;
    final speed = (bench?.bytesPerSecond ?? 0) / 1000000;
    final selectedLink = choice > 0 && choice <= links.length
        ? links[choice - 1]
        : null;
    final targetLabel = selectedLink == null
        ? l10n.benchLoopback
        : '${linkKindLabel(l10n, selectedLink.kind)}'
              '${selectedLink.interface.isEmpty ? '' : ' · ${selectedLink.interface}'}';

    final result = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (running) ...[
          Text(l10n.benchRunning, style: text.titleSmall),
          const SizedBox(height: SparkSpacing.sm),
          const LinearProgressIndicator(minHeight: 4),
          const SizedBox(height: SparkSpacing.sm),
          Text(
            '${l10n.benchTarget}: $targetLabel · ${formatBytes(bench?.bytes ?? 0)}',
            style: text.labelSmall?.copyWith(color: palette.textTertiary),
          ),
        ] else if (done) ...[
          Text(
            '${speed.toStringAsFixed(speed >= 10 ? 0 : 1)} MB/s',
            style: SparkType.mono(
              size: 28,
              weight: 600,
              color: palette.textPrimary,
            ),
          ),
          Text(
            '${l10n.speedTestResult(formatSpeed(bench!.bytesPerSecond), bench!.elapsedMs)}'
            ' · $targetLabel',
            style: text.bodySmall?.copyWith(color: palette.textTertiary),
          ),
        ] else if (failed) ...[
          Text(
            l10n.benchFailed,
            style: text.titleSmall?.copyWith(color: palette.danger),
          ),
          const SizedBox(height: 2),
          Text(
            bench?.error ?? l10n.speedTestFailed,
            style: text.bodySmall?.copyWith(color: palette.danger),
          ),
        ] else ...[
          Text(
            l10n.benchHint,
            style: text.bodySmall?.copyWith(color: palette.textTertiary),
          ),
        ],
      ],
    );

    final runButton = FilledButton.icon(
      onPressed: running ? null : onRun,
      icon: const Icon(Icons.network_check_rounded, size: 18),
      label: Text(done || failed ? l10n.benchAgain : l10n.benchStart),
    );

    return SparkCard(
      padding: const EdgeInsets.all(SparkSpacing.xl),
      liftOnHover: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: palette.brandSoft,
                  borderRadius: BorderRadius.circular(SparkRadii.md),
                ),
                child: Icon(
                  Icons.speed_rounded,
                  color: palette.primary,
                  size: 20,
                ),
              ),
              const SizedBox(width: SparkSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(l10n.benchTitle, style: text.titleSmall),
                    const SizedBox(height: 2),
                    Text(
                      l10n.benchSubtitle,
                      style: text.bodySmall?.copyWith(
                        color: palette.textTertiary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: SparkSpacing.lg),
          Text(
            l10n.benchTarget,
            style: text.labelSmall?.copyWith(color: palette.textTertiary),
          ),
          const SizedBox(height: SparkSpacing.xs),
          Wrap(
            spacing: SparkSpacing.xs,
            runSpacing: SparkSpacing.xs,
            children: [
              ChoiceChip(
                label: Text(l10n.benchLoopback),
                selected: choice == 0,
                onSelected: running ? null : (_) => onSelect(0),
              ),
              for (var i = 0; i < links.length; i++)
                ChoiceChip(
                  label: Text(
                    '${linkKindLabel(l10n, links[i].kind)}'
                    '${links[i].interface.isEmpty ? '' : ' · ${links[i].interface}'}',
                  ),
                  selected: choice == i + 1,
                  onSelected: running ? null : (_) => onSelect(i + 1),
                ),
            ],
          ),
          const SizedBox(height: SparkSpacing.lg),
          LayoutBuilder(
            builder: (context, constraints) {
              if (constraints.maxWidth >= 620) {
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(child: result),
                    const SizedBox(width: SparkSpacing.lg),
                    runButton,
                  ],
                );
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  result,
                  const SizedBox(height: SparkSpacing.md),
                  Align(alignment: Alignment.centerRight, child: runButton),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class _Overview extends StatelessWidget {
  const _Overview({
    required this.palette,
    required this.totalMBps,
    required this.gaugeMax,
    required this.samples,
    required this.activeCount,
    required this.sendingSpeed,
    required this.receivingSpeed,
    required this.peakSpeed,
    required this.l10n,
  });

  final SparkPalette palette;
  final double totalMBps;
  final double gaugeMax;
  final List<double> samples;
  final int activeCount;
  final String sendingSpeed;
  final String receivingSpeed;
  final String peakSpeed;
  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context) {
    final gauge = Column(
      children: [
        SizedBox(
          height: 190,
          width: double.infinity,
          child: LayoutBuilder(
            builder: (context, gaugeSize) {
              return Stack(
                alignment: Alignment.bottomCenter,
                children: [
                  CustomPaint(
                    size: Size(gaugeSize.maxWidth, 190),
                    painter: _GaugePainter(
                      value: totalMBps / gaugeMax,
                      palette: palette,
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 22),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          totalMBps.toStringAsFixed(totalMBps >= 10 ? 0 : 1),
                          style: SparkType.mono(
                            size: 38,
                            weight: 600,
                            color: palette.textPrimary,
                          ),
                        ),
                        Text(
                          'MB/s',
                          style: TextStyle(
                            fontFamily: 'JetBrainsMono',
                            fontSize: 11,
                            letterSpacing: 1,
                            color: palette.textTertiary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
        ),
        const SizedBox(height: SparkSpacing.md),
        Text(l10n.currentSpeed, style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: 2),
        Text(
          activeCount == 0
              ? l10n.noActiveTransfer
              : l10n.activeSessions(activeCount),
          textAlign: TextAlign.center,
          style: SparkType.mono(size: 10, color: palette.textTertiary),
        ),
        const SizedBox(height: SparkSpacing.md),
        SizedBox(
          height: 44,
          width: double.infinity,
          child: SpeedSparkline(samples: samples.isEmpty ? const [0] : samples),
        ),
        const SizedBox(height: 2),
        Text(
          l10n.diagnosticsSparkline,
          style: SparkType.mono(size: 9, color: palette.textTertiary),
        ),
      ],
    );

    final stats = Column(
      children: [
        _StatRow(
          icon: Icons.upload_rounded,
          label: l10n.sendingSpeed,
          value: sendingSpeed,
          color: palette.success,
        ),
        const SizedBox(height: SparkSpacing.md),
        _StatRow(
          icon: Icons.download_rounded,
          label: l10n.receivingSpeed,
          value: receivingSpeed,
          color: palette.textSecondary,
        ),
        const SizedBox(height: SparkSpacing.md),
        _StatRow(
          icon: Icons.speed_rounded,
          label: l10n.peakSpeed,
          value: peakSpeed,
          color: palette.textSecondary,
        ),
      ],
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 760;
        if (!wide) {
          return Column(
            children: [
              SparkCard(
                padding: const EdgeInsets.all(SparkSpacing.xl),
                liftOnHover: false,
                child: gauge,
              ),
              const SizedBox(height: SparkSpacing.lg),
              stats,
            ],
          );
        }
        return SparkCard(
          padding: const EdgeInsets.all(SparkSpacing.xl),
          liftOnHover: false,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(flex: 5, child: gauge),
              const SizedBox(width: SparkSpacing.xxl),
              Expanded(flex: 4, child: stats),
            ],
          ),
        );
      },
    );
  }
}

class _PeerTestRow extends ConsumerWidget {
  const _PeerTestRow({
    required this.peer,
    required this.probe,
    required this.probeBusy,
  });

  final PeerDevice peer;
  final ProbeInfo? probe;
  final bool probeBusy;

  Future<void> _start(BuildContext context, WidgetRef ref) async {
    try {
      await ref
          .read(nodeProvider.notifier)
          .netTest(peer: peer.id, bytes: _probeBytes);
    } catch (error) {
      if (!context.mounted) return;
      showSparkNotice(
        context,
        message: error.toString(),
        kind: SparkNoticeKind.error,
      );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final palette = SparkPalette.of(context);
    final text = Theme.of(context).textTheme;
    final mine = probe != null && probe!.peerId == peer.id;
    final running = mine && probe!.running;
    final done = mine && probe!.state == 'done';
    final failed = mine && probe!.state == 'failed';
    final speed = (probe?.bytesPerSecond ?? 0) / 1000000;

    final detail = done
        ? '${formatSpeed(probe!.bytesPerSecond)} · ${probe!.elapsedMs} ms'
              '${probe!.routeKind == null ? '' : ' · ${l10n.speedTestRoute(linkKindLabel(l10n, probe!.routeKind!))}'}'
        : failed
        ? (probe!.error ?? l10n.speedTestFailed)
        : '${platformLabel(peer.platform)} · ${peer.ip}';

    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: SparkSpacing.lg,
        vertical: SparkSpacing.md,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(peer.icon, size: 20, color: palette.textSecondary),
              const SizedBox(width: SparkSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      peer.name,
                      style: text.titleSmall,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    Text(
                      detail,
                      style: text.bodySmall?.copyWith(
                        color: failed
                            ? palette.danger
                            : done
                            ? palette.success
                            : palette.textTertiary,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: SparkSpacing.sm),
              if (done || failed)
                Padding(
                  padding: const EdgeInsets.only(right: SparkSpacing.sm),
                  child: Text(
                    '${speed.toStringAsFixed(speed >= 10 ? 0 : 1)} MB/s',
                    style: SparkType.mono(
                      size: 15,
                      weight: 600,
                      color: palette.textPrimary,
                    ),
                  ),
                ),
              OutlinedButton(
                onPressed: probeBusy ? null : () => _start(context, ref),
                child: Text(
                  done || failed
                      ? l10n.speedTestAgainShort
                      : l10n.speedTestMeasure,
                ),
              ),
            ],
          ),
          if (running) ...[
            const SizedBox(height: SparkSpacing.sm),
            const LinearProgressIndicator(minHeight: 3),
            const SizedBox(height: SparkSpacing.xs),
            Text(
              '${l10n.speedTestMeasuring} '
              '${formatBytes(probe!.bytes)}',
              style: text.labelSmall?.copyWith(color: palette.textTertiary),
            ),
          ],
        ],
      ),
    );
  }
}

class _TechnicalDetails extends StatelessWidget {
  const _TechnicalDetails({
    required this.l10n,
    required this.links,
    required this.interfaces,
    required this.status,
    required this.warnings,
    required this.exporting,
    required this.onExport,
  });

  final AppLocalizations l10n;
  final List<LocalLinkInfo> links;
  final List<String> interfaces;
  final NodeStatus? status;
  final List<String> warnings;
  final bool exporting;
  final VoidCallback onExport;

  @override
  Widget build(BuildContext context) {
    final palette = SparkPalette.of(context);
    final text = Theme.of(context).textTheme;
    return SparkCard(
      padding: EdgeInsets.zero,
      liftOnHover: false,
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          tilePadding: const EdgeInsets.symmetric(horizontal: SparkSpacing.lg),
          childrenPadding: const EdgeInsets.fromLTRB(
            SparkSpacing.lg,
            0,
            SparkSpacing.lg,
            SparkSpacing.lg,
          ),
          leading: Icon(
            Icons.settings_suggest_outlined,
            size: 19,
            color: palette.textSecondary,
          ),
          title: Text(l10n.technicalDetails, style: text.titleSmall),
          children: [
            Align(
              alignment: Alignment.centerLeft,
              child: Text(
                l10n.connectionLinks,
                style: text.labelMedium?.copyWith(color: palette.textTertiary),
              ),
            ),
            const SizedBox(height: SparkSpacing.xs),
            if (links.isEmpty)
              Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  l10n.connectionNoLinksBody,
                  style: text.bodySmall?.copyWith(color: palette.textTertiary),
                ),
              )
            else
              Align(
                alignment: Alignment.centerLeft,
                child: Wrap(
                  spacing: SparkSpacing.xs,
                  runSpacing: SparkSpacing.xs,
                  children: [
                    for (final link in links)
                      LinkChip(
                        kind: link.kind,
                        detail: link.detail,
                        label: link.interface.isEmpty
                            ? null
                            : '${linkKindLabel(l10n, link.kind)} · '
                                  '${link.interface}',
                      ),
                  ],
                ),
              ),
            const SizedBox(height: SparkSpacing.lg),
            Align(
              alignment: Alignment.centerLeft,
              child: Text(
                l10n.networkInterfaces,
                style: text.labelMedium?.copyWith(color: palette.textTertiary),
              ),
            ),
            const SizedBox(height: SparkSpacing.xs),
            if (interfaces.isEmpty)
              _InterfaceRow(name: 'LAN', detail: '—', active: false)
            else
              for (final address in interfaces)
                _InterfaceRow(
                  name: 'LAN',
                  detail: address,
                  active: status != null,
                ),
            _InterfaceRow(
              name: 'Port',
              detail: 'TCP ${status?.port ?? '—'}',
              active: status != null,
              icon: Icons.numbers_rounded,
              showStatus: false,
            ),
            _InterfaceRow(
              name: 'Identity',
              detail: status?.fingerprint ?? '—',
              active: true,
              icon: Icons.fingerprint_rounded,
              showStatus: false,
            ),
            _InterfaceRow(
              name: 'Platform',
              detail: status?.platform ?? '—',
              active: true,
              icon: Icons.memory_rounded,
              showStatus: false,
            ),
            _InterfaceRow(
              name: 'Receive',
              detail: status?.receiveDir ?? '—',
              active: status != null,
              icon: Icons.folder_open_rounded,
              showStatus: false,
            ),
            const SizedBox(height: SparkSpacing.lg),
            Row(
              children: [
                Expanded(
                  child: Text(
                    l10n.logs,
                    style: text.labelMedium?.copyWith(
                      color: palette.textTertiary,
                    ),
                  ),
                ),
                TextButton.icon(
                  onPressed: exporting ? null : onExport,
                  icon: const Icon(Icons.download_rounded, size: 16),
                  label: Text(l10n.exportLogs),
                ),
              ],
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: Text(
                warnings.isEmpty ? l10n.noWarnings : l10n.logsHint,
                style: text.labelSmall?.copyWith(color: palette.textTertiary),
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
    final text = Theme.of(context).textTheme;
    final showPill = MediaQuery.sizeOf(context).width >= 520;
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
              'SparkDrop / ${l10n.speedTestTitle}',
              style: text.labelLarge,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          if (showPill)
            StatusPill(
              label: 'v$appVersion · $appStage',
              dense: true,
              color: palette.textSecondary,
            ),
        ],
      ),
    );
  }
}

class _StatRow extends StatelessWidget {
  const _StatRow({
    required this.icon,
    required this.label,
    required this.value,
    required this.color,
  });

  final IconData icon;
  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final palette = SparkPalette.of(context);
    final text = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.all(SparkSpacing.md),
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(SparkRadii.md),
        border: Border.all(color: palette.border),
      ),
      child: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(SparkRadii.xs),
            ),
            child: Icon(icon, size: 17, color: color),
          ),
          const SizedBox(width: SparkSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  label,
                  style: text.labelSmall?.copyWith(color: palette.textTertiary),
                ),
                Text(
                  value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: SparkType.mono(size: 12, color: palette.textPrimary),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _InterfaceRow extends StatelessWidget {
  const _InterfaceRow({
    required this.name,
    required this.detail,
    required this.active,
    this.icon,
    this.showStatus = true,
  });

  final String name;
  final String detail;
  final bool active;
  final IconData? icon;

  /// Interface rows report UP/DOWN. Connection details (port, identity…)
  /// are not links, so they hide the pill instead of claiming a state.
  final bool showStatus;

  @override
  Widget build(BuildContext context) {
    final palette = SparkPalette.of(context);
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: SparkSpacing.sm),
      child: Row(
        children: [
          Icon(
            icon ?? (active ? Icons.wifi_rounded : Icons.loop_rounded),
            size: 18,
            color: active ? palette.textSecondary : palette.textTertiary,
          ),
          const SizedBox(width: SparkSpacing.md),
          SizedBox(
            width: 84,
            child: Text(
              name,
              style: text.titleSmall,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          Expanded(
            child: Text(
              detail,
              style: SparkType.mono(size: 11, color: palette.textSecondary),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          if (showStatus) ...[
            const SizedBox(width: SparkSpacing.sm),
            StatusPill(
              label: active ? 'UP' : 'DOWN',
              dense: true,
              color: active ? palette.success : palette.textTertiary,
            ),
          ],
        ],
      ),
    );
  }
}

class _GaugePainter extends CustomPainter {
  const _GaugePainter({required this.value, required this.palette});

  final double value;
  final SparkPalette palette;

  @override
  void paint(Canvas canvas, Size size) {
    final centre = Offset(size.width / 2, size.height - 12);
    final radius = math.min(size.width / 2, size.height) - 22;
    final rect = Rect.fromCircle(center: centre, radius: radius);

    final track = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 10
      ..strokeCap = StrokeCap.round
      ..color = palette.border;
    canvas.drawArc(rect, math.pi, math.pi, false, track);

    final clamped = value.clamp(0.0, 1.0);
    if (clamped > 0) {
      final arc = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 10
        ..strokeCap = StrokeCap.round
        ..color = palette.primary;
      canvas.drawArc(rect, math.pi, math.pi * clamped, false, arc);
    }

    for (var i = 0; i <= 8; i++) {
      final angle = math.pi + math.pi * (i / 8);
      final inner =
          centre + Offset(math.cos(angle), math.sin(angle)) * (radius - 24);
      final outer =
          centre + Offset(math.cos(angle), math.sin(angle)) * (radius - 16);
      canvas.drawLine(
        inner,
        outer,
        Paint()
          ..strokeWidth = 1
          ..color = palette.borderStrong,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _GaugePainter oldDelegate) {
    return oldDelegate.value != value || oldDelegate.palette != palette;
  }
}
