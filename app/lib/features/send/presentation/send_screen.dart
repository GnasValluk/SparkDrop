import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:sparkdrop/core/bridge/models.dart';
import 'package:sparkdrop/core/bridge/node_service.dart';
import 'package:sparkdrop/core/state/node_state.dart';
import 'package:sparkdrop/core/theme/tokens.dart';
import 'package:sparkdrop/core/utils/formatters.dart';
import 'package:sparkdrop/core/widgets/path_input.dart';
import 'package:sparkdrop/core/widgets/section_header.dart';
import 'package:sparkdrop/core/widgets/spark_card.dart';
import 'package:sparkdrop/core/widgets/status_pill.dart';
import 'package:sparkdrop/l10n/generated/app_localizations.dart';

class SendScreen extends ConsumerStatefulWidget {
  const SendScreen({super.key, this.deviceId, this.initialPaths = const []});

  final String? deviceId;
  final List<String> initialPaths;

  @override
  ConsumerState<SendScreen> createState() => _SendScreenState();
}

class _SendScreenState extends ConsumerState<SendScreen> {
  late final List<String> _paths = [...widget.initialPaths];
  bool _compress = true;
  bool _verify = true;
  bool _keepMetadata = true;
  bool _busy = false;

  PeerDevice? _peer(List<PeerDevice> peers) {
    final id = widget.deviceId;
    if (id == null) return null;
    for (final peer in peers) {
      if (peer.id == id || peer.id.startsWith(id)) return peer;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final palette = SparkPalette.of(context);
    final snapshot = ref.watch(nodeProvider).snapshot;
    final device = _peer(snapshot.peers);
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
                                device?.name ?? l10n.destination,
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
                                  device: device,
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
                                  onPickDevice: _pickDevice,
                                  onStart: () => _start(device),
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

  Future<void> _pickDevice() async {
    final l10n = AppLocalizations.of(context);
    final peers = ref
        .read(nodeProvider)
        .snapshot
        .peers
        .where((peer) => peer.online)
        .toList();
    final id = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.destination),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 360),
          child: peers.isEmpty
              ? Text(l10n.noDevicesBody)
              : SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (final peer in peers)
                        ListTile(
                          leading: Icon(peer.icon),
                          title: Text(peer.name),
                          subtitle: Text(peer.ip),
                          onTap: () => Navigator.of(context).pop(peer.id),
                        ),
                    ],
                  ),
                ),
        ),
      ),
    );
    if (id == null || !mounted) return;
    context.pushReplacement(
      '/send?device=${Uri.encodeComponent(id)}'
      '&paths=${Uri.encodeComponent(_jsonPaths())}',
    );
  }

  String _jsonPaths() => jsonEncode(_paths);

  Future<void> _start(PeerDevice? device) async {
    final l10n = AppLocalizations.of(context);
    if (device == null) {
      await _pickDevice();
      return;
    }
    if (_paths.isEmpty) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(l10n.chooseFiles), width: 320));
      return;
    }
    setState(() => _busy = true);
    try {
      final settings = ref.read(nodeProvider).snapshot.status;
      await ref
          .read(nodeProvider.notifier)
          .send(
            peer: device.id,
            paths: _paths,
            streams: settings == null || settings.maxThreads <= 0
                ? null
                : settings.maxThreads,
          );
      if (mounted) context.go('/transfers');
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('$error'), width: 520));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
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

class _SummaryCard extends StatelessWidget {
  const _SummaryCard({
    required this.l10n,
    required this.device,
    required this.paths,
    required this.stats,
    required this.compress,
    required this.verify,
    required this.keepMetadata,
    required this.busy,
    required this.onCompress,
    required this.onVerify,
    required this.onKeepMetadata,
    required this.onPickDevice,
    required this.onStart,
  });

  final AppLocalizations l10n;
  final PeerDevice? device;
  final List<String> paths;
  final ({int bytes, int files}) stats;
  final bool compress;
  final bool verify;
  final bool keepMetadata;
  final bool busy;
  final ValueChanged<bool> onCompress;
  final ValueChanged<bool> onVerify;
  final ValueChanged<bool> onKeepMetadata;
  final VoidCallback onPickDevice;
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
          Text(
            l10n.destination,
            style: text.labelMedium?.copyWith(color: palette.textTertiary),
          ),
          const SizedBox(height: SparkSpacing.sm),
          InkWell(
            borderRadius: BorderRadius.circular(SparkRadii.md),
            onTap: onPickDevice,
            child: Container(
              padding: const EdgeInsets.all(SparkSpacing.md),
              decoration: BoxDecoration(
                color: palette.surfaceSunken,
                borderRadius: BorderRadius.circular(SparkRadii.md),
                border: Border.all(color: palette.border),
              ),
              child: Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: palette.surface,
                      borderRadius: BorderRadius.circular(SparkRadii.sm),
                      border: Border.all(color: palette.border),
                    ),
                    child: Icon(
                      device?.icon ?? Icons.devices_other_rounded,
                      color: palette.textSecondary,
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: SparkSpacing.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          device?.name ?? l10n.destination,
                          style: text.titleSmall,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 1),
                        Text(
                          device?.ip ?? l10n.noDevicesBody,
                          style: SparkType.mono(
                            size: 11,
                            color: palette.textTertiary,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                  Icon(
                    device?.trusted ?? false
                        ? Icons.verified_user_rounded
                        : Icons.edit_outlined,
                    size: 17,
                    color: device?.trusted ?? false
                        ? palette.success
                        : palette.textTertiary,
                  ),
                ],
              ),
            ),
          ),
          if (device?.trusted == false) ...[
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
