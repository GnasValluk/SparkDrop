import 'package:flutter/material.dart';

import '../../../core/bridge/models.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/progress_ring.dart';
import '../../../core/widgets/spark_card.dart';
import '../../../core/widgets/spark_logo.dart';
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
    final tone = transfer.failed
        ? palette.danger
        : transfer.paused
        ? palette.warning
        : palette.primary;

    return SparkCard(
      onTap: widget.onTap,
      padding: EdgeInsets.all(
        widget.expanded ? SparkSpacing.lg : SparkSpacing.md,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              SparkProgressRing(
                value: transfer.progress,
                size: widget.expanded ? 50 : 40,
                strokeWidth: widget.expanded ? 5 : 4,
                paused: transfer.paused,
                color: transfer.failed ? palette.danger : null,
                child: _complete
                    ? _CompletionMark(
                        size: widget.expanded ? 26 : 22,
                        color: palette.success,
                      )
                    : Text(
                        '${(transfer.progress * 100).round()}%',
                        style: SparkType.mono(
                          size: widget.expanded ? 11 : 9.5,
                          weight: 600,
                          color: palette.textPrimary,
                        ),
                      ),
              ),
              const SizedBox(width: SparkSpacing.md),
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
                          _Pill(
                            label: widget.pausedLabel,
                            color: palette.warning,
                          ),
                        ],
                        if (transfer.failed) ...[
                          const SizedBox(width: 8),
                          _Pill(label: l10n.failed, color: palette.danger),
                        ],
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${formatBytes(transfer.bytesDone)} / '
                      '${formatBytes(transfer.bytesTotal)}',
                      style: SparkType.mono(
                        size: 11.5,
                        color: palette.textSecondary,
                      ),
                    ),
                    if (widget.expanded) ...[
                      const SizedBox(height: 5),
                      Wrap(
                        spacing: 10,
                        runSpacing: 3,
                        children: [
                          Text(
                            transfer.speedBps > 0
                                ? formatSpeed(transfer.speedBps)
                                : '—',
                            style: text.bodySmall?.copyWith(
                              color: tone,
                              fontVariations: const [
                                FontVariation('wght', 500),
                              ],
                            ),
                          ),
                          Text(
                            '${transfer.filesDone}/${transfer.filesTotal}',
                            style: text.bodySmall?.copyWith(
                              color: palette.textTertiary,
                            ),
                          ),
                          Text(
                            '${widget.etaLabel} '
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
                    size: 20,
                  ),
                ),
              if (widget.onCancel != null)
                IconButton(
                  tooltip: 'Cancel',
                  onPressed: widget.onCancel,
                  icon: const Icon(Icons.close_rounded, size: 19),
                ),
            ],
          ),
          if (widget.expanded) ...[
            const SizedBox(height: SparkSpacing.md),
            ClipRRect(
              borderRadius: BorderRadius.circular(SparkRadii.pill),
              child: LinearProgressIndicator(
                value: transfer.progress.clamp(0, 1),
                minHeight: 4,
                color: tone,
                backgroundColor: palette.border,
              ),
            ),
            if (transfer.error != null) ...[
              const SizedBox(height: SparkSpacing.sm),
              Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  transfer.error!,
                  style: text.labelSmall?.copyWith(color: palette.danger),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
            if (transfer.files.isNotEmpty) ...[
              const SizedBox(height: SparkSpacing.sm),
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
                  constraints: const BoxConstraints(maxHeight: 220),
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
        ],
      ),
    );
  }
}

/// Plays the short `end` logo phase once, then settles on a check mark.
class _CompletionMark extends StatefulWidget {
  const _CompletionMark({required this.size, required this.color});

  final double size;
  final Color color;

  @override
  State<_CompletionMark> createState() => _CompletionMarkState();
}

class _CompletionMarkState extends State<_CompletionMark> {
  bool _done = false;

  @override
  Widget build(BuildContext context) {
    if (_done) {
      return Icon(Icons.check_rounded, size: 18, color: widget.color);
    }
    return SparkLogo(
      size: widget.size,
      phase: SparkLogoPhase.end,
      onCompleted: () {
        if (mounted) setState(() => _done = true);
      },
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(SparkRadii.pill),
      ),
      child: Text(label, style: text.labelSmall?.copyWith(color: color)),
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
          Icon(icon, size: 13, color: tone),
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
