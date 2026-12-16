import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:sparkdrop/core/theme/tokens.dart';
import 'package:sparkdrop/l10n/generated/app_localizations.dart';

/// Frame for surfaces pushed on top of the three tabs.
///
/// Tabs live inside the app shell and get a rail or a bottom bar; secondary
/// surfaces (history, trusted devices, connections) keep a slim bar with a
/// back affordance instead, so they never look like a fourth tab. The
/// [Scaffold] also supplies the [Material] ancestor those pages need for ink,
/// which they no longer inherit from the shell.
class SubPageScaffold extends StatelessWidget {
  const SubPageScaffold({super.key, required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final palette = SparkPalette.of(context);

    return Scaffold(
      backgroundColor: palette.canvas,
      body: SafeArea(
        child: Column(
          children: [
            Container(
              height: 56,
              padding: const EdgeInsets.symmetric(horizontal: SparkSpacing.md),
              decoration: BoxDecoration(
                border: Border(bottom: BorderSide(color: palette.border)),
              ),
              child: Row(
                children: [
                  IconButton(
                    tooltip: l10n.commonBack,
                    onPressed: () =>
                        context.canPop() ? context.pop() : context.go('/'),
                    icon: const Icon(Icons.arrow_back_rounded),
                  ),
                  const SizedBox(width: SparkSpacing.xs),
                  Expanded(
                    child: Text(
                      'SparkDrop / $title',
                      style: Theme.of(context).textTheme.labelLarge,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
            Expanded(child: child),
          ],
        ),
      ),
    );
  }
}
