import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:sparkdrop/core/bridge/models.dart';
import 'package:sparkdrop/core/state/node_state.dart';
import 'package:sparkdrop/core/theme/tokens.dart';
import 'package:sparkdrop/core/widgets/link_badge.dart';
import 'package:sparkdrop/features/devices/widgets/qr_scanner_page.dart';
import 'package:sparkdrop/l10n/generated/app_localizations.dart';

enum PairMode { receive, send }

/// Two-way pairing flow backed by the Rust node.
///
/// `receive` shows this device's PIN and QR link; `send` accepts the other
/// device's PIN or QR link. Both modes stay one tap apart so the user can
/// switch direction at any point before the SAS confirmation. The SAS
/// confirmation appears as soon as the node reports it, and the dialog closes
/// once trust is stored.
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
  final _pinFocus = FocusNode();
  late PairMode _mode = widget.initialMode;
  String? _receiveKind;
  bool _busy = false;
  bool _successScheduled = false;
  String? _localError;

  @override
  void initState() {
    super.initState();
    _receiveKind = widget.initialKind;
    if (widget.initialAddress != null) {
      _address.text = widget.initialAddress!;
    }
    _busy = _mode == PairMode.receive;
    if (_mode == PairMode.receive) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => unawaited(_startReceive(alreadyBusy: true)),
      );
    }
  }

  @override
  void dispose() {
    _address.dispose();
    _pin.dispose();
    _pinFocus.dispose();
    super.dispose();
  }

  Future<void> _startReceive({bool alreadyBusy = false}) async {
    if (mounted && !alreadyBusy) {
      setState(() {
        _busy = true;
        _localError = null;
      });
    }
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
    if (_busy) return;
    final next = kind == 'auto' ? null : kind;
    if (_receiveKind == next) return;
    setState(() {
      _receiveKind = next;
      _busy = true;
      _localError = null;
    });
    try {
      await ref.read(nodeProvider.notifier).cancelPairing();
    } catch (_) {
      // Starting a fresh ticket below overwrites any stale pairing state.
    }
    if (!mounted) return;
    await _startReceive(alreadyBusy: true);
  }

  Future<void> _switchMode(PairMode mode) async {
    if (_busy) return;
    final pairing = ref.read(nodeProvider).snapshot.pairing;
    if (mode == _mode) {
      if (mode == PairMode.send) return;
      if (pairing != null && !pairing.failed && !pairing.succeeded) return;
    }
    setState(() {
      _mode = mode;
      _localError = null;
      _busy = true;
    });
    try {
      if (pairing != null) {
        await ref.read(nodeProvider.notifier).cancelPairing();
      }
    } catch (_) {
      // The next receive ticket replaces the pairing state anyway.
    }
    if (!mounted) return;
    if (mode == PairMode.receive) {
      await _startReceive(alreadyBusy: true);
    } else {
      setState(() => _busy = false);
    }
  }

  Future<void> _startSend({String? qr}) async {
    final l10n = AppLocalizations.of(context);
    final address = _address.text.trim();
    final pin = _pin.text.trim();
    final link = qr?.trim() ?? '';
    if (link.isEmpty && address.isEmpty) {
      setState(() => _localError = l10n.pairNeedTarget);
      return;
    }
    if (link.isEmpty && !RegExp(r'^\d{6}$').hasMatch(pin)) {
      setState(() => _localError = l10n.pairPinInvalid);
      return;
    }
    setState(() {
      _busy = true;
      _localError = null;
    });
    try {
      await ref
          .read(nodeProvider.notifier)
          .startPairSend(
            address: link.isEmpty && address.isNotEmpty ? address : null,
            pin: link.isEmpty && pin.isNotEmpty ? pin : null,
            qr: link.isEmpty ? null : link,
          );
    } catch (error) {
      if (mounted) setState(() => _localError = error.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _close({bool result = false}) async {
    try {
      await ref.read(nodeProvider.notifier).cancelPairing();
    } catch (_) {
      // Closing the dialog must succeed even if the node is restarting.
    }
    if (mounted) Navigator.of(context).pop(result);
  }

  Future<void> _finishSuccess() async {
    try {
      await ref.read(nodeProvider.notifier).cancelPairing();
    } catch (_) {
      // Trust is already stored; closing is still safe.
    }
    if (mounted) Navigator.of(context).pop(true);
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
      await _startSend(qr: value);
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
    await _startSend(qr: text);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final palette = SparkPalette.of(context);
    final text = Theme.of(context).textTheme;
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
      if (next == null || !next.succeeded || _busy || _successScheduled) {
        return;
      }
      _successScheduled = true;
      Future<void>.delayed(const Duration(milliseconds: 900), () {
        if (mounted) unawaited(_finishSuccess());
      });
    });

    final succeeded = pairing?.succeeded ?? false;
    final needsSas = pairing?.needsSas ?? false;
    final failed = pairing?.failed ?? false;
    final active =
        pairing != null && !failed && !succeeded && !needsSas && !_busy;
    final showModes = !succeeded && !needsSas;
    final errorText =
        _localError ??
        (failed && pairing?.error != null ? pairing!.error : null);

    return AlertDialog(
      title: Text(l10n.pairTitle),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: SparkSizes.dialogMax),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (showModes) ...[
                _ModeChoice(
                  mode: _mode,
                  enabled: !_busy,
                  onChanged: _switchMode,
                  receiveLabel: l10n.pairShowCode,
                  sendLabel: l10n.pairEnterCode,
                ),
                const SizedBox(height: SparkSpacing.md),
              ],
              if (succeeded)
                _SuccessBody(label: l10n.pairSuccess(pairing?.peerName ?? ''))
              else if (needsSas)
                _sasBody(l10n, pairing!)
              else if (_busy)
                const Center(
                  child: Padding(
                    padding: EdgeInsets.all(SparkSpacing.xl),
                    child: CircularProgressIndicator(),
                  ),
                )
              else if (active)
                _pairingBody(l10n, pairing)
              else if (_mode == PairMode.receive)
                _receiveIntro(l10n)
              else
                _sendForm(l10n, nearby),
              if (errorText != null) ...[
                const SizedBox(height: SparkSpacing.md),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(SparkSpacing.sm),
                  decoration: BoxDecoration(
                    color: palette.danger.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(SparkRadii.sm),
                    border: Border.all(
                      color: palette.danger.withValues(alpha: 0.3),
                    ),
                  ),
                  child: Text(
                    errorText,
                    style: text.bodySmall?.copyWith(color: palette.danger),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => _close(result: succeeded),
          child: Text(succeeded ? l10n.commonClose : l10n.cancel),
        ),
        if (!succeeded && !needsSas && !_busy && _mode == PairMode.receive)
          FilledButton(
            onPressed: _startReceive,
            child: Text(l10n.pairTryAgain),
          ),
        if (!succeeded && !needsSas && _mode == PairMode.send)
          FilledButton(
            onPressed: _busy ? null : _startSend,
            child: Text(l10n.pairAction),
          ),
        if (needsSas) ...[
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

  Widget _receiveIntro(AppLocalizations l10n) {
    final text = Theme.of(context).textTheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(
          Icons.qr_code_2_rounded,
          size: SparkSizes.iconLg,
          color: SparkPalette.of(context).accentText,
        ),
        const SizedBox(width: SparkSpacing.sm),
        Expanded(child: Text(l10n.pairReceiveSteps, style: text.bodySmall)),
      ],
    );
  }

  Widget _sendForm(AppLocalizations l10n, List<PeerDevice> nearby) {
    final text = Theme.of(context).textTheme;
    final palette = SparkPalette.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(l10n.pairSendSteps, style: text.bodySmall),
        const SizedBox(height: SparkSpacing.md),
        if (_cameraScanSupported) ...[
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: _busy ? null : _scanQr,
              icon: const Icon(
                Icons.qr_code_scanner_rounded,
                size: SparkSizes.iconMd,
              ),
              label: Text(l10n.pairScanQrAction),
            ),
          ),
          const SizedBox(height: SparkSpacing.xs),
          Center(
            child: TextButton.icon(
              onPressed: _busy ? null : _pasteLink,
              icon: const Icon(
                Icons.content_paste_rounded,
                size: SparkSizes.iconSm,
              ),
              label: Text(l10n.pairPasteLink),
            ),
          ),
        ] else ...[
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: _busy ? null : _pasteLink,
              icon: const Icon(
                Icons.content_paste_rounded,
                size: SparkSizes.iconMd,
              ),
              label: Text(l10n.pairPasteLink),
            ),
          ),
          const SizedBox(height: SparkSpacing.xs),
          Text(l10n.pairQrHint, style: text.labelSmall),
        ],
        const SizedBox(height: SparkSpacing.md),
        _OrDivider(label: l10n.pairOr),
        const SizedBox(height: SparkSpacing.md),
        Row(
          children: [
            Icon(
              Icons.devices_other_rounded,
              size: SparkSizes.iconSm,
              color: palette.textSecondary,
            ),
            const SizedBox(width: SparkSpacing.xs),
            Text(
              l10n.pairNearbyDevices,
              style: text.labelMedium?.copyWith(color: palette.textSecondary),
            ),
          ],
        ),
        const SizedBox(height: SparkSpacing.xs),
        if (nearby.isEmpty)
          Text(
            l10n.pairNoNearby,
            style: text.labelSmall?.copyWith(color: palette.textTertiary),
          )
        else ...[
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
                  avatar: Icon(peer.icon, size: SparkSizes.iconSm),
                  label: Text(peer.name),
                  onPressed: _busy
                      ? null
                      : () {
                          setState(() {
                            _address.text = peer.address ?? '';
                            _localError = null;
                          });
                          _pinFocus.requestFocus();
                        },
                ),
            ],
          ),
        ],
        const SizedBox(height: SparkSpacing.lg),
        Text(
          l10n.pairManualEntry,
          style: text.labelMedium?.copyWith(color: palette.textSecondary),
        ),
        const SizedBox(height: SparkSpacing.sm),
        TextField(
          controller: _address,
          enabled: !_busy,
          onChanged: (_) {
            if (_localError != null) setState(() => _localError = null);
          },
          decoration: InputDecoration(
            labelText: l10n.pairAddress,
            hintText: '192.168.1.24',
            helperText: l10n.pairAddressHint,
            helperMaxLines: 2,
            prefixIcon: const Icon(Icons.lan_outlined, size: SparkSizes.iconMd),
          ),
        ),
        const SizedBox(height: SparkSpacing.md),
        TextField(
          controller: _pin,
          focusNode: _pinFocus,
          enabled: !_busy,
          maxLength: 6,
          keyboardType: TextInputType.number,
          textAlign: TextAlign.center,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          onChanged: (_) {
            if (_localError != null) setState(() => _localError = null);
          },
          style: SparkType.mono(
            size: SparkSizes.pairCodeInput,
            weight: 600,
            color: palette.textPrimary,
          ),
          decoration: InputDecoration(
            counterText: '',
            hintText: '••••••',
            labelText: l10n.pairCodeLabel,
          ),
        ),
      ],
    );
  }

  Widget _sasBody(AppLocalizations l10n, PairingState pairing) {
    final palette = SparkPalette.of(context);
    final text = Theme.of(context).textTheme;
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
              size: SparkSizes.sasDisplay,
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

  Widget _pairingBody(AppLocalizations l10n, PairingState pairing) {
    final palette = SparkPalette.of(context);
    final text = Theme.of(context).textTheme;
    if (pairing.mode == 'receive') {
      return Column(
        children: [
          if (pairing.qr != null)
            Container(
              padding: const EdgeInsets.all(SparkSpacing.sm),
              decoration: BoxDecoration(
                color: palette.qrSurface,
                borderRadius: BorderRadius.circular(SparkRadii.lg),
                border: Border.all(color: palette.border),
              ),
              child: SizedBox.square(
                dimension: SparkSizes.qrPreview,
                child: QrImageView(
                  data: pairing.qr!,
                  size: SparkSizes.qrPreview,
                  backgroundColor: palette.qrSurface,
                  padding: EdgeInsets.zero,
                  eyeStyle: QrEyeStyle(
                    eyeShape: QrEyeShape.square,
                    color: palette.qrInk,
                  ),
                  dataModuleStyle: QrDataModuleStyle(
                    dataModuleShape: QrDataModuleShape.square,
                    color: palette.qrInk,
                  ),
                ),
              ),
            ),
          const SizedBox(height: SparkSpacing.md),
          Text(l10n.pairReceiveHint, style: text.bodySmall),
          const SizedBox(height: SparkSpacing.md),
          Text(l10n.pairPinTitle, style: text.labelMedium),
          const SizedBox(height: SparkSpacing.xs),
          Text(
            pairing.pin ?? '••••••',
            style: SparkType.mono(
              size: SparkSizes.pinDisplay,
              weight: 700,
              color: palette.textPrimary,
            ),
          ),
          const SizedBox(height: SparkSpacing.xs),
          if (pairing.address != null)
            Text(
              pairing.address!,
              style: SparkType.mono(color: palette.textTertiary),
            ),
          const SizedBox(height: SparkSpacing.md),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const SizedBox(
                width: SparkSizes.progressSm,
                height: SparkSizes.progressSm,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
              const SizedBox(width: SparkSpacing.xs),
              Text(l10n.pairWaiting, style: text.bodySmall),
            ],
          ),
          const SizedBox(height: SparkSpacing.md),
          _ReceiveLinkChoice(
            selected: _receiveKind,
            enabled: !_busy,
            onSelected: _pickReceiveKind,
          ),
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
            style: SparkType.mono(color: palette.textTertiary),
          ),
        ],
      ],
    );
  }
}

