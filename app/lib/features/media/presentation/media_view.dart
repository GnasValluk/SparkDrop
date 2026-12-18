import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sparkdrop/core/bridge/models.dart';
import 'package:sparkdrop/core/bridge/node_service.dart';
import 'package:sparkdrop/core/platform/platform_integration.dart';
import 'package:sparkdrop/core/state/app_state.dart';
import 'package:sparkdrop/core/state/node_state.dart';
import 'package:sparkdrop/core/state/ui_state.dart';
import 'package:sparkdrop/core/theme/tokens.dart';
import 'package:sparkdrop/core/utils/formatters.dart';
import 'package:sparkdrop/core/widgets/empty_state.dart';
import 'package:sparkdrop/core/widgets/page_scroll.dart';
import 'package:sparkdrop/core/widgets/section_header.dart';
import 'package:sparkdrop/core/widgets/spark_card.dart';
import 'package:sparkdrop/core/widgets/spark_notice.dart';
import 'package:sparkdrop/features/media/widgets/media_status_badge.dart';
import 'package:sparkdrop/l10n/generated/app_localizations.dart';

/// The Media segment: every completed receive, its saved path and whether the
/// files are still on disk.
///
/// Rust checks the filesystem; this surface only renders the status it gets
/// back, so a deleted or changed file is reported the same way on every
/// platform.
class MediaView extends ConsumerStatefulWidget {
  const MediaView({super.key});

  @override
  ConsumerState<MediaView> createState() => _MediaViewState();
}

