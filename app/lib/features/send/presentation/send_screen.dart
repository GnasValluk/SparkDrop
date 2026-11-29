import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:meshgate/core/demo/demo_data.dart';
import 'package:meshgate/core/theme/tokens.dart';
import 'package:meshgate/core/utils/formatters.dart';
import 'package:meshgate/core/widgets/aurora_background.dart';
import 'package:meshgate/core/widgets/gradient_button.dart';
import 'package:meshgate/core/widgets/mesh_card.dart';
import 'package:meshgate/core/widgets/section_header.dart';
import 'package:meshgate/core/widgets/status_pill.dart';
import 'package:meshgate/l10n/generated/app_localizations.dart';

class SendScreen extends StatefulWidget {
  const SendScreen({super.key, required this.deviceId});

  final String deviceId;

  @override
  State<SendScreen> createState() => _SendScreenState();
}

class _SendScreenState extends State<SendScreen> {
  bool _compress = true;
  bool _verify = true;
  bool _keepMetadata = true;

  DemoDevice get _device => demoDevices.firstWhere(
    (device) => device.id == widget.deviceId,
    orElse: () => demoDevices.first,
  );

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final palette = MeshPalette.of(context);
    final text = Theme.of(context).textTheme;
    final device = _device;

    return Scaffold(
      backgroundColor: palette.canvas,
      body: AuroraBackground(
        child: SafeArea(
          child: Column(
            children: [
              _TopBar(l10n: l10n),
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(
                    MeshSpacing.xxl,
                    MeshSpacing.sm,
                    MeshSpacing.xxl,
                    MeshSpacing.huge,
                  ),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 1180),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          PageHeader(
                            title: l10n.sendTitle(device.name),
                            subtitle: l10n.sendSubtitle,
                            trailing: StatusPill(
                              label: l10n.encryptedNote,
                              icon: Icons.lock_outline_rounded,
                              color: palette.success,
                            ),
                          ),
                          const SizedBox(height: MeshSpacing.xxxl),
                          LayoutBuilder(
                            builder: (context, constraints) {
                              final wide = constraints.maxWidth >= 900;
                              final items = _ItemsCard(l10n: l10n);
                              final summary = _SummaryCard(
                                l10n: l10n,
                                device: device,
                                compress: _compress,
                                verify: _verify,
                                keepMetadata: _keepMetadata,
                                onCompress: (value) =>
                                    setState(() => _compress = value),
                                onVerify: (value) =>
                                    setState(() => _verify = value),
                                onKeepMetadata: (value) =>
                                    setState(() => _keepMetadata = value),
                                onStart: () {
                                  ScaffoldMessenger.of(context)
                                    ..hideCurrentSnackBar()
                                    ..showSnackBar(
                                      SnackBar(
                                        content: Text(l10n.demoNotice),
                                        width: 420,
                                      ),
                                    );
                                  context.go('/transfers');
                                },
                              );
                              if (!wide) {
                                return Column(
                                  children: [
                                    items,
                                    const SizedBox(height: MeshSpacing.lg),
                                    summary,
                                  ],
                                );
                              }
                              return Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Expanded(flex: 7, child: items),
                                  const SizedBox(width: MeshSpacing.xxl),
                                  SizedBox(width: 390, child: summary),
                                ],
                              );
                            },
                          ),
                          const SizedBox(height: MeshSpacing.xxl),
                          Text(
                            l10n.encryptedNote,
                            style: text.bodySmall?.copyWith(
                              color: palette.textTertiary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar({required this.l10n});

  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context) {
    final palette = MeshPalette.of(context);
    final text = Theme.of(context).textTheme;
    return Container(
      height: 68,
      padding: const EdgeInsets.symmetric(horizontal: MeshSpacing.lg),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: palette.border)),
      ),
      child: Row(
        children: [
          IconButton(
            tooltip: l10n.commonBack,
            onPressed: () => context.canPop() ? context.pop() : context.go('/'),
            icon: const Icon(Icons.arrow_back_rounded),
          ),
          const SizedBox(width: MeshSpacing.xs),
          Text('Meshgate', style: text.bodySmall),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Text('/', style: text.bodySmall),
          ),
          Text(l10n.send, style: text.labelLarge),
          const Spacer(),
          StatusPill(
            label: l10n.encryptedNote,
            icon: Icons.lock_outline_rounded,
            color: palette.success,
            dense: true,
          ),
        ],
      ),
    );
  }
}

