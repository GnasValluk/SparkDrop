import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:meshgate/core/demo/demo_data.dart';
import 'package:meshgate/core/state/app_state.dart';
import 'package:meshgate/core/theme/tokens.dart';
import 'package:meshgate/core/utils/formatters.dart';
import 'package:meshgate/core/widgets/drop_zone.dart';
import 'package:meshgate/core/widgets/mesh_card.dart';
import 'package:meshgate/core/widgets/mesh_logo.dart';
import 'package:meshgate/core/widgets/radar_view.dart';
import 'package:meshgate/core/widgets/section_header.dart';
import 'package:meshgate/core/widgets/status_pill.dart';
import 'package:meshgate/features/home/widgets/device_card.dart';
import 'package:meshgate/features/transfers/widgets/transfer_card.dart';
import 'package:meshgate/l10n/generated/app_localizations.dart';

class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final palette = MeshPalette.of(context);
    final locale = ref.watch(localeProvider);
    final text = Theme.of(context).textTheme;

    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 980;
        return SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(
            wide ? MeshSpacing.xxxl : MeshSpacing.lg,
            wide ? MeshSpacing.xxxl : MeshSpacing.xl,
            wide ? MeshSpacing.xxxl : MeshSpacing.lg,
            MeshSpacing.huge,
          ),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                maxWidth: MeshSpacing.maxContent,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              greetingFor(
                                DateTime.now(),
                                vietnamese: locale.languageCode == 'vi',
                              ),
                              style: wide
                                  ? text.headlineLarge
                                  : text.headlineMedium,
                            ),
                            const SizedBox(height: 6),
                            Row(
                              children: [
                                const PulseDot(
                                  color: MeshColors.teal400,
                                  size: 7,
                                ),
                                const SizedBox(width: 8),
                                Flexible(
                                  child: Text(
                                    l10n.homeSubtitle('Home-5G'),
                                    style: text.bodyMedium?.copyWith(
                                      color: palette.textSecondary,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      if (wide)
                        OutlinedButton.icon(
                          onPressed: () => _manualConnect(context, l10n),
                          icon: const Icon(Icons.link_rounded, size: 18),
                          label: Text(l10n.manualConnect),
                        )
                      else
                        IconButton(
                          tooltip: l10n.manualConnect,
                          onPressed: () => _manualConnect(context, l10n),
                          icon: const Icon(Icons.link_rounded),
                        ),
                    ],
                  ),
                  SizedBox(height: wide ? MeshSpacing.xxxl : MeshSpacing.xxl),
                  if (wide)
                    SizedBox(
                      height: 320,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(flex: 3, child: _RadarCard(l10n: l10n)),
                          const SizedBox(width: MeshSpacing.xl),
                          Expanded(flex: 2, child: _buildDropZone(l10n)),
                        ],
                      ),
                    )
                  else ...[
                    _RadarCard(l10n: l10n),
                    const SizedBox(height: MeshSpacing.lg),
                    _buildDropZone(l10n),
                  ],
                  const SizedBox(height: MeshSpacing.huge),
                  SectionHeader(
                    title: l10n.nearbyTitle,
                    subtitle: l10n.nearbyCount(demoDevices.length),
                    trailing: TextButton.icon(
                      onPressed: () => _notImplemented(context, l10n),
                      icon: const Icon(Icons.refresh_rounded, size: 16),
                      label: Text(l10n.refresh),
                    ),
                  ),
                  const SizedBox(height: MeshSpacing.lg),
                  _DeviceGrid(wide: wide),
                  const SizedBox(height: MeshSpacing.huge),
                  SectionHeader(
                    title: l10n.activeTransfers,
                    trailing: TextButton(
                      onPressed: () => context.go('/transfers'),
                      child: Text(l10n.viewAll),
                    ),
                  ),
                  const SizedBox(height: MeshSpacing.md),
                  TransferCard(
                    transfer: demoTransfers.first,
                    expanded: false,
                    pausedLabel: l10n.paused,
                    etaLabel: l10n.eta,
                    onPause: () => _notImplemented(context, l10n),
                    onTap: () => context.go('/transfers'),
                  ).animate().fadeIn(duration: 360.ms).slideY(begin: 0.04),
                  const SizedBox(height: MeshSpacing.huge),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildDropZone(AppLocalizations l10n) {
    return Builder(
      builder: (context) => DropZone(
        height: 320,
        title: l10n.dropTitle,
        subtitle: l10n.dropSubtitle,
        chooseFilesLabel: l10n.chooseFiles,
        chooseFolderLabel: l10n.chooseFolder,
        onChooseFiles: () => _notImplemented(context, l10n),
        onChooseFolder: () => _notImplemented(context, l10n),
      ),
    );
  }

  void _notImplemented(BuildContext context, AppLocalizations l10n) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(l10n.demoNotice), width: 420));
  }

  Future<void> _manualConnect(
    BuildContext context,
    AppLocalizations l10n,
  ) async {
    final result = await showDialog<String>(
      context: context,
      builder: (context) => _ManualConnectDialog(l10n: l10n),
    );
    if (result == null || !context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('${l10n.manualConnect}: $result'), width: 420),
    );
  }
}

