import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:sparkdrop/core/bridge/models.dart';
import 'package:sparkdrop/core/bridge/node_service.dart';
import 'package:sparkdrop/core/platform/platform_integration.dart';
import 'package:sparkdrop/core/state/node_state.dart';
import 'package:sparkdrop/core/theme/tokens.dart';
import 'package:sparkdrop/core/utils/formatters.dart';
import 'package:sparkdrop/core/widgets/empty_state.dart';
import 'package:sparkdrop/core/widgets/motion_enter.dart';
import 'package:sparkdrop/core/widgets/page_scroll.dart';
import 'package:sparkdrop/core/widgets/section_header.dart';
import 'package:sparkdrop/core/widgets/spark_card.dart';
import 'package:sparkdrop/core/widgets/spark_notice.dart';
import 'package:sparkdrop/features/transfers/widgets/transfer_card.dart';
import 'package:sparkdrop/l10n/generated/app_localizations.dart';

class TransfersScreen extends ConsumerWidget {
  const TransfersScreen({super.key});

  Future<void> _openTransfer(
    BuildContext context,
    ActiveTransfer transfer,
  ) async {
    final l10n = AppLocalizations.of(context);
    final path = transfer.savePath;
    if (path == null || path.isEmpty) return;
    try {
      if (PlatformIntegration.isAndroid && transfer.direction != 'send') {
        // Completed receives are published to the chosen folder or public
        // Download/SparkDrop; never reveal the hidden staging path.
        final opened = await PlatformIntegration.openReceiveFolder();
        if (!opened && context.mounted) {
          showSparkNotice(
            context,
            message: l10n.openLocationFailed,
            kind: SparkNoticeKind.error,
          );
        }
        return;
      }
      await NodeService.instance.openPath(path);
    } catch (_) {
      if (context.mounted) {
        showSparkNotice(
          context,
          message: l10n.openLocationFailed,
          kind: SparkNoticeKind.error,
        );
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final palette = SparkPalette.of(context);
    final transfers = ref.watch(nodeProvider).snapshot.transfers;
    final active = transfers.where((t) => t.active).toList();
    final completed = transfers.where((t) => !t.active).toList();
    final throughput = active.fold<int>(0, (sum, t) => sum + t.speedBps);
    final empty = active.isEmpty && completed.isEmpty;

    return PageScroll(
      header: PageHeader(
        title: l10n.transfersTitle,
        subtitle: l10n.transfersSubtitle,
        trailing: FilledButton.icon(
          onPressed: () => context.go('/'),
          icon: const Icon(Icons.add_rounded, size: 18),
          label: Text(l10n.send),
        ),
      ),
      child: empty
          ? EmptyState(
              icon: Icons.check_rounded,
              title: l10n.noTransfersTitle,
              body: l10n.noTransfersBody,
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _StatStrip(
                  stats: [
                    _StatData(
                      icon: Icons.speed_rounded,
                      value: throughput > 0
                          ? formatSpeed(throughput)
                          : l10n.transferConnecting,
                      label: 'Throughput',
                      color: palette.textPrimary,
                    ),
                    _StatData(
                      icon: Icons.swap_vert_rounded,
                      value: '${active.length}',
                      label: l10n.activeSection,
                      color: palette.textPrimary,
                    ),
                    _StatData(
                      icon: Icons.check_circle_outline_rounded,
                      value: '${completed.length}',
                      label: l10n.completed,
                      color: palette.success,
                    ),
                  ],
                ),
                const SizedBox(height: SparkSpacing.xxxl),
                SectionHeader(
                  title: l10n.activeSection,
                  subtitle: l10n.itemsCount(active.length),
                ),
                const SizedBox(height: SparkSpacing.md),
                if (active.isEmpty)
                  Text(
                    l10n.noTransfersBody,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: palette.textTertiary,
                    ),
                  )
                else
                  for (final transfer in active)
                    enterAnimated(
                      context,
                      Padding(
                        padding: const EdgeInsets.only(bottom: SparkSpacing.md),
                        child: TransferCard(
                          transfer: transfer,
                          pausedLabel: l10n.paused,
                          etaLabel: l10n.eta,
                          onPause: () =>
                              ref.read(nodeProvider.notifier).pause(transfer),
                          onCancel: () =>
                              ref.read(nodeProvider.notifier).cancel(transfer),
                        ),
                      ),
                      slide: 0.02,
                    ),
                const SizedBox(height: SparkSpacing.xxxl),
                SectionHeader(title: l10n.completedSection),
                const SizedBox(height: SparkSpacing.md),
                if (completed.isEmpty)
                  Text(
                    l10n.noTransfersBody,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: palette.textTertiary,
                    ),
                  )
                else
                  for (final transfer in completed)
                    enterAnimated(
                      context,
                      Padding(
                        padding: const EdgeInsets.only(bottom: SparkSpacing.md),
                        child: TransferCard(
                          transfer: transfer,
                          expanded: false,
                          pausedLabel: l10n.paused,
                          etaLabel: l10n.eta,
                          onTap: transfer.savePath == null
                              ? null
                              : () => _openTransfer(context, transfer),
                        ),
                      ),
                      index: 1,
                    ),
              ],
            ),
    );
  }
}

class _StatData {
  const _StatData({
    required this.icon,
    required this.value,
    required this.label,
    required this.color,
  });

  final IconData icon;
  final String value;
  final String label;
  final Color color;
}

class _StatStrip extends StatelessWidget {
  const _StatStrip({required this.stats});

  final List<_StatData> stats;

  @override
  Widget build(BuildContext context) {
    return SparkCard(
      padding: EdgeInsets.zero,
      liftOnHover: false,
      child: LayoutBuilder(
        builder: (context, constraints) {
          if (constraints.maxWidth < 560) {
            return Column(
              children: [
                for (var i = 0; i < stats.length; i++) ...[
                  _StatCell(data: stats[i], horizontal: true),
                  if (i != stats.length - 1) const Divider(height: 1),
                ],
              ],
            );
          }
          return Row(
            children: [
              for (var i = 0; i < stats.length; i++) ...[
                Expanded(child: _StatCell(data: stats[i])),
                if (i != stats.length - 1)
                  SizedBox(
                    height: 36,
                    child: VerticalDivider(
                      width: 1,
                      color: SparkPalette.of(context).border,
                    ),
                  ),
              ],
            ],
          );
        },
      ),
    );
  }
}

class _StatCell extends StatelessWidget {
  const _StatCell({required this.data, this.horizontal = false});

  final _StatData data;
  final bool horizontal;

  @override
  Widget build(BuildContext context) {
    final palette = SparkPalette.of(context);
    final text = Theme.of(context).textTheme;
    final icon = Container(
      width: 32,
      height: 32,
      decoration: BoxDecoration(
        color: data.color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(SparkRadii.sm),
      ),
      child: Icon(data.icon, size: 16, color: data.color),
    );
    final copy = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          data.value,
          style: SparkType.mono(
            size: 15,
            weight: 600,
            color: palette.textPrimary,
          ),
        ),
        Text(
          data.label,
          style: text.labelSmall?.copyWith(color: palette.textTertiary),
          overflow: TextOverflow.ellipsis,
        ),
      ],
    );

    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: SparkSpacing.lg,
        vertical: SparkSpacing.md,
      ),
      child: horizontal
          ? Row(
              children: [
                icon,
                const SizedBox(width: SparkSpacing.md),
                Expanded(child: copy),
              ],
            )
          : Row(
              children: [
                icon,
                const SizedBox(width: SparkSpacing.md),
                Expanded(child: copy),
              ],
            ),
    );
  }
}
