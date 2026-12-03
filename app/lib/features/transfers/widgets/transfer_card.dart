import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/bridge/models.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/spark_card.dart';
import '../../../core/widgets/progress_ring.dart';
import '../../../core/widgets/sparkline.dart';
import '../../../l10n/generated/app_localizations.dart';

class TransferCard extends StatefulWidget {
  const TransferCard({
    super.key,
    required this.transfer,
    this.onPause,
    this.onTap,
    this.onCancel,
    this.expanded = true,
    this.pausedLabel = 'Paused',
    this.etaLabel = 'ETA',
  });

  final ActiveTransfer transfer;
  final VoidCallback? onPause;
  final VoidCallback? onTap;
  final VoidCallback? onCancel;
  final bool expanded;
  final String pausedLabel;
  final String etaLabel;

  @override
  State<TransferCard> createState() => _TransferCardState();
}

class _TransferCardState extends State<TransferCard> {
  bool _filesOpen = false;

  ActiveTransfer get transfer => widget.transfer;

  bool get _complete => transfer.progress >= 1;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final palette = SparkPalette.of(context);
    final text = Theme.of(context).textTheme;

    return SparkCard(
      onTap: widget.onTap,
      padding: EdgeInsets.all(
        widget.expanded ? SparkSpacing.xl : SparkSpacing.lg,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              SparkProgressRing(
                value: transfer.progress,
                size: widget.expanded ? 58 : 44,
                strokeWidth: widget.expanded ? 6 : 5,
                paused: transfer.paused,
                child: _complete
                    ? Icon(
                        Icons.check_rounded,
                        size: 20,
                        color: palette.success,
                      )
                    : Text(
                        '${(transfer.progress * 100).round()}%',
                        style: SparkType.mono(
                          size: widget.expanded ? 12 : 10,
                          weight: 600,
                          color: palette.textPrimary,
                        ),
                      ),
              ),
              const SizedBox(width: SparkSpacing.lg),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            transfer.peerName,
                            style: text.titleSmall,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (transfer.paused) ...[
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: palette.warning.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(
                                SparkRadii.pill,
                              ),
                            ),
                            child: Text(
                              widget.pausedLabel,
                              style: text.labelSmall?.copyWith(
                                color: palette.warning,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '${formatBytes(transfer.bytesDone)} / '
                      '${formatBytes(transfer.bytesTotal)}',
                      style: SparkType.mono(
                        size: 12,
                        color: palette.textSecondary,
                      ),
                    ),
                    if (widget.expanded) ...[
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          Text(
                            transfer.speedBps > 0
                                ? formatSpeed(transfer.speedBps)
                                : '—',
                            style: text.bodySmall?.copyWith(
                              color: palette.accentText,
                              fontVariations: const [
                                FontVariation('wght', 600),
                              ],
                            ),
                          ),
                          const SizedBox(width: 10),
                          Text(
                            '· ${transfer.filesDone}/${transfer.filesTotal}',
                            style: text.bodySmall?.copyWith(
                              color: palette.textTertiary,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Text(
                            '· ${widget.etaLabel} '
                            '${formatEta(transfer.etaSeconds ?? 0)}',
                            style: text.bodySmall?.copyWith(
                              color: palette.textTertiary,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              if (!_complete && widget.onPause != null)
                IconButton(
                  tooltip: transfer.paused ? 'Resume' : 'Pause',
                  onPressed: widget.onPause,
                  icon: Icon(
                    transfer.paused
                        ? Icons.play_arrow_rounded
                        : Icons.pause_rounded,
                  ),
                ),
              if (widget.onCancel != null)
                IconButton(
                  tooltip: 'Cancel',
                  onPressed: widget.onCancel,
                  icon: const Icon(Icons.close_rounded, size: 20),
                ),
            ],
          ),
          if (widget.expanded && !_complete) ...[
            const SizedBox(height: SparkSpacing.md),
            SpeedSparkline(
              samples: _samples(transfer.speedBps),
              height: 40,
              color: transfer.paused ? palette.warning : palette.accent,
            ),
          ],
          if (widget.expanded && transfer.files.isNotEmpty) ...[
            const SizedBox(height: SparkSpacing.md),
            Divider(height: 1, color: palette.border),
            InkWell(
              borderRadius: BorderRadius.circular(SparkRadii.sm),
              onTap: () => setState(() => _filesOpen = !_filesOpen),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Row(
                  children: [
                    Icon(
                      Icons.insert_drive_file_outlined,
                      size: 15,
                      color: palette.textSecondary,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      '${l10n.filesTitle} (${transfer.files.length})',
                      style: text.labelMedium?.copyWith(
                        color: palette.textSecondary,
                      ),
                    ),
                    const Spacer(),
                    Icon(
                      _filesOpen
                          ? Icons.expand_less_rounded
                          : Icons.expand_more_rounded,
                      size: 18,
                      color: palette.textTertiary,
                    ),
                  ],
                ),
              ),
            ),
            if (_filesOpen)
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 240),
                child: ListView.builder(
                  shrinkWrap: true,
                  padding: EdgeInsets.zero,
                  itemCount: transfer.files.length,
                  itemBuilder: (context, index) =>
                      _FileRow(file: transfer.files[index], l10n: l10n),
                ),
              ),
          ],
        ],
      ),
    );
  }
}

class _FileRow extends StatelessWidget {
  const _FileRow({required this.file, required this.l10n});

  final FileEntryInfo file;
  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context) {
    final palette = SparkPalette.of(context);
    final (icon, tone, label) = file.completed
        ? (
            Icons.check_circle_outline_rounded,
            palette.success,
            l10n.fileStatusCompleted,
          )
        : file.skipped
        ? (Icons.skip_next_rounded, palette.warning, l10n.fileStatusSkipped)
        : file.failed
        ? (Icons.error_outline_rounded, palette.danger, l10n.fileStatusFailed)
        : (
            Icons.radio_button_unchecked_rounded,
            palette.textTertiary,
            l10n.fileStatusPending,
          );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Icon(icon, size: 14, color: tone),
          const SizedBox(width: 7),
          Expanded(
            child: Text(
              file.path,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: SparkType.mono(size: 10.5, color: palette.textSecondary),
            ),
          ),
          const SizedBox(width: 8),
          Text(
            '${formatBytes(file.size)} · $label',
            style: SparkType.mono(size: 10, color: palette.textTertiary),
          ),
        ],
      ),
    );
  }
}

List<double> _samples(int bytesPerSecond) {
  final base = bytesPerSecond / (1024 * 1024);
  if (base <= 0) return List<double>.filled(24, 0.1);
  return List<double>.generate(
    24,
    (index) => base * (0.82 + 0.18 * math.sin(index / 2.6)),
  );
}
