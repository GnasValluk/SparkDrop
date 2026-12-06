import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:sparkdrop/core/bridge/models.dart';
import 'package:sparkdrop/core/bridge/node_service.dart';
import 'package:sparkdrop/core/state/node_state.dart';
import 'package:sparkdrop/core/theme/tokens.dart';
import 'package:sparkdrop/core/utils/formatters.dart';
import 'package:sparkdrop/core/widgets/link_badge.dart';
import 'package:sparkdrop/core/widgets/path_input.dart';
import 'package:sparkdrop/core/widgets/section_header.dart';
import 'package:sparkdrop/core/widgets/spark_card.dart';
import 'package:sparkdrop/core/widgets/spark_notice.dart';
import 'package:sparkdrop/core/widgets/status_pill.dart';
import 'package:sparkdrop/features/connection/widgets/route_picker_sheet.dart';
import 'package:sparkdrop/l10n/generated/app_localizations.dart';

class SendScreen extends ConsumerStatefulWidget {
  const SendScreen({
    super.key,
    this.deviceIds = const [],
    this.initialPaths = const [],
  });

  final List<String> deviceIds;
  final List<String> initialPaths;

  @override
  ConsumerState<SendScreen> createState() => _SendScreenState();
}

class _SendScreenState extends ConsumerState<SendScreen> {
  late final List<String> _paths = [...widget.initialPaths];
  late final List<String> _targetIds = [...widget.deviceIds];
  bool _busy = false;

  /// Concurrent send targets allowed by the 0.1.3 scope: three on desktop,
  /// two on mobile. Each target is an independent Rust session.
  int get _maxTargets => Platform.isAndroid ? 2 : 3;

  PeerDevice? _resolvePeer(List<PeerDevice> peers, String id) {
    for (final peer in peers) {
      if (peer.id == id || peer.id.startsWith(id)) return peer;
    }
    return null;
  }

