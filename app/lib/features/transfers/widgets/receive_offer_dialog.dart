import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:meshgate/core/bridge/models.dart';
import 'package:meshgate/core/state/node_state.dart';
import 'package:meshgate/core/theme/tokens.dart';
import 'package:meshgate/core/utils/formatters.dart';
import 'package:meshgate/core/widgets/mesh_card.dart';
import 'package:meshgate/l10n/generated/app_localizations.dart';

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
  ConsumerState<ReceiveOfferDialog> createState() =>
      _ReceiveOfferDialogState();
}

class _ReceiveOfferDialogState extends ConsumerState<ReceiveOfferDialog> {
  bool _busy = false;

  Future<void> _respond(bool accept) async {
    setState(() => _busy = true);
    try {
      await ref
          .read(nodeProvider.notifier)
          .respondOffer(widget.offer, accept);
      if (mounted) Navigator.of(context).pop(accept);
    } catch (error) {
      if (!mounted) return;
      setState(() => _busy = false);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('$error'), width: 520));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final palette = MeshPalette.of(context);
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
          const SizedBox(width: MeshSpacing.sm),
          Expanded(child: Text(l10n.incomingTitle)),
        ],
      ),
      content: SizedBox(
        width: 430,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.offer.name,
              style: text.titleMedium,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: MeshSpacing.xs),
            Text(
              l10n.incomingItems(
                widget.offer.items,
                formatBytes(widget.offer.bytes),
              ),
              style: text.bodySmall?.copyWith(color: palette.textSecondary),
            ),
            if (widget.offer.scanning) ...[
              const SizedBox(height: MeshSpacing.sm),
              Row(
                children: [
                  const SizedBox(
                    width: 12,
                    height: 12,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  const SizedBox(width: MeshSpacing.sm),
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
            const SizedBox(height: MeshSpacing.lg),
            MeshCard(
              padding: const EdgeInsets.all(MeshSpacing.md),
              liftOnHover: false,
              child: Column(
                children: [
                  _InfoRow(
                    label: l10n.savedTo,
                    value: status?.receiveDir ?? '—',
                  ),
                  const SizedBox(height: MeshSpacing.sm),
                  _InfoRow(label: l10n.conflictPolicy, value: conflict),
                ],
              ),
            ),
          ],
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
            padding: EdgeInsets.only(left: MeshSpacing.sm),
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
    final palette = MeshPalette.of(context);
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
            style: MeshType.mono(
              size: 11,
              color: palette.textSecondary,
            ),
            textAlign: TextAlign.right,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }
}
