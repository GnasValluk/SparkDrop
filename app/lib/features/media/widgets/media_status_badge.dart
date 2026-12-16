import 'package:flutter/material.dart';
import 'package:sparkdrop/core/bridge/models.dart';
import 'package:sparkdrop/core/theme/tokens.dart';
import 'package:sparkdrop/l10n/generated/app_localizations.dart';

/// Human label for a media status code returned by Rust.
String mediaStatusLabel(AppLocalizations l10n, String status) {
  return switch (status) {
    'ok' => l10n.mediaStatusOk,
    'missing' => l10n.mediaStatusMissing,
    'modified' => l10n.mediaStatusModified,
    _ => l10n.mediaStatusUnknown,
  };
}

/// Small coloured pill for `ok`, `missing`, `modified` or `unknown`.
class MediaStatusBadge extends StatelessWidget {
  const MediaStatusBadge({super.key, required this.status, this.dense = false});

  final String status;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final palette = SparkPalette.of(context);
    final text = Theme.of(context).textTheme;
    final color = switch (status) {
      'ok' => palette.success,
      'missing' => palette.danger,
      'modified' => palette.warning,
      _ => palette.textTertiary,
    };
    final icon = switch (status) {
      'ok' => Icons.check_circle_rounded,
      'missing' => Icons.delete_outline_rounded,
      'modified' => Icons.change_circle_outlined,
      _ => Icons.help_outline_rounded,
    };
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: dense ? SparkSpacing.sm : SparkSpacing.md,
        vertical: 3,
      ),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(SparkRadii.pill),
        border: Border.all(color: color.withValues(alpha: 0.28)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            icon,
            size: dense ? SparkSizes.iconXs : SparkSizes.iconSm,
            color: color,
          ),
          const SizedBox(width: 4),
          Text(
            mediaStatusLabel(l10n, status),
            style: (dense ? text.labelSmall : text.labelMedium)?.copyWith(
              color: color,
              fontVariations: const [FontVariation('wght', 600)],
            ),
          ),
        ],
      ),
    );
  }
}

/// File or folder glyph that stays readable without reading file contents.
IconData mediaItemIcon(MediaItem item) {
  if (item.dir) return Icons.folder_rounded;
  final name = item.name.toLowerCase();
  if (name.endsWith('.jpg') ||
      name.endsWith('.jpeg') ||
      name.endsWith('.png') ||
      name.endsWith('.gif') ||
      name.endsWith('.webp') ||
      name.endsWith('.heic')) {
    return Icons.image_outlined;
  }
  if (name.endsWith('.mp4') ||
      name.endsWith('.mkv') ||
      name.endsWith('.mov') ||
      name.endsWith('.webm')) {
    return Icons.movie_outlined;
  }
  if (name.endsWith('.mp3') ||
      name.endsWith('.wav') ||
      name.endsWith('.flac') ||
      name.endsWith('.m4a')) {
    return Icons.audio_file_outlined;
  }
  if (name.endsWith('.pdf')) return Icons.picture_as_pdf_outlined;
  if (name.endsWith('.zip') ||
      name.endsWith('.7z') ||
      name.endsWith('.rar') ||
      name.endsWith('.tar') ||
      name.endsWith('.gz')) {
    return Icons.archive_outlined;
  }
  if (name.endsWith('.apk')) return Icons.android_rounded;
  return Icons.insert_drive_file_outlined;
}
