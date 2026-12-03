import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:sparkdrop/core/theme/tokens.dart';
import 'package:sparkdrop/core/utils/path_input.dart';
import 'package:sparkdrop/l10n/generated/app_localizations.dart';

/// Inline path field with a clipboard button, used by the Send screen.
class PathInputField extends StatefulWidget {
  const PathInputField({
    super.key,
    required this.onPaths,
    this.autofocus = false,
  });

  final ValueChanged<List<String>> onPaths;
  final bool autofocus;

  @override
  State<PathInputField> createState() => _PathInputFieldState();
}

class _PathInputFieldState extends State<PathInputField> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final paths = parsePastedPaths(_controller.text);
    if (paths.isEmpty) return;
    widget.onPaths(paths);
    _controller.clear();
  }

  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text?.trim();
    if (text == null || text.isEmpty) return;
    final existing = _controller.text.trim();
    _controller.text = existing.isEmpty ? text : '$existing\n$text';
    _controller.selection = TextSelection.collapsed(
      offset: _controller.text.length,
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final palette = SparkPalette.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: TextField(
            controller: _controller,
            autofocus: widget.autofocus,
            minLines: 1,
            maxLines: 3,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _submit(),
            decoration: InputDecoration(
              hintText: l10n.pastePathHint,
              prefixIcon: Icon(
                Icons.link_rounded,
                size: 18,
                color: palette.textTertiary,
              ),
              suffixIcon: IconButton(
                tooltip: l10n.pasteFromClipboard,
                onPressed: _paste,
                icon: const Icon(Icons.content_paste_rounded, size: 18),
                visualDensity: VisualDensity.compact,
              ),
            ),
          ),
        ),
        const SizedBox(width: SparkSpacing.sm),
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: FilledButton(onPressed: _submit, child: Text(l10n.addPath)),
        ),
      ],
    );
  }
}

/// Dialog used from the home drop zone and compact layouts.
class PathPasteDialog extends StatefulWidget {
  const PathPasteDialog({super.key});

  static Future<List<String>> show(BuildContext context) async {
    final result = await showDialog<List<String>>(
      context: context,
      builder: (context) => const PathPasteDialog(),
    );
    return result ?? const [];
  }

  @override
  State<PathPasteDialog> createState() => _PathPasteDialogState();
}

class _PathPasteDialogState extends State<PathPasteDialog> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text?.trim();
    if (text == null || text.isEmpty) return;
    final existing = _controller.text.trim();
    _controller.text = existing.isEmpty ? text : '$existing\n$text';
    _controller.selection = TextSelection.collapsed(
      offset: _controller.text.length,
    );
  }

  void _submit() {
    Navigator.of(context).pop(parsePastedPaths(_controller.text));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AlertDialog(
      title: Text(l10n.pastePathTitle),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: _controller,
              autofocus: true,
              minLines: 3,
              maxLines: 6,
              decoration: InputDecoration(
                hintText: l10n.pastePathHint,
                alignLabelWithHint: true,
              ),
            ),
            const SizedBox(height: SparkSpacing.sm),
            Text(
              l10n.pastePathHelp,
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                color: SparkPalette.of(context).textTertiary,
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton.icon(
          onPressed: _paste,
          icon: const Icon(Icons.content_paste_rounded, size: 16),
          label: Text(l10n.pasteFromClipboard),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(const <String>[]),
          child: Text(l10n.cancel),
        ),
        FilledButton(onPressed: _submit, child: Text(l10n.addPath)),
      ],
    );
  }
}
