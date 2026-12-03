import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sparkdrop/core/bridge/models.dart';
import 'package:sparkdrop/core/state/node_state.dart';
import 'package:sparkdrop/core/theme/tokens.dart';
import 'package:sparkdrop/core/widgets/spark_card.dart';
import 'package:sparkdrop/l10n/generated/app_localizations.dart';
import 'package:qr_flutter/qr_flutter.dart';

enum PairMode { receive, send }

/// Two-way pairing flow backed by the Rust node.
///
/// `receive` shows this device's PIN and QR link; `send` accepts the other
/// device's PIN or QR link. The SAS confirmation appears as soon as the node
/// reports it, and the dialog closes once trust is stored.
class PairDeviceDialog extends ConsumerStatefulWidget {
  const PairDeviceDialog({super.key, this.initialMode = PairMode.receive});

  final PairMode initialMode;

  static Future<bool> show(
    BuildContext context, {
    PairMode initialMode = PairMode.receive,
  }) async {
    final result = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) => PairDeviceDialog(initialMode: initialMode),
    );
    return result ?? false;
  }

  @override
  ConsumerState<PairDeviceDialog> createState() => _PairDeviceDialogState();
}

class _PairDeviceDialogState extends ConsumerState<PairDeviceDialog> {
  final _address = TextEditingController();
  final _pin = TextEditingController();
  final _qr = TextEditingController();
  late PairMode _mode = widget.initialMode;
  bool _started = false;
  bool _busy = false;
  String? _localError;

