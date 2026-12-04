import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sparkdrop/core/theme/app_theme.dart';
import 'package:sparkdrop/core/theme/motion_scope.dart';
import 'package:sparkdrop/core/theme/tokens.dart';
import 'package:sparkdrop/core/widgets/spark_logo.dart';

Widget _wrap(
  Widget child, {
  MotionPreference motion = MotionPreference.full,
  ThemeData? theme,
}) {
  return SparkMotionScope(
    motion: motion,
    child: MaterialApp(
      theme: theme ?? SparkTheme.dark(),
      home: MediaQuery(
        data: const MediaQueryData(
          size: Size(800, 600),
          disableAnimations: false,
        ),
        child: Scaffold(body: Center(child: child)),
      ),
    ),
  );
}

void main() {
  testWidgets('start hands over to the loop and reports completion', (
    tester,
  ) async {
    final completed = Completer<void>();
    await tester.pumpWidget(
      _wrap(
        SparkLogo(
          phase: SparkLogoPhase.start,
          onCompleted: () => completed.complete(),
        ),
      ),
    );
    await tester.pump();
    expect(completed.isCompleted, isFalse);

    await tester.pump(
      SparkMotion.logoStart + const Duration(milliseconds: 100),
    );
    expect(completed.isCompleted, isTrue);

    // Stop the repeating loop before the test ends.
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets('end reports completion', (tester) async {
    var completed = 0;
    await tester.pumpWidget(
      _wrap(
        SparkLogo(phase: SparkLogoPhase.end, onCompleted: () => completed++),
      ),
    );
    await tester.pump();
    await tester.pump(SparkMotion.logoEnd + const Duration(milliseconds: 100));
    expect(completed, 1);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('motion off keeps the mark static and finishes end immediately', (
    tester,
  ) async {
    var completed = 0;
    await tester.pumpWidget(
      _wrap(
        SparkLogo(phase: SparkLogoPhase.loop),
        motion: MotionPreference.off,
      ),
    );
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(CustomPaint), findsWidgets);

    await tester.pumpWidget(
      _wrap(
        SparkLogo(phase: SparkLogoPhase.end, onCompleted: () => completed++),
        motion: MotionPreference.off,
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(completed, 1);
  });

  testWidgets('spark stays inside the sphere and behind the star', (
    tester,
  ) async {
    final key = GlobalKey();
    await tester.pumpWidget(
      _wrap(
        RepaintBoundary(
          key: key,
          child: SparkLogo(
            size: 200,
            phase: SparkLogoPhase.loop,
            showGlow: false,
          ),
        ),
        // The dark palette paints the mark in white; the light palette keeps
        // it orange so the white spark can be detected unambiguously.
        theme: SparkTheme.light(),
      ),
    );
    await tester.pump();
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
    });

    // 200 px logo: the sphere is centred at (100, 100) with radius 90.
    const centre = Offset(100, 100);
    const radius = 90.0;
    for (var frame = 0; frame < 30; frame++) {
      await tester.pump(const Duration(milliseconds: 80));
      final found = await tester.runAsync(() async {
        final boundary =
            key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final image = await boundary.toImage();
        final data = await image.toByteData(
          format: ui.ImageByteFormat.rawStraightRgba,
        );
        image.dispose();
        if (data == null) return <String>[];
        final pixels = data.buffer.asUint8List();
        final hits = <String>[];
        for (var y = 0; y < 200; y++) {
          for (var x = 0; x < 200; x++) {
            final i = (y * 200 + x) * 4;
            final r = pixels[i];
            final g = pixels[i + 1];
            final b = pixels[i + 2];
            final a = pixels[i + 3];
            if (a < 60) continue;
            // The travelling spark is white; the mark itself is orange.
            if (r < 200 || g < 200 || b < 200) continue;
            final dx = x + 0.5 - centre.dx;
            final dy = y + 0.5 - centre.dy;
            // Allow the one-pixel anti-aliased fringe at the clip edge.
            const limit = radius + 2;
            if (dx * dx + dy * dy > limit * limit) {
              hits.add('outside the sphere at $x,$y');
            }
            if ((x - 100).abs() <= 25 && (y - 103).abs() <= 25) {
              hits.add('over the star at $x,$y');
            }
          }
        }
        return hits;
      });
      expect(found, isEmpty, reason: 'loop frame $frame');
    }
  });
}
