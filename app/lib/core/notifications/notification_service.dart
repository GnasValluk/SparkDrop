import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:sparkdrop/core/desktop/desktop_integration.dart';

/// The kinds of events that can raise an OS-level notification.
enum NotificationKind {
  /// A nearby device asks the user to accept an incoming transfer.
  offer,

  /// Data started moving for a newly accepted transfer.
  started,
  completed,
  failed,
  paired,

  /// A pairing session needs the user to compare and confirm the SAS code.
  pairingRequest,

  /// A paired device sent a chat message.
  chat,
}

/// User-facing notification choices. Offers, transfer starts, results and
/// pairing requests can be muted independently of the master switch.
class NotificationSettings {
  const NotificationSettings({
    this.enabled = true,
    this.offers = true,
    this.started = true,
    this.results = true,
    this.pairing = true,
    this.chat = true,
    this.onlyWhenBackground = true,
  });

  final bool enabled;
  final bool offers;
  final bool started;
  final bool results;
  final bool pairing;
  final bool chat;
  final bool onlyWhenBackground;

  bool allows(NotificationKind kind) {
    if (!enabled) return false;
    return switch (kind) {
      NotificationKind.offer => offers,
      NotificationKind.started => started,
      NotificationKind.pairingRequest => pairing,
      NotificationKind.chat => chat,
      NotificationKind.completed ||
      NotificationKind.failed ||
      NotificationKind.paired => results,
    };
  }

  NotificationSettings copyWith({
    bool? enabled,
    bool? offers,
    bool? started,
    bool? results,
    bool? pairing,
    bool? chat,
    bool? onlyWhenBackground,
  }) {
    return NotificationSettings(
      enabled: enabled ?? this.enabled,
      offers: offers ?? this.offers,
      started: started ?? this.started,
      results: results ?? this.results,
      pairing: pairing ?? this.pairing,
      chat: chat ?? this.chat,
      onlyWhenBackground: onlyWhenBackground ?? this.onlyWhenBackground,
    );
  }
}

/// Decides whether an OS notification is appropriate, deduplicates repeated
/// poll snapshots and forwards the request to the platform shell.
///
/// In-app notices are independent: this service never replaces them, it only
/// decides whether the same event should also reach the system tray.
class NotificationService with WidgetsBindingObserver {
  NotificationService._();

  static final NotificationService instance = NotificationService._();

  final Set<String> _seen = <String>{};
  final StreamController<String> _routes = StreamController<String>.broadcast();

  bool _attached = false;
  bool _background = true;

  /// Routes requested by a tapped notification. The app shell listens and
  /// navigates when it is ready.
  Stream<String> get routes => _routes.stream;

  void attach() {
    if (_attached) return;
    _attached = true;
    WidgetsBinding.instance.addObserver(this);
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    _background = lifecycle != AppLifecycleState.resumed;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _background = state != AppLifecycleState.resumed;
  }

  /// True while the app is not the focused window. Exposed for tests.
  bool get isBackground => _background;

  void handleRoute(String route) {
    if (route.isEmpty) return;
    if (!_routes.isClosed) _routes.add(route);
  }

  /// Forget a dedupe key, e.g. when a session is dismissed from the UI.
  void forget(String key) => _seen.remove(key);

  /// Seed a key without notifying, used to ignore sessions that already
  /// existed when the app launched.
  void markSeen(String key) => _seen.add(key);

  /// Returns true when the platform was actually asked to show something.
  Future<bool> notify({
    required NotificationKind kind,
    required String key,
    required String title,
    required String body,
    required NotificationSettings settings,
    String? route,
  }) async {
    if (!settings.allows(kind)) return false;
    if (settings.onlyWhenBackground && !_background) return false;
    if (_seen.contains(key)) return false;
    // Keep the dedupe set bounded on long-running sessions.
    if (_seen.length >= 512) {
      _seen.remove(_seen.first);
    }
    _seen.add(key);
    await DesktopIntegration.notify(
      title: title,
      body: body,
      type: switch (kind) {
        NotificationKind.offer => 'offer',
        NotificationKind.started => 'started',
        NotificationKind.failed => 'failed',
        NotificationKind.completed => 'completed',
        NotificationKind.paired => 'paired',
        NotificationKind.pairingRequest => 'pairing',
        NotificationKind.chat => 'chat',
      },
      route: route,
      id: key,
    );
    return true;
  }
}