  List<PeerDevice> _targets(List<PeerDevice> peers) {
    return [for (final id in _targetIds) ?_resolvePeer(peers, id)];
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final palette = SparkPalette.of(context);
    final snapshot = ref.watch(nodeProvider).snapshot;
    final targets = _targets(snapshot.peers);
    final online = snapshot.peers.where((peer) => peer.online).toList();
    final stats = _measure(_paths);

    return Scaffold(
      backgroundColor: palette.canvas,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            _TopBar(l10n: l10n),
            Expanded(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final gutter = SparkSpacing.gutter(constraints.maxWidth);
                  return SingleChildScrollView(
                    padding: EdgeInsets.fromLTRB(
                      gutter,
                      gutter,
                      gutter,
                      SparkSpacing.xxl,
                    ),
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 820),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            PageHeader(
                              title: l10n.sendFilesTitle,
                              subtitle: l10n.sendSubtitle,
                              trailing: StatusPill(
                                label: l10n.encryptedNote,
                                icon: Icons.lock_outline_rounded,
                                color: palette.success,
                              ),
                            ),
                            const SizedBox(height: SparkSpacing.xxl),
                            _FilesCard(
                              l10n: l10n,
                              paths: _paths,
                              onAdd: _addFiles,
                              onAddFolder: _addFolder,
                              onAddPaths: _addPaths,
                              onRemove: (path) =>
                                  setState(() => _paths.remove(path)),
                            ),
                            const SizedBox(height: SparkSpacing.lg),
                            _DestinationCard(
                              l10n: l10n,
                              peers: online,
                              selected: targets,
                              maxTargets: _maxTargets,
                              onToggle: _toggleTarget,
                              onRefresh: () =>
                                  ref.read(nodeProvider.notifier).refresh(),
                              onRoute: (peer) =>
                                  RoutePickerSheet.show(context, peer),
                            ),
                            const SizedBox(height: SparkSpacing.lg),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: _SendBar(
        l10n: l10n,
        stats: stats,
        targets: targets.length,
        busy: _busy,
        enabled: !_busy && _paths.isNotEmpty && targets.isNotEmpty,
        onStart: _start,
      ),
    );
  }

  Future<void> _addFiles() async {
    final paths = await NodeService.instance.pickPaths(
      folders: false,
      multiple: true,
    );
    if (!mounted) return;
    setState(() => _paths.addAll(paths.where((p) => !_paths.contains(p))));
  }

  Future<void> _addFolder() async {
    final paths = await NodeService.instance.pickPaths(
      folders: true,
      multiple: false,
    );
    if (!mounted) return;
    setState(() => _paths.addAll(paths.where((p) => !_paths.contains(p))));
  }

  void _addPaths(List<String> paths) {
    if (paths.isEmpty || !mounted) return;
    setState(() => _paths.addAll(paths.where((p) => !_paths.contains(p))));
  }

  void _toggleTarget(PeerDevice peer) {
    setState(() {
      if (_targetIds.any((id) => peer.id == id || peer.id.startsWith(id))) {
        _targetIds.removeWhere((id) => peer.id == id || peer.id.startsWith(id));
        return;
      }
      if (_targetIds.length < _maxTargets) _targetIds.add(peer.id);
    });
  }

  /// Splits the configured connection budget across independent sessions so
  /// two or three simultaneous sends do not multiply the thread count.
  static int? _streamsFor(int targets, int maxThreads) {
    if (maxThreads <= 0) return null;
    if (targets <= 1) return maxThreads;
    return math.max(1, math.min(8, maxThreads ~/ targets));
  }

  Future<void> _start() async {
    final l10n = AppLocalizations.of(context);
    if (_paths.isEmpty) {
      showSparkNotice(
        context,
        message: l10n.chooseFiles,
        kind: SparkNoticeKind.warning,
      );
      return;
    }
    final peers = ref.read(nodeProvider).snapshot.peers;
    final targets = _targets(peers).where((peer) => peer.online).toList();
    if (targets.isEmpty) {
      showSparkNotice(
        context,
        message: l10n.noOnlineDevicesBody,
        kind: SparkNoticeKind.warning,
      );
      return;
    }

    setState(() => _busy = true);
    final maxThreads = ref.read(nodeProvider).snapshot.status?.maxThreads ?? 0;
    final streams = _streamsFor(targets.length, maxThreads);
    var started = 0;
    String? failure;
    await Future.wait(
      targets.map((target) async {
        try {
          await ref
              .read(nodeProvider.notifier)
              .send(peer: target.id, paths: _paths, streams: streams);
          started++;
        } catch (error) {
          failure ??= error.toString();
        }
      }),
    );
    if (!mounted) return;
    setState(() => _busy = false);
    if (started == 0) {
      showSparkNotice(
        context,
        message: failure ?? l10n.speedTestFailed,
        kind: SparkNoticeKind.error,
      );
      return;
    }
    if (started < targets.length) {
      showSparkNotice(
        context,
        message: l10n.startedSessions(started, targets.length),
        kind: SparkNoticeKind.warning,
      );
    }
    context.go('/transfers');
  }
}

String _baseName(String path) {
  final normalized = path.replaceAll('\\', '/');
  final trimmed = normalized.endsWith('/')
      ? normalized.substring(0, normalized.length - 1)
      : normalized;
  final index = trimmed.lastIndexOf('/');
  return index < 0 ? trimmed : trimmed.substring(index + 1);
}

String _parentPath(String path) {
  final normalized = path.replaceAll('\\', '/');
  final index = normalized.lastIndexOf('/');
  return index <= 0 ? normalized : normalized.substring(0, index);
}

({int bytes, int files}) _measure(List<String> paths) {
  var bytes = 0;
  var files = 0;
  for (final path in paths) {
    final type = FileSystemEntity.typeSync(path);
    if (type == FileSystemEntityType.file) {
      bytes += File(path).lengthSync();
      files += 1;
    } else if (type == FileSystemEntityType.directory) {
      try {
        for (final entry in Directory(path).listSync(followLinks: false)) {
          if (entry is File) {
            bytes += entry.lengthSync();
            files += 1;
          } else if (entry is Directory) {
            files += 1;
          }
        }
      } on FileSystemException {
        files += 1;
      }
    }
  }
  return (bytes: bytes, files: files);
}

class _TopBar extends StatelessWidget {
  const _TopBar({required this.l10n});

  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context) {
    final palette = SparkPalette.of(context);
    final text = Theme.of(context).textTheme;
    final showPill = MediaQuery.sizeOf(context).width >= 560;
    return Container(
      height: 56,
      padding: const EdgeInsets.symmetric(horizontal: SparkSpacing.lg),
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
          const SizedBox(width: SparkSpacing.xs),
          Expanded(
            child: Text(
              'SparkDrop / ${l10n.send}',
              style: text.labelLarge,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          if (showPill)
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

class _FilesCard extends StatelessWidget {
  const _FilesCard({
    required this.l10n,
    required this.paths,
    required this.onAdd,
    required this.onAddFolder,
    required this.onAddPaths,
    required this.onRemove,
  });

  final AppLocalizations l10n;
  final List<String> paths;
  final VoidCallback onAdd;
  final VoidCallback onAddFolder;
  final ValueChanged<List<String>> onAddPaths;
  final ValueChanged<String> onRemove;

  @override
  Widget build(BuildContext context) {
    final palette = SparkPalette.of(context);
    final text = Theme.of(context).textTheme;

    final actions = Wrap(
      spacing: SparkSpacing.sm,
      runSpacing: SparkSpacing.sm,
      alignment: WrapAlignment.end,
      children: [
        TextButton.icon(
          onPressed: onAddFolder,
          icon: const Icon(Icons.create_new_folder_outlined, size: 18),
          label: Text(l10n.chooseFolder),
        ),
        TextButton.icon(
          onPressed: onAdd,
          icon: const Icon(Icons.add_rounded, size: 18),
          label: Text(l10n.addMore),
        ),
      ],
    );

    return SparkCard(
      padding: const EdgeInsets.all(SparkSpacing.xl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          LayoutBuilder(
            builder: (context, constraints) {
              if (constraints.maxWidth < 520) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      l10n.itemsCount(paths.length),
                      style: text.titleMedium,
                    ),
                    const SizedBox(height: SparkSpacing.xs),
                    actions,
                  ],
                );
              }
              return Row(
                children: [
                  Text(l10n.itemsCount(paths.length), style: text.titleMedium),
                  const Spacer(),
                  actions,
                ],
              );
            },
          ),
          const SizedBox(height: SparkSpacing.md),
          PathInputField(onPaths: onAddPaths),
          const SizedBox(height: SparkSpacing.md),
          if (paths.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: SparkSpacing.xl),
              child: Center(
                child: Text(
                  l10n.chooseFiles,
                  style: text.bodyMedium?.copyWith(color: palette.textTertiary),
                ),
              ),
            )
          else
            for (var i = 0; i < paths.length; i++) ...[
              _ItemRow(
                path: paths[i],
                cancelLabel: l10n.cancel,
                onRemove: () => onRemove(paths[i]),
              ),
              if (i != paths.length - 1)
                Divider(color: palette.border, height: 1),
            ],
        ],
      ),
    );
  }
}

