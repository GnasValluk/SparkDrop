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
import 'package:sparkdrop/core/widgets/page_scroll.dart';
import 'package:sparkdrop/core/widgets/section_header.dart';
import 'package:sparkdrop/core/widgets/spark_card.dart';
import 'package:sparkdrop/core/widgets/spark_notice.dart';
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

    return PageScroll(
      header: PageHeader(
        title: l10n.historyTitle,
        subtitle: l10n.historySubtitle,
        trailing: OutlinedButton.icon(
          onPressed: _loading ? null : _load,
          icon: const Icon(Icons.refresh_rounded, size: 18),
          label: Text(l10n.refresh),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _FilterTabs(
            selected: _filter,
            onSelected: (filter) => setState(() => _filter = filter),
          ),
          const SizedBox(height: SparkSpacing.xxl),
          if (_loading)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: SparkSpacing.huge),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (_error != null)
            SparkCard(
              liftOnHover: false,
              borderColor: palette.danger.withValues(alpha: 0.35),
              child: Row(
                children: [
                  Icon(
                    Icons.error_outline_rounded,
                    color: palette.danger,
                    size: 18,
                  ),
                  const SizedBox(width: SparkSpacing.sm),
                  Expanded(
                    child: Text(
                      _error!,
                      style: Theme.of(
                        context,
                      ).textTheme.bodySmall?.copyWith(color: palette.danger),
                    ),
                  ),
                  TextButton(onPressed: _load, child: Text(l10n.refresh)),
                ],
              ),
            )
          else if (filtered.isEmpty)
            EmptyState(
              icon: Icons.history_rounded,
              title: l10n.noHistoryTitle,
              body: l10n.noHistoryBody,
              action: FilledButton(
                onPressed: () => context.go('/'),
                child: Text(l10n.send),
              ),
            )
          else ...[
            if (today.isNotEmpty)
              _Group(
                title: l10n.today,
                entries: today,
                l10n: l10n,
                onResume: _resume,
                onSave: _save,
                onOpen: _open,
              ),
            if (yesterday.isNotEmpty) ...[
              const SizedBox(height: SparkSpacing.xxl),
              _Group(
                title: l10n.yesterday,
                entries: yesterday,
                l10n: l10n,
                onResume: _resume,
                onSave: _save,
                onOpen: _open,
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
                onOpen: _open,
              ),
            ],
          ],
        ],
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
    showSparkNotice(context, message: message);
  }

  /// Copies the files of a completed receive into the public Downloads tree.
  Future<void> _save(HistoryEntry entry) async {
    final l10n = AppLocalizations.of(context);
    final paths = _savePaths(entry);
    if (paths.isEmpty) {
      _toast(l10n.saveToDownloadsFailed);
      return;
    }
    final saved = await PlatformIntegration.saveToDownloads(paths);
    if (!mounted) return;
    _toast(
      saved.isEmpty
          ? l10n.saveToDownloadsFailed
          : l10n.saveToDownloadsDone(saved.length),
    );
  }

  /// Only plain filesystem paths can be copied by the Android shell. Relocated
  /// SAF/MediaStore items are already visible in their chosen destination.
  static bool _copyablePath(String? path) =>
      path != null &&
      path.isNotEmpty &&
      path.startsWith('/') &&
      !path.startsWith('content://') &&
      !path.startsWith('file://');

  static List<String> _savePaths(HistoryEntry entry) {
    if (entry.items.isNotEmpty) {
      return [
        for (final item in entry.items)
          if (!item.external && _copyablePath(item.path)) item.path,
      ];
    }
    final path = entry.savePath;
    return _copyablePath(path) ? [path!] : const [];
  }

  /// Opens a completed receive at its saved location. A single item opens
  /// directly; multi-item sessions open their shared destination folder.
  static String _openPath(HistoryEntry entry) {
    if (entry.items.length == 1) return entry.items.first.path;
    final saved = entry.savePath;
    if (saved != null && saved.isNotEmpty) return saved;
    return entry.items.isNotEmpty ? entry.items.first.path : '';
  }

  Future<void> _open(HistoryEntry entry) async {
    final l10n = AppLocalizations.of(context);
    final path = _openPath(entry);
    if (path.isEmpty) return;
    var opened = false;
    try {
      if (PlatformIntegration.isAndroid) {
        // Relocated receives point at the visible destination (filesystem or
        // content URI); legacy rows still fall back to the receive folder.
        opened = await PlatformIntegration.openPath(path);
        if (!opened) {
          opened = await PlatformIntegration.openReceiveFolder();
        }
      } else {
        await NodeService.instance.openPath(path);
        opened = true;
      }
    } catch (_) {
      opened = false;
    }
    if (!opened && mounted) _toast(l10n.openLocationFailed);
  }
}

class _FilterTabs extends StatelessWidget {
  const _FilterTabs({required this.selected, required this.onSelected});

  final _HistoryFilter selected;
  final ValueChanged<_HistoryFilter> onSelected;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final palette = SparkPalette.of(context);
    final options = [
      (_HistoryFilter.all, l10n.filterAll),
      (_HistoryFilter.sent, l10n.filterSent),
      (_HistoryFilter.received, l10n.filterReceived),
      (_HistoryFilter.incomplete, l10n.filterIncomplete),
    ];

    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: palette.surfaceSunken,
        borderRadius: BorderRadius.circular(SparkRadii.sm),
        border: Border.all(color: palette.border),
      ),
      child: Wrap(
        spacing: 2,
        runSpacing: 2,
        children: [
          for (final (value, label) in options)
            _FilterTab(
              label: label,
              selected: value == selected,
              onTap: () => onSelected(value),
            ),
        ],
      ),
    );
  }
}

