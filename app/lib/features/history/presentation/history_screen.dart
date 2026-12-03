import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:sparkdrop/core/bridge/models.dart';
import 'package:sparkdrop/core/platform/platform_integration.dart';
import 'package:sparkdrop/core/state/node_state.dart';
import 'package:sparkdrop/core/theme/tokens.dart';
import 'package:sparkdrop/core/utils/formatters.dart';
import 'package:sparkdrop/core/widgets/empty_state.dart';
import 'package:sparkdrop/core/widgets/spark_card.dart';
import 'package:sparkdrop/core/widgets/section_header.dart';
import 'package:sparkdrop/l10n/generated/app_localizations.dart';

enum _HistoryFilter { all, sent, received, incomplete }

class HistoryScreen extends ConsumerStatefulWidget {
  const HistoryScreen({super.key});

  @override
  ConsumerState<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends ConsumerState<HistoryScreen> {
  _HistoryFilter _filter = _HistoryFilter.all;
  List<HistoryEntry> _entries = const [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      await ref.read(nodeProvider.notifier).refresh();
      final entries = await ref.read(nodeProvider.notifier).history();
      if (mounted) {
        setState(() {
          _entries = entries;
          _loading = false;
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = error.toString();
          _loading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final palette = SparkPalette.of(context);
    final filtered = _filtered();
    final today = <HistoryEntry>[];
    final yesterday = <HistoryEntry>[];
    final earlier = <HistoryEntry>[];
    final now = DateTime.now();
    for (final entry in filtered) {
      final date = DateTime.fromMillisecondsSinceEpoch(entry.startedAt * 1000);
      final days = DateTime(
        now.year,
        now.month,
        now.day,
      ).difference(DateTime(date.year, date.month, date.day)).inDays;
      if (days <= 0) {
        today.add(entry);
      } else if (days == 1) {
        yesterday.add(entry);
      } else {
        earlier.add(entry);
      }
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.all(SparkSpacing.xxxl),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1120),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              PageHeader(
                title: l10n.historyTitle,
                subtitle: l10n.historySubtitle,
                trailing: IconButton(
                  tooltip: l10n.refresh,
                  onPressed: _loading ? null : _load,
                  icon: const Icon(Icons.refresh_rounded),
                ),
              ),
              const SizedBox(height: SparkSpacing.xxl),
              Wrap(
                spacing: SparkSpacing.sm,
                runSpacing: SparkSpacing.sm,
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
              const SizedBox(height: SparkSpacing.xxxl),
              if (_loading)
                const Center(child: CircularProgressIndicator())
              else if (_error != null)
                Text(
                  _error!,
                  style: Theme.of(
                    context,
                  ).textTheme.bodyMedium?.copyWith(color: palette.danger),
                )
              else if (filtered.isEmpty)
                EmptyState(
                  icon: Icons.history_rounded,
                  title: l10n.noHistoryTitle,
                  body: l10n.noHistoryBody,
                )
              else ...[
                if (today.isNotEmpty)
                  _Group(
                    title: l10n.today,
                    entries: today,
                    l10n: l10n,
                    onResume: _resume,
                    onSave: _save,
                  ),
                if (yesterday.isNotEmpty) ...[
                  const SizedBox(height: SparkSpacing.xxl),
                  _Group(
                    title: l10n.yesterday,
                    entries: yesterday,
                    l10n: l10n,
                    onResume: _resume,
                    onSave: _save,
                  ),
                ],
                if (earlier.isNotEmpty) ...[
                  const SizedBox(height: SparkSpacing.xxl),
                  _Group(
                    title: l10n.earlier,
                    entries: earlier,
                    l10n: l10n,
                    onResume: _resume,
                    onSave: _save,
                  ),
                ],
              ],
              const SizedBox(height: SparkSpacing.huge),
            ],
          ),
        ),
      ),
    );
  }

  List<HistoryEntry> _filtered() {
    return switch (_filter) {
      _HistoryFilter.all => _entries,
      _HistoryFilter.sent => _entries.where((e) => e.sent).toList(),
      _HistoryFilter.received => _entries.where((e) => !e.sent).toList(),
      _HistoryFilter.incomplete => _entries.where((e) => e.incomplete).toList(),
    };
  }

  void _select(_HistoryFilter filter) => setState(() => _filter = filter);