class _ItemRow extends StatefulWidget {
  const _ItemRow({
    required this.path,
    required this.cancelLabel,
    required this.onRemove,
  });

  final String path;
  final String cancelLabel;
  final VoidCallback onRemove;

  @override
  State<_ItemRow> createState() => _ItemRowState();
}

class _ItemRowState extends State<_ItemRow> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final palette = SparkPalette.of(context);
    final text = Theme.of(context).textTheme;
    final type = FileSystemEntity.typeSync(widget.path);
    final folder = type == FileSystemEntityType.directory;
    final size = type == FileSystemEntityType.file
        ? File(widget.path).lengthSync()
        : null;
    final icon = folder
        ? Icons.folder_rounded
        : Icons.insert_drive_file_rounded;

    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: AnimatedContainer(
        duration: SparkMotion.fast,
        padding: const EdgeInsets.symmetric(
          vertical: SparkSpacing.md,
          horizontal: SparkSpacing.sm,
        ),
        decoration: BoxDecoration(
          color: _hovered
              ? palette.surfaceSunken
              : palette.surfaceSunken.withValues(alpha: 0),
          borderRadius: BorderRadius.circular(SparkRadii.sm),
        ),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: palette.surfaceSunken,
                borderRadius: BorderRadius.circular(SparkRadii.sm),
                border: Border.all(color: palette.border),
              ),
              child: Icon(icon, color: palette.textSecondary, size: 20),
            ),
            const SizedBox(width: SparkSpacing.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    _baseName(widget.path),
                    style: text.titleSmall,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    _parentPath(widget.path),
                    style: text.bodySmall?.copyWith(
                      color: palette.textTertiary,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            const SizedBox(width: SparkSpacing.md),
            Text(
              size == null ? '—' : formatBytes(size),
              style: SparkType.mono(size: 12, color: palette.textSecondary),
            ),
            const SizedBox(width: SparkSpacing.xs),
            IconButton(
              tooltip: widget.cancelLabel,
              onPressed: widget.onRemove,
              icon: const Icon(Icons.close_rounded, size: 18),
              visualDensity: VisualDensity.compact,
            ),
          ],
        ),
      ),
    );
  }
}

