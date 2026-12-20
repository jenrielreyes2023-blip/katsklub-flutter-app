import 'package:flutter/material.dart';
import '../services/pixel_buddy_settings.dart';
import 'gold_shimmer_text.dart';
import 'pixel_name_buddy.dart';
import 'rainbow_shimmer_text.dart';

class SpecialNameText extends StatelessWidget {
  const SpecialNameText({
    super.key,
    required this.username,
    required this.displayName,
    required this.style,
    this.maxLines = 1,
    this.overflow = TextOverflow.ellipsis,
    this.textAlign,
    this.isAdmin = false,
    this.isAuthor = false,
    this.roleTitle,
  });

  static bool isSpecial(String username, {bool isAdmin = false}) {
    final cleanUsername = username.trim().toLowerCase();
    return cleanUsername == 'human_equality' ||
        cleanUsername == 'gemini' ||
        isAdmin;
  }

  final String username;
  final String displayName;
  final TextStyle style;
  final int maxLines;
  final TextOverflow overflow;
  final TextAlign? textAlign;
  final bool isAdmin;
  final bool isAuthor;
  final String? roleTitle;

  @override
  Widget build(BuildContext context) {
    final cleanUsername = username.trim().toLowerCase();
    final Widget nameText;
    if (cleanUsername == 'human_equality') {
      nameText = RainbowShimmerText(
        text: displayName,
        style: style,
        maxLines: maxLines,
        overflow: overflow,
        textAlign: textAlign,
      );
    } else if (cleanUsername == 'gemini' || isAdmin) {
      nameText = GoldShimmerText(
        text: displayName,
        style: style,
        maxLines: maxLines,
        overflow: overflow,
        textAlign: textAlign,
      );
    } else {
      nameText = Text(
        displayName,
        style: style,
        maxLines: maxLines,
        overflow: overflow,
        textAlign: textAlign,
      );
    }

    if (!isPixelBuddyEligible(
      username: username,
      isAdmin: isAdmin,
      isAuthor: isAuthor,
      roleTitle: roleTitle,
    )) {
      return nameText;
    }

    return ValueListenableBuilder<bool>(
      valueListenable: PixelBuddySettings.enabled,
      builder: (context, buddiesEnabled, _) {
        if (!buddiesEnabled) return nameText;
        return _buildWithBuddy(nameText);
      },
    );
  }

  Widget _buildWithBuddy(Widget nameText) {
    final buddySize = (style.fontSize ?? 14).clamp(10.0, 18.0) * 0.95;

    if (isPixelBuddyOwner(username: username, roleTitle: roleTitle)) {
      final heartSize = buddySize * 1.1;
      return Stack(
        clipBehavior: Clip.none,
        children: [
          Padding(
            padding: EdgeInsets.only(top: heartSize * 0.35),
            child: nameText,
          ),
          Positioned(
            top: -heartSize * 0.25,
            right: -heartSize * 0.15,
            child: PixelNameBuddy(
              username: username,
              size: heartSize,
              spriteIndex: kOwnerHeartSpriteIndex,
            ),
          ),
        ],
      );
    }

    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Flexible(child: nameText),
        const SizedBox(width: 3),
        PixelNameBuddy(username: username, size: buddySize),
      ],
    );
  }
}
