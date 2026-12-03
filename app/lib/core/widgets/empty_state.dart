import 'package:flutter/material.dart';

import '../theme/tokens.dart';

class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.body,
    this.action,
    this.dense = false,
  });

  final IconData icon;
  final String title;
  final String body;
  final Widget? action;

  /// Tightens the vertical padding and mark size. Use inside a page section
  /// where another section follows, instead of a full-page empty state.
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final palette = SparkPalette.of(context);
    final text = Theme.of(context).textTheme;
    return Center(
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: SparkSpacing.xxl,
          vertical: dense ? SparkSpacing.lg : SparkSpacing.huge,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: dense ? 48 : 64,
              height: dense ? 48 : 64,
              decoration: BoxDecoration(
                color: palette.surfaceSunken,
                shape: BoxShape.circle,
                border: Border.all(color: palette.border),
              ),
              child: Icon(
                icon,
                size: dense ? 22 : 28,
                color: palette.textTertiary,
              ),
            ),
            SizedBox(height: dense ? SparkSpacing.md : SparkSpacing.xl),
            Text(title, style: text.titleMedium, textAlign: TextAlign.center),
            const SizedBox(height: SparkSpacing.sm),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 360),
              child: Text(
                body,
                style: text.bodyMedium?.copyWith(color: palette.textSecondary),
                textAlign: TextAlign.center,
              ),
            ),
            if (action != null) ...[
              const SizedBox(height: SparkSpacing.xl),
              action!,
            ],
          ],
        ),
      ),
    );
  }
}
