import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sparkdrop/core/desktop/desktop_integration.dart';
import 'package:sparkdrop/core/routing/app_router.dart';
import 'package:sparkdrop/core/state/app_state.dart';
import 'package:sparkdrop/core/state/node_state.dart';
import 'package:sparkdrop/core/state/ui_state.dart';
import 'package:sparkdrop/core/utils/formatters.dart';
import 'package:sparkdrop/core/widgets/spark_notice.dart';
import 'package:sparkdrop/l10n/generated/app_localizations.dart';

/// Bridges desktop-only concerns (tray, notification icon, incoming offers)
/// into the widget tree without adding Flutter plugins.
class DesktopLifecycle extends ConsumerStatefulWidget {
  const DesktopLifecycle({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<DesktopLifecycle> createState() => _DesktopLifecycleState();
}

class _DesktopLifecycleState extends ConsumerState<DesktopLifecycle> {
  String? _trayLocale;
  bool? _trayMinimize;
  StreamSubscription<List<String>>? _dropSubscription;
  StreamSubscription<NodeAlert>? _alertSubscription;

  @override
  void initState() {
    super.initState();
    _dropSubscription = DesktopIntegration.droppedPaths.listen(_handleDrop);
    _alertSubscription = ref
        .read(nodeProvider.notifier)
        .alerts
        .listen(_handleAlert);
  }

  @override
  void dispose() {
    _dropSubscription?.cancel();
    _alertSubscription?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final locale = ref.watch(localeProvider);
    final settings = ref.watch(appSettingsProvider);

    if (_trayLocale != locale.languageCode ||
        _trayMinimize != settings.minimizeToTray) {
      _trayLocale = locale.languageCode;
      _trayMinimize = settings.minimizeToTray;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        DesktopIntegration.configureTray(
          tooltip: 'SparkDrop',
          show: l10n.trayOpen,
          quit: l10n.trayQuit,
          minimizeToTray: settings.minimizeToTray,
        );
      });
    }

    // Incoming offers are answered inline in the peer's conversation, so the
    // old blocking offer dialog is intentionally not scheduled here.
    return widget.child;
  }

  void _handleDrop(List<String> paths) {
    if (!mounted || paths.isEmpty) return;
    final encoded = Uri.encodeComponent(jsonEncode(paths));
    appRouter.go('/send?paths=$encoded');
  }

  /// Announce a finished or failed transfer inside the app.
  ///
  /// OS notifications can be muted, denied or suppressed by Focus Assist, so
  /// the foreground experience must never depend on them.
  void _handleAlert(NodeAlert alert) {
    if (!mounted) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final context = rootNavigatorKey.currentContext;
      if (context == null) return;
      final l10n = AppLocalizations.of(context);
      if (alert.publish) {
        final lost = alert.error == 'folder_permission_lost';
        showSparkNotice(
          context,
          title: l10n.receivePublishFailedTitle,
          message: lost
              ? l10n.receivePublishFolderLost
              : alert.error == 'permission_denied'
              ? l10n.receivePublishPermissionHint
              : l10n.receivePublishFailedHint,
          kind: SparkNoticeKind.warning,
          actionLabel: l10n.chooseFolder,
          onAction: () => appRouter.go('/settings'),
        );
        return;
      }
      if (alert.chat) {
        showSparkNotice(
          context,
          title: alert.peerName,
          message: alert.text,
          kind: SparkNoticeKind.info,
          actionLabel: l10n.viewAll,
          onAction: () {
            ref.read(selectedPeerProvider.notifier).select(alert.peerId);
            appRouter.go('/devices');
          },
        );
        return;
      }
      final sent = alert.direction == 'send';
      final title = alert.failed
          ? l10n.alertFailed
          : sent
          ? l10n.alertSentDone
          : l10n.alertReceivedDone;
      final detail = alert.error == null
          ? '${alert.peerName} · ${formatBytes(alert.bytes)}'
          : '${alert.peerName} · ${alert.error}';
      showSparkNotice(
        context,
        title: title,
        message: detail,
        kind: alert.failed ? SparkNoticeKind.error : SparkNoticeKind.success,
        actionLabel: l10n.viewAll,
        onAction: () => appRouter.go('/'),
      );
    });
  }
}
