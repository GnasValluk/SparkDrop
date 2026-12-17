import 'package:flutter/material.dart';
import 'package:sparkdrop/core/theme/tokens.dart';

/// Small, watch-sized building blocks shared by the watch pages and sheets.
///
/// The watch surface has its own spacing and control heights ([SparkWatch])
/// but reads the same palette and text theme as every other screen.

/// Opens a floating sheet that fits a tiny or odd-shaped frame.
Future<T?> showWatchSheet<T>(
  BuildContext context, {
  required WidgetBuilder builder,
}) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (sheetContext) {
      final palette = SparkPalette.of(sheetContext);
      final media = MediaQuery.of(sheetContext);
      return Padding(
        padding: EdgeInsets.fromLTRB(
          SparkSpacing.sm,
          SparkSpacing.sm,
          SparkSpacing.sm,
          media.viewInsets.bottom + SparkSpacing.sm,
        ),
        child: Align(
          alignment: Alignment.bottomCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              maxWidth: SparkWatch.sheetMaxWidth,
            ),
            child: Material(
              color: palette.surface,
              elevation: 8,
              clipBehavior: Clip.antiAlias,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(SparkRadii.lg),
                side: BorderSide(color: palette.border),
              ),
              child: SafeArea(top: false, child: builder(sheetContext)),
            ),
          ),
        ),
      );
    },
  );
}

/// Scrollable frame for a watch sheet with a title row and optional close.
class WatchSheetFrame extends StatelessWidget {
  const WatchSheetFrame({
    super.key,
    required this.title,
    required this.child,
    this.onClose,
  });

  final String title;
  final Widget child;
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) {
    final palette = SparkPalette.of(context);
    final text = Theme.of(context).textTheme;
    return SingleChildScrollView(
      padding: const EdgeInsets.all(SparkSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: text.titleSmall,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (onClose != null)
                WatchIconButton(
                  icon: Icons.close_rounded,
                  tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
                  onTap: onClose!,
                ),
            ],
          ),
          const SizedBox(height: SparkSpacing.xs),
          DefaultTextStyle(
            style: text.bodySmall!.copyWith(color: palette.textSecondary),
            child: child,
          ),
        ],
      ),
    );
  }
}

/// Full-width primary/secondary action sized for a watch screen.
class WatchButton extends StatelessWidget {
  const WatchButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.primary = false,
    this.danger = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool primary;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final palette = SparkPalette.of(context);
    final text = Theme.of(context).textTheme;
    final foreground = danger && primary
        ? palette.surface
        : primary
        ? palette.onPrimary
        : palette.textPrimary;
    final background = danger
        ? palette.danger
        : primary
        ? palette.primary
        : palette.surfaceSunken;
    final child = FittedBox(
      fit: BoxFit.scaleDown,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: SparkSizes.iconSm, color: foreground),
            const SizedBox(width: SparkSpacing.xs),
          ],
          Text(
            label,
            maxLines: 1,
            style: text.labelMedium?.copyWith(
              color: foreground,
              fontVariations: const [FontVariation('wght', 600)],
            ),
          ),
        ],
      ),
    );
    if (primary) {
      return SizedBox(
        width: double.infinity,
        child: FilledButton(
          onPressed: onPressed,
          style: FilledButton.styleFrom(
            backgroundColor: background,
            foregroundColor: foreground,
            minimumSize: const Size.fromHeight(SparkWatch.controlHeight),
            padding: const EdgeInsets.symmetric(horizontal: SparkSpacing.sm),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
          child: child,
        ),
      );
    }
    return SizedBox(
      width: double.infinity,
      child: OutlinedButton(
        onPressed: onPressed,
        style: OutlinedButton.styleFrom(
          backgroundColor: background,
          foregroundColor: foreground,
          side: BorderSide(color: palette.borderStrong),
          minimumSize: const Size.fromHeight(SparkWatch.controlHeight),
          padding: const EdgeInsets.symmetric(horizontal: SparkSpacing.sm),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
        child: child,
      ),
    );
  }
}

/// Square icon action with a large enough hit area for a tiny touch screen.
class WatchIconButton extends StatelessWidget {
  const WatchIconButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.color,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onTap;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final palette = SparkPalette.of(context);
    return SizedBox(
      width: SparkWatch.controlHeight,
      height: SparkWatch.controlHeight,
      child: IconButton(
        tooltip: tooltip,
        onPressed: onTap,
        padding: EdgeInsets.zero,
        visualDensity: VisualDensity.compact,
        constraints: const BoxConstraints.tightFor(
          width: SparkWatch.controlHeight,
          height: SparkWatch.controlHeight,
        ),
        icon: Icon(
          icon,
          size: SparkSizes.iconMd,
          color: onTap == null
              ? palette.textTertiary
              : color ?? palette.textSecondary,
        ),
      ),
    );
  }
}

/// Rounded surface for a compact card, optionally tappable.
class WatchCard extends StatelessWidget {
  const WatchCard({
    super.key,
    required this.child,
    this.onTap,
    this.padding = const EdgeInsets.all(SparkSpacing.sm),
  });

  final Widget child;
  final VoidCallback? onTap;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final palette = SparkPalette.of(context);
    final radius = BorderRadius.circular(SparkRadii.lg);
    final content = Padding(padding: padding, child: child);
    return Material(
      color: palette.surface,
      shape: RoundedRectangleBorder(
        borderRadius: radius,
        side: BorderSide(color: palette.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: onTap == null
          ? content
          : InkWell(onTap: onTap, borderRadius: radius, child: content),
    );
  }
}

/// Button style for compact split actions inside a watch card.
ButtonStyle watchSmallButtonStyle(BuildContext context) {
  final text = Theme.of(context).textTheme;
  return OutlinedButton.styleFrom(
    minimumSize: const Size(0, SparkWatch.keyHeight),
    padding: const EdgeInsets.symmetric(horizontal: SparkSpacing.xs),
    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    textStyle: text.labelMedium,
  );
}

/// Shows a short message using a snack bar that wraps inside a tiny screen.
void showWatchMessage(BuildContext context, String message) {
  final palette = SparkPalette.of(context);
  final text = Theme.of(context).textTheme;
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        margin: const EdgeInsets.all(SparkSpacing.xs),
        backgroundColor: palette.surfaceRaised,
        duration: const Duration(seconds: 3),
        content: Text(
          message,
          maxLines: 4,
          overflow: TextOverflow.ellipsis,
          style: text.bodySmall?.copyWith(color: palette.textPrimary),
        ),
      ),
    );
}
