import 'package:flutter/material.dart';

import '../theme/tokens.dart';

class UserAvatar extends StatelessWidget {
  const UserAvatar({
    super.key,
    this.initials = 'G',
    this.size = 36,
    this.online = true,
  });

  final String initials;
  final double size;
  final bool online;

  @override
  Widget build(BuildContext context) {
    final palette = SparkPalette.of(context);
    return SizedBox.square(
      dimension: size,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Container(
            width: size,
            height: size,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              gradient: SparkGradients.aurora,
              shape: BoxShape.circle,
              border: Border.all(
                color: palette.isDark
                    ? Colors.white.withValues(alpha: 0.12)
                    : Colors.white,
                width: 2,
              ),
            ),
            child: Text(
              initials,
              style: TextStyle(
                fontFamily: 'Inter',
                fontSize: size * 0.38,
                color: Colors.white,
                fontVariations: const [FontVariation('wght', 650)],
              ),
            ),
          ),
          if (online)
            Positioned(
              right: -1,
              bottom: -1,
              child: Container(
                width: size * 0.3,
                height: size * 0.3,
                decoration: BoxDecoration(
                  color: palette.success,
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: palette.isDark ? palette.surface : Colors.white,
                    width: 2,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
