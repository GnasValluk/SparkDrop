import 'package:flutter/material.dart';

import '../../../core/theme/tokens.dart';

/// One peer row/card in the conversation list.
class ConversationPeerTile extends StatelessWidget {
  const ConversationPeerTile({
    super.key,
    required this.name,
    required this.icon,
    required this.online,
    required this.trusted,
    required this.selected,
    required this.preview,
    required this.onTap,
    this.pendingOffers = 0,
    this.unread = 0,
    this.active = false,
    this.compact = false,
  });

  final String name;
  final IconData icon;
  final bool online;
  final bool trusted;
  final bool selected;
  final String preview;
  final VoidCallback onTap;
  final int pendingOffers;
  final int unread;
  final bool active;

  /// Horizontal strip card used on narrow layouts instead of a sidebar row.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final palette = SparkPalette.of(context);
    final text = Theme.of(context).textTheme;
    final totalPending = pendingOffers + unread;
    final badgeColor = unread > 0
        ? palette.primary
        : pendingOffers > 0
        ? palette.warning
        : palette.textTertiary;
    final badgeOnColor = unread > 0
        ? palette.onPrimary
        : pendingOffers > 0
        ? (palette.isDark ? palette.canvas : palette.surface)
        : palette.surface;

    final avatar = Stack(
      clipBehavior: Clip.none,
      children: [
        Container(
          width: compact ? SparkSizes.avatarSm : SparkSizes.avatarMd,
          height: compact ? SparkSizes.avatarSm : SparkSizes.avatarMd,
          decoration: BoxDecoration(
            color: palette.surfaceSunken,
            borderRadius: BorderRadius.circular(SparkRadii.md),
            border: Border.all(color: palette.border),
          ),
          child: Icon(
            icon,
            size: SparkSizes.iconMd,
            color: online ? palette.textSecondary : palette.textTertiary,
          ),
        ),
        Positioned(
          right: -2,
          bottom: -2,
          child: Container(
            width: SparkSizes.dot,
            height: SparkSizes.dot,
            decoration: BoxDecoration(
              color: online ? palette.success : palette.textTertiary,
              shape: BoxShape.circle,
              border: Border.all(color: palette.surface, width: 2),
            ),
          ),
        ),
      ],
    );

    final indicator = totalPending > 0 || active
        ? Container(
            constraints: const BoxConstraints(
              minWidth: SparkSizes.badgeMin,
              minHeight: SparkSizes.badgeMin,
            ),
            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
            decoration: BoxDecoration(
              color: badgeColor,
              borderRadius: BorderRadius.circular(SparkRadii.pill),
            ),
            alignment: Alignment.center,
            child: Text(
              totalPending > 0 ? '$totalPending' : '•',
              style: text.labelSmall?.copyWith(
                color: badgeOnColor,
                fontVariations: const [FontVariation('wght', 600)],
              ),
            ),
          )
        : null;

    if (compact) {
      return SizedBox(
        width: SparkSizes.peerCardWidth,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(SparkRadii.lg),
            child: AnimatedContainer(
              duration: SparkMotion.fast,
              padding: const EdgeInsets.all(SparkSpacing.md),
              decoration: BoxDecoration(
                color: selected ? palette.brandSoft : palette.surface,
                borderRadius: BorderRadius.circular(SparkRadii.lg),
                border: Border.all(
                  color: selected ? palette.primary : palette.border,
                ),
              ),
              child: Row(
                children: [
                  avatar,
                  const SizedBox(width: SparkSpacing.sm),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                name,
                                style: text.labelLarge?.copyWith(
                                  color: palette.textPrimary,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            if (trusted) ...[
                              const SizedBox(width: 3),
                              Icon(
                                Icons.verified_user_rounded,
                                size: SparkSizes.iconSm,
                                color: palette.success,
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 2),
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                preview,
                                style: text.labelSmall?.copyWith(
                                  color: palette.textTertiary,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            if (indicator != null) ...[
                              const SizedBox(width: 4),
                              indicator,
                            ],
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(SparkRadii.md),
        child: AnimatedContainer(
          duration: SparkMotion.fast,
          padding: const EdgeInsets.all(SparkSpacing.md),
          decoration: BoxDecoration(
            color: selected
                ? palette.brandSoft
                : palette.surfaceSunken.withValues(alpha: 0),
            borderRadius: BorderRadius.circular(SparkRadii.md),
            border: Border.all(
              color: selected ? palette.borderStrong : Colors.transparent,
            ),
          ),
          child: Row(
            children: [
              avatar,
              const SizedBox(width: SparkSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            name,
                            style: text.titleSmall,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (trusted) ...[
                          const SizedBox(width: 4),
                          Icon(
                            Icons.verified_user_rounded,
                            size: SparkSizes.iconSm,
                            color: palette.success,
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      preview,
                      style: text.bodySmall?.copyWith(
                        color: palette.textTertiary,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              if (indicator != null) ...[
                const SizedBox(width: SparkSpacing.sm),
                indicator,
              ],
            ],
          ),
        ),
      ),
    );
  }
}
