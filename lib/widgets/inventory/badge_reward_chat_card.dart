import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../screens/my_inventory_screen.dart';
import '../profile/profile_achievements.dart';

/// Rich Achievement Pill reward card rendered inside Ingrid's DM bubble.
/// Displays badge info, a live animated 3D pill preview, validity duration,
/// and a "Decorate it now" button linking straight into My Inventory.
class BadgeRewardChatCard extends StatelessWidget {
  const BadgeRewardChatCard({super.key, required this.metadata});

  final Map<String, dynamic> metadata;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final badgeKey = (metadata['badgeKey'] ?? '').toString().trim();
    final title = (metadata['title'] ?? 'Achievement Pill').toString();
    final description = (metadata['description'] ?? '').toString();
    final days = (metadata['days'] as num?)?.toInt() ?? 1;
    final durationLabel = days == 1 ? 'Valid 1 day' : 'Valid $days days';

    final cardBg = isDark ? const Color(0xFF171B29) : const Color(0xFFFDFDFF);
    final stageBg = isDark ? const Color(0xFF212640) : const Color(0xFFEEF2FF);
    final border = isDark
        ? const Color(0xFF3B4370)
        : const Color(0xFFDCE3FF);
    final titleColor =
        isDark ? const Color(0xFFF8FAFC) : const Color(0xFF111827);
    final mutedColor =
        isDark ? const Color(0xFF9CA3AF) : const Color(0xFF4B5563);

    return Container(
      width: 244,
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: border, width: 1.1),
      ),
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              const Icon(
                Icons.auto_awesome_rounded,
                size: 14,
                color: Color(0xFF8B5CF6),
              ),
              const SizedBox(width: 5),
              const Expanded(
                child: Text(
                  'Achievement Unlocked',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: 'SF Pro Rounded',
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF8B5CF6),
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color: const Color(0xFF8B5CF6).withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  durationLabel,
                  style: const TextStyle(
                    fontFamily: 'SF Pro Rounded',
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF8B5CF6),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Container(
            width: double.infinity,
            height: 64,
            decoration: BoxDecoration(
              color: stageBg,
              borderRadius: BorderRadius.circular(12),
            ),
            alignment: Alignment.center,
            child: badgeKey.isNotEmpty
                ? EarnedBadge(badgeKey: badgeKey, height: 34)
                : const Icon(
                    Icons.workspace_premium_rounded,
                    size: 32,
                    color: Color(0xFF8B5CF6),
                  ),
          ),
          const SizedBox(height: 10),
          Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontFamily: 'SF Pro Rounded',
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: titleColor,
            ),
          ),
          if (description.isNotEmpty) ...[
            const SizedBox(height: 3),
            Text(
              description,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontFamily: 'SF Pro Rounded',
                fontSize: 12,
                color: mutedColor,
                height: 1.35,
              ),
            ),
          ],
          const SizedBox(height: 4),
          Text(
            'Stored in My Inventory · Decorations',
            style: TextStyle(
              fontFamily: 'SF Pro Rounded',
              fontSize: 11,
              fontWeight: FontWeight.w500,
              color: mutedColor.withValues(alpha: 0.85),
            ),
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            height: 36,
            child: ElevatedButton(
              onPressed: () {
                HapticFeedback.lightImpact();
                Navigator.of(context).push<void>(
                  MaterialPageRoute(
                    builder: (_) => MyInventoryScreen(
                      highlightBadgeKey: badgeKey.isEmpty ? null : badgeKey,
                    ),
                  ),
                );
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF7C3AED),
                foregroundColor: Colors.white,
                elevation: 0,
                padding: EdgeInsets.zero,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(18),
                ),
              ),
              child: const Text(
                'Decorate it now',
                style: TextStyle(
                  fontFamily: 'SF Pro Rounded',
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
