import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sparkdrop/core/state/node_state.dart';
import 'package:sparkdrop/core/theme/tokens.dart';
import 'package:sparkdrop/features/devices/widgets/pair_dialog.dart'
    show PairMode;
import 'package:sparkdrop/features/watch/widgets/watch_controls.dart';
import 'package:sparkdrop/l10n/generated/app_localizations.dart';

String _groupCode(String value) {
  final clean = value.replaceAll(RegExp(r'\s+'), '');
  if (clean.isEmpty) return '------';
  if (clean.length <= 3) return clean;
  return '${clean.substring(0, 3)} ${clean.substring(3)}';
}

/// Pairing sheet laid out for small and round screens.
///
/// Shows this device's six-digit code on a big readout and, in the other
/// direction, picks a nearby device with a numeric keypad instead of a full
/// keyboard. The SAS confirmation uses two large Reject/Confirm targets.
class WatchPairSheet extends ConsumerStatefulWidget {
  const WatchPairSheet({
    super.key,
    this.initialMode = PairMode.receive,
    this.initialAddress,
  });

  final PairMode initialMode;
  final String? initialAddress;

  static Future<bool> show(
    BuildContext context, {
    PairMode initialMode = PairMode.receive,
    String? initialAddress,
  }) async {
    final result = await showWatchSheet<bool>(
      context,
      builder: (sheetContext) => WatchPairSheet(
        initialMode: initialMode,
        initialAddress: initialAddress,
      ),
    );
    return result ?? false;
  }

  @override
  ConsumerState<WatchPairSheet> createState() => _WatchPairSheetState();
}

class _WatchPairSheetState extends ConsumerState<WatchPairSheet> {
  final _address = TextEditingController();
  late PairMode _mode = widget.initialMode;
  String _pin = '';
  bool _busy = false;
  bool _closing = false;
  String? _localError;