class _MediaViewState extends ConsumerState<MediaView> {
  String? _busySession;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        ref.read(mediaFeedProvider.notifier).load(showSpinner: true);
      }
    });
  }

  Future<void> _open(MediaEntry entry) async {
    final path = entry.items.isNotEmpty
        ? entry.items.first.path
        : entry.savePath ?? '';
    if (path.isEmpty) return;
    await _revealPath(path);
  }

  Future<void> _revealFolder(MediaEntry entry) async {
    // On Android the completed file was published out of app storage; reveal
    // the chosen destination instead of the hidden staging folder.
    if (PlatformIntegration.isAndroid) {
      await _openReceiveFolder();
      return;
    }
    final path = entry.savePath?.isNotEmpty == true
        ? entry.savePath!
        : (entry.items.isNotEmpty ? entry.items.first.path : '');
    if (path.isEmpty) return;
    await _revealPath(path);
  }

  Future<void> _revealPath(String path) async {
    final l10n = AppLocalizations.of(context);
    try {
      await NodeService.instance.openPath(path);
    } catch (_) {
      if (mounted) {
        showSparkNotice(
          context,
          message: l10n.openLocationFailed,
          kind: SparkNoticeKind.error,
        );
      }
    }
  }

  Future<void> _remove(MediaEntry entry) async {
    final l10n = AppLocalizations.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        final palette = SparkPalette.of(dialogContext);
        return AlertDialog(
          icon: Icon(Icons.delete_outline_rounded, color: palette.danger),
          title: Text(l10n.mediaRemoveTitle),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: SparkSizes.dialogMax),
            child: Text(l10n.mediaRemoveBody),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(l10n.cancel),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: palette.danger,
                foregroundColor: palette.surface,
              ),
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text(l10n.mediaRemove),
            ),
          ],
        );
      },
    );
    if (confirmed != true || !mounted) return;
    setState(() => _busySession = entry.sessionId);
    try {
      final removed = await ref
          .read(mediaFeedProvider.notifier)
          .remove(entry.sessionId);
      if (!mounted) return;
      if (removed) {
        showSparkNotice(
          context,
          message: l10n.mediaRemoved,
          kind: SparkNoticeKind.info,
        );
      }
    } catch (error) {
      if (mounted) {
        showSparkNotice(
          context,
          message: '$error',
          kind: SparkNoticeKind.error,
        );
      }
    } finally {
      if (mounted) setState(() => _busySession = null);
    }
  }

  Future<void> _openReceiveFolder() async {
    final l10n = AppLocalizations.of(context);
    if (PlatformIntegration.isAndroid) {
      // The shell opens the chosen SAF/public folder; Rust's `receiveDir` is
      // app-private staging and must never be shown as the destination.
      try {
        final opened = await PlatformIntegration.openReceiveFolder();
        if (opened || !mounted) return;
      } catch (_) {}
      if (mounted) {
        showSparkNotice(
          context,
          message: l10n.openLocationFailed,
          kind: SparkNoticeKind.error,
        );
      }
      return;
    }
    final path = ref.read(nodeProvider).snapshot.status?.receiveDir ?? '';
    if (path.isEmpty) return;
    try {
      await NodeService.instance.openPath(path);
    } catch (_) {
      if (mounted) {
        showSparkNotice(
          context,
          message: l10n.openLocationFailed,
          kind: SparkNoticeKind.error,
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final palette = SparkPalette.of(context);
    final feed = ref.watch(mediaFeedProvider);
    final androidFolder = PlatformIntegration.isAndroid
        ? ref.watch(receiveFolderProvider)
        : null;

    return PageScroll(
      maxWidth: 1100,
      header: PageHeader(
        title: l10n.mediaTitle,
        subtitle: l10n.mediaSubtitle,
        trailing: OutlinedButton.icon(
          onPressed: feed.loading
              ? null
              : () => ref
                    .read(mediaFeedProvider.notifier)
                    .load(showSpinner: true),
          icon: const Icon(Icons.refresh_rounded, size: 18),
          label: Text(l10n.refresh),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (feed.error != null) ...[
            SparkCard(
              liftOnHover: false,
              borderColor: palette.danger.withValues(alpha: 0.35),
              child: Row(
                children: [
                  Icon(
                    Icons.error_outline_rounded,
                    color: palette.danger,
                    size: SparkSizes.iconMd,
                  ),
                  const SizedBox(width: SparkSpacing.sm),
                  Expanded(
                    child: Text(
                      feed.error!,
                      style: Theme.of(
                        context,
                      ).textTheme.bodySmall?.copyWith(color: palette.danger),
                    ),
                  ),
                  TextButton(
                    onPressed: () => ref
                        .read(mediaFeedProvider.notifier)
                        .load(showSpinner: true),
                    child: Text(l10n.refresh),
                  ),
                ],
              ),
            ),
            const SizedBox(height: SparkSpacing.xxl),
          ],
          if (feed.loading && feed.entries.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: SparkSpacing.huge),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (feed.entries.isEmpty)
            EmptyState(
              icon: Icons.inbox_outlined,
              title: l10n.mediaEmptyTitle,
              body: l10n.mediaEmptyBody,
              action: FilledButton.icon(
                onPressed: _openReceiveFolder,
                icon: const Icon(Icons.folder_open_rounded, size: 18),
                label: Text(l10n.homeOpenFolder),
              ),
            )
          else ...[
            if (feed.hasIssues) ...[
              _IssuesBanner(
                missing: feed.missingCount,
                changed: feed.changedCount,
              ),
              const SizedBox(height: SparkSpacing.xxl),
            ],
            for (final entry in feed.entries) ...[
              _MediaEntryCard(
                entry: entry,
                savedFolder: androidFolder,
                busy: _busySession == entry.sessionId,
                onOpen: () => _open(entry),
                onReveal: () => _revealFolder(entry),
                onRemove: () => _remove(entry),
              ),
              const SizedBox(height: SparkSpacing.md),
            ],
          ],
        ],
      ),
    );
  }
}

class _IssuesBanner extends StatelessWidget {
  const _IssuesBanner({required this.missing, required this.changed});

  final int missing;
  final int changed;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final palette = SparkPalette.of(context);
    final tone = missing > 0 ? palette.danger : palette.warning;
    return Container(
      padding: const EdgeInsets.all(SparkSpacing.md),
      decoration: BoxDecoration(
        color: tone.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(SparkRadii.md),
        border: Border.all(color: tone.withValues(alpha: 0.3)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            Icons.warning_amber_rounded,
            color: tone,
            size: SparkSizes.iconMd,
          ),
          const SizedBox(width: SparkSpacing.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  l10n.mediaIssuesTitle,
                  style: Theme.of(
                    context,
                  ).textTheme.titleSmall?.copyWith(color: tone),
                ),
                const SizedBox(height: 2),
                Text(
                  l10n.mediaIssuesBody(missing, changed),
                  style: Theme.of(
                    context,
                  ).textTheme.bodySmall?.copyWith(color: palette.textSecondary),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _MediaEntryCard extends StatelessWidget {
  const _MediaEntryCard({
    required this.entry,
    this.savedFolder,
    required this.busy,
    required this.onOpen,
    required this.onReveal,
    required this.onRemove,
  });

  final MediaEntry entry;

  /// Visible Android destination label; never show the app-private staging
  /// path there because files have been published to this folder.
  final String? savedFolder;
  final bool busy;
  final VoidCallback onOpen;
  final VoidCallback onReveal;
  final VoidCallback onRemove;

  String _title(AppLocalizations l10n) {
    final name = entry.items.isEmpty ? '' : entry.items.first.name;
    if (name.isNotEmpty) return name;
    final savePath = entry.savePath;
    if (savePath != null && savePath.isNotEmpty) {
      final parts = savePath.split(RegExp(r'[\\/]')).where((p) => p.isNotEmpty);
      if (parts.isNotEmpty) return parts.last;
    }
    return entry.peerName;
  }

  String _whenLabel(
    BuildContext context,
    AppLocalizations l10n,
    DateTime when,
  ) {
    final localizations = MaterialLocalizations.of(context);
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final day = DateTime(when.year, when.month, when.day);
    final days = today.difference(day).inDays;
    if (days <= 0) {
      return localizations.formatTimeOfDay(
        TimeOfDay.fromDateTime(when),
        alwaysUse24HourFormat: true,
      );
    }
    if (days == 1) return l10n.yesterday;
    return localizations.formatShortDate(when);
  }

  String _problemReason(AppLocalizations l10n, MediaItem item) {
    if (item.missing) return l10n.mediaItemMissing;
    if (item.modified) return l10n.mediaItemModified;
    return l10n.mediaItemUnknown;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final palette = SparkPalette.of(context);
    final text = Theme.of(context).textTheme;
    final item = entry.items.isEmpty ? null : entry.items.first;
    final title = _title(l10n);
    final storedPath = entry.savePath ?? '';
    final savePath = (savedFolder != null && savedFolder!.isNotEmpty)
        ? savedFolder!
        : storedPath;
    final problems = [
      for (final entry in entry.items)
        if (!entry.intact) entry,
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < SparkBreakpoints.compact;
        final meta = [
          entry.peerName,
          l10n.filesCount(entry.fileCount),
          formatBytes(entry.bytes),
          l10n.mediaReceivedAt(_whenLabel(context, l10n, entry.receivedAt)),
        ].where((part) => part.isNotEmpty).join(' · ');

        return SparkCard(
          liftOnHover: false,
          onTap: onOpen,
          padding: EdgeInsets.all(
            SparkSpacing.cardPadding(constraints.maxWidth),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: SparkSizes.iconTileSm,
                    height: SparkSizes.iconTileSm,
                    decoration: BoxDecoration(
                      color: palette.surfaceSunken,
                      borderRadius: BorderRadius.circular(SparkRadii.md),
                      border: Border.all(color: palette.border),
                    ),
                    child: Icon(
                      item == null
                          ? Icons.insert_drive_file_outlined
                          : mediaItemIcon(item),
                      size: SparkSizes.iconMd,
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
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: Text(
                                title,
                                style: text.titleSmall,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            const SizedBox(width: SparkSpacing.sm),
                            MediaStatusBadge(
                              status: entry.status,
                              dense: compact,
                            ),
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text(
                          meta,
                          style: text.bodySmall?.copyWith(
                            color: palette.textTertiary,
                          ),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              if (savePath.isNotEmpty) ...[
                const SizedBox(height: SparkSpacing.md),
                Row(
                  children: [
                    Icon(
                      Icons.folder_open_rounded,
                      size: SparkSizes.iconSm,
                      color: palette.textTertiary,
                    ),
                    const SizedBox(width: SparkSpacing.xs),
                    Flexible(
                      child: Text(
                        savePath,
                        style: SparkType.mono(
                          size: 11.5,
                          color: palette.textSecondary,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ],
              if (problems.isNotEmpty) ...[
                const SizedBox(height: SparkSpacing.md),
                for (final problem in problems.take(4))
                  Padding(
                    padding: const EdgeInsets.only(bottom: SparkSpacing.xs),
                    child: Row(
                      children: [
                        Icon(
                          problem.missing
                              ? Icons.delete_outline_rounded
                              : Icons.change_circle_outlined,
                          size: SparkSizes.iconSm,
                          color: problem.missing
                              ? palette.danger
                              : palette.warning,
                        ),
                        const SizedBox(width: SparkSpacing.xs),
                        Expanded(
                          child: Text.rich(
                            TextSpan(
                              children: [
                                TextSpan(text: problem.name),
                                TextSpan(
                                  text: ' · ${_problemReason(l10n, problem)}',
                                  style: TextStyle(
                                    color: problem.missing
                                        ? palette.danger
                                        : palette.warning,
                                  ),
                                ),
                              ],
                            ),
                            style: text.bodySmall?.copyWith(
                              color: palette.textSecondary,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ),
                if (entry.items.length > 4 && problems.length > 4)
                  Padding(
                    padding: const EdgeInsets.only(top: SparkSpacing.xs),
                    child: Text(
                      '+${problems.length - 4}',
                      style: text.labelSmall?.copyWith(
                        color: palette.textTertiary,
                      ),
                    ),
                  ),
              ],
              const SizedBox(height: SparkSpacing.md),
              Wrap(
                spacing: SparkSpacing.xs,
                runSpacing: SparkSpacing.xs,
                children: [
                  TextButton.icon(
                    onPressed: onOpen,
                    icon: const Icon(
                      Icons.open_in_new_rounded,
                      size: SparkSizes.iconSm,
                    ),
                    label: Text(l10n.mediaOpen),
                  ),
                  TextButton.icon(
                    onPressed: onReveal,
                    icon: const Icon(
                      Icons.folder_open_rounded,
                      size: SparkSizes.iconSm,
                    ),
                    label: Text(l10n.mediaReveal),
                  ),
                  TextButton.icon(
                    style: TextButton.styleFrom(
                      foregroundColor: palette.danger,
                    ),
                    onPressed: busy ? null : onRemove,
                    icon: busy
                        ? const SizedBox(
                            width: SparkSizes.progress,
                            height: SparkSizes.progress,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(
                            Icons.delete_outline_rounded,
                            size: SparkSizes.iconSm,
                          ),
                    label: Text(l10n.mediaRemove),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}
