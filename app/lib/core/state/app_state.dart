import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sparkdrop/core/state/app_preferences.dart';
import 'package:sparkdrop/core/theme/motion_scope.dart';

/// Theme preference. First run defaults to the dark brand surface; the
/// onboarding screen and Settings let the user switch to the warmer light
/// theme, which now uses the brand orange for primary actions.
class ThemeModeNotifier extends Notifier<ThemeMode> {
  @override
  ThemeMode build() => AppPreferences.instance.themeMode;

  void set(ThemeMode mode) {
    state = mode;
    unawaited(AppPreferences.instance.saveThemeMode(mode));
  }
}

final themeModeProvider = NotifierProvider<ThemeModeNotifier, ThemeMode>(
  ThemeModeNotifier.new,
);

class LocaleNotifier extends Notifier<Locale> {
  @override
  Locale build() => AppPreferences.instance.locale;

  void set(Locale locale) {
    state = locale;
    unawaited(AppPreferences.instance.saveLocale(locale));
  }
}

final localeProvider = NotifierProvider<LocaleNotifier, Locale>(
  LocaleNotifier.new,
);

/// Receive destination shown in onboarding, settings and diagnostics.
///
/// On Android the Rust receiver writes to app-private staging and publishes
/// completed sessions to this label (a SAF folder or public Downloads).
class ReceiveFolderNotifier extends Notifier<String> {
  @override
  String build() => AppPreferences.instance.receiveFolderLabel;

  Future<void> set(String label) async {
    state = label;
    await AppPreferences.instance.saveReceiveFolderLabel(label);
  }
}

final receiveFolderProvider = NotifierProvider<ReceiveFolderNotifier, String>(
  ReceiveFolderNotifier.new,
);

@immutable
class AppSettings {
  const AppSettings({
    this.autoAccept = false,
    this.motion = MotionPreference.full,
    this.maxThreads = 6,
    this.notifications = true,
    this.notifyOffers = true,
    this.notifyStarted = true,
    this.notifyResults = true,
    this.notifyPairing = true,
    this.notifyChat = true,
    this.notifyOnlyBackground = true,
    this.minimizeToTray = true,
  });

  final bool autoAccept;
  final MotionPreference motion;
  final int maxThreads;
  final bool notifications;
  final bool notifyOffers;
  final bool notifyStarted;
  final bool notifyResults;
  final bool notifyPairing;
  final bool notifyChat;
  final bool notifyOnlyBackground;
  final bool minimizeToTray;

  /// Compatibility shim for call sites that only care whether the full
  /// animation set is disabled.
  bool get reduceMotion => motion != MotionPreference.full;

  AppSettings copyWith({
    bool? autoAccept,
    MotionPreference? motion,
    int? maxThreads,
    bool? notifications,
    bool? notifyOffers,
    bool? notifyStarted,
    bool? notifyResults,
    bool? notifyPairing,
    bool? notifyChat,
    bool? notifyOnlyBackground,
    bool? minimizeToTray,
  }) {
    return AppSettings(
      autoAccept: autoAccept ?? this.autoAccept,
      motion: motion ?? this.motion,
      maxThreads: maxThreads ?? this.maxThreads,
      notifications: notifications ?? this.notifications,
      notifyOffers: notifyOffers ?? this.notifyOffers,
      notifyStarted: notifyStarted ?? this.notifyStarted,
      notifyResults: notifyResults ?? this.notifyResults,
      notifyPairing: notifyPairing ?? this.notifyPairing,
      notifyChat: notifyChat ?? this.notifyChat,
      notifyOnlyBackground: notifyOnlyBackground ?? this.notifyOnlyBackground,
      minimizeToTray: minimizeToTray ?? this.minimizeToTray,
    );
  }
}

class SettingsNotifier extends Notifier<AppSettings> {
  @override
  AppSettings build() => AppSettings(
    motion: AppPreferences.instance.motion,
    notifications: AppPreferences.instance.notifications,
    notifyOffers: AppPreferences.instance.notifyOffers,
    notifyStarted: AppPreferences.instance.notifyStarted,
    notifyResults: AppPreferences.instance.notifyResults,
    notifyPairing: AppPreferences.instance.notifyPairing,
    notifyChat: AppPreferences.instance.notifyChat,
    notifyOnlyBackground: AppPreferences.instance.notifyOnlyBackground,
  );

  void setAutoAccept(bool value) => state = state.copyWith(autoAccept: value);

  void setMotion(MotionPreference value) {
    state = state.copyWith(motion: value);
    unawaited(AppPreferences.instance.saveMotion(value));
  }

  /// Kept so existing tests and integrations that flip a boolean still work.
  void setReduceMotion(bool value) =>
      setMotion(value ? MotionPreference.reduced : MotionPreference.full);

  void setMaxThreads(int value) => state = state.copyWith(maxThreads: value);

  void setNotifications(bool value) {
    state = state.copyWith(notifications: value);
    unawaited(AppPreferences.instance.saveNotifications(enabled: value));
  }

  void setNotifyOffers(bool value) {
    state = state.copyWith(notifyOffers: value);
    unawaited(AppPreferences.instance.saveNotifications(offers: value));
  }

  void setNotifyStarted(bool value) {
    state = state.copyWith(notifyStarted: value);
    unawaited(AppPreferences.instance.saveNotifications(started: value));
  }

  void setNotifyResults(bool value) {
    state = state.copyWith(notifyResults: value);
    unawaited(AppPreferences.instance.saveNotifications(results: value));
  }

  void setNotifyPairing(bool value) {
    state = state.copyWith(notifyPairing: value);
    unawaited(AppPreferences.instance.saveNotifications(pairing: value));
  }

  void setNotifyChat(bool value) {
    state = state.copyWith(notifyChat: value);
    unawaited(AppPreferences.instance.saveNotifications(chat: value));
  }

  void setNotifyOnlyBackground(bool value) {
    state = state.copyWith(notifyOnlyBackground: value);
    unawaited(AppPreferences.instance.saveNotifications(onlyBackground: value));
  }

  void setMinimizeToTray(bool value) =>
      state = state.copyWith(minimizeToTray: value);
}

final appSettingsProvider = NotifierProvider<SettingsNotifier, AppSettings>(
  SettingsNotifier.new,
);