class _SuccessBody extends StatelessWidget {
  const _SuccessBody({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final palette = SparkPalette.of(context);
    return Row(
      children: [
        Icon(Icons.verified_user_rounded, color: palette.success),
        const SizedBox(width: SparkSpacing.sm),
        Expanded(
          child: Text(label, style: Theme.of(context).textTheme.bodyMedium),
        ),
      ],
    );
  }
}

class _OrDivider extends StatelessWidget {
  const _OrDivider({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final palette = SparkPalette.of(context);
    final text = Theme.of(context).textTheme;
    return Row(
      children: [
        Expanded(child: Divider(color: palette.border)),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: SparkSpacing.sm),
          child: Text(
            label,
            style: text.labelSmall?.copyWith(color: palette.textTertiary),
          ),
        ),
        Expanded(child: Divider(color: palette.border)),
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
                avatar: Icon(linkKindIcon(kind), size: SparkSizes.iconSm),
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
    required this.enabled,
    required this.onChanged,
    required this.receiveLabel,
    required this.sendLabel,
  });

  final PairMode mode;
  final bool enabled;
  final ValueChanged<PairMode> onChanged;
  final String receiveLabel;
  final String sendLabel;

  @override
  Widget build(BuildContext context) {
    final palette = SparkPalette.of(context);
    final text = Theme.of(context).textTheme;
    Widget option(PairMode value, IconData icon, String label) {
      final selected = value == mode;
      return Expanded(
        child: Semantics(
          button: true,
          selected: selected,
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              borderRadius: BorderRadius.circular(SparkRadii.md),
              onTap: enabled ? () => onChanged(value) : null,
              child: AnimatedContainer(
                duration: SparkMotion.fast,
                curve: SparkMotion.standard,
                padding: const EdgeInsets.symmetric(
                  horizontal: SparkSpacing.sm,
                  vertical: SparkSpacing.md,
                ),
                decoration: BoxDecoration(
                  color: selected ? palette.brandSoft : palette.surfaceSunken,
                  borderRadius: BorderRadius.circular(SparkRadii.md),
                  border: Border.all(
                    color: selected
                        ? palette.accent.withValues(alpha: 0.5)
                        : palette.border,
                  ),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      icon,
                      size: SparkSizes.iconMd,
                      color: selected
                          ? palette.accentText
                          : palette.textSecondary,
                    ),
                    const SizedBox(height: SparkSpacing.xs),
                    Text(
                      label,
                      textAlign: TextAlign.center,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: text.labelMedium?.copyWith(
                        color: selected
                            ? palette.accentText
                            : palette.textSecondary,
                        fontVariations: [
                          FontVariation('wght', selected ? 600 : 500),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          option(PairMode.receive, Icons.qr_code_2_rounded, receiveLabel),
          const SizedBox(width: SparkSpacing.sm),
          option(PairMode.send, Icons.keyboard_rounded, sendLabel),
        ],
      ),
    );
  }
}
