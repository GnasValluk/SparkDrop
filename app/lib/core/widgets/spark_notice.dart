import 'package:flutter/material.dart';

import '../theme/tokens.dart';

enum SparkNoticeKind { info, success, warning, error }

/// Branded in-app notice used instead of the default [SnackBar].
///
/// One visual language for success, errors, warnings and offers: an icon tile,
/// an optional short title, the message, an optional action and a close button.
/// Errors stay on screen until dismissed; everything else auto-hides.
void showSparkNotice(
  BuildContext context, {
  required String message,
  String? title,
  SparkNoticeKind kind = SparkNoticeKind.info,
  String? actionLabel,
  VoidCallback? onAction,
  bool persistent = false,
  Duration duration = const Duration(seconds: 4),
}) {
  final palette = SparkPalette.of(context);
  final text = Theme.of(context).textTheme;
  final messenger = ScaffoldMessenger.of(context);
  final (color, icon) = switch (kind) {
    SparkNoticeKind.info => (palette.textSecondary, Icons.info_outline_rounded),
    SparkNoticeKind.success => (palette.success, Icons.check_circle_outline),
    SparkNoticeKind.warning => (palette.warning, Icons.warning_amber_rounded),
    SparkNoticeKind.error => (palette.danger, Icons.error_outline_rounded),
  };
  final stays =
      persistent ||
      kind == SparkNoticeKind.error ||
      kind == SparkNoticeKind.warning;

  final borderColor = switch (kind) {
    SparkNoticeKind.error => palette.danger.withValues(alpha: 0.45),
    SparkNoticeKind.warning => palette.warning.withValues(alpha: 0.45),
    SparkNoticeKind.success => palette.success.withValues(alpha: 0.35),
    SparkNoticeKind.info => palette.borderStrong,
  };

  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        width: 560,
        behavior: SnackBarBehavior.floating,
        elevation: 8,
        backgroundColor: palette.surfaceRaised,
        duration: stays ? const Duration(days: 1) : duration,
        dismissDirection: DismissDirection.horizontal,
        padding: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(SparkRadii.lg),
          side: BorderSide(color: borderColor),
        ),
        content: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // A coloured rail makes the notice feel anchored instead of
            // floating grey text, and keeps the kind readable at a glance.
            Container(
              width: 4,
              height: 44,
              margin: const EdgeInsets.only(top: 12, bottom: 12),
              decoration: BoxDecoration(
                color: color,
                borderRadius: const BorderRadius.horizontal(
                  right: Radius.circular(SparkRadii.pill),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 13, 0, 12),
              child: Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(SparkRadii.sm),
                ),
                child: Icon(icon, size: 18, color: color),
              ),
            ),
            const SizedBox(width: SparkSpacing.md),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 11),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (title != null) ...[
                      Text(
                        title,
                        style: text.titleSmall?.copyWith(
                          color: palette.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 2),
                    ],
                    Text(
                      message,
                      style: text.bodySmall?.copyWith(
                        color: title == null
                            ? palette.textPrimary
                            : palette.textSecondary,
                        height: 1.35,
                      ),
                    ),
                    if (actionLabel != null) ...[
                      const SizedBox(height: 2),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton(
                          style: TextButton.styleFrom(
                            minimumSize: const Size(0, 32),
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            foregroundColor: palette.accentText,
                            textStyle: text.labelLarge,
                          ),
                          onPressed: () {
                            messenger.hideCurrentSnackBar();
                            onAction?.call();
                          },
                          child: Text(actionLabel),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            const SizedBox(width: 2),
            IconButton(
              tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
              visualDensity: VisualDensity.compact,
              onPressed: messenger.hideCurrentSnackBar,
              icon: Icon(Icons.close_rounded, size: 17, color: color),
            ),
          ],
        ),
      ),
    );
}