class _ItemsCard extends StatelessWidget {
  const _ItemsCard({required this.l10n});

  final AppLocalizations l10n;

  static const _items = [
    (
      icon: Icons.folder_zip_rounded,
      name: 'Project-Orion.zip',
      path: '~/Documents/Projects',
      size: 2400000000,
      color: MeshColors.indigo400,
    ),
    (
      icon: Icons.movie_outlined,
      name: 'launch-teaser.mov',
      path: '~/Movies/2026',
      size: 1680000000,
      color: MeshColors.teal500,
    ),
    (
      icon: Icons.folder_rounded,
      name: 'Design system',
      path: '~/Design/tokens',
      size: 84000000,
      color: MeshColors.indigo300,
    ),
    (
      icon: Icons.description_outlined,
      name: 'handoff-notes.pdf',
      path: '~/Documents/Design',
      size: 6200000,
      color: MeshColors.warningLight,
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final palette = MeshPalette.of(context);
    final text = Theme.of(context).textTheme;
    return MeshCard(
      padding: const EdgeInsets.all(MeshSpacing.xl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(l10n.itemsCount(_items.length), style: text.titleMedium),
              const Spacer(),
              TextButton.icon(
                onPressed: () {},
                icon: const Icon(Icons.add_rounded, size: 18),
                label: Text(l10n.addMore),
              ),
            ],
          ),
          const SizedBox(height: MeshSpacing.sm),
          for (var i = 0; i < _items.length; i++) ...[
            _ItemRow(item: _items[i], cancelLabel: l10n.cancel),
            if (i != _items.length - 1)
              Divider(color: palette.border, height: 1),
          ],
        ],
      ),
    );
  }
}

class _ItemRow extends StatefulWidget {
  const _ItemRow({required this.item, required this.cancelLabel});

  final ({IconData icon, String name, String path, int size, Color color}) item;
  final String cancelLabel;

  @override
  State<_ItemRow> createState() => _ItemRowState();
}

