import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sparkdrop/core/state/ui_state.dart';
import 'package:sparkdrop/core/theme/tokens.dart';
import 'package:sparkdrop/features/devices/presentation/conversations_view.dart';
import 'package:sparkdrop/features/media/presentation/media_view.dart';
import 'package:sparkdrop/l10n/generated/app_localizations.dart';

/// Second tab: conversations with machines on one side, received media on the
/// other. Both surfaces stay alive in an [IndexedStack] so switching back to a
/// thread keeps its scroll position and selected device.
class DevicesMediaScreen extends ConsumerWidget {
  const DevicesMediaScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final view = ref.watch(devicesViewProvider);
    return Column(
      children: [
        _SegmentBar(
          view: view,
          onChanged: (next) =>
              ref.read(devicesViewProvider.notifier).show(next),
        ),
        Expanded(
          child: IndexedStack(
            index: view.index,
            children: const [ConversationsView(), MediaView()],
          ),
        ),
      ],
    );
  }
}

class _SegmentBar extends StatelessWidget {
  const _SegmentBar({required this.view, required this.onChanged});

  final DevicesView view;
  final ValueChanged<DevicesView> onChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final palette = SparkPalette.of(context);

    return LayoutBuilder(
      builder: (context, constraints) {
        final gutter = SparkSpacing.gutter(constraints.maxWidth);
        return Container(
          padding: EdgeInsets.symmetric(
            horizontal: gutter,
            vertical: SparkSpacing.sm,
          ),
          decoration: BoxDecoration(
            color: palette.canvas,
            border: Border(bottom: BorderSide(color: palette.border)),
          ),
          child: Row(
            children: [
              Flexible(
                child: _Segment(
                  icon: Icons.forum_outlined,
                  label: l10n.devicesSegmentDevices,
                  selected: view == DevicesView.devices,
                  onTap: () => onChanged(DevicesView.devices),
                ),
              ),
              const SizedBox(width: SparkSpacing.xs),
              Flexible(
                child: _Segment(
                  icon: Icons.perm_media_outlined,
                  label: l10n.devicesSegmentMedia,
                  selected: view == DevicesView.media,
                  onTap: () => onChanged(DevicesView.media),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _Segment extends StatelessWidget {
  const _Segment({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = SparkPalette.of(context);
    final text = Theme.of(context).textTheme;
    final foreground = selected ? palette.accentText : palette.textSecondary;

    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(SparkRadii.pill),
          child: AnimatedContainer(
            duration: SparkMotion.fast,
            curve: SparkMotion.standard,
            padding: const EdgeInsets.symmetric(
              horizontal: SparkSpacing.md,
              vertical: SparkSpacing.xs,
            ),
            constraints: const BoxConstraints(
              minHeight: 36,
              minWidth: SparkSizes.controlHeight * 1.6,
            ),
            decoration: BoxDecoration(
              color: selected ? palette.brandSoft : Colors.transparent,
              borderRadius: BorderRadius.circular(SparkRadii.pill),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: SparkSizes.iconMd, color: foreground),
                const SizedBox(width: SparkSpacing.xs),
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: text.labelLarge?.copyWith(
                      color: foreground,
                      fontVariations: [
                        FontVariation('wght', selected ? 600 : 500),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
