import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:sparkdrop/core/bridge/node_service.dart';
import 'package:sparkdrop/core/state/node_state.dart';
import 'package:sparkdrop/core/theme/tokens.dart';
import 'package:sparkdrop/core/utils/formatters.dart';
import 'package:sparkdrop/core/widgets/empty_state.dart';
import 'package:sparkdrop/core/widgets/spark_card.dart';
import 'package:sparkdrop/core/widgets/section_header.dart';
import 'package:sparkdrop/features/transfers/widgets/transfer_card.dart';
import 'package:sparkdrop/l10n/generated/app_localizations.dart';

class TransfersScreen extends ConsumerWidget {
  const TransfersScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final palette = SparkPalette.of(context);
    final transfers = ref.watch(nodeProvider).snapshot.transfers;
    final active = transfers.where((t) => t.active).toList();
    final completed = transfers.where((t) => !t.active).toList();
    final throughput = active.fold<int>(0, (sum, t) => sum + t.speedBps);

    return SingleChildScrollView(
      padding: const EdgeInsets.all(SparkSpacing.xxxl),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1120),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              PageHeader(
                title: l10n.transfersTitle,
                subtitle: l10n.transfersSubtitle,
                trailing: OutlinedButton.icon(
                  onPressed: () => context.go('/'),
                  icon: const Icon(Icons.add_rounded, size: 18),
                  label: Text(l10n.send),
                ),
              ),
              const SizedBox(height: SparkSpacing.xxl),
              Wrap(
                spacing: SparkSpacing.lg,
                runSpacing: SparkSpacing.lg,
                children: [
                  _StatTile(
                    icon: Icons.speed_rounded,
                    value: throughput > 0 ? formatSpeed(throughput) : '—',
                    label: 'Throughput',
                    color: palette.accentText,
                  ),
                  _StatTile(
                    icon: Icons.swap_vert_rounded,
                    value: '${active.length}',
                    label: l10n.activeSection,
                    color: palette.brand,
                  ),
                  _StatTile(
                    icon: Icons.check_circle_outline_rounded,
                    value: '${completed.length}',
                    label: l10n.completed,
                    color: palette.success,
                  ),
                ],
              ),
              const SizedBox(height: SparkSpacing.huge),
              SectionHeader(
                title: l10n.activeSection,
                subtitle: l10n.itemsCount(active.length),
              ),
              const SizedBox(height: SparkSpacing.lg),
              if (active.isEmpty)
                EmptyState(
                  icon: Icons.check_rounded,
                  title: l10n.noTransfersTitle,
                  body: l10n.noTransfersBody,
                )
              else
                for (final transfer in active)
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
                      onTap: () {},
                    ),
                  ).animate().fadeIn(duration: 320.ms).slideY(begin: 0.03),
              const SizedBox(height: SparkSpacing.huge),
              SectionHeader(title: l10n.completedSection),
              const SizedBox(height: SparkSpacing.lg),
              if (completed.isEmpty)
                Text(
                  l10n.noTransfersBody,
                  style: Theme.of(
                    context,
                  ).textTheme.bodySmall?.copyWith(color: palette.textTertiary),
                )
              else
                for (final transfer in completed)
                  Padding(
                    padding: const EdgeInsets.only(bottom: SparkSpacing.md),
                    child: TransferCard(
                      transfer: transfer,
                      expanded: false,
                      pausedLabel: l10n.paused,
                      etaLabel: l10n.eta,
                      onTap: transfer.savePath == null
                          ? null
                          : () => NodeService.instance.openPath(
                              transfer.savePath!,
                            ),
                    ),
                  ).animate().fadeIn(duration: 320.ms, delay: 80.ms),
              const SizedBox(height: SparkSpacing.huge),
            ],
          ),
        ),
      ),
    );
  }
}

class _StatTile extends StatelessWidget {
  const _StatTile({
    required this.icon,
    required this.value,
    required this.label,
    required this.color,
  });

  final IconData icon;
  final String value;
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final palette = SparkPalette.of(context);
    final text = Theme.of(context).textTheme;
    return SparkCard(
      padding: const EdgeInsets.symmetric(
        horizontal: SparkSpacing.xl,
        vertical: SparkSpacing.lg,
      ),
      liftOnHover: false,
      child: SizedBox(
        width: 190,
        child: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(SparkRadii.sm),
              ),
              child: Icon(icon, size: 19, color: color),
            ),
            const SizedBox(width: SparkSpacing.md),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  value,
                  style: SparkType.mono(
                    size: 16,
                    weight: 600,
                    color: palette.textPrimary,
                  ),
                ),
                const SizedBox(height: 1),
                Text(
                  label,
                  style: text.labelSmall?.copyWith(color: palette.textTertiary),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
