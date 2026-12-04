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
import 'package:sparkdrop/core/widgets/path_input.dart';
import 'package:sparkdrop/core/widgets/link_badge.dart';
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
  bool _compress = true;
  bool _verify = true;
  bool _keepMetadata = true;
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
    final stats = _measure(_paths);

    return Scaffold(
      backgroundColor: palette.canvas,
      body: SafeArea(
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
                      SparkSpacing.huge,
                    ),
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(
                          maxWidth: SparkSpacing.maxContent,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            PageHeader(
                              title: l10n.sendTitle(
                                targets.isEmpty
                                    ? l10n.destination
                                    : targets.length == 1
                                    ? targets.first.name
                                    : l10n.sendToDevices(targets.length),
                              ),
                              subtitle: l10n.sendSubtitle,
                              trailing: StatusPill(
                                label: l10n.encryptedNote,
                                icon: Icons.lock_outline_rounded,
                                color: palette.success,
                              ),
                            ),
                            const SizedBox(height: SparkSpacing.xxl),
                            LayoutBuilder(
                              builder: (context, inner) {
                                final wide = inner.maxWidth >= 900;
                                final items = _ItemsCard(
                                  l10n: l10n,
                                  paths: _paths,
                                  onAdd: _addFiles,
                                  onAddFolder: _addFolder,
                                  onAddPaths: _addPaths,
                                  onRemove: (path) =>
                                      setState(() => _paths.remove(path)),
                                );
                                final summary = _SummaryCard(
                                  l10n: l10n,
                                  devices: targets,
                                  maxTargets: _maxTargets,
                                  paths: _paths,
                                  stats: stats,
                                  compress: _compress,
                                  verify: _verify,
                                  keepMetadata: _keepMetadata,
                                  busy: _busy,
                                  onCompress: (value) =>
                                      setState(() => _compress = value),
                                  onVerify: (value) =>
                                      setState(() => _verify = value),
                                  onKeepMetadata: (value) =>
                                      setState(() => _keepMetadata = value),
                                  onPickDevices: _pickTargets,
                                  onRemoveTarget: (id) =>
                                      setState(() => _targetIds.remove(id)),
                                  onStart: _start,
                                );
                                if (!wide) {
                                  return Column(
                                    children: [
                                      items,
                                      const SizedBox(height: SparkSpacing.lg),
                                      summary,
                                    ],
                                  );
                                }
                                return Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Expanded(flex: 7, child: items),
                                    const SizedBox(width: SparkSpacing.xxl),
                                    SizedBox(width: 390, child: summary),
                                  ],
                                );
                              },
                            ),
                            const SizedBox(height: SparkSpacing.xxl),
                            Text(
                              l10n.encryptedNote,
                              style: Theme.of(context).textTheme.bodySmall
                                  ?.copyWith(color: palette.textTertiary),
                            ),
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

  Future<void> _pickTargets() async {
    final l10n = AppLocalizations.of(context);
    final peers = ref
        .read(nodeProvider)
        .snapshot
        .peers
        .where((peer) => peer.online)
        .toList();
    if (peers.isEmpty) {
      showSparkNotice(
        context,
        message: l10n.noOnlineDevicesBody,
        kind: SparkNoticeKind.warning,
      );
      return;
    }
    final picked = await showDialog<List<String>>(
      context: context,
      builder: (context) => _TargetPickerDialog(
        peers: peers,
        initial: _targetIds,
        maxTargets: _maxTargets,
      ),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _targetIds
        ..clear()
        ..addAll(picked);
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
    if (_targetIds.isEmpty) {
      await _pickTargets();
      if (_targetIds.isEmpty || !mounted) return;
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

class _TargetPickerDialog extends StatefulWidget {
  const _TargetPickerDialog({
    required this.peers,
    required this.initial,
    required this.maxTargets,
  });

  final List<PeerDevice> peers;
  final List<String> initial;
  final int maxTargets;

  @override
  State<_TargetPickerDialog> createState() => _TargetPickerDialogState();
}

class _TargetPickerDialogState extends State<_TargetPickerDialog> {
  late final Set<String> _selected = {
    for (final peer in widget.peers)
      if (widget.initial.any((id) => peer.id == id || peer.id.startsWith(id)))
        peer.id,
  };

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final palette = SparkPalette.of(context);
    final full = _selected.length >= widget.maxTargets;
    return AlertDialog(
      title: Text(l10n.destination),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 380),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              l10n.recipientLimit(widget.maxTargets),
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(color: palette.textTertiary),
            ),
            const SizedBox(height: SparkSpacing.sm),
            Flexible(
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final peer in widget.peers)
                      CheckboxListTile(
                        dense: true,
                        value: _selected.contains(peer.id),
                        onChanged: (value) {
                          setState(() {
                            if (value ?? false) {
                              if (_selected.length < widget.maxTargets) {
                                _selected.add(peer.id);
                              }
                            } else {
                              _selected.remove(peer.id);
                            }
                          });
                        },
                        secondary: Icon(peer.icon, size: 20),
                        title: Text(peer.name),
                        subtitle: Text(peer.ip),
                        controlAffinity: ListTileControlAffinity.trailing,
                      ),
                    if (full)
                      Padding(
                        padding: const EdgeInsets.only(top: SparkSpacing.xs),
                        child: Text(
                          l10n.recipientLimitReached,
                          style: Theme.of(context).textTheme.labelSmall
                              ?.copyWith(color: palette.textTertiary),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_selected.toList()),
          child: Text(l10n.commonDone),
        ),
      ],
    );
  }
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

