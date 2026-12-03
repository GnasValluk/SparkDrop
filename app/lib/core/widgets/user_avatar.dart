import 'package:flutter/material.dart';

import '../theme/tokens.dart';

class UserAvatar extends StatelessWidget {
  const UserAvatar({
    super.key,
    this.initials = 'G',
    this.size = 34,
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
              color: palette.primary,
              shape: BoxShape.circle,
              border: Border.all(color: palette.surface, width: 1.5),
            ),
            child: Text(
              initials,
              style: TextStyle(
                fontFamily: 'Inter',
                fontSize: size * 0.38,
                color: palette.onPrimary,
                fontVariations: const [FontVariation('wght', 600)],
              ),
            ),
          ),
          if (online)
            Positioned(
              right: -1,
              bottom: -1,
              child: Container(
                width: size * 0.28,
                height: size * 0.28,
                decoration: BoxDecoration(
                  color: palette.success,
                  shape: BoxShape.circle,
                  border: Border.all(color: palette.surface, width: 1.5),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
