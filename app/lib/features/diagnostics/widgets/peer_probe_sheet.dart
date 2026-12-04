import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/bridge/models.dart';
import '../../../core/state/node_state.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/utils/formatters.dart';
import '../../../l10n/generated/app_localizations.dart';

/// Point-to-point throughput test between this device and one peer.
///
/// The Rust node owns the probe (`net_test` → TLS 1.3 + `PROBE`/`PROBE_ACK`),
/// so this sheet only starts it and renders `snapshot.probe`. A probe never
/// creates an offer and never shows up in history.
class PeerProbeSheet extends ConsumerStatefulWidget {
  const PeerProbeSheet({super.key, required this.peer});

  final PeerDevice peer;

  static const sizes = <int>[8, 32, 128];

  static Future<void> show(BuildContext context, PeerDevice peer) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (context) => PeerProbeSheet(peer: peer),
    );
  }

  @override
  ConsumerState<PeerProbeSheet> createState() => _PeerProbeSheetState();
}

class _PeerProbeSheetState extends ConsumerState<PeerProbeSheet> {
  int _sizeMib = 32;
  String? _error;

  Future<void> _start() async {
    setState(() => _error = null);
    try {
      await ref
          .read(nodeProvider.notifier)
          .netTest(peer: widget.peer.id, bytes: _sizeMib * 1024 * 1024);
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final palette = SparkPalette.of(context);
    final text = Theme.of(context).textTheme;
    final probe = ref.watch(nodeProvider).snapshot.probe;
    final mine = probe != null && probe.peerId == widget.peer.id;
    final busy = probe?.running ?? false;
    final running = mine && busy;
    final done = mine && probe.state == 'done';
    final failed = mine && probe.state == 'failed';
    final speed = (probe?.bytesPerSecond ?? 0) / 1000000;

    return Padding(
      padding: EdgeInsets.fromLTRB(
        SparkSpacing.xxl,
        0,
        SparkSpacing.xxl,
        SparkSpacing.xxl + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: palette.surfaceSunken,
                    borderRadius: BorderRadius.circular(SparkRadii.md),
                    border: Border.all(color: palette.border),
                  ),
                  child: Icon(
                    widget.peer.icon,
                    color: palette.textSecondary,
                    size: 22,
                  ),
                ),
                const SizedBox(width: SparkSpacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(l10n.probeTitle, style: text.titleMedium),
                      const SizedBox(height: 2),
                      Text(
                        '${widget.peer.name} · '
                        '${platformLabel(widget.peer.platform)}',
                        style: text.bodySmall?.copyWith(
                          color: palette.textTertiary,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: l10n.commonClose,
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close_rounded, size: 20),
                ),
              ],
            ),
            if (widget.peer.fingerprint?.isNotEmpty ?? false) ...[
              const SizedBox(height: SparkSpacing.sm),
              Text(
                '${l10n.fingerprint} '
                '${shortFingerprint(widget.peer.fingerprint!)}',
                style: SparkType.mono(size: 11, color: palette.textTertiary),
              ),
            ],
            const SizedBox(height: SparkSpacing.lg),
            Text(
              l10n.probeBody,
              style: text.bodySmall?.copyWith(color: palette.textSecondary),
            ),
            const SizedBox(height: SparkSpacing.lg),
            Text(
              l10n.probeSize,
              style: text.labelSmall?.copyWith(color: palette.textTertiary),
            ),
            const SizedBox(height: SparkSpacing.xs),
            Wrap(
              spacing: SparkSpacing.sm,
              children: [
                for (final size in PeerProbeSheet.sizes)
                  ChoiceChip(
                    label: Text(formatBytes(size * 1024 * 1024)),
                    selected: _sizeMib == size,
                    onSelected: busy || running
                        ? null
                        : (_) => setState(() => _sizeMib = size),
                  ),
              ],
            ),
            const SizedBox(height: SparkSpacing.lg),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(SparkSpacing.lg),
              decoration: BoxDecoration(
                color: palette.surfaceSunken,
                borderRadius: BorderRadius.circular(SparkRadii.md),
                border: Border.all(
                  color: failed
                      ? palette.danger.withValues(alpha: 0.4)
                      : palette.border,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (running) ...[
                    const LinearProgressIndicator(minHeight: 3),
                    const SizedBox(height: SparkSpacing.md),
                    Text(
                      l10n.probeSending(formatBytes((probe.bytes).toDouble())),
                      style: text.bodySmall,
                    ),
                  ] else if (done) ...[
                    Text(
                      '${speed.toStringAsFixed(0)} MB/s',
                      style: SparkType.mono(
                        size: 30,
                        weight: 600,
                        color: palette.textPrimary,
                      ),
                    ),
                    Text(
                      l10n.speedTestResult(
                        formatSpeed(probe.bytesPerSecond),
                        probe.elapsedMs,
                      ),
                      style: text.bodySmall?.copyWith(
                        color: palette.textTertiary,
                      ),
                    ),
                  ] else if (failed) ...[
                    Text(
                      l10n.probeFailed,
                      style: text.titleSmall?.copyWith(color: palette.danger),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      probe.error ?? '',
                      style: text.bodySmall?.copyWith(color: palette.danger),
                    ),
                  ] else ...[
                    Text(
                      l10n.probeNotRun,
                      style: text.bodySmall?.copyWith(
                        color: palette.textTertiary,
                      ),
                    ),
                  ],
                  if (busy && !mine) ...[
                    const SizedBox(height: SparkSpacing.sm),
                    Text(
                      l10n.probeBusy,
                      style: text.bodySmall?.copyWith(
                        color: palette.textTertiary,
                      ),
                    ),
                  ],
                  if (_error != null) ...[
                    const SizedBox(height: SparkSpacing.sm),
                    Text(
                      _error!,
                      style: text.bodySmall?.copyWith(color: palette.danger),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: SparkSpacing.lg),
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    onPressed: busy ? null : _start,
                    icon: const Icon(Icons.speed_rounded, size: 18),
                    label: Text(
                      done || failed ? l10n.probeAgain : l10n.probeStart,
                    ),
                  ),
                ),
                const SizedBox(width: SparkSpacing.sm),
                TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: Text(l10n.commonClose),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