  @override
  void initState() {
    super.initState();
    if (_mode == PairMode.receive) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _startReceive());
    }
  }

  @override
  void dispose() {
    _address.dispose();
    _pin.dispose();
    _qr.dispose();
    super.dispose();
  }

  Future<void> _startReceive() async {
    setState(() {
      _busy = true;
      _localError = null;
      _started = true;
    });
    try {
      await ref.read(nodeProvider.notifier).startPairReceive();
    } catch (error) {
      if (mounted) setState(() => _localError = error.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _startSend() async {
    final address = _address.text.trim();
    final pin = _pin.text.trim();
    final qr = _qr.text.trim();
    if (qr.isEmpty && address.isEmpty) {
      setState(() => _localError = 'Enter an address or a QR link.');
      return;
    }
    if (qr.isEmpty && !RegExp(r'^\d{6}$').hasMatch(pin)) {
      setState(() => _localError = 'The PIN must have six digits.');
      return;
    }
    setState(() {
      _busy = true;
      _localError = null;
      _started = true;
    });
    try {
      await ref
          .read(nodeProvider.notifier)
          .startPairSend(
            address: address.isEmpty ? null : address,
            pin: pin.isEmpty ? null : pin,
            qr: qr.isEmpty ? null : qr,
          );
    } catch (error) {
      if (mounted) setState(() => _localError = error.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _close({bool result = false}) async {
    await ref.read(nodeProvider.notifier).cancelPairing();
    if (mounted) Navigator.of(context).pop(result);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final pairing = ref.watch(
      nodeProvider.select((state) => state.snapshot.pairing),
    );

    ref.listen(nodeProvider.select((state) => state.snapshot.pairing), (
      _,
      next,
    ) {
      if (next == null || !next.succeeded || _busy) return;
      Future<void>.delayed(const Duration(milliseconds: 900), () {
        if (!context.mounted) return;
        final navigator = Navigator.of(context);
        if (navigator.canPop()) navigator.pop(true);
      });
    });

    return AlertDialog(
      title: Text(l10n.pairTitle),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 430),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (!_started && pairing == null) ...[
                _ModeChoice(
                  mode: _mode,
                  onChanged: (mode) => setState(() => _mode = mode),
                  receiveLabel: l10n.pairShowCode,
                  sendLabel: l10n.pairEnterCode,
                ),
                const SizedBox(height: SparkSpacing.lg),
              ],
              if (pairing == null && !_started && _mode == PairMode.receive)
                Text(
                  l10n.pairReceiveHint,
                  style: Theme.of(context).textTheme.bodySmall,
                )
              else if (pairing == null && !_started)
                _sendForm(l10n)
              else if (pairing == null)
                const Center(
                  child: Padding(
                    padding: EdgeInsets.all(SparkSpacing.xl),
                    child: CircularProgressIndicator(),
                  ),
                )
              else
                _pairingBody(l10n, pairing),
              if (_localError != null || pairing?.error != null) ...[
                const SizedBox(height: SparkSpacing.md),
                Text(
                  _localError ?? pairing!.error!,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: SparkPalette.of(context).danger,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy
              ? null
              : () => _close(result: pairing?.succeeded ?? false),
          child: Text(
            pairing?.succeeded ?? false ? l10n.commonClose : l10n.cancel,
          ),
        ),
        if (pairing == null && _mode == PairMode.send && !_started)
          FilledButton(
            onPressed: _busy ? null : _startSend,
            child: Text(l10n.pairConfirm),
          ),
        if (pairing?.needsSas ?? false) ...[
          TextButton(
            onPressed: () =>
                ref.read(nodeProvider.notifier).confirmPairing(false),
            child: Text(l10n.pairReject),
          ),
          FilledButton(
            onPressed: () =>
                ref.read(nodeProvider.notifier).confirmPairing(true),
            child: Text(l10n.pairConfirm),
          ),
        ],
      ],
    );
  }

  Widget _sendForm(AppLocalizations l10n) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(l10n.pairBody, style: Theme.of(context).textTheme.bodySmall),
        const SizedBox(height: SparkSpacing.lg),
        TextField(
          controller: _address,
          decoration: InputDecoration(
            labelText: l10n.pairAddress,
            hintText: '192.168.1.24:47200',
            prefixIcon: const Icon(Icons.lan_outlined, size: 18),
          ),
        ),
        const SizedBox(height: SparkSpacing.md),
        TextField(
          controller: _pin,
          maxLength: 6,
          keyboardType: TextInputType.number,
          textAlign: TextAlign.center,
          style: SparkType.mono(size: 24, weight: 600),
          decoration: const InputDecoration(
            counterText: '',
            hintText: '••••••',
            labelText: 'PIN',
          ),
        ),
        const SizedBox(height: SparkSpacing.sm),
        TextField(
          controller: _qr,
          decoration: InputDecoration(
            labelText: l10n.pairScanQr,
            hintText: 'sparkdrop://pair?...',
            prefixIcon: const Icon(Icons.qr_code_2_rounded, size: 18),
          ),
        ),
        const SizedBox(height: SparkSpacing.xs),
        Text(l10n.pairQrHint, style: Theme.of(context).textTheme.labelSmall),
      ],
    );
  }

  Widget _pairingBody(AppLocalizations l10n, PairingState pairing) {
    final palette = SparkPalette.of(context);
    final text = Theme.of(context).textTheme;
    if (pairing.succeeded) {
      return Row(
        children: [
          Icon(Icons.verified_user_rounded, color: palette.success),
          const SizedBox(width: SparkSpacing.sm),
          Expanded(
            child: Text(
              l10n.pairSuccess(pairing.peerName ?? ''),
              style: text.bodyMedium,
            ),
          ),
        ],
      );
    }
    if (pairing.needsSas) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(l10n.pairSasTitle, style: text.titleMedium),
          const SizedBox(height: SparkSpacing.sm),
          Text(l10n.pairSasBody, style: text.bodySmall),
          const SizedBox(height: SparkSpacing.lg),
          Center(
            child: Text(
              pairing.sas ?? '—',
              style: SparkType.mono(
                size: 40,
                weight: 700,
                color: palette.textPrimary,
              ),
            ),
          ),
          const SizedBox(height: SparkSpacing.md),
          Text(
            '${l10n.pairPeer}: ${pairing.peerName ?? pairing.address ?? ''}',
            style: text.bodySmall?.copyWith(color: palette.textTertiary),
          ),
        ],
      );
    }
    if (pairing.failed) {
      return Text(
        pairing.error ?? l10n.pairFailed,
        style: text.bodyMedium?.copyWith(color: palette.danger),
      );
    }
    if (pairing.mode == 'receive') {
      return Column(
        children: [
          if (pairing.qr != null)
            SparkCard(
              padding: const EdgeInsets.all(SparkSpacing.md),
              liftOnHover: false,
              child: QrImageView(
                data: pairing.qr!,
                size: 190,
                backgroundColor: Colors.white,
                padding: EdgeInsets.zero,
              ),
            ),
          const SizedBox(height: SparkSpacing.lg),
          Text(l10n.pairPinTitle, style: text.labelMedium),
          const SizedBox(height: SparkSpacing.xs),
          Text(
            pairing.pin ?? '••••••',
            style: SparkType.mono(
              size: 38,
              weight: 700,
              color: palette.textPrimary,
            ),
          ),
          const SizedBox(height: SparkSpacing.sm),
          Text(
            pairing.address ?? '',
            style: SparkType.mono(size: 11, color: palette.textTertiary),
          ),
          const SizedBox(height: SparkSpacing.md),
          Text(l10n.pairWaiting, style: text.bodySmall),
        ],
      );
    }
    return Column(
      children: [
        const SizedBox(height: SparkSpacing.lg),
        const CircularProgressIndicator(),
        const SizedBox(height: SparkSpacing.lg),
        Text(l10n.pairWaiting, style: text.bodySmall),
        if (pairing.address != null) ...[
          const SizedBox(height: SparkSpacing.xs),
          Text(
            pairing.address!,
            style: SparkType.mono(size: 11, color: palette.textTertiary),
          ),
        ],
      ],
    );
  }
}

class _ModeChoice extends StatelessWidget {
  const _ModeChoice({
    required this.mode,
    required this.onChanged,
    required this.receiveLabel,
    required this.sendLabel,
  });

  final PairMode mode;
  final ValueChanged<PairMode> onChanged;
  final String receiveLabel;
  final String sendLabel;

  @override
  Widget build(BuildContext context) {
    final palette = SparkPalette.of(context);
    return Row(
      children: [
        for (final (value, label) in [
          (PairMode.receive, receiveLabel),
          (PairMode.send, sendLabel),
        ])
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(right: SparkSpacing.sm),
              child: InkWell(
                borderRadius: BorderRadius.circular(SparkRadii.sm),
                onTap: () => onChanged(value),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: SparkSpacing.md,
                    vertical: SparkSpacing.md,
                  ),
                  decoration: BoxDecoration(
                    color: value == mode
                        ? palette.brandSoft
                        : palette.surfaceSunken,
                    borderRadius: BorderRadius.circular(SparkRadii.sm),
                    border: Border.all(
                      color: value == mode
                          ? palette.accent.withValues(alpha: 0.4)
                          : palette.border,
                    ),
                  ),
                  child: Text(
                    label,
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.labelMedium?.copyWith(
                      color: value == mode
                          ? palette.brand
                          : palette.textSecondary,
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
