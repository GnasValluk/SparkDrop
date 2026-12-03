import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:sparkdrop/core/app_info.dart';
import 'package:sparkdrop/core/state/node_state.dart';
import 'package:sparkdrop/core/theme/tokens.dart';
import 'package:sparkdrop/core/widgets/section_header.dart';
import 'package:sparkdrop/core/widgets/spark_card.dart';
import 'package:sparkdrop/core/widgets/status_pill.dart';
import 'package:sparkdrop/l10n/generated/app_localizations.dart';

class DiagnosticsScreen extends ConsumerStatefulWidget {
  const DiagnosticsScreen({super.key});

  @override
  ConsumerState<DiagnosticsScreen> createState() => _DiagnosticsScreenState();
}

class _DiagnosticsScreenState extends ConsumerState<DiagnosticsScreen> {
  static const _maxMBps = 1200.0;
  bool _exporting = false;

  Future<void> _runTest() async {
    final l10n = AppLocalizations.of(context);
    final snapshot = ref.read(nodeProvider).snapshot;
    final peers = snapshot.peers
        .where((peer) => peer.online && peer.trusted)
        .toList();
    if (peers.isEmpty) {
      _toast(l10n.speedTestNoPeer);
      return;
    }
    try {
      await ref.read(nodeProvider.notifier).netTest(peer: peers.first.id);
    } catch (error) {
      if (mounted) _toast(error.toString());
    }
  }

