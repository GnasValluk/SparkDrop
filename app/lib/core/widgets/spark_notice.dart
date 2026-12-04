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

  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        width: 520,
        behavior: SnackBarBehavior.floating,
        elevation: 0,
        backgroundColor: palette.surfaceRaised,
        duration: stays ? const Duration(days: 1) : duration,
        dismissDirection: DismissDirection.horizontal,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(SparkRadii.lg),
          side: BorderSide(
            color: kind == SparkNoticeKind.error
                ? palette.danger.withValues(alpha: 0.45)
                : palette.border,
          ),
        ),
        content: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(SparkRadii.sm),
              ),
              child: Icon(icon, size: 18, color: color),
            ),
            const SizedBox(width: SparkSpacing.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (title != null)
                    Text(
                      title,
                      style: text.titleSmall?.copyWith(
                        color: palette.textPrimary,
                      ),
                    ),
                  Text(
                    message,
                    style: text.bodySmall?.copyWith(
                      color: title == null
                          ? palette.textPrimary
                          : palette.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: SparkSpacing.xs),
            IconButton(
              tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
              visualDensity: VisualDensity.compact,
              onPressed: messenger.hideCurrentSnackBar,
              icon: Icon(Icons.close_rounded, size: 17, color: color),
            ),
          ],
        ),
        action: actionLabel == null
            ? null
            : SnackBarAction(
                label: actionLabel,
                textColor: palette.primary,
                onPressed: onAction ?? () {},
              ),
      ),
    );
}
