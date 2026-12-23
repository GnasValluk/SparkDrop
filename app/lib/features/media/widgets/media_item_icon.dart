import 'package:flutter/material.dart';
import 'package:sparkdrop/core/bridge/models.dart';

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