class _ItemRowState extends State<_ItemRow> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final palette = MeshPalette.of(context);
    final text = Theme.of(context).textTheme;
    final item = widget.item;
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: AnimatedContainer(
        duration: MeshMotion.fast,
        padding: const EdgeInsets.symmetric(
          vertical: MeshSpacing.md,
          horizontal: MeshSpacing.sm,
        ),
        decoration: BoxDecoration(
          color: _hovered ? palette.surfaceSunken : Colors.transparent,
          borderRadius: BorderRadius.circular(MeshRadii.sm),
        ),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: item.color.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(MeshRadii.sm),
              ),
              child: Icon(item.icon, color: item.color, size: 20),
            ),
            const SizedBox(width: MeshSpacing.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    item.name,
                    style: text.titleSmall,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    item.path,
                    style: text.bodySmall?.copyWith(
                      color: palette.textTertiary,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            const SizedBox(width: MeshSpacing.md),
            Text(
              formatBytes(item.size),
              style: MeshType.mono(size: 12, color: palette.textSecondary),
            ),
            const SizedBox(width: MeshSpacing.sm),
            AnimatedOpacity(
              opacity: _hovered ? 1 : 0,
              duration: MeshMotion.fast,
              child: IconButton(
                tooltip: widget.cancelLabel,
                onPressed: () {},
                icon: const Icon(Icons.close_rounded, size: 18),
                visualDensity: VisualDensity.compact,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SummaryCard extends StatelessWidget {
  const _SummaryCard({
    required this.l10n,
    required this.device,
    required this.compress,
    required this.verify,
    required this.keepMetadata,
    required this.onCompress,
    required this.onVerify,
    required this.onKeepMetadata,
    required this.onStart,
  });

  final AppLocalizations l10n;
  final DemoDevice device;
  final bool compress;
  final bool verify;
  final bool keepMetadata;
  final ValueChanged<bool> onCompress;
  final ValueChanged<bool> onVerify;
  final ValueChanged<bool> onKeepMetadata;
  final VoidCallback onStart;

  @override
  Widget build(BuildContext context) {
    final palette = MeshPalette.of(context);
    final text = Theme.of(context).textTheme;
    return MeshCard(
      padding: const EdgeInsets.all(MeshSpacing.xl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(l10n.readyToSend, style: text.titleMedium),
              const Spacer(),
              StatusPill(
                label: '4.2 GB',
                dense: true,
                color: palette.accentText,
              ),
            ],
          ),
          const SizedBox(height: MeshSpacing.xs),
          Text(
            l10n.itemsCount(4),
            style: text.bodySmall?.copyWith(color: palette.textTertiary),
          ),
          const SizedBox(height: MeshSpacing.xl),
          Text(
            l10n.destination,
            style: text.labelMedium?.copyWith(color: palette.textTertiary),
          ),
          const SizedBox(height: MeshSpacing.sm),
          Container(
            padding: const EdgeInsets.all(MeshSpacing.md),
            decoration: BoxDecoration(
              color: palette.surfaceSunken,
              borderRadius: BorderRadius.circular(MeshRadii.md),
              border: Border.all(color: palette.border),
            ),
            child: Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    gradient: MeshGradients.aurora,
                    borderRadius: BorderRadius.circular(MeshRadii.sm),
                  ),
                  child: Icon(device.icon, color: Colors.white, size: 20),
                ),
                const SizedBox(width: MeshSpacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(device.name, style: text.titleSmall),
                      const SizedBox(height: 1),
                      Text(
                        device.ip,
                        style: MeshType.mono(
                          size: 11,
                          color: palette.textTertiary,
                        ),
                      ),
                    ],
                  ),
                ),
                Icon(
                  Icons.verified_user_rounded,
                  size: 17,
                  color: palette.success,
                ),
              ],
            ),
          ),
          const SizedBox(height: MeshSpacing.xl),
          Text(
            l10n.transferOptions,
            style: text.labelMedium?.copyWith(color: palette.textTertiary),
          ),
          const SizedBox(height: MeshSpacing.xs),
          _OptionRow(
            title: l10n.compress,
            subtitle: l10n.compressHint,
            value: compress,
            onChanged: onCompress,
          ),
          _OptionRow(
            title: l10n.verify,
            subtitle: l10n.verifyHint,
            value: verify,
            onChanged: onVerify,
          ),
          _OptionRow(
            title: l10n.keepMetadata,
            subtitle: null,
            value: keepMetadata,
            onChanged: onKeepMetadata,
          ),
          const SizedBox(height: MeshSpacing.xl),
          GradientButton(
            label: l10n.startTransfer,
            icon: Icons.arrow_upward_rounded,
            onPressed: onStart,
          ),
          const SizedBox(height: MeshSpacing.md),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                Icons.lock_outline_rounded,
                size: 13,
                color: palette.textTertiary,
              ),
              const SizedBox(width: 5),
              Flexible(
                child: Text(
                  l10n.encryptedNote,
                  style: text.labelSmall?.copyWith(color: palette.textTertiary),
                  textAlign: TextAlign.center,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _OptionRow extends StatelessWidget {
  const _OptionRow({
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  final String title;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final palette = MeshPalette.of(context);
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: text.bodySmall?.copyWith(color: palette.textPrimary),
                ),
                if (subtitle != null)
                  Text(
                    subtitle!,
                    style: text.labelSmall?.copyWith(
                      color: palette.textTertiary,
                    ),
                  ),
              ],
            ),
          ),
          Transform.scale(
            scale: 0.8,
            child: Switch.adaptive(value: value, onChanged: onChanged),
          ),
        ],
      ),
    );
  }
}
