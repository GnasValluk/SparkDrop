import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sparkdrop/core/bridge/models.dart';
import 'package:sparkdrop/core/state/node_state.dart';
import 'package:sparkdrop/core/theme/tokens.dart';
import 'package:sparkdrop/core/widgets/link_badge.dart';
import 'package:sparkdrop/core/widgets/spark_card.dart';
import 'package:sparkdrop/features/devices/widgets/qr_scanner_page.dart';
import 'package:sparkdrop/l10n/generated/app_localizations.dart';
import 'package:qr_flutter/qr_flutter.dart';

enum PairMode { receive, send }

/// Two-way pairing flow backed by the Rust node.
///
/// `receive` shows this device's PIN and QR link; `send` accepts the other
/// device's PIN or QR link. The SAS confirmation appears as soon as the node
/// reports it, and the dialog closes once trust is stored.
class PairDeviceDialog extends ConsumerStatefulWidget {
  const PairDeviceDialog({
    super.key,
    this.initialMode = PairMode.receive,
    this.initialAddress,
    this.initialKind,
  });

  final PairMode initialMode;
  final String? initialAddress;

  /// Link the receiving side should advertise (`wifi`, `usb`, `hotspot`,
  /// `wifi_direct`). Null lets the node choose its best current interface.
  final String? initialKind;

  static Future<bool> show(
    BuildContext context, {
    PairMode initialMode = PairMode.receive,
    String? initialAddress,
    String? initialKind,
  }) async {
    final result = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) => PairDeviceDialog(
        initialMode: initialMode,
        initialAddress: initialAddress,
        initialKind: initialKind,
      ),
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
  String? _receiveKind;
  bool _started = false;
  bool _busy = false;
  String? _localError;

