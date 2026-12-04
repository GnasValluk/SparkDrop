// Renders the three SparkLogo phases to PNG frames for the animated WebP in
// README/docs. Run it explicitly, then compose the frames with
// `scripts/render-logo.ps1`:
//
//   cd app
//   flutter test tool/logo/export_logo_test.dart
//
// Frames land in `build/logo-frames/{start,loop,end}/frame_XXXX.png`. The
// renderer uses the real widget, so the exported animation always matches the
// app instead of a hand-drawn approximation.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sparkdrop/core/theme/app_theme.dart';
import 'package:sparkdrop/core/theme/tokens.dart';
import 'package:sparkdrop/core/widgets/spark_logo.dart';

const _canvas = 360.0;
const _interval = Duration(milliseconds: 40);

void main() {
  testWidgets('export logo frames', (tester) async {
    final root = Directory('build/logo-frames');
    if (root.existsSync()) root.deleteSync(recursive: true);
    root.createSync(recursive: true);

    await tester.binding.setSurfaceSize(const Size.square(_canvas));
    tester.view.devicePixelRatio = 1;

    for (final entry in <(SparkLogoPhase, Duration)>[
      (SparkLogoPhase.start, SparkMotion.logoStart),
      (SparkLogoPhase.loop, SparkMotion.logoLoop),
      (SparkLogoPhase.end, SparkMotion.logoEnd),
    ]) {
      final phase = entry.$1;
      final duration = entry.$2;
      final dir = Directory('${root.path}/${phase.name}')..createSync();
      final frames = duration.inMilliseconds ~/ _interval.inMilliseconds;

      final key = GlobalKey();
      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: SparkTheme.dark(),
          home: RepaintBoundary(
            key: key,
            child: ColoredBox(
              color: const Color(0xFF141312),
              child: Center(
                child: SparkLogo(size: _canvas * 0.8, phase: phase),
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      for (var i = 0; i <= frames; i++) {
        await _write(tester, key, File('${dir.path}/frame_${_pad(i)}.png'));
        if (i == frames) break;
        await tester.pump(_interval);
      }
    }
  });
}

String _pad(int value) => value.toString().padLeft(4, '0');

Future<void> _write(WidgetTester tester, GlobalKey key, File file) async {
  await tester.runAsync(() async {
    final boundary =
        key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 2);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    if (data != null) {
      await file.writeAsBytes(data.buffer.asUint8List(), flush: true);
    }
  });
}