class _ItemsCard extends StatelessWidget {
  const _ItemsCard({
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
          color: _hovered ? palette.surfaceSunken : Colors.transparent,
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

PeerAddress? _recommended(PeerDevice peer) {
  for (final address in peer.addresses) {
    if (address.recommended) return address;
  }
  return peer.addresses.isEmpty ? null : peer.addresses.first;
}

class _SummaryCard extends StatelessWidget {
  const _SummaryCard({
    required this.l10n,
    required this.devices,
    required this.maxTargets,
    required this.paths,
    required this.stats,
    required this.compress,
    required this.verify,
    required this.keepMetadata,
    required this.busy,
    required this.onCompress,
    required this.onVerify,
    required this.onKeepMetadata,
    required this.onPickDevices,
    required this.onRemoveTarget,
    required this.onStart,
  });

  final AppLocalizations l10n;
  final List<PeerDevice> devices;
  final int maxTargets;
  final List<String> paths;
  final ({int bytes, int files}) stats;
  final bool compress;
  final bool verify;
  final bool keepMetadata;
  final bool busy;
  final ValueChanged<bool> onCompress;
  final ValueChanged<bool> onVerify;
  final ValueChanged<bool> onKeepMetadata;
  final VoidCallback onPickDevices;
  final ValueChanged<String> onRemoveTarget;
  final VoidCallback onStart;

  @override
  Widget build(BuildContext context) {
    final palette = SparkPalette.of(context);
    final text = Theme.of(context).textTheme;
    return SparkCard(
      padding: const EdgeInsets.all(SparkSpacing.xl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text(l10n.readyToSend, style: text.titleMedium)),
              const SizedBox(width: SparkSpacing.sm),
              StatusPill(
                label: formatBytes(stats.bytes),
                dense: true,
                color: palette.textSecondary,
              ),
            ],
          ),
          const SizedBox(height: SparkSpacing.xs),
          Text(
            l10n.itemsCount(stats.files),
            style: text.bodySmall?.copyWith(color: palette.textTertiary),
          ),
          const SizedBox(height: SparkSpacing.xl),
          Row(
            children: [
              Text(
                l10n.destination,
                style: text.labelMedium?.copyWith(color: palette.textTertiary),
              ),
              const Spacer(),
              if (devices.isNotEmpty)
                Text(
                  l10n.sendingToCount(devices.length),
                  style: text.labelSmall?.copyWith(color: palette.textTertiary),
                ),
            ],
          ),
          const SizedBox(height: SparkSpacing.sm),
          if (devices.isEmpty)
            OutlinedButton.icon(
              onPressed: onPickDevices,
              icon: const Icon(Icons.devices_other_rounded, size: 18),
              label: Text(l10n.addRecipient),
            )
          else
            Wrap(
              spacing: SparkSpacing.sm,
              runSpacing: SparkSpacing.sm,
              children: [
                for (final device in devices)
                  InputChip(
                    avatar: Icon(device.icon, size: 16),
                    label: Text(device.name),
                    deleteButtonTooltipMessage: l10n.cancel,
                    onDeleted: () => onRemoveTarget(device.id),
                  ),
                if (devices.length < maxTargets)
                  ActionChip(
                    avatar: const Icon(Icons.add_rounded, size: 16),
                    label: Text(l10n.addRecipient),
                    onPressed: onPickDevices,
                  ),
              ],
            ),
          if (devices.length == 1 && !devices.first.trusted) ...[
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
          if (devices.length == 1 && devices.first.addresses.isNotEmpty) ...[
            const SizedBox(height: SparkSpacing.md),
            Row(
              children: [
                Text(
                  l10n.routeAuto,
                  style: text.labelSmall?.copyWith(color: palette.textTertiary),
                ),
                const SizedBox(width: SparkSpacing.sm),
                if (_recommended(devices.first) case final recommended?)
                  LinkChip(
                    kind: recommended.kind,
                    mbps: recommended.mbps,
                    rttMs: recommended.rttMs,
                    dense: true,
                    highlighted: true,
                  ),
                const Spacer(),
                TextButton(
                  onPressed: devices.first.hasRoutes
                      ? () => RoutePickerSheet.show(context, devices.first)
                      : null,
                  child: Text(l10n.routeChange),
                ),
              ],
            ),
          ],
          const SizedBox(height: SparkSpacing.xl),
          Text(
            l10n.transferOptions,
            style: text.labelMedium?.copyWith(color: palette.textTertiary),
          ),
          const SizedBox(height: SparkSpacing.xs),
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
          const SizedBox(height: SparkSpacing.xl),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: busy || paths.isEmpty ? null : onStart,
              icon: const Icon(Icons.arrow_upward_rounded, size: 18),
              label: Text(busy ? l10n.pairWaiting : l10n.startTransfer),
            ),
          ),
          const SizedBox(height: SparkSpacing.md),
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
    final palette = SparkPalette.of(context);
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