  @override
  void initState() {
    super.initState();
    _receiveKind = widget.initialKind;
    if (widget.initialAddress != null) {
      _address.text = widget.initialAddress!;
    }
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
      await ref
          .read(nodeProvider.notifier)
          .startPairReceive(kind: _receiveKind);
    } catch (error) {
      if (mounted) setState(() => _localError = error.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Restart the receive ticket so the QR/address uses another interface.
  Future<void> _pickReceiveKind(String kind) async {
    final next = kind == 'auto' ? null : kind;
    if (_receiveKind == next) return;
    setState(() => _receiveKind = next);
    await ref.read(nodeProvider.notifier).cancelPairing();
    await _startReceive();
  }

  Future<void> _startSend() async {
    final l10n = AppLocalizations.of(context);
    final address = _address.text.trim();
    final pin = _pin.text.trim();
    final qr = _qr.text.trim();
    if (qr.isEmpty && address.isEmpty) {
      setState(() => _localError = l10n.pairNeedTarget);
      return;
    }
    if (qr.isEmpty && !RegExp(r'^\d{6}$').hasMatch(pin)) {
      setState(() => _localError = l10n.pairPinInvalid);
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

  bool get _cameraScanSupported {
    if (kIsWeb) return false;
    return defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS ||
        defaultTargetPlatform == TargetPlatform.macOS;
  }

  Future<void> _scanQr() async {
    final l10n = AppLocalizations.of(context);
    if (!_cameraScanSupported) {
      setState(() => _localError = l10n.pairCameraUnavailable);
      return;
    }
    try {
      final value = await QrScannerPage.show(context);
      if (value == null || !mounted) return;
      _qr.text = value;
      await _startSend();
    } catch (error) {
      if (mounted) setState(() => _localError = '$error');
    }
  }

  Future<void> _pasteLink() async {
    final l10n = AppLocalizations.of(context);
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text?.trim() ?? '';
    if (!mounted) return;
    if (!text.startsWith('sparkdrop://pair')) {
      setState(
        () => _localError = text.isEmpty
            ? l10n.pairLinkMissing
            : l10n.pairQrInvalid,
      );
      return;
    }
    _qr.text = text;
    await _startSend();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final pairing = ref.watch(
      nodeProvider.select((state) => state.snapshot.pairing),
    );
    final nearby = ref
        .watch(nodeProvider.select((state) => state.snapshot.peers))
        .where((peer) => peer.online && peer.address != null)
        .toList(growable: false);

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
                _sendForm(l10n, nearby)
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

  Widget _sendForm(AppLocalizations l10n, List<PeerDevice> nearby) {
    final text = Theme.of(context).textTheme;
    final palette = SparkPalette.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(l10n.pairBody, style: text.bodySmall),
        const SizedBox(height: SparkSpacing.lg),
        Row(
          children: [
            if (_cameraScanSupported) ...[
              Expanded(
                child: FilledButton.tonalIcon(
                  onPressed: _busy ? null : _scanQr,
                  icon: const Icon(Icons.qr_code_scanner_rounded, size: 18),
                  label: Text(l10n.pairScanQrAction),
                ),
              ),
              const SizedBox(width: SparkSpacing.sm),
            ],
            Expanded(
              child: OutlinedButton.icon(
                onPressed: _busy ? null : _pasteLink,
                icon: const Icon(Icons.content_paste_rounded, size: 18),
                label: Text(l10n.pairPasteLink),
              ),
            ),
          ],
        ),
        const SizedBox(height: SparkSpacing.lg),
        if (nearby.isNotEmpty) ...[
          Text(
            l10n.pairNearbyDevices,
            style: text.labelMedium?.copyWith(color: palette.textSecondary),
          ),
          const SizedBox(height: SparkSpacing.xs),
          Text(
            l10n.pairNearbyHint,
            style: text.labelSmall?.copyWith(color: palette.textTertiary),
          ),
          const SizedBox(height: SparkSpacing.sm),
          Wrap(
            spacing: SparkSpacing.sm,
            runSpacing: SparkSpacing.xs,
            children: [
              for (final peer in nearby)
                ActionChip(
                  avatar: Icon(peer.icon, size: 16),
                  label: Text(peer.name),
                  onPressed: _busy
                      ? null
                      : () {
                          setState(() {
                            _address.text = peer.address ?? '';
                            _qr.clear();
                            _localError = null;
                          });
                        },
                ),
            ],
          ),
          const SizedBox(height: SparkSpacing.lg),
        ],
        TextField(
          controller: _address,
          onChanged: (_) {
            if (_qr.text.isNotEmpty) _qr.clear();
          },
          decoration: InputDecoration(
            labelText: l10n.pairAddress,
            hintText: '192.168.1.24',
            helperText: l10n.pairAddressHint,
            helperMaxLines: 2,
            prefixIcon: const Icon(Icons.lan_outlined, size: 18),
          ),
        ),
        const SizedBox(height: SparkSpacing.md),
        TextField(
          controller: _pin,
          maxLength: 6,
          keyboardType: TextInputType.number,
          textAlign: TextAlign.center,
          onChanged: (_) {
            if (_qr.text.isNotEmpty) _qr.clear();
          },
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
        Text(l10n.pairQrHint, style: text.labelSmall),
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
          _ReceiveLinkChoice(
            selected: _receiveKind,
            enabled: !_busy,
            onSelected: _pickReceiveKind,
          ),
          const SizedBox(height: SparkSpacing.md),
          if (pairing.qr != null)
            SparkCard(
              padding: const EdgeInsets.all(SparkSpacing.md),
              liftOnHover: false,
              // QrImageView uses a LayoutBuilder, which cannot answer the
              // intrinsic-width query AlertDialog performs. Sizing it here
              // keeps the dialog layoutable while the QR still fills 190 px.
              child: SizedBox.square(
                dimension: 190,
                child: QrImageView(
                  data: pairing.qr!,
                  size: 190,
                  backgroundColor: Colors.white,
                  padding: EdgeInsets.zero,
                ),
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

class _ReceiveLinkChoice extends StatelessWidget {
  const _ReceiveLinkChoice({
    required this.selected,
    required this.enabled,
    required this.onSelected,
  });

  final String? selected;
  final bool enabled;
  final ValueChanged<String> onSelected;

  static const _kinds = ['wifi', 'usb', 'hotspot', 'wifi_direct'];

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final palette = SparkPalette.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          l10n.connectionShareVia,
          style: Theme.of(
            context,
          ).textTheme.labelSmall?.copyWith(color: palette.textTertiary),
        ),
        const SizedBox(height: SparkSpacing.xs),
        Wrap(
          spacing: SparkSpacing.xs,
          runSpacing: SparkSpacing.xs,
          children: [
            ChoiceChip(
              label: Text(l10n.routeAuto),
              selected: selected == null,
              onSelected: enabled ? (_) => onSelected('auto') : null,
            ),
            for (final kind in _kinds)
              ChoiceChip(
                avatar: Icon(linkKindIcon(kind), size: 15),
                label: Text(linkKindLabel(l10n, kind)),
                selected: selected == kind,
                onSelected: enabled ? (_) => onSelected(kind) : null,
              ),
          ],
        ),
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
