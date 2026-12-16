import 'package:flutter/material.dart';

import '../../../core/theme/tokens.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/spark_card.dart';
import '../../../l10n/generated/app_localizations.dart';

/// One completed or failed transfer kept only in the temporary chat session.
class ChatReceipt {
  const ChatReceipt({
    required this.sessionId,
    required this.peerId,
    required this.peerName,
    required this.direction,
    required this.failed,
    required this.bytes,
    required this.files,
    required this.at,
    this.error,
  });

  final String sessionId;
  final String peerId;
  final String peerName;

  /// `send` or `receive`.
  final String direction;
  final bool failed;
  final int bytes;
  final int files;
  final DateTime at;
  final String? error;

  bool get sent => direction == 'send';
}

/// Chat-bubble card for a finished or failed transfer.
class ChatReceiptCard extends StatelessWidget {
  const ChatReceiptCard({super.key, required this.receipt});

  final ChatReceipt receipt;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final palette = SparkPalette.of(context);
    final text = Theme.of(context).textTheme;
    final sent = receipt.sent;
    final tone = receipt.failed
        ? palette.danger
        : sent
        ? palette.primary
        : palette.success;
    final title = receipt.failed
        ? l10n.messageFailedTitle
        : sent
        ? l10n.messageSentTitle
        : l10n.messageReceivedTitle;
    final time =
        '${receipt.at.hour.toString().padLeft(2, '0')}:'
        '${receipt.at.minute.toString().padLeft(2, '0')}';

    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < SparkBreakpoints.compact;
        return Align(
          alignment: sent ? Alignment.centerRight : Alignment.centerLeft,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: SparkSizes.bubbleMax),
            child: SparkCard(
              liftOnHover: false,
              radius: SparkRadii.xl,
              color: sent ? palette.surfaceRaised : palette.surface,
              padding: EdgeInsets.all(
                compact ? SparkSpacing.md : SparkSpacing.lg,
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: SparkSizes.iconTileSm,
                    height: SparkSizes.iconTileSm,
                    decoration: BoxDecoration(
                      color: tone.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(SparkRadii.md),
                    ),
                    child: Icon(
                      receipt.failed
                          ? Icons.error_outline_rounded
                          : sent
                          ? Icons.north_east_rounded
                          : Icons.south_west_rounded,
                      size: SparkSizes.iconMd,
                      color: tone,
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
                            Expanded(
                              child: Text(
                                title,
                                style: text.titleSmall?.copyWith(color: tone),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            const SizedBox(width: SparkSpacing.sm),
                            Text(
                              time,
                              style: SparkType.mono(
                                size: 10.5,
                                color: palette.textTertiary,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${receipt.files > 0 ? l10n.filesCount(receipt.files) : l10n.filesTitle}'
                          ' · ${formatBytes(receipt.bytes)}',
                          style: text.bodySmall?.copyWith(
                            color: palette.textSecondary,
                          ),
                        ),
                        if (receipt.error != null &&
                            receipt.error!.isNotEmpty) ...[
                          const SizedBox(height: 3),
                          Text(
                            receipt.error!,
                            style: text.labelSmall?.copyWith(
                              color: palette.danger,
                            ),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