class _RadarCard extends StatelessWidget {
  const _RadarCard({required this.l10n});

  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context) {
    final palette = MeshPalette.of(context);
    final text = Theme.of(context).textTheme;

    return MeshCard(
      padding: EdgeInsets.zero,
      clip: true,
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: palette.isDark
            ? [MeshColors.indigo900.withValues(alpha: 0.85), palette.surface]
            : [MeshColors.indigo700, MeshColors.indigo600, MeshColors.teal700],
        stops: palette.isDark ? null : const [0, 0.62, 1],
      ),
      borderColor: palette.accent.withValues(alpha: 0.16),
      child: SizedBox(
        height: 320,
        child: Stack(
          children: [
            Positioned.fill(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final size = math.min(
                    280.0,
                    math.min(constraints.maxWidth, constraints.maxHeight) *
                        0.92,
                  );
                  return Center(
                    child: RadarView(
                      size: size,
                      deviceCount: demoDevices.length,
                    ),
                  );
                },
              ),
            ),
            Positioned(
              top: MeshSpacing.lg,
              left: MeshSpacing.lg,
              child: StatusPill(
                label: l10n.radarScanning,
                pulse: true,
                dense: true,
                color: palette.isDark ? palette.accentText : Colors.white,
              ),
            ),
            Positioned(
              top: MeshSpacing.lg,
              right: MeshSpacing.lg,
              child: Opacity(
                opacity: palette.isDark ? 0.9 : 0.7,
                child: const MeshLogo(size: 30),
              ),
            ),
            Positioned(
              left: MeshSpacing.xl,
              right: MeshSpacing.xl,
              bottom: MeshSpacing.xl,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        l10n.radarFound(demoDevices.length),
                        style: text.titleMedium?.copyWith(
                          color: palette.isDark
                              ? palette.textPrimary
                              : Colors.white,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'mDNS · UDP 47200',
                        style: MeshType.mono(
                          size: 11,
                          color: palette.isDark
                              ? palette.textTertiary
                              : Colors.white.withValues(alpha: 0.62),
                        ),
                      ),
                    ],
                  ),
                  const Spacer(),
                  Icon(
                    Icons.graphic_eq_rounded,
                    color: palette.isDark
                        ? palette.accent
                        : Colors.white.withValues(alpha: 0.8),
                    size: 22,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    ).animate().fadeIn(duration: 420.ms).slideY(begin: 0.03);
  }
}

class _DeviceGrid extends StatelessWidget {
  const _DeviceGrid({required this.wide});

  final bool wide;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final columns = width >= 1150
            ? 4
            : width >= 860
            ? 3
            : width >= 560
            ? 2
            : 1;
        return GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: demoDevices.length,
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: columns,
            crossAxisSpacing: MeshSpacing.lg,
            mainAxisSpacing: MeshSpacing.lg,
            mainAxisExtent: 168,
          ),
          itemBuilder: (context, index) {
            final device = demoDevices[index];
            return DeviceCard(
                  device: device,
                  trustedLabel: l10n.trusted,
                  newLabel: l10n.newDevice,
                  sendLabel: l10n.send,
                  onSend: () => context.push('/send?device=${device.id}'),
                )
                .animate()
                .fadeIn(
                  duration: 360.ms,
                  delay: (40 * index).ms,
                  curve: MeshMotion.standard,
                )
                .slideY(
                  begin: 0.06,
                  end: 0,
                  duration: 360.ms,
                  delay: (40 * index).ms,
                  curve: MeshMotion.emphasized,
                );
          },
        );
      },
    );
  }
}

class _ManualConnectDialog extends StatefulWidget {
  const _ManualConnectDialog({required this.l10n});

  final AppLocalizations l10n;

  @override
  State<_ManualConnectDialog> createState() => _ManualConnectDialogState();
}

class _ManualConnectDialogState extends State<_ManualConnectDialog> {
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
      title: Text(widget.l10n.manualConnect),
      content: SizedBox(
        width: 380,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Nhập địa chỉ IP và cổng của thiết bị kia.',
              style: text.bodyMedium?.copyWith(color: palette.textSecondary),
            ),
            const SizedBox(height: MeshSpacing.lg),
            TextField(
              controller: _controller,
              autofocus: true,
              style: MeshType.mono(size: 14),
              decoration: InputDecoration(
                hintText: '192.168.1.24:47200',
                errorText: _error,
                prefixIcon: const Icon(Icons.lan_outlined, size: 18),
              ),
              onSubmitted: (_) => _submit(),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(widget.l10n.cancel),
        ),
        FilledButton(
          onPressed: _submit,
          child: Text(widget.l10n.manualConnect),
        ),
      ],
    );
  }

  void _submit() {
    final value = _controller.text.trim();
    final valid = RegExp(r'^.+:\d{1,5}$').hasMatch(value);
    if (!valid) {
      setState(() => _error = 'Định dạng: IP:cổng');
      return;
    }
    Navigator.of(context).pop(value);
  }
}