  @override
  void initState() {
    super.initState();
    final initial = widget.initialAddress?.trim() ?? '';
    if (initial.isNotEmpty) _address.text = initial;
    if (_mode == PairMode.receive) {
      _busy = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        unawaited(_startReceive(alreadyBusy: true));
      });
    }
  }

  @override
  void dispose() {
    _address.dispose();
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
      await ref.read(nodeProvider.notifier).startPairReceive();
    } catch (error) {
      if (mounted) setState(() => _localError = error.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _switchMode() async {
    if (_busy || _closing) return;
    final next = _mode == PairMode.receive ? PairMode.send : PairMode.receive;
    setState(() {
      _mode = next;
      _localError = null;
      _busy = true;
    });
    try {
      if (ref.read(nodeProvider).snapshot.pairing != null) {
        await ref.read(nodeProvider.notifier).cancelPairing();
      }
    } catch (_) {
      // Starting a fresh receive ticket or sending a request will overwrite it.
    }
    if (!mounted) return;
    if (next == PairMode.receive) {
      await _startReceive(alreadyBusy: true);
    } else {
      setState(() => _busy = false);
    }
  }

  Future<void> _startSend() async {
    final l10n = AppLocalizations.of(context);
    final address = _address.text.trim();
    if (address.isEmpty) {
      setState(() => _localError = l10n.pairNeedTarget);
      return;
    }
    if (!RegExp(r'^\d{6}$').hasMatch(_pin)) {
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
          .startPairSend(address: address, pin: _pin);
    } catch (error) {
      if (mounted) setState(() => _localError = error.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _respondSas(bool accepted) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await ref.read(nodeProvider.notifier).confirmPairing(accepted);
      if (!accepted && mounted) await _close(false);
    } catch (error) {
      if (mounted) {
        setState(() {
          _busy = false;
          _localError = error.toString();
        });
      }
    } finally {
      if (mounted && _busy) setState(() => _busy = false);
    }
  }

  Future<void> _finishSuccess() async {
    if (_closing) return;
    _closing = true;
    try {
      await ref.read(nodeProvider.notifier).cancelPairing();
    } catch (_) {
      // Trust is already stored; closing the sheet is still safe.
    }
    if (mounted) Navigator.of(context).pop(true);
  }

  Future<void> _close([bool result = false]) async {
    if (_closing) return;
    _closing = true;
    try {
      if (ref.read(nodeProvider).snapshot.pairing != null) {
        await ref.read(nodeProvider.notifier).cancelPairing();
      }
    } catch (_) {
      // Closing must succeed even if the node is restarting.
    }
    if (mounted) Navigator.of(context).pop(result);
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
        .where((peer) => peer.online && (peer.address ?? '').isNotEmpty)
        .toList(growable: false);

    ref.listen(nodeProvider.select((state) => state.snapshot.pairing), (
      _,
      next,
    ) {
      if (next == null || !next.succeeded || _closing) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_finishSuccess());
      });
    });

    final needsSas = pairing?.needsSas ?? false;
    final failed = pairing?.failed ?? false;
    final succeeded = pairing?.succeeded ?? false;
    final errorText = _localError ?? (failed ? pairing?.error : null) ?? '';

    if (needsSas) {
      final peer = pairing?.peerName ?? l10n.pairPeer;
      return WatchSheetFrame(
        title: l10n.pairSasTitle,
        onClose: _busy ? null : () => unawaited(_close(false)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              peer,
              style: text.titleSmall,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: SparkSpacing.xs),
            Text(l10n.pairSasBody, style: text.bodySmall),
            const SizedBox(height: SparkSpacing.sm),
            Center(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  _groupCode(pairing?.sas ?? ''),
                  style: SparkType.mono(
                    size: SparkWatch.codeSize,
                    weight: 600,
                    color: palette.textPrimary,
                  ),
                ),
              ),
            ),
            if (errorText.isNotEmpty) ...[
              const SizedBox(height: SparkSpacing.xs),
              Text(
                errorText,
                style: text.bodySmall?.copyWith(color: palette.danger),
              ),
            ],
            const SizedBox(height: SparkSpacing.sm),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: _busy ? null : () => _respondSas(false),
                    style: watchSmallButtonStyle(context),
                    child: Text(
                      l10n.pairReject,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
                const SizedBox(width: SparkSpacing.xs),
                Expanded(
                  child: FilledButton(
                    onPressed: _busy ? null : () => _respondSas(true),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, SparkWatch.keyHeight),
                      padding: const EdgeInsets.symmetric(
                        horizontal: SparkSpacing.xs,
                      ),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      textStyle: text.labelMedium,
                    ),
                    child: Text(
                      l10n.pairConfirm,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      );
    }

    if (_mode == PairMode.receive) {
      final pin = pairing?.pin ?? '';
      final address = pairing?.address ?? '';
      return WatchSheetFrame(
        title: l10n.pairShowCode,
        onClose: _busy ? null : () => unawaited(_close(false)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (succeeded)
              Text(
                l10n.pairSuccess(pairing?.peerName ?? l10n.pairPeer),
                style: text.bodyMedium?.copyWith(color: palette.success),
              )
            else ...[
              Text(l10n.pairReceiveHint, style: text.bodySmall),
              const SizedBox(height: SparkSpacing.sm),
              if (pin.isEmpty)
                Center(
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const SizedBox(
                        width: SparkSizes.progress,
                        height: SparkSizes.progress,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                      const SizedBox(width: SparkSpacing.xs),
                      Flexible(
                        child: Text(
                          l10n.pairWaiting,
                          style: text.bodySmall,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                )
              else
                Center(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      _groupCode(pin),
                      style: SparkType.mono(
                        size: SparkWatch.codeSize,
                        weight: 600,
                        color: palette.textPrimary,
                      ),
                    ),
                  ),
                ),
              if (address.isNotEmpty) ...[
                const SizedBox(height: SparkSpacing.xs),
                Text(
                  address,
                  style: SparkType.mono(
                    size: 10.5,
                    color: palette.textTertiary,
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
              if (errorText.isNotEmpty) ...[
                const SizedBox(height: SparkSpacing.xs),
                Text(
                  errorText,
                  style: text.bodySmall?.copyWith(color: palette.danger),
                ),
              ],
              const SizedBox(height: SparkSpacing.sm),
              WatchButton(
                label: l10n.pairEnterCode,
                icon: Icons.dialpad_rounded,
                onPressed: _busy ? null : _switchMode,
              ),
              const SizedBox(height: SparkSpacing.xs),
              WatchButton(
                label: l10n.cancel,
                onPressed: _busy ? null : () => unawaited(_close(false)),
              ),
            ],
          ],
        ),
      );
    }

    final ready = _address.text.trim().isNotEmpty && _pin.length == 6;
    return WatchSheetFrame(
      title: l10n.pairEnterCode,
      onClose: _busy ? null : () => unawaited(_close(false)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (nearby.isNotEmpty) ...[
            Text(l10n.pairNearbyDevices, style: text.labelSmall),
            const SizedBox(height: SparkSpacing.xs),
            Wrap(
              spacing: SparkSpacing.xs,
              runSpacing: SparkSpacing.xs,
              children: [
                for (final peer in nearby)
                  OutlinedButton(
                    onPressed: _busy
                        ? null
                        : () => setState(() {
                            _address.text = peer.address ?? '';
                            _localError = null;
                          }),
                    style: watchSmallButtonStyle(context),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 150),
                      child: Text(
                        peer.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: SparkSpacing.sm),
          ],
          TextField(
            controller: _address,
            enabled: !_busy,
            style: text.bodySmall?.copyWith(color: palette.textPrimary),
            decoration: InputDecoration(
              isDense: true,
              hintText: l10n.pairAddress,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: SparkSpacing.sm,
                vertical: SparkSpacing.sm,
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(SparkRadii.sm),
              ),
            ),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: SparkSpacing.sm),
          Center(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                _groupCode(_pin),
                style: SparkType.mono(
                  size: SparkWatch.codeSize,
                  weight: 600,
                  color: _pin.length == 6
                      ? palette.textPrimary
                      : palette.textTertiary,
                ),
              ),
            ),
          ),
          const SizedBox(height: SparkSpacing.xs),
          _Keypad(
            enabled: !_busy,
            onDigit: (digit) {
              if (_pin.length >= 6) return;
              setState(() {
                _pin += digit;
                _localError = null;
              });
            },
            onBackspace: () {
              if (_pin.isEmpty) return;
              setState(() {
                _pin = _pin.substring(0, _pin.length - 1);
                _localError = null;
              });
            },
            onClear: () {
              if (_pin.isEmpty) return;
              setState(() {
                _pin = '';
                _localError = null;
              });
            },
          ),
          if (errorText.isNotEmpty) ...[
            const SizedBox(height: SparkSpacing.xs),
            Text(
              errorText,
              style: text.bodySmall?.copyWith(color: palette.danger),
            ),
          ],
          const SizedBox(height: SparkSpacing.sm),
          WatchButton(
            label: l10n.pairAction,
            icon: Icons.link_rounded,
            primary: true,
            onPressed: _busy || !ready ? null : _startSend,
          ),
          const SizedBox(height: SparkSpacing.xs),
          WatchButton(
            label: l10n.pairShowCode,
            onPressed: _busy ? null : _switchMode,
          ),
          const SizedBox(height: SparkSpacing.xs),
          WatchButton(
            label: l10n.cancel,
            onPressed: _busy ? null : () => unawaited(_close(false)),
          ),
        ],
      ),
    );
  }
}

