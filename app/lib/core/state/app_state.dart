import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Theme preference. Defaults to dark to show the brand at its best; the
/// system option is one tap away in Settings.
class ThemeModeNotifier extends Notifier<ThemeMode> {
  @override
  ThemeMode build() => ThemeMode.dark;

  void set(ThemeMode mode) => state = mode;
}

final themeModeProvider = NotifierProvider<ThemeModeNotifier, ThemeMode>(
  ThemeModeNotifier.new,
);

class LocaleNotifier extends Notifier<Locale> {
  @override
  Locale build() => const Locale('vi');

  void set(Locale locale) => state = locale;
}

final localeProvider = NotifierProvider<LocaleNotifier, Locale>(
  LocaleNotifier.new,
);

@immutable
class AppSettings {
  const AppSettings({
    this.autoAccept = false,
    this.reduceMotion = false,
    this.maxThreads = 6,
    this.notifications = true,
    this.minimizeToTray = true,
  });

  final bool autoAccept;
  final bool reduceMotion;
  final int maxThreads;
  final bool notifications;
  final bool minimizeToTray;

  AppSettings copyWith({
    bool? autoAccept,
    bool? reduceMotion,
    int? maxThreads,
    bool? notifications,
    bool? minimizeToTray,
  }) {
    return AppSettings(
      autoAccept: autoAccept ?? this.autoAccept,
      reduceMotion: reduceMotion ?? this.reduceMotion,
      maxThreads: maxThreads ?? this.maxThreads,
      notifications: notifications ?? this.notifications,
      minimizeToTray: minimizeToTray ?? this.minimizeToTray,
    );
  }
}

class SettingsNotifier extends Notifier<AppSettings> {
  @override
  AppSettings build() => const AppSettings();

  void setAutoAccept(bool value) => state = state.copyWith(autoAccept: value);

  void setReduceMotion(bool value) =>
      state = state.copyWith(reduceMotion: value);

  void setMaxThreads(int value) => state = state.copyWith(maxThreads: value);

  void setNotifications(bool value) =>
      state = state.copyWith(notifications: value);

  void setMinimizeToTray(bool value) =>
      state = state.copyWith(minimizeToTray: value);
}

final appSettingsProvider = NotifierProvider<SettingsNotifier, AppSettings>(
  SettingsNotifier.new,
);
