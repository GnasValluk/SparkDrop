import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sparkdrop/core/bridge/models.dart';
import 'package:sparkdrop/core/state/node_state.dart';

/// Which surface the Devices tab is showing.
enum DevicesView { devices, media }

/// Peer selected in the conversation list.
///
/// The Home dashboard and the Devices tab share this value, so tapping a
/// machine on Home lands on the same thread instead of resetting the list.
class SelectedPeerNotifier extends Notifier<String?> {
  @override
  String? build() => null;

  void select(String? peerId) => state = peerId;
}

final selectedPeerProvider = NotifierProvider<SelectedPeerNotifier, String?>(
  SelectedPeerNotifier.new,
);

/// Devices or Media segment inside the second tab.
class DevicesViewNotifier extends Notifier<DevicesView> {
  @override
  DevicesView build() => DevicesView.devices;

  void show(DevicesView view) => state = view;
}

final devicesViewProvider = NotifierProvider<DevicesViewNotifier, DevicesView>(
  DevicesViewNotifier.new,
);

/// Completed receives plus the live on-disk status Rust reports for each one.
///
/// Home and the Media segment read the same feed, so a file that disappears
/// from disk is reported by both surfaces without loading the list twice.
class MediaFeed {
  const MediaFeed({this.entries = const [], this.loading = false, this.error});

  final List<MediaEntry> entries;
  final bool loading;
  final String? error;

  int get missingCount =>
      entries.fold(0, (sum, entry) => sum + entry.missingCount);

  int get changedCount =>
      entries.fold(0, (sum, entry) => sum + entry.changedCount);

  bool get hasIssues => missingCount > 0 || changedCount > 0;
}

class MediaFeedNotifier extends Notifier<MediaFeed> {
  Timer? _timer;
  bool _inFlight = false;

  @override
  MediaFeed build() {
    // Transfers finishing or being cleared change what is on disk; refresh
    // shortly after each alert instead of polling the filesystem.
    final alerts = ref
        .read(nodeProvider.notifier)
        .alerts
        .listen((_) => _scheduleRefresh());
    ref.onDispose(() {
      alerts.cancel();
      _timer?.cancel();
    });
    return const MediaFeed();
  }

  void _scheduleRefresh({int delayMs = 350}) {
    _timer?.cancel();
    _timer = Timer(Duration(milliseconds: delayMs), () {
      unawaited(load());
    });
  }

  /// Load every completed receive and re-check its files.
  ///
  /// Errors are kept in the feed so a page can show them once instead of
  /// throwing inside a build method; the node banner still explains transport
  /// failures.
  Future<void> load({bool showSpinner = false}) async {
    if (_inFlight) return;
    _inFlight = true;
    if (showSpinner && !state.loading) {
      state = MediaFeed(entries: state.entries, loading: true);
    }
    try {
      final entries = await ref.read(nodeProvider.notifier).mediaList();
      state = MediaFeed(entries: entries);
    } catch (error) {
      state = MediaFeed(entries: state.entries, error: '$error');
    } finally {
      _inFlight = false;
    }
  }

  /// Remove one entry from the list without deleting the file on disk.
  Future<bool> remove(String sessionId) async {
    final removed = await ref
        .read(nodeProvider.notifier)
        .removeMedia(sessionId);
    if (!removed) return false;
    state = MediaFeed(
      entries: [
        for (final entry in state.entries)
          if (entry.sessionId != sessionId) entry,
      ],
    );
    return true;
  }
}

final mediaFeedProvider = NotifierProvider<MediaFeedNotifier, MediaFeed>(
  MediaFeedNotifier.new,
);
