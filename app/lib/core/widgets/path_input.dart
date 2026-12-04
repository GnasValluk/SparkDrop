import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:sparkdrop/core/theme/tokens.dart';
import 'package:sparkdrop/core/utils/path_input.dart';
import 'package:sparkdrop/core/widgets/spark_notice.dart';
import 'package:sparkdrop/l10n/generated/app_localizations.dart';

/// Reads text from the clipboard and parses it into file paths.
///
/// Returns an empty list for an empty clipboard, non-path text or a platform
/// clipboard error, so callers can show a friendly notice instead of crashing.
Future<List<String>> readClipboardPaths() async {
  try {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    return parsePastedPaths(data?.text ?? '');
  } catch (_) {
    return const [];
  }
}

/// Inline path field with two explicit actions: type ([Text]) and [Paste].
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
    final paths = await readClipboardPaths();
    if (!mounted) return;
    if (paths.isEmpty) {
      _notice(AppLocalizations.of(context).pasteEmpty);
      return;
    }
    widget.onPaths(paths);
  }

  Future<void> _openTextDialog() async {
    final paths = await PathTextDialog.show(context);
    if (!mounted || paths.isEmpty) return;
    widget.onPaths(paths);
  }

  void _notice(String message) {
    showSparkNotice(context, message: message, kind: SparkNoticeKind.warning);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final palette = SparkPalette.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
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
                ),
              ),
            ),
            const SizedBox(width: SparkSpacing.sm),
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: FilledButton(
                onPressed: _submit,
                child: Text(l10n.addPath),
              ),
            ),
          ],
        ),
        const SizedBox(height: SparkSpacing.xs),
        Wrap(
          spacing: SparkSpacing.sm,
          children: [
            TextButton.icon(
              onPressed: _openTextDialog,
              icon: const Icon(Icons.keyboard_alt_outlined, size: 16),
              label: Text(l10n.textPath),
            ),
            TextButton.icon(
              onPressed: _paste,
              icon: const Icon(Icons.content_paste_rounded, size: 16),
              label: Text(l10n.pastePath),
            ),
          ],
        ),
      ],
    );
  }
}

/// Multi-line path entry dialog. It never reads the clipboard: pasting is a
/// separate explicit action on the screen that opened it.
class PathTextDialog extends StatefulWidget {
  const PathTextDialog({super.key, this.initial});

  final String? initial;

  static Future<List<String>> show(
    BuildContext context, {
    String? initial,
  }) async {
    final result = await showDialog<List<String>>(
      context: context,
      builder: (context) => PathTextDialog(initial: initial),
    );
    return result ?? const [];
  }

  @override
  State<PathTextDialog> createState() => _PathTextDialogState();
}

class _PathTextDialogState extends State<PathTextDialog> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initial ?? '',
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    Navigator.of(context).pop(parsePastedPaths(_controller.text));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AlertDialog(
      title: Text(l10n.textPathTitle),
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
        TextButton(
          onPressed: () => Navigator.of(context).pop(const <String>[]),
          child: Text(l10n.cancel),
        ),
        FilledButton(onPressed: _submit, child: Text(l10n.addPath)),
      ],
    );
  }
}
