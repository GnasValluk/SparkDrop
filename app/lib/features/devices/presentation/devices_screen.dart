import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:meshgate/core/demo/demo_data.dart';
import 'package:meshgate/core/theme/tokens.dart';
import 'package:meshgate/core/utils/formatters.dart';
import 'package:meshgate/core/widgets/mesh_card.dart';
import 'package:meshgate/core/widgets/section_header.dart';
import 'package:meshgate/l10n/generated/app_localizations.dart';

class DevicesScreen extends StatelessWidget {
  const DevicesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final trusted = demoDevices.where((device) => device.trusted).toList();
    final recent = demoDevices.where((device) => !device.trusted).toList();

    return SingleChildScrollView(
      padding: const EdgeInsets.all(MeshSpacing.xxxl),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1120),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              PageHeader(
                title: l10n.devicesTitle,
                subtitle: l10n.devicesSubtitle,
                trailing: FilledButton.icon(
                  onPressed: () => _pair(context, l10n),
                  icon: const Icon(Icons.qr_code_2_rounded, size: 18),
                  label: Text(l10n.pairDevice),
                ),
              ),
              const SizedBox(height: MeshSpacing.xxxl),
              SectionHeader(
                title: l10n.trustedDevices,
                subtitle: l10n.itemsCount(trusted.length),
              ),
              const SizedBox(height: MeshSpacing.md),
              MeshCard(
                padding: const EdgeInsets.symmetric(horizontal: MeshSpacing.lg),
                liftOnHover: false,
                child: Column(
                  children: [
                    for (var i = 0; i < trusted.length; i++) ...[
                      _DeviceRow(device: trusted[i], l10n: l10n),
                      if (i != trusted.length - 1) const Divider(height: 1),
                    ],
                  ],
                ),
              ).animate().fadeIn(duration: 320.ms),
              const SizedBox(height: MeshSpacing.xxxl),
              SectionHeader(
                title: l10n.seenRecently,
                subtitle: l10n.itemsCount(recent.length),
              ),
              const SizedBox(height: MeshSpacing.md),
              MeshCard(
                padding: const EdgeInsets.symmetric(horizontal: MeshSpacing.lg),
                liftOnHover: false,
                child: Column(
                  children: [
                    for (var i = 0; i < recent.length; i++) ...[
                      _DeviceRow(device: recent[i], l10n: l10n),
                      if (i != recent.length - 1) const Divider(height: 1),
                    ],
                  ],
                ),
              ).animate().fadeIn(duration: 320.ms, delay: 60.ms),
              const SizedBox(height: MeshSpacing.huge),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _pair(BuildContext context, AppLocalizations l10n) async {
    final code = await showDialog<String>(
      context: context,
      builder: (context) => _PairDialog(l10n: l10n),
    );
    if (code == null || !context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('${l10n.pairConfirm}: $code · ${l10n.demoNotice}'),
        width: 460,
      ),
    );
  }
}

class _DeviceRow extends StatelessWidget {
  const _DeviceRow({required this.device, required this.l10n});

  final DemoDevice device;
  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context) {
    final palette = MeshPalette.of(context);
    final text = Theme.of(context).textTheme;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: MeshSpacing.md),
      child: Row(
        children: [
          Container(
            width: 46,
            height: 46,
            decoration: BoxDecoration(
              gradient: MeshGradients.aurora,
              borderRadius: BorderRadius.circular(MeshRadii.md),
            ),
            child: Icon(device.icon, color: Colors.white, size: 22),
          ),
          const SizedBox(width: MeshSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        device.name,
                        style: text.titleSmall,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (device.trusted) ...[
                      const SizedBox(width: 6),
                      Icon(
                        Icons.verified_user_rounded,
                        size: 14,
                        color: palette.success,
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  '${platformLabel(device.platform)} · ${device.ip}',
                  style: text.bodySmall?.copyWith(color: palette.textTertiary),
                ),
              ],
            ),
          ),
          if (MediaQuery.sizeOf(context).width > 720)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: palette.surfaceSunken,
                borderRadius: BorderRadius.circular(MeshRadii.xs),
                border: Border.all(color: palette.border),
              ),
              child: Text(
                shortFingerprint(device.fingerprint),
                style: MeshType.mono(size: 10, color: palette.textTertiary),
              ),
            ),
          const SizedBox(width: MeshSpacing.sm),
          PopupMenuButton<String>(
            icon: const Icon(Icons.more_horiz_rounded, size: 20),
            tooltip: '',
            onSelected: (value) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(
                    value == 'forget' ? l10n.forgetDevice : l10n.deviceName,
                  ),
                  width: 320,
                ),
              );
            },
            itemBuilder: (context) => [
              PopupMenuItem(value: 'rename', child: Text(l10n.deviceName)),
              PopupMenuItem(
                value: 'forget',
                child: Text(
                  l10n.forgetDevice,
                  style: TextStyle(color: palette.danger),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _PairDialog extends StatefulWidget {
  const _PairDialog({required this.l10n});

  final AppLocalizations l10n;

  @override
  State<_PairDialog> createState() => _PairDialogState();
}

class _PairDialogState extends State<_PairDialog> {
  final _controller = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = MeshPalette.of(context);
    final text = Theme.of(context).textTheme;
    return AlertDialog(
      title: Text(widget.l10n.pairTitle),
      content: SizedBox(
        width: 400,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.l10n.pairBody,
              style: text.bodyMedium?.copyWith(color: palette.textSecondary),
            ),
            const SizedBox(height: MeshSpacing.xl),
            TextField(
              controller: _controller,
              autofocus: true,
              maxLength: 6,
              textAlign: TextAlign.center,
              keyboardType: TextInputType.number,
              style: MeshType.mono(
                size: 30,
                weight: 600,
                color: palette.textPrimary,
              ),
              decoration: InputDecoration(
                counterText: '',
                hintText: '••••••',
                errorText: _error,
                contentPadding: const EdgeInsets.symmetric(vertical: 18),
              ),
              onChanged: (value) {
                if (_error != null) setState(() => _error = null);
              },
              onSubmitted: (_) => _submit(),
            ),
            const SizedBox(height: MeshSpacing.md),
            Row(
              children: [
                Icon(
                  Icons.lock_outline_rounded,
                  size: 14,
                  color: palette.textTertiary,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    widget.l10n.encryptedNote,
                    style: text.labelSmall?.copyWith(
                      color: palette.textTertiary,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: MeshSpacing.md),
            OutlinedButton.icon(
              onPressed: () {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text(widget.l10n.demoNotice), width: 360),
                );
              },
              icon: const Icon(Icons.qr_code_scanner_rounded, size: 18),
              label: Text(widget.l10n.pairScanQr),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(widget.l10n.cancel),
        ),
        FilledButton(onPressed: _submit, child: Text(widget.l10n.pairConfirm)),
      ],
    );
  }

  void _submit() {
    final value = _controller.text.trim();
    if (!RegExp(r'^\d{6}$').hasMatch(value)) {
      setState(() => _error = 'Nhập đủ 6 chữ số');
      return;
    }
    Navigator.of(context).pop(value);
  }
}