  Future<void> _resume(HistoryEntry entry) async {
    final l10n = AppLocalizations.of(context);
    final online = ref
        .read(nodeProvider)
        .snapshot
        .peers
        .any((peer) => peer.id == entry.peerId && peer.online);
    if (!online) {
      _toast(l10n.resumeNeedsPeer);
      return;
    }
    try {
      await ref
          .read(nodeProvider.notifier)
          .send(
            peer: entry.peerId,
            paths: entry.sourcePaths,
            resume: entry.sessionId,
          );
      if (!mounted) return;
      _toast(l10n.resumeStarted);
      context.go('/transfers');
    } catch (error) {
      if (mounted) _toast(error.toString());
    }
  }

  void _toast(String message) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message), width: 460));
  }

  /// Copies a completed receive folder into the public Downloads tree.
  Future<void> _save(HistoryEntry entry) async {
    final l10n = AppLocalizations.of(context);
    final path = entry.savePath;
    if (path == null || path.isEmpty) return;
    final saved = await PlatformIntegration.saveToDownloads([path]);
    if (!mounted) return;
    _toast(
      saved.isEmpty
          ? l10n.saveToDownloadsFailed
          : l10n.saveToDownloadsDone(saved.length),
    );
  }
}

class _Group extends StatelessWidget {
  const _Group({
    required this.title,
    required this.entries,
    required this.l10n,
    required this.onResume,
    required this.onSave,
  });

  final String title;
  final List<HistoryEntry> entries;
  final AppLocalizations l10n;
  final ValueChanged<HistoryEntry> onResume;
  final ValueChanged<HistoryEntry> onSave;

  @override
  Widget build(BuildContext context) {
    final palette = SparkPalette.of(context);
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
        const SizedBox(height: SparkSpacing.md),
        SparkCard(
          padding: const EdgeInsets.symmetric(horizontal: SparkSpacing.lg),
          liftOnHover: false,
          child: Column(
            children: [
              for (var i = 0; i < entries.length; i++) ...[
                _HistoryRow(
                  entry: entries[i],
                  l10n: l10n,
                  onResume: onResume,
                  onSave: onSave,
                ),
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
  const _HistoryRow({
    required this.entry,
    required this.l10n,
    required this.onResume,
    required this.onSave,
  });

  final HistoryEntry entry;
  final AppLocalizations l10n;
  final ValueChanged<HistoryEntry> onResume;
  final ValueChanged<HistoryEntry> onSave;

  @override
  Widget build(BuildContext context) {
    final palette = SparkPalette.of(context);
    final text = Theme.of(context).textTheme;
    final canSave =
        PlatformIntegration.isAndroid &&
        !entry.sent &&
        entry.state == 'completed' &&
        (entry.savePath?.isNotEmpty ?? false);
    final tone = entry.failed
        ? palette.danger
        : entry.incomplete
        ? palette.warning
        : palette.success;
    final date = DateTime.fromMillisecondsSinceEpoch(entry.startedAt * 1000);
    final time =
        '${date.hour.toString().padLeft(2, '0')}:'
        '${date.minute.toString().padLeft(2, '0')}';

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: SparkSpacing.md),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: palette.surfaceSunken,
              borderRadius: BorderRadius.circular(SparkRadii.sm),
              border: Border.all(color: palette.border),
            ),
            child: Icon(
              entry.sent ? Icons.north_east_rounded : Icons.south_west_rounded,
              size: 20,
              color: palette.textSecondary,
            ),
          ),
          const SizedBox(width: SparkSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        entry.peerName,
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
                  '${l10n.itemsCount(entry.fileCount)} · '
                  '${formatBytes(entry.totalBytes)}',
                  style: text.bodySmall?.copyWith(color: palette.textTertiary),
                ),
                if (entry.error != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    entry.error!,
                    style: text.labelSmall?.copyWith(color: palette.danger),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ],
            ),
          ),
          if (entry.resumable)
            TextButton(
              onPressed: () => onResume(entry),
              child: Text(l10n.resumeTransfer),
            ),
          if (canSave) ...[
            const SizedBox(width: SparkSpacing.sm),
            TextButton(
              onPressed: () => onSave(entry),
              child: Text(l10n.saveToDownloads),
            ),
          ],
          const SizedBox(width: SparkSpacing.sm),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                time,
                style: SparkType.mono(size: 11, color: palette.textTertiary),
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
    final palette = SparkPalette.of(context);
    final text = Theme.of(context).textTheme;
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: SparkMotion.fast,
        padding: const EdgeInsets.symmetric(
          horizontal: SparkSpacing.lg,
          vertical: 8,
        ),
        decoration: BoxDecoration(
          color: selected ? palette.brandSoft : Colors.transparent,
          borderRadius: BorderRadius.circular(SparkRadii.pill),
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