class _FilterTab extends StatelessWidget {
  const _FilterTab({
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
    return InkWell(
      borderRadius: BorderRadius.circular(SparkRadii.xs),
      onTap: onTap,
      child: AnimatedContainer(
        duration: SparkMotion.fast,
        padding: const EdgeInsets.symmetric(
          horizontal: SparkSpacing.md,
          vertical: 7,
        ),
        decoration: BoxDecoration(
          color: selected
              ? palette.surfaceRaised
              : palette.surfaceRaised.withValues(alpha: 0),
          borderRadius: BorderRadius.circular(SparkRadii.xs),
          border: Border.all(
            color: selected
                ? palette.border
                : palette.border.withValues(alpha: 0),
          ),
        ),
        child: Text(
          label,
          style: text.labelMedium?.copyWith(
            color: selected ? palette.textPrimary : palette.textSecondary,
            fontVariations: [FontVariation('wght', selected ? 600 : 500)],
          ),
        ),
      ),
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
    required this.onOpen,
  });

  final String title;
  final List<HistoryEntry> entries;
  final AppLocalizations l10n;
  final ValueChanged<HistoryEntry> onResume;
  final ValueChanged<HistoryEntry> onSave;
  final ValueChanged<HistoryEntry> onOpen;

  @override
  Widget build(BuildContext context) {
    final palette = SparkPalette.of(context);
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: text.labelMedium?.copyWith(color: palette.textTertiary),
        ),
        const SizedBox(height: SparkSpacing.sm),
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
                  onOpen: onOpen,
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
    required this.onOpen,
  });

  final HistoryEntry entry;
  final AppLocalizations l10n;
  final ValueChanged<HistoryEntry> onResume;
  final ValueChanged<HistoryEntry> onSave;
  final ValueChanged<HistoryEntry> onOpen;

  @override
  Widget build(BuildContext context) {
    final palette = SparkPalette.of(context);
    final text = Theme.of(context).textTheme;
    final canSave =
        PlatformIntegration.isAndroid &&
        !entry.sent &&
        entry.state == 'completed' &&
        _HistoryScreenState._savePaths(entry).isNotEmpty;
    final canOpen =
        !entry.sent &&
        entry.state == 'completed' &&
        _HistoryScreenState._openPath(entry).isNotEmpty;
    final tone = entry.failed
        ? palette.danger
        : entry.incomplete
        ? palette.warning
        : palette.success;
    final date = DateTime.fromMillisecondsSinceEpoch(entry.startedAt * 1000);
    final time =
        '${date.hour.toString().padLeft(2, '0')}:'
        '${date.minute.toString().padLeft(2, '0')}';

    final icon = Container(
      width: 38,
      height: 38,
      decoration: BoxDecoration(
        color: palette.surfaceSunken,
        borderRadius: BorderRadius.circular(SparkRadii.sm),
        border: Border.all(color: palette.border),
      ),
      child: Icon(
        entry.sent ? Icons.north_east_rounded : Icons.south_west_rounded,
        size: 18,
        color: palette.textSecondary,
      ),
    );

    final copy = Column(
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
              entry.sent ? Icons.north_east_rounded : Icons.south_west_rounded,
              size: 12,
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
    );

    final actions = <Widget>[
      if (entry.resumable)
        TextButton(
          onPressed: () => onResume(entry),
          child: Text(l10n.resumeTransfer),
        ),
      if (canOpen)
        TextButton(
          onPressed: () => onOpen(entry),
          child: Text(l10n.openLocation),
        ),
      if (canSave)
        TextButton(
          onPressed: () => onSave(entry),
          child: Text(l10n.saveToDownloads),
        ),
    ];

    final row = Padding(
      padding: const EdgeInsets.symmetric(vertical: SparkSpacing.md),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final compact = constraints.maxWidth < 620;
          if (compact) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    icon,
                    const SizedBox(width: SparkSpacing.md),
                    Expanded(child: copy),
                    const SizedBox(width: SparkSpacing.sm),
                    Text(
                      time,
                      style: SparkType.mono(
                        size: 10.5,
                        color: palette.textTertiary,
                      ),
                    ),
                  ],
                ),
                if (actions.isNotEmpty) ...[
                  const SizedBox(height: SparkSpacing.sm),
                  Padding(
                    padding: const EdgeInsets.only(left: 50),
                    child: Wrap(spacing: SparkSpacing.sm, children: actions),
                  ),
                ],
              ],
            );
          }
          return Row(
            children: [
              icon,
              const SizedBox(width: SparkSpacing.md),
              Expanded(child: copy),
              ...actions,
              const SizedBox(width: SparkSpacing.sm),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    time,
                    style: SparkType.mono(
                      size: 10.5,
                      color: palette.textTertiary,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Container(
                    width: 6,
                    height: 6,
                    decoration: BoxDecoration(
                      color: tone,
                      shape: BoxShape.circle,
                    ),
                  ),
                ],
              ),
            ],
          );
        },
      ),
    );
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(SparkRadii.sm),
        onTap: canOpen ? () => onOpen(entry) : null,
        child: row,
      ),
    );
  }
}