class _Keypad extends StatelessWidget {
  const _Keypad({
    required this.enabled,
    required this.onDigit,
    required this.onBackspace,
    required this.onClear,
  });

  final bool enabled;
  final ValueChanged<String> onDigit;
  final VoidCallback onBackspace;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    Widget key(Widget child, VoidCallback? onTap) {
      return Expanded(
        child: Padding(
          padding: const EdgeInsets.all(2),
          child: SizedBox(
            height: SparkWatch.keyHeight,
            child: OutlinedButton(
              onPressed: enabled ? onTap : null,
              style: OutlinedButton.styleFrom(
                padding: EdgeInsets.zero,
                minimumSize: const Size(0, SparkWatch.keyHeight),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(SparkRadii.sm),
                ),
                textStyle: text.titleSmall,
              ),
              child: child,
            ),
          ),
        ),
      );
    }

    Widget digit(String value) => Expanded(
      child: Padding(
        padding: const EdgeInsets.all(2),
        child: SizedBox(
          height: SparkWatch.keyHeight,
          child: OutlinedButton(
            key: ValueKey('watch-pin-$value'),
            onPressed: enabled ? () => onDigit(value) : null,
            style: OutlinedButton.styleFrom(
              padding: EdgeInsets.zero,
              minimumSize: const Size(0, SparkWatch.keyHeight),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(SparkRadii.sm),
              ),
              textStyle: text.titleSmall,
            ),
            child: Text(value),
          ),
        ),
      ),
    );

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(children: [digit('1'), digit('2'), digit('3')]),
        Row(children: [digit('4'), digit('5'), digit('6')]),
        Row(children: [digit('7'), digit('8'), digit('9')]),
        Row(
          children: [
            key(const Text('C', key: ValueKey('watch-pin-clear')), onClear),
            digit('0'),
            key(
              const Icon(
                Icons.backspace_outlined,
                key: ValueKey('watch-pin-backspace'),
                size: SparkSizes.iconSm,
              ),
              onBackspace,
            ),
          ],
        ),
      ],
    );
  }
}
