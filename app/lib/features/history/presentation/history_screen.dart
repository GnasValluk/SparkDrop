import 'package:flutter/material.dart';
import 'package:meshgate/core/demo/demo_data.dart';
import 'package:meshgate/core/theme/tokens.dart';
import 'package:meshgate/core/utils/formatters.dart';
import 'package:meshgate/core/widgets/empty_state.dart';
import 'package:meshgate/core/widgets/mesh_card.dart';
import 'package:meshgate/core/widgets/section_header.dart';
import 'package:meshgate/l10n/generated/app_localizations.dart';

enum _HistoryFilter { all, sent, received, incomplete }

class HistoryScreen extends StatefulWidget {
  const HistoryScreen({super.key});

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  _HistoryFilter _filter = _HistoryFilter.all;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final filtered = _filtered();

    return SingleChildScrollView(
      padding: const EdgeInsets.all(MeshSpacing.xxxl),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1120),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              PageHeader(
                title: l10n.historyTitle,
                subtitle: l10n.historySubtitle,
              ),
              const SizedBox(height: MeshSpacing.xxl),
              Wrap(
                spacing: MeshSpacing.sm,
                runSpacing: MeshSpacing.sm,
                children: [
                  _FilterChip(
                    label: l10n.filterAll,
                    selected: _filter == _HistoryFilter.all,
                    onTap: () => _select(_HistoryFilter.all),
                  ),
                  _FilterChip(
                    label: l10n.filterSent,
                    selected: _filter == _HistoryFilter.sent,
                    onTap: () => _select(_HistoryFilter.sent),
                  ),
                  _FilterChip(
                    label: l10n.filterReceived,
                    selected: _filter == _HistoryFilter.received,
                    onTap: () => _select(_HistoryFilter.received),
                  ),
                  _FilterChip(
                    label: l10n.filterIncomplete,
                    selected: _filter == _HistoryFilter.incomplete,
                    onTap: () => _select(_HistoryFilter.incomplete),
                  ),
                ],
              ),
              const SizedBox(height: MeshSpacing.xxxl),
              if (filtered.isEmpty)
                EmptyState(
                  icon: Icons.history_rounded,
                  title: l10n.noHistoryTitle,
                  body: l10n.noHistoryBody,
                )
              else ...[
                _Group(
                  title: l10n.today,
                  entries: filtered.take(4).toList(),
                  l10n: l10n,
                ),
                if (filtered.length > 4) ...[
                  const SizedBox(height: MeshSpacing.xxl),
                  _Group(
                    title: l10n.yesterday,
                    entries: filtered.skip(4).toList(),
                    l10n: l10n,
                  ),
                ],
              ],
              const SizedBox(height: MeshSpacing.huge),
            ],
          ),
        ),
      ),
    );
  }

  List<DemoHistoryEntry> _filtered() {
    return switch (_filter) {
      _HistoryFilter.all => demoHistory,
      _HistoryFilter.sent => demoHistory.where((e) => e.sent).toList(),
      _HistoryFilter.received => demoHistory.where((e) => !e.sent).toList(),
      _HistoryFilter.incomplete =>
        demoHistory.where((e) => e.incomplete).toList(),
    };
  }

  void _select(_HistoryFilter filter) => setState(() => _filter = filter);
}

class _Group extends StatelessWidget {
  const _Group({
    required this.title,
    required this.entries,
    required this.l10n,
  });

  final String title;
  final List<DemoHistoryEntry> entries;
  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context) {
    final palette = MeshPalette.of(context);
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: text.labelMedium?.copyWith(
            color: palette.textTertiary,
            letterSpacing: 0.6,
          ),
        ),
        const SizedBox(height: MeshSpacing.md),
        MeshCard(
          padding: const EdgeInsets.symmetric(horizontal: MeshSpacing.lg),
          liftOnHover: false,
          child: Column(
            children: [
              for (var i = 0; i < entries.length; i++) ...[
                _HistoryRow(entry: entries[i], l10n: l10n),
                if (i != entries.length - 1)
                  Divider(color: palette.border, height: 1),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _HistoryRow extends StatelessWidget {
  const _HistoryRow({required this.entry, required this.l10n});

  final DemoHistoryEntry entry;
  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context) {
    final palette = MeshPalette.of(context);
    final text = Theme.of(context).textTheme;
    final tone = entry.failed
        ? palette.danger
        : entry.incomplete
        ? palette.warning
        : palette.success;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: MeshSpacing.md),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: palette.surfaceSunken,
              borderRadius: BorderRadius.circular(MeshRadii.sm),
              border: Border.all(color: palette.border),
            ),
            child: Icon(
              entry.deviceIcon,
              size: 20,
              color: palette.textSecondary,
            ),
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
                        entry.deviceName,
                        style: text.titleSmall,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Icon(
                      entry.sent
                          ? Icons.north_east_rounded
                          : Icons.south_west_rounded,
                      size: 13,
                      color: palette.textTertiary,
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  '${entry.sent ? l10n.filterSent : l10n.filterReceived} · '
                  '${l10n.itemsCount(entry.items)} · ${formatBytes(entry.bytes)}',
                  style: text.bodySmall?.copyWith(color: palette.textTertiary),
                ),
              ],
            ),
          ),
          if (entry.incomplete) ...[
            OutlinedButton(
              onPressed: () {},
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(0, 34),
                padding: const EdgeInsets.symmetric(horizontal: 12),
              ),
              child: Text(l10n.resume),
            ),
            const SizedBox(width: MeshSpacing.md),
          ],
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                entry.time,
                style: MeshType.mono(size: 11, color: palette.textTertiary),
              ),
              const SizedBox(height: 4),
              Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(color: tone, shape: BoxShape.circle),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _FilterChip extends StatelessWidget {
  const _FilterChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = MeshPalette.of(context);
    final text = Theme.of(context).textTheme;
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: MeshMotion.fast,
        padding: const EdgeInsets.symmetric(
          horizontal: MeshSpacing.lg,
          vertical: 8,
        ),
        decoration: BoxDecoration(
          color: selected ? palette.brandSoft : Colors.transparent,
          borderRadius: BorderRadius.circular(MeshRadii.pill),
          border: Border.all(
            color: selected
                ? palette.accent.withValues(alpha: 0.4)
                : palette.border,
          ),
        ),
        child: Text(
          label,
          style: text.labelMedium?.copyWith(
            color: selected ? palette.brand : palette.textSecondary,
            fontVariations: [FontVariation('wght', selected ? 600 : 500)],
          ),
        ),
      ),
    );
  }
}
