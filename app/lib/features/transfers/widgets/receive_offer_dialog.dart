import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sparkdrop/core/bridge/models.dart';
import 'package:sparkdrop/core/state/node_state.dart';
import 'package:sparkdrop/core/theme/tokens.dart';
import 'package:sparkdrop/core/utils/formatters.dart';
import 'package:sparkdrop/core/widgets/spark_card.dart';
import 'package:sparkdrop/core/widgets/spark_notice.dart';
import 'package:sparkdrop/l10n/generated/app_localizations.dart';

/// Prompts the user before accepting an incoming offer.
class ReceiveOfferDialog extends ConsumerStatefulWidget {
  const ReceiveOfferDialog({super.key, required this.offer});

  final IncomingOffer offer;

  static Future<bool> show(BuildContext context, IncomingOffer offer) async {
    final result = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) => ReceiveOfferDialog(offer: offer),
    );
    return result ?? false;
  }

  @override
  ConsumerState<ReceiveOfferDialog> createState() => _ReceiveOfferDialogState();
}

class _ReceiveOfferDialogState extends ConsumerState<ReceiveOfferDialog> {
  bool _busy = false;

  Future<void> _respond(bool accept) async {
    setState(() => _busy = true);
    try {
      await ref.read(nodeProvider.notifier).respondOffer(widget.offer, accept);
      if (mounted) Navigator.of(context).pop(accept);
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
    final status = ref.watch(nodeProvider).snapshot.status;
    final conflict = switch (status?.conflict) {
      'overwrite' => l10n.conflictOverwrite,
      'skip' => l10n.conflictSkip,
      _ => l10n.conflictRename,
    };

    return AlertDialog(
      title: Row(
        children: [
          Icon(Icons.download_rounded, color: palette.accentText),
          const SizedBox(width: SparkSpacing.sm),
          Expanded(child: Text(l10n.incomingTitle)),
        ],
      ),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 430),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (widget.offer.peerName.isNotEmpty) ...[
                Text(
                  l10n.incomingFrom(widget.offer.peerName),
                  style: text.labelMedium?.copyWith(
                    color: palette.textSecondary,
                  ),
                ),
                const SizedBox(height: SparkSpacing.xs),
              ],
              Text(
                widget.offer.name,
                style: text.titleMedium,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: SparkSpacing.xs),
              Text(
                l10n.incomingItems(
                  widget.offer.items,
                  formatBytes(widget.offer.bytes),
                ),
                style: text.bodySmall?.copyWith(color: palette.textSecondary),
              ),
              if (widget.offer.scanning) ...[
                const SizedBox(height: SparkSpacing.sm),
                Row(
                  children: [
                    const SizedBox(
                      width: 12,
                      height: 12,
                      child: CircularProgressIndicator(strokeWidth: 2),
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
              const SizedBox(height: SparkSpacing.lg),
              SparkCard(
                padding: const EdgeInsets.all(SparkSpacing.md),
                liftOnHover: false,
                child: Column(
                  children: [
                    _InfoRow(
                      label: l10n.savedTo,
                      value: status?.receiveDir ?? '—',
                    ),
                    const SizedBox(height: SparkSpacing.sm),
                    _InfoRow(label: l10n.conflictPolicy, value: conflict),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => _respond(false),
          child: Text(l10n.reject),
        ),
        FilledButton.icon(
          onPressed: _busy ? null : () => _respond(true),
          icon: const Icon(Icons.download_rounded, size: 18),
          label: Text(l10n.accept),
        ),
        if (_busy)
          const Padding(
            padding: EdgeInsets.only(left: SparkSpacing.sm),
            child: SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
          ),
      ],
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final palette = SparkPalette.of(context);
    final text = Theme.of(context).textTheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 110,
          child: Text(
            label,
            style: text.labelSmall?.copyWith(color: palette.textTertiary),
          ),
        ),
        Expanded(
          child: Text(
            value,
            style: SparkType.mono(size: 11, color: palette.textSecondary),
            textAlign: TextAlign.right,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }
}
