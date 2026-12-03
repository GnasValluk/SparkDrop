import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:sparkdrop/core/bridge/models.dart';
import 'package:sparkdrop/core/desktop/desktop_integration.dart';
import 'package:sparkdrop/core/state/app_state.dart';
import 'package:sparkdrop/core/state/node_state.dart';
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

  @override
  void initState() {
    super.initState();
    _dropSubscription = DesktopIntegration.droppedPaths.listen(_handleDrop);
  }

  @override
  void dispose() {
    _dropSubscription?.cancel();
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
    GoRouter.of(context).go('/send?paths=$encoded');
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
      await ReceiveOfferDialog.show(context, offer);
      if (mounted) _offerDialogOpen = false;
    });
  }
}
