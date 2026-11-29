import 'package:flutter/material.dart';

import '../../../core/demo/demo_data.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/mesh_card.dart';
import '../../../core/widgets/progress_ring.dart';
import '../../../core/widgets/sparkline.dart';

class TransferCard extends StatelessWidget {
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

  final DemoTransfer transfer;
  final VoidCallback? onPause;
  final VoidCallback? onTap;
  final VoidCallback? onCancel;
  final bool expanded;
  final String pausedLabel;
  final String etaLabel;

  bool get _complete => transfer.progress >= 1;

  @override
  Widget build(BuildContext context) {
    final palette = MeshPalette.of(context);
    final text = Theme.of(context).textTheme;

    return MeshCard(
      onTap: onTap,
      padding: EdgeInsets.all(expanded ? MeshSpacing.xl : MeshSpacing.lg),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              MeshProgressRing(
                value: transfer.progress,
                size: expanded ? 58 : 44,
                strokeWidth: expanded ? 6 : 5,
                paused: transfer.paused,
                child: _complete
                    ? Icon(
                        Icons.check_rounded,
                        size: 20,
                        color: palette.success,
                      )
                    : Text(
                        '${(transfer.progress * 100).round()}%',
                        style: MeshType.mono(
                          size: expanded ? 12 : 10,
                          weight: 600,
                          color: palette.textPrimary,
                        ),
                      ),
              ),
              const SizedBox(width: MeshSpacing.lg),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            transfer.deviceName,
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
                                MeshRadii.pill,
                              ),
                            ),
                            child: Text(
                              pausedLabel,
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
                      style: MeshType.mono(
                        size: 12,
                        color: palette.textSecondary,
                      ),
                    ),
                    if (expanded) ...[
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          Text(
                            transfer.speed > 0
                                ? formatSpeed(transfer.speed)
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
                            '· $etaLabel ${formatEta(transfer.etaSeconds)}',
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
              if (!_complete && onPause != null)
                IconButton(
                  tooltip: transfer.paused ? 'Resume' : 'Pause',
                  onPressed: onPause,
                  icon: Icon(
                    transfer.paused
                        ? Icons.play_arrow_rounded
                        : Icons.pause_rounded,
                  ),
                ),
              if (onCancel != null)
                IconButton(
                  tooltip: 'Cancel',
                  onPressed: onCancel,
                  icon: const Icon(Icons.close_rounded, size: 20),
                ),
            ],
          ),
          if (expanded && !_complete) ...[
            const SizedBox(height: MeshSpacing.md),
            SpeedSparkline(
              samples: demoSpeedSamples,
              height: 40,
              color: transfer.paused ? palette.warning : palette.accent,
            ),
          ],
        ],
      ),
    );
  }
}
