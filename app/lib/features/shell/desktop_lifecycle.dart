import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sparkdrop/core/bridge/models.dart';
import 'package:sparkdrop/core/desktop/desktop_integration.dart';
import 'package:sparkdrop/core/routing/app_router.dart';
import 'package:sparkdrop/core/state/app_state.dart';
import 'package:sparkdrop/core/state/node_state.dart';
import 'package:sparkdrop/core/utils/formatters.dart';
import 'package:sparkdrop/core/widgets/spark_notice.dart';
import 'package:sparkdrop/features/transfers/widgets/receive_offer_dialog.dart';
import 'package:sparkdrop/l10n/generated/app_localizations.dart';

/// Bridges desktop-only concerns (tray, notification icon, incoming dialogs)
/// into the widget tree without adding Flutter plugins.
class DesktopLifecycle extends ConsumerStatefulWidget {
  const DesktopLifecycle({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<DesktopLifecycle> createState() => _DesktopLifecycleState();
}

class _DesktopLifecycleState extends ConsumerState<DesktopLifecycle> {
  final Set<String> _handledOffers = <String>{};
  bool _offerDialogOpen = false;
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

    ref.listen<List<IncomingOffer>>(
      nodeProvider.select((state) => state.snapshot.offers),
      (_, offers) => _scheduleOfferDialog(offers),
    );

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
        onAction: () => appRouter.go('/transfers'),
      );
    });
  }

  void _scheduleOfferDialog(List<IncomingOffer> offers) {
    if (_offerDialogOpen) return;
    IncomingOffer? pending;
    for (final offer in offers) {
      if (_handledOffers.add(offer.sessionId)) {
        pending = offer;
        break;
      }
    }
    if (pending == null) return;
    final offer = pending;
    _offerDialogOpen = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      // This widget sits above the app Navigator (MaterialApp.builder), so
      // `showDialog(context)` would throw. Use the root navigator instead.
      final navContext = rootNavigatorKey.currentContext;
      if (navContext == null) {
        _offerDialogOpen = false;
        return;
      }
      await ReceiveOfferDialog.show(navContext, offer);
      if (mounted) _offerDialogOpen = false;
    });
  }
}
