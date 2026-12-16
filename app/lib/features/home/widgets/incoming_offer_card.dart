import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sparkdrop/core/bridge/models.dart';
import 'package:sparkdrop/core/state/app_state.dart';
import 'package:sparkdrop/core/platform/receive_folders.dart';
import 'package:sparkdrop/core/state/node_state.dart';
import 'package:sparkdrop/core/theme/tokens.dart';
import 'package:sparkdrop/core/utils/formatters.dart';
import 'package:sparkdrop/core/widgets/spark_card.dart';
import 'package:sparkdrop/core/widgets/spark_notice.dart';
import 'package:sparkdrop/l10n/generated/app_localizations.dart';

/// Inline consent card shown in the peer's conversation for one offer.
///
/// The receiver only accepts explicitly unless the sender is a trusted device
/// with auto-accept enabled, in which case the offer never waits here.
class IncomingOfferCard extends ConsumerStatefulWidget {
  const IncomingOfferCard({super.key, required this.offer, this.onRespond});

  final IncomingOffer offer;

  /// Optional override so the surrounding conversation can refresh its
  /// history right after a request is accepted.
  final Future<void> Function(bool accept)? onRespond;

  @override
  ConsumerState<IncomingOfferCard> createState() => _IncomingOfferCardState();
}

class _IncomingOfferCardState extends ConsumerState<IncomingOfferCard> {
  bool _busy = false;

  Future<void> _respond(bool accept) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      if (widget.onRespond != null) {
        await widget.onRespond!(accept);
      } else {
        await ref
            .read(nodeProvider.notifier)
            .respondOffer(widget.offer, accept);
      }
      if (mounted) setState(() => _busy = false);
    } catch (error) {
      if (!mounted) return;
      setState(() => _busy = false);
      showSparkNotice(context, message: '$error', kind: SparkNoticeKind.error);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final palette = SparkPalette.of(context);
    final text = Theme.of(context).textTheme;
    final offer = widget.offer;
    final status = ref.watch(nodeProvider).snapshot.status;
    final androidFolder = ref.watch(receiveFolderProvider);
    final destination = Platform.isAndroid
        ? androidFolder
        : (status?.receiveDir.isNotEmpty ?? false)
        ? status!.receiveDir
        : kDesktopReceiveFolderLabel;

    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 460;
        final copy = Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: SparkSizes.iconTileMd,
              height: SparkSizes.iconTileMd,
              decoration: BoxDecoration(
                color: palette.brandSoft,
                borderRadius: BorderRadius.circular(SparkRadii.md),
              ),
              child: Icon(
                Icons.download_rounded,
                color: palette.accentText,
                size: SparkSizes.iconMd,
              ),
            ),
            const SizedBox(width: SparkSpacing.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    l10n.incomingRequest,
                    style: text.labelSmall?.copyWith(
                      color: palette.textTertiary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    offer.name,
                    style: text.titleSmall,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    l10n.incomingItems(offer.items, formatBytes(offer.bytes)),
                    style: text.bodySmall?.copyWith(
                      color: palette.textSecondary,
                    ),
                  ),
                  const SizedBox(height: SparkSpacing.xs),
                  Text(
                    '${l10n.savedTo}: $destination',
                    style: SparkType.mono(
                      size: 10.5,
                      color: palette.textTertiary,
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  if (offer.scanning) ...[
                    const SizedBox(height: SparkSpacing.sm),
                    Row(
                      children: [
                        const SizedBox(
                          width: SparkSizes.progressSm,
                          height: SparkSizes.progressSm,
                          child: CircularProgressIndicator(strokeWidth: 1.8),
                        ),
                        const SizedBox(width: SparkSpacing.sm),
                        Expanded(
                          child: Text(
                            l10n.scanningFiles,
                            style: text.labelSmall?.copyWith(
                              color: palette.textTertiary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ],
        );

        final actions = Wrap(
          spacing: SparkSpacing.sm,
          runSpacing: SparkSpacing.xs,
          alignment: WrapAlignment.end,
          children: [
            OutlinedButton(
              onPressed: _busy ? null : () => _respond(false),
              child: Text(l10n.reject),
            ),
            FilledButton.icon(
              onPressed: _busy ? null : () => _respond(true),
              icon: _busy
                  ? const SizedBox(
                      width: SparkSizes.progress,
                      height: SparkSizes.progress,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.download_rounded, size: SparkSizes.iconMd),
              label: Text(l10n.accept),
            ),
          ],
        );

        return ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: SparkSizes.offerMax),
          child: SparkCard(
            liftOnHover: false,
            radius: SparkRadii.xl,
            borderColor: palette.borderStrong,
            padding: EdgeInsets.all(
              SparkSpacing.cardPadding(constraints.maxWidth),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        l10n.incomingFrom(
                          offer.peerName.isEmpty
                              ? l10n.sessionActive
                              : offer.peerName,
                        ),
                        style: text.labelSmall?.copyWith(
                          color: palette.accentText,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: SparkSpacing.sm),
                    Icon(
                      Icons.lock_outline_rounded,
                      size: SparkSizes.iconSm,
                      color: palette.textTertiary,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      l10n.waitingConsent,
                      style: text.labelSmall?.copyWith(
                        color: palette.textTertiary,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: SparkSpacing.sm),
                copy,
                const SizedBox(height: SparkSpacing.md),
                if (compact)
                  Align(alignment: Alignment.centerRight, child: actions)
                else
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [actions],
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}
