import 'package:flutter/material.dart';

import '../theme/tokens.dart';
import 'dashed_border.dart';

class DropZone extends StatefulWidget {
  const DropZone({
    super.key,
    required this.title,
    required this.subtitle,
    required this.chooseFilesLabel,
    required this.chooseFolderLabel,
    this.onChooseFiles,
    this.onChooseFolder,
    this.height = 300,
  });

  final String title;
  final String subtitle;
  final String chooseFilesLabel;
  final String chooseFolderLabel;
  final VoidCallback? onChooseFiles;
  final VoidCallback? onChooseFolder;
  final double height;

  @override
  State<DropZone> createState() => _DropZoneState();
}

class _DropZoneState extends State<DropZone> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final palette = MeshPalette.of(context);
    final text = Theme.of(context).textTheme;
    final reduceMotion =
        MediaQuery.maybeOf(context)?.disableAnimations ?? false;

    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: AnimatedScale(
        scale: _hovered && !reduceMotion ? 1.006 : 1,
        duration: MeshMotion.fast,
        curve: MeshMotion.standard,
        child: SizedBox(
          height: widget.height,
          child: AnimatedContainer(
            duration: MeshMotion.base,
            curve: MeshMotion.standard,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(MeshRadii.lg),
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: palette.isDark
                    ? [
                        MeshColors.indigo900.withValues(alpha: 0.55),
                        palette.surface.withValues(alpha: 0.8),
                      ]
                    : [
                        palette.brandSoft.withValues(alpha: 0.7),
                        palette.surface,
                      ],
              ),
              boxShadow: _hovered && !palette.isDark ? MeshShadows.e2 : null,
            ),
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (_hovered)
                  DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(MeshRadii.lg),
                      gradient: RadialGradient(
                        colors: [
                          palette.accent.withValues(alpha: 0.10),
                          palette.accent.withValues(alpha: 0),
                        ],
                        radius: 0.9,
                      ),
                    ),
                  ),
                DashedBorder(
                  color: _hovered ? palette.accent : palette.borderStrong,
                  child: Padding(
                    padding: const EdgeInsets.all(MeshSpacing.xxl),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        AnimatedContainer(
                          duration: MeshMotion.base,
                          width: 56,
                          height: 56,
                          decoration: BoxDecoration(
                            gradient: MeshGradients.aurora,
                            borderRadius: BorderRadius.circular(MeshRadii.md),
                            boxShadow: _hovered
                                ? [
                                    BoxShadow(
                                      color: palette.accent.withValues(
                                        alpha: 0.28,
                                      ),
                                      blurRadius: 24,
                                      spreadRadius: 2,
                                    ),
                                  ]
                                : null,
                          ),
                          child: const Icon(
                            Icons.arrow_upward_rounded,
                            color: Colors.white,
                            size: 26,
                          ),
                        ),
                        const SizedBox(height: MeshSpacing.lg),
                        Text(
                          widget.title,
                          style: text.titleMedium,
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: MeshSpacing.xs),
                        Text(
                          widget.subtitle,
                          style: text.bodySmall?.copyWith(
                            color: palette.textTertiary,
                          ),
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: MeshSpacing.xl),
                        Wrap(
                          spacing: MeshSpacing.sm,
                          runSpacing: MeshSpacing.sm,
                          alignment: WrapAlignment.center,
                          children: [
                            FilledButton.icon(
                              onPressed: widget.onChooseFiles,
                              icon: const Icon(Icons.add_rounded, size: 18),
                              label: Text(widget.chooseFilesLabel),
                            ),
                            OutlinedButton.icon(
                              onPressed: widget.onChooseFolder,
                              icon: const Icon(Icons.folder_outlined, size: 18),
                              label: Text(widget.chooseFolderLabel),
                            ),
                          ],
                        ),
                      ],
                    ),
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
