import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sparkdrop/app.dart';
import 'package:sparkdrop/core/platform/platform_integration.dart';
import 'package:sparkdrop/core/state/app_preferences.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await AppPreferences.instance.load();
  await PlatformIntegration.detectScreenShape();
  runApp(const ProviderScope(child: SparkDropApp()));
}