class _DestinationCard extends StatelessWidget {
  const _DestinationCard({
    required this.l10n,
    required this.peers,
    required this.selected,
    required this.maxTargets,
    required this.onToggle,
    required this.onRefresh,
    required this.onRoute,
  });

  final AppLocalizations l10n;
  final List<PeerDevice> peers;
  final List<PeerDevice> selected;
  final int maxTargets;
  final ValueChanged<PeerDevice> onToggle;
  final VoidCallback onRefresh;
  final ValueChanged<PeerDevice> onRoute;

  @override
  Widget build(BuildContext context) {
    final palette = SparkPalette.of(context);
    final text = Theme.of(context).textTheme;
    final full = selected.length >= maxTargets;
    final routePeer = selected.length == 1 ? selected.first : null;

    return SparkCard(
      padding: const EdgeInsets.all(SparkSpacing.xl),
      liftOnHover: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(l10n.destination, style: text.titleMedium),
                    const SizedBox(height: 2),
                    Text(
                      l10n.selectDevicesHint,
                      style: text.bodySmall?.copyWith(
                        color: palette.textTertiary,
                      ),
                    ),
                  ],
                ),
              ),
              StatusPill(
                label: '${selected.length}/$maxTargets',
                dense: true,
                color: selected.isEmpty
                    ? palette.textTertiary
                    : palette.primary,
              ),
            ],
          ),
          const SizedBox(height: SparkSpacing.md),
          if (peers.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: SparkSpacing.md),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      l10n.noOnlineDevicesBody,
                      style: text.bodySmall?.copyWith(
                        color: palette.textTertiary,
                      ),
                    ),
                  ),
                  TextButton.icon(
                    onPressed: onRefresh,
                    icon: const Icon(Icons.refresh_rounded, size: 16),
                    label: Text(l10n.refresh),
                  ),
                ],
              ),
            )
          else
            for (final peer in peers) ...[
              _PeerOption(
                peer: peer,
                selected: selected.any((item) => item.id == peer.id),
                enabled: selected.any((item) => item.id == peer.id) || !full,
                trustedLabel: l10n.trusted,
                onTap: () => onToggle(peer),
              ),
              const SizedBox(height: SparkSpacing.xs),
            ],
          if (routePeer != null) ...[
            const SizedBox(height: SparkSpacing.sm),
            _RouteRow(
              l10n: l10n,
              peer: routePeer,
              onTap: () => onRoute(routePeer),
            ),
          ],
          if (selected.length == 1 && !selected.first.trusted) ...[
            const SizedBox(height: SparkSpacing.sm),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  Icons.info_outline_rounded,
                  size: 14,
                  color: palette.textTertiary,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    l10n.oneOffSendHint,
                    style: text.labelSmall?.copyWith(
                      color: palette.textTertiary,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _PeerOption extends StatelessWidget {
  const _PeerOption({
    required this.peer,
    required this.selected,
    required this.enabled,
    required this.trustedLabel,
    required this.onTap,
  });

  final PeerDevice peer;
  final bool selected;
  final bool enabled;
  final String trustedLabel;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = SparkPalette.of(context);
    final text = Theme.of(context).textTheme;
    return Opacity(
      opacity: enabled ? 1 : 0.45,
      child: InkWell(
        borderRadius: BorderRadius.circular(SparkRadii.md),
        onTap: enabled ? onTap : null,
        child: AnimatedContainer(
          duration: SparkMotion.fast,
          padding: const EdgeInsets.symmetric(
            horizontal: SparkSpacing.md,
            vertical: SparkSpacing.md,
          ),
          decoration: BoxDecoration(
            color: selected ? palette.brandSoft : palette.surfaceSunken,
            borderRadius: BorderRadius.circular(SparkRadii.md),
            border: Border.all(
              color: selected
                  ? palette.accent.withValues(alpha: 0.45)
                  : palette.border,
            ),
          ),
          child: Row(
            children: [
              Icon(
                peer.icon,
                size: 22,
                color: selected ? palette.brand : palette.textSecondary,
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
                            peer.name,
                            style: text.titleSmall,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (peer.trusted) ...[
                          const SizedBox(width: 6),
                          Icon(
                            Icons.verified_user_rounded,
                            size: 13,
                            color: palette.success,
                          ),
                          const SizedBox(width: 3),
                          Text(
                            trustedLabel,
                            style: text.labelSmall?.copyWith(
                              color: palette.success,
                            ),
                          ),
                        ],
                      ],
                    ),
                    Text(
                      '${platformLabel(peer.platform)} · ${peer.ip}',
                      style: text.bodySmall?.copyWith(
                        color: palette.textTertiary,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: SparkSpacing.sm),
              Icon(
                selected
                    ? Icons.check_circle_rounded
                    : Icons.radio_button_unchecked_rounded,
                size: 20,
                color: selected ? palette.primary : palette.textTertiary,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RouteRow extends StatelessWidget {
  const _RouteRow({
    required this.l10n,
    required this.peer,
    required this.onTap,
  });

  final AppLocalizations l10n;
  final PeerDevice peer;
  final VoidCallback onTap;

  PeerAddress? get _recommended {
    for (final address in peer.addresses) {
      if (address.recommended) return address;
    }
    return peer.addresses.isEmpty ? null : peer.addresses.first;
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final palette = SparkPalette.of(context);
    final recommended = _recommended;
    return Row(
      children: [
        Text(
          l10n.routeAuto,
          style: text.labelSmall?.copyWith(color: palette.textTertiary),
        ),
        const SizedBox(width: SparkSpacing.sm),
        if (recommended != null)
          LinkChip(
            kind: recommended.kind,
            mbps: recommended.mbps,
            rttMs: recommended.rttMs,
            dense: true,
            highlighted: true,
          ),
        const Spacer(),
        TextButton(
          onPressed: peer.hasRoutes ? onTap : null,
          child: Text(l10n.routeChange),
        ),
      ],
    );
  }
}

class _SendBar extends StatelessWidget {
  const _SendBar({
    required this.l10n,
    required this.stats,
    required this.targets,
    required this.busy,
    required this.enabled,
    required this.onStart,
  });

  final AppLocalizations l10n;
  final ({int bytes, int files}) stats;
  final int targets;
  final bool busy;
  final bool enabled;
  final VoidCallback onStart;

  @override
  Widget build(BuildContext context) {
    final palette = SparkPalette.of(context);
    final text = Theme.of(context).textTheme;
    final gutter = SparkSpacing.gutter(MediaQuery.sizeOf(context).width);
    return SafeArea(
      top: false,
      child: Container(
        decoration: BoxDecoration(
          color: palette.surface,
          border: Border(top: BorderSide(color: palette.border)),
        ),
        padding: EdgeInsets.fromLTRB(
          gutter,
          SparkSpacing.md,
          gutter,
          SparkSpacing.md,
        ),
        // `heightFactor: 1` keeps the bar shrink-wrapped. A plain Center would
        // expand to the full window height, and because this widget is the
        // Scaffold's bottomNavigationBar that leaves the body with zero height.
        child: Align(
          alignment: Alignment.center,
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 820),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        formatBytes(stats.bytes),
                        style: SparkType.mono(
                          size: 14,
                          weight: 600,
                          color: palette.textPrimary,
                        ),
                      ),
                      Text(
                        l10n.itemsCount(stats.files),
                        style: text.labelSmall?.copyWith(
                          color: palette.textTertiary,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: SparkSpacing.md),
                FilledButton.icon(
                  onPressed: enabled ? onStart : null,
                  icon: const Icon(Icons.arrow_upward_rounded, size: 18),
                  label: Text(
                    busy
                        ? l10n.pairWaiting
                        : targets > 0
                        ? l10n.sendCount(targets)
                        : l10n.sendNow,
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
