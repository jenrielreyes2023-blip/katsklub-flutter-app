import 'package:flutter/material.dart';

/// Full-screen "About My Home" guide opened from More > Introduction.
/// Adapts cleanly to both light and dark themes.
class CoupleIntroductionScreen extends StatelessWidget {
  const CoupleIntroductionScreen({super.key});

  static const _sections = [
    (
      '1. How to get a Home?',
      'First, you and your partner must follow each other mutually and have no active partner. '
          'Open their profile and tap the ring icon beside their avatar to propose with a Blessing Ring (5,000 KatsCoins). '
          'Once your partner accepts, My Home unlocks on both profiles. '
          'If they decline or do not answer within 3 days, all your KatsCoins are refunded in full.',
    ),
    (
      '2. Will the Home remain if we remarry after a divorce?',
      'Your Home will remain if you divorce and become a couple with the same partner again. '
          'Your days together will still be calculated from the first time you became a couple, '
          'and your Love Pts, Blessing Pts, Ring Box, and custom background will all remain.',
    ),
    (
      '3. What will happen if I change the ring?',
      'When you add or change your ring from the Ring Box or Use New Rings, '
          'the ring displayed in your Profile interface and My Home updates automatically, '
          'your Ring Box count increases, and your Love Pts grow with every ring added.',
    ),
    (
      '4. How to increase Love Pts and Blessing Pts?',
      'Send a Blessing Gift inside My Home to increase both Love Pts and Blessing Pts '
          '(Charm points and voice room earnings are not affected). '
          'Gifts exchanged between you and your partner in voice rooms and additional rings added '
          'to your Ring Box also increase Love Pts and raise your Love Level.',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? const Color(0xFF0E1015) : Colors.white;
    final titleColor =
        isDark ? const Color(0xFFF3F4F6) : const Color(0xFF1F2937);
    final headingColor =
        isDark ? const Color(0xFFF472B6) : const Color(0xFFDF527D);
    final bodyColor =
        isDark ? const Color(0xFFD1D5DB) : const Color(0xFF4B5563);

    return Scaffold(
      backgroundColor: bg,
      appBar: AppBar(
        backgroundColor: bg,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          icon: Icon(Icons.arrow_back_rounded, color: titleColor),
          onPressed: () => Navigator.of(context).pop(),
        ),
        titleSpacing: 0,
        title: Text(
          'About My Home',
          style: TextStyle(
            fontFamily: 'SF Pro Rounded',
            fontSize: 18,
            fontWeight: FontWeight.w600,
            color: titleColor,
          ),
        ),
      ),
      body: ListView.separated(
        padding: EdgeInsets.fromLTRB(
          20,
          16,
          20,
          28 + MediaQuery.paddingOf(context).bottom,
        ),
        itemCount: _sections.length,
        separatorBuilder: (_, __) => const SizedBox(height: 24),
        itemBuilder: (context, index) {
          final (heading, body) = _sections[index];
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                heading,
                style: TextStyle(
                  fontFamily: 'SF Pro Rounded',
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  color: headingColor,
                  height: 1.35,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                body,
                style: TextStyle(
                  fontFamily: 'SF Pro Rounded',
                  fontSize: 14.5,
                  fontWeight: FontWeight.w400,
                  color: bodyColor,
                  height: 1.55,
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
