import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sparkdrop/core/theme/app_theme.dart';
import 'package:sparkdrop/core/theme/motion_scope.dart';
import 'package:sparkdrop/core/theme/tokens.dart';
import 'package:sparkdrop/core/widgets/spark_logo.dart';

Widget _wrap(Widget child, {MotionPreference motion = MotionPreference.full}) {
  return SparkMotionScope(
    motion: motion,
    child: MaterialApp(
      theme: SparkTheme.dark(),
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
}