  Future<void> _export() async {
    final l10n = AppLocalizations.of(context);
    setState(() => _exporting = true);
    try {
      final path = await ref.read(nodeProvider.notifier).exportLogs();
      if (mounted) _toast(l10n.logsExported(path));
    } catch (error) {
      if (mounted) _toast(error.toString());
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  void _toast(String message) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message), width: 520));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final palette = SparkPalette.of(context);
    final node = ref.watch(nodeProvider);
    final status = node.snapshot.status;
    final snapshot = node.snapshot;
    final warnings = snapshot.warnings;
    final probe = snapshot.probe;
    final testing = probe?.running ?? false;
    final result = (probe?.bytesPerSecond ?? 0) / 1000000;
    final interfaces = status?.interfaces ?? const <String>[];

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
                              title: l10n.diagnosticsTitle,
                              subtitle: l10n.diagnosticsSubtitle,
                            ),
                            const SizedBox(height: SparkSpacing.xxl),
                            LayoutBuilder(
                              builder: (context, inner) {
                                final wide = inner.maxWidth >= 760;
                                final gauge = SparkCard(
                                  padding: const EdgeInsets.all(
                                    SparkSpacing.xl,
                                  ),
                                  liftOnHover: false,
                                  child: Column(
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
                                                  size: Size(
                                                    gaugeSize.maxWidth,
                                                    190,
                                                  ),
                                                  painter: _GaugePainter(
                                                    value: result / _maxMBps,
                                                    palette: palette,
                                                    testing: testing,
                                                  ),
                                                ),
                                                Padding(
                                                  padding:
                                                      const EdgeInsets.only(
                                                        bottom: 22,
                                                      ),
                                                  child: Column(
                                                    mainAxisSize:
                                                        MainAxisSize.min,
                                                    children: [
                                                      Text(
                                                        testing
                                                            ? '…'
                                                            : result
                                                                  .toStringAsFixed(
                                                                    0,
                                                                  ),
                                                        style: SparkType.mono(
                                                          size: 38,
                                                          weight: 600,
                                                          color: palette
                                                              .textPrimary,
                                                        ),
                                                      ),
                                                      Text(
                                                        'MB/s',
                                                        style: TextStyle(
                                                          fontFamily:
                                                              'JetBrainsMono',
                                                          fontSize: 11,
                                                          letterSpacing: 1,
                                                          color: palette
                                                              .textTertiary,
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
                                      Text(
                                        l10n.rawThroughput,
                                        style: Theme.of(
                                          context,
                                        ).textTheme.titleSmall,
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        probe == null
                                            ? 'TCP · mutual TLS'
                                            : testing
                                            ? l10n.speedTestRunning
                                            : probe.failed
                                            ? '${l10n.speedTestFailed}: ${probe.error ?? ''}'
                                            : l10n.speedTestResult(
                                                '${result.toStringAsFixed(0)} MB/s',
                                                probe.elapsedMs,
                                              ),
                                        textAlign: TextAlign.center,
                                        style: SparkType.mono(
                                          size: 10,
                                          color: probe?.failed ?? false
                                              ? palette.danger
                                              : palette.textTertiary,
                                        ),
                                      ),
                                    ],
                                  ),
                                );

                                final stats = Column(
                                  children: [
                                    _StatRow(
                                      icon: Icons.lock_outline_rounded,
                                      label: 'Cipher',
                                      value: 'AES-256-GCM',
                                      color: palette.success,
                                    ),
                                    const SizedBox(height: SparkSpacing.md),
                                    _StatRow(
                                      icon: Icons.router_outlined,
                                      label: 'Device',
                                      value: status?.name ?? '—',
                                      color: palette.textSecondary,
                                    ),
                                    const SizedBox(height: SparkSpacing.md),
                                    _StatRow(
                                      icon: Icons.numbers_rounded,
                                      label: 'Port',
                                      value: '${status?.port ?? '—'}',
                                      color: palette.textSecondary,
                                    ),
                                    const SizedBox(height: SparkSpacing.xl),
                                    SizedBox(
                                      width: double.infinity,
                                      child: FilledButton.icon(
                                        onPressed: testing ? null : _runTest,
                                        icon: const Icon(
                                          Icons.speed_rounded,
                                          size: 18,
                                        ),
                                        label: Text(l10n.runTest),
                                      ),
                                    ),
                                  ],
                                );

                                if (!wide) {
                                  return Column(
                                    children: [
                                      gauge,
                                      const SizedBox(height: SparkSpacing.lg),
                                      stats,
                                    ],
                                  );
                                }
                                return Row(
                                  crossAxisAlignment: CrossAxisAlignment.center,
                                  children: [
                                    Expanded(flex: 5, child: gauge),
                                    const SizedBox(width: SparkSpacing.xxl),
                                    Expanded(flex: 4, child: stats),
                                  ],
                                );
                              },
                            ),
                            const SizedBox(height: SparkSpacing.xxxl),
                            SectionHeader(
                              title: l10n.networkInterfaces,
                              subtitle: l10n.interfacesHint,
                            ),
                            const SizedBox(height: SparkSpacing.md),
                            SparkCard(
                              padding: const EdgeInsets.symmetric(
                                horizontal: SparkSpacing.lg,
                              ),
                              liftOnHover: false,
                              child: Column(
                                children: [
                                  if (interfaces.isEmpty)
                                    _InterfaceRow(
                                      name: 'LAN',
                                      detail: '—',
                                      active: false,
                                    ),
                                  for (final address in interfaces) ...[
                                    if (address != interfaces.first)
                                      const Divider(height: 1),
                                    _InterfaceRow(
                                      name: 'LAN',
                                      detail: address,
                                      active: status != null,
                                    ),
                                  ],
                                  const Divider(height: 1),
                                  _InterfaceRow(
                                    name: 'Port',
                                    detail: 'TCP ${status?.port ?? '—'}',
                                    active: status != null,
                                    icon: Icons.numbers_rounded,
                                    showStatus: false,
                                  ),
                                  const Divider(height: 1),
                                  _InterfaceRow(
                                    name: 'Identity',
                                    detail: status?.fingerprint ?? '—',
                                    active: true,
                                    icon: Icons.fingerprint_rounded,
                                    showStatus: false,
                                  ),
                                  const Divider(height: 1),
                                  _InterfaceRow(
                                    name: 'Platform',
                                    detail: status?.platform ?? '—',
                                    active: true,
                                    icon: Icons.memory_rounded,
                                    showStatus: false,
                                  ),
                                  const Divider(height: 1),
                                  _InterfaceRow(
                                    name: 'Receive',
                                    detail: status?.receiveDir ?? '—',
                                    active: status != null,
                                    icon: Icons.folder_open_rounded,
                                    showStatus: false,
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: SparkSpacing.xxl),
                            SectionHeader(
                              title: l10n.logs,
                              subtitle: l10n.logsHint,
                              trailing: TextButton.icon(
                                onPressed: _exporting ? null : _export,
                                icon: const Icon(
                                  Icons.download_rounded,
                                  size: 16,
                                ),
                                label: Text(l10n.exportLogs),
                              ),
                            ),
                            const SizedBox(height: SparkSpacing.md),
                            SparkCard(
                              padding: const EdgeInsets.all(SparkSpacing.lg),
                              liftOnHover: false,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  for (final line
                                      in warnings.isEmpty
                                          ? [l10n.noWarnings]
                                          : warnings.reversed.take(20))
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
              'SparkDrop / ${l10n.diagnosticsTitle}',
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

  /// Interface rows report UP/DOWN. Connection details (port, identity…) are
  /// not links, so they hide the pill instead of claiming a state.
  final bool showStatus;

  @override
  Widget build(BuildContext context) {
    final palette = SparkPalette.of(context);
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: SparkSpacing.md),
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
  const _GaugePainter({
    required this.value,
    required this.palette,
    required this.testing,
  });

  final double value;
  final SparkPalette palette;
  final bool testing;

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
        ..color = testing ? palette.textSecondary : palette.primary;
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
    return oldDelegate.value != value ||
        oldDelegate.palette != palette ||
        oldDelegate.testing != testing;
  }
}
