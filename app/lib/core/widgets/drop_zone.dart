import 'package:flutter/material.dart';

import '../theme/tokens.dart';
import 'spark_logo.dart';

class DropZone extends StatefulWidget {
  const DropZone({
    super.key,
    required this.title,
    required this.subtitle,
    required this.chooseFilesLabel,
    required this.chooseFolderLabel,
    required this.textLabel,
    required this.pasteLabel,
    this.onChooseFiles,
    this.onChooseFolder,
    this.onText,
    this.onPaste,
  });

  final String title;
  final String subtitle;
  final String chooseFilesLabel;
  final String chooseFolderLabel;
  final String textLabel;
  final String pasteLabel;
  final VoidCallback? onChooseFiles;
  final VoidCallback? onChooseFolder;
  final VoidCallback? onText;
  final VoidCallback? onPaste;

  @override
  State<DropZone> createState() => _DropZoneState();
}

class _DropZoneState extends State<DropZone> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final palette = SparkPalette.of(context);
    final text = Theme.of(context).textTheme;

    final copy = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(widget.title, style: text.titleMedium),
        const SizedBox(height: 2),
        Text(
          widget.subtitle,
          style: text.bodySmall?.copyWith(color: palette.textSecondary),
        ),
      ],
    );

    final filesButton = FilledButton.icon(
      onPressed: widget.onChooseFiles,
      icon: const Icon(Icons.add_rounded, size: 18),
      label: Text(widget.chooseFilesLabel),
    );
    final folderButton = OutlinedButton.icon(
      onPressed: widget.onChooseFolder,
      icon: const Icon(Icons.folder_outlined, size: 18),
      label: Text(widget.chooseFolderLabel),
    );
    final textButton = TextButton.icon(
      onPressed: widget.onText,
      icon: const Icon(Icons.keyboard_alt_outlined, size: 16),
      label: Text(widget.textLabel),
    );
    final pasteButton = TextButton.icon(
      onPressed: widget.onPaste,
      icon: const Icon(Icons.content_paste_rounded, size: 16),
      label: Text(widget.pasteLabel),
    );

    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: AnimatedContainer(
        duration: SparkMotion.base,
        curve: SparkMotion.standard,
        padding: const EdgeInsets.all(SparkSpacing.xxl),
        decoration: BoxDecoration(
          color: _hovered ? palette.surfaceRaised : palette.surface,
          borderRadius: BorderRadius.circular(SparkRadii.lg),
          border: Border.all(
            color: _hovered ? palette.primary : palette.border,
          ),
        ),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final wide = constraints.maxWidth >= 620;
            if (!wide) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SparkLogo(
                        size: 52,
                        phase: _hovered
                            ? SparkLogoPhase.loop
                            : SparkLogoPhase.idle,
                        showGlow: _hovered,
                      ),
                      const SizedBox(width: SparkSpacing.lg),
                      Expanded(child: copy),
                    ],
                  ),
                  const SizedBox(height: SparkSpacing.xl),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      filesButton,
                      const SizedBox(height: SparkSpacing.sm),
                      folderButton,
                      const SizedBox(height: SparkSpacing.xs),
                      textButton,
                      pasteButton,
                    ],
                  ),
                ],
              );
            }
            return Row(
              children: [
                SparkLogo(
                  size: 52,
                  phase: _hovered ? SparkLogoPhase.loop : SparkLogoPhase.idle,
                  showGlow: _hovered,
                ),
                const SizedBox(width: SparkSpacing.lg),
                Expanded(child: copy),
                const SizedBox(width: SparkSpacing.xl),
                Wrap(
                  spacing: SparkSpacing.sm,
                  runSpacing: SparkSpacing.sm,
                  children: [
                    filesButton,
                    folderButton,
                    textButton,
                    pasteButton,
                  ],
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
