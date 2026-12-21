import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import '../../config/api_config.dart';
import '../../models/post.dart';
import '../../models/user.dart';
import '../../models/voice_room.dart';
import '../../screens/webview_screen.dart';
import '../../widgets/profile_music_badge.dart';
import 'profile_achievements.dart';

class ProfileTabBar extends StatelessWidget {
  const ProfileTabBar({super.key, required this.controller});

  static const String _postsSvg =
      '<svg width="800" height="800" viewBox="0 0 24 24" fill="none" xmlns="http://www.w3.org/2000/svg"><path d="M9 22h6c5 0 7-2 7-7V9c0-5-2-7-7-7H9C4 2 2 4 2 9v6c0 5 2 7 7 7z" stroke="#292D32" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"/><g opacity=".4"><path d="M18.3801 15.2702V7.58023C18.3801 6.81023 17.7601 6.25024 17.0001 6.31024H16.9601C15.6201 6.42024 13.5901 7.11025 12.4501 7.82025L12.3401 7.89026c-.18.110000000000001-.49.110000000000001-.68.0L11.5001 7.79025c-1.13-.71-3.15998-1.38002-4.49998-1.49002-.76-.0599999999999996-1.38.51002-1.38 1.27002V15.2702c0 .609999999999999.49998 1.19 1.10998 1.26L6.9101 16.5602C8.2901 16.7402 10.4301 17.4502 11.6501 18.1202L11.6801 18.1302C11.8501 18.2302 12.1301 18.2302 12.2901 18.1302c1.22-.68 3.37-1.38 4.76-1.57L17.2601 16.5302C17.8801 16.4602 18.3801 15.8902 18.3801 15.2702z" stroke="#292D32" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"/><path d="M12 8.1001v9.56" stroke="#292D32" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"/></g></svg>';
  static const String _reelsSvg =
      '<svg width="800" height="800" viewBox="0 0 24 24" fill="none" xmlns="http://www.w3.org/2000/svg"><path d="M9 22h6c5 0 7-2 7-7V9c0-5-2-7-7-7H9C4 2 2 4 2 9v6c0 5 2 7 7 7z" stroke="#292D32" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"/><path opacity=".4" d="M9.09961 12V10.52c0-1.91001 1.34999-2.68001 2.99999-1.73001l1.28.74 1.28.74001c1.65.950000000000001 1.65 2.51.0 3.46l-1.28.74-1.28.74C10.4496 16.16 9.09961 15.38 9.09961 13.48V12z" stroke="#292D32" stroke-width="1.5" stroke-miterlimit="10" stroke-linecap="round" stroke-linejoin="round"/></svg>';
  static const String _musicSvg =
      '<svg width="800" height="800" viewBox="0 0 24 24" fill="none" xmlns="http://www.w3.org/2000/svg"><path d="M6.28016 21.9998c1.72312.0 3.12-1.3969 3.12-3.12.0-1.7232-1.39688-3.12-3.12-3.12-1.72313.0-3.12 1.3968-3.12 3.12.0 1.7231 1.39687 3.12 3.12 3.12z" stroke="#292D32" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"/><path d="M17.7196 19.9202c1.7231.0 3.12-1.3969 3.12-3.12.0-1.7232-1.3969-3.12-3.12-3.12-1.7231.0-3.12 1.3968-3.12 3.12.0 1.7231 1.3969 3.12 3.12 3.12z" stroke="#292D32" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"/><g opacity=".4"><path d="M20.8404 16.8003V4.60034c0-2.6-1.63-2.96-3.28-2.51l-6.24 1.7c-1.14.31-1.92001 1.21-1.92001 2.51v2.17 1.46V18.8703" stroke="#292D32" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"/><path d="M9.40039 9.52039l11.44001-3.12" stroke="#292D32" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"/></g></svg>';
  static const String _othersSvg =
      '<svg width="800" height="800" viewBox="0 0 24 24" fill="none" xmlns="http://www.w3.org/2000/svg"><path d="M9.31993 13.28H12.4099v7.2c0 1.06 1.32 1.56 2.02.759999999999998l7.57-8.6C22.6599 11.89 22.1299 10.72 21.1299 10.72h-3.09V3.51997c0-1.06-1.32-1.56-2.02-.76L8.44994 11.36c-.65.75-.120010000000001 1.92.86999 1.92z" stroke="#292D32" stroke-width="1.5" stroke-miterlimit="10" stroke-linecap="round" stroke-linejoin="round"/><path opacity=".4" d="M8.5 4h-7" stroke="#292D32" stroke-width="1.5" stroke-miterlimit="10" stroke-linecap="round" stroke-linejoin="round"/><path opacity=".4" d="M7.5 20h-6" stroke="#292D32" stroke-width="1.5" stroke-miterlimit="10" stroke-linecap="round" stroke-linejoin="round"/><path opacity=".4" d="M4.5 12h-3" stroke="#292D32" stroke-width="1.5" stroke-miterlimit="10" stroke-linecap="round" stroke-linejoin="round"/></svg>';

  final TabController controller;

  @override
  Widget build(BuildContext context) {
    final selectedColor = const Color(0xFFFF7A45); // Orange
    final unselectedColor = Theme.of(context).brightness == Brightness.dark
        ? const Color(0xFFB0B3B8)
        : const Color(0xFF65676B);

    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        return Container(
          color: Theme.of(context).colorScheme.surface,
          child: TabBar(
            controller: controller,
            indicatorColor: selectedColor,
            indicatorWeight: 1,
            labelColor: selectedColor,
            unselectedLabelColor: unselectedColor,
            labelStyle: TextStyle(fontFamily: 'SF Pro Rounded', fontSize: 12.5.sp, fontWeight: FontWeight.w700),
            unselectedLabelStyle: TextStyle(fontFamily: 'SF Pro Rounded', fontSize: 12.5.sp, fontWeight: FontWeight.w700),
            tabs: [
              Tab(
                icon: ProfileTabSvgIcon(
                  svg: _postsSvg,
                  color: controller.index == 0 ? selectedColor : unselectedColor,
                ),
                text: 'Posts',
              ),
              Tab(
                icon: ProfileTabSvgIcon(
                  svg: _reelsSvg,
                  color: controller.index == 1 ? selectedColor : unselectedColor,
                ),
                text: 'Reels',
              ),
              Tab(
                icon: ProfileTabSvgIcon(
                  svg: _musicSvg,
                  color: controller.index == 2 ? selectedColor : unselectedColor,
                ),
                text: 'Music',
              ),
              Tab(
                icon: ProfileTabSvgIcon(
                  svg: _othersSvg,
                  color: controller.index == 3 ? selectedColor : unselectedColor,
                ),
                text: 'Others',
              ),
            ],
          ),
        );
      },
    );
  }
}

class ProfileTabSvgIcon extends StatelessWidget {
  const ProfileTabSvgIcon({
    super.key,
    required this.svg,
    required this.color,
  });

  final String svg;
  final Color color;

  // Parsed once per unique svg string; the tint is applied via ColorFiltered
  // at paint time so rebuilds never re-parse the SVG XML.
  static final Map<String, Widget> _iconCache = {};

  @override
  Widget build(BuildContext context) {
    final base = _iconCache.putIfAbsent(
      svg,
      () => SvgPicture.string(svg, width: 22, height: 22),
    );
    return ColorFiltered(
      colorFilter: ColorFilter.mode(color, BlendMode.srcIn),
      child: base,
    );
  }
}

class ProfileTabBarHeaderDelegate extends SliverPersistentHeaderDelegate {
  const ProfileTabBarHeaderDelegate({required this.child});

  final Widget child;

  @override
  double get minExtent => 72;

  @override
  double get maxExtent => 72;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) {
    return child;
  }

  @override
  bool shouldRebuild(ProfileTabBarHeaderDelegate oldDelegate) {
    return child != oldDelegate.child;
  }
}

class ProfileBio extends StatelessWidget {
  const ProfileBio({
    super.key,
    required this.user,
    required this.isOwnProfile,
    this.activeVoiceRoom,
    this.onOpenVoiceRoom,
    this.isTabActive = true,
  });

  final User user;
  final bool isOwnProfile;
  final VoiceRoom? activeVoiceRoom;
  final VoidCallback? onOpenVoiceRoom;
  final bool isTabActive;

  @override
  Widget build(BuildContext context) {
    final achievementKeys = resolveProfileAchievements(user.achievements);
    final hasRoleTitle =
        user.roleTitle != null && user.roleTitle!.trim().isNotEmpty;
    final secondaryLines = <ProfileBioLine>[
      if (user.bio != null && user.bio!.trim().isNotEmpty)
        ProfileBioLine(
          text: user.bio!.trim(),
          color: Theme.of(context).brightness == Brightness.dark
              ? const Color(0xFFE4E6EB)
              : const Color(0xFF000000),
          fontSize: 12.5,
          fontWeight: FontWeight.w500,
          height: 1.33,
        ),
      if (isOwnProfile &&
          user.profileShowEmail &&
          user.bio == null &&
          user.email != null &&
          user.email!.trim().isNotEmpty)
        ProfileBioLine(
          text: user.email!.trim(),
          color: const Color(0xFF65676B),
          fontSize: 12,
        ),
    ];

    final hasContent = activeVoiceRoom != null ||
        achievementKeys.isNotEmpty ||
        hasRoleTitle ||
        user.hasProfileMusic ||
        secondaryLines.isNotEmpty ||
        user.profileLinks.isNotEmpty;
    if (!hasContent) {
      return const SizedBox.shrink();
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (achievementKeys.isNotEmpty || activeVoiceRoom != null) ...[
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                if (achievementKeys.isNotEmpty)
                  Expanded(
                    child: ProfileAchievementPillGroup(
                      achievementKeys: achievementKeys,
                    ),
                  )
                else
                  const Spacer(),
                if (activeVoiceRoom != null) ...[
                  if (achievementKeys.isNotEmpty) const SizedBox(width: 8),
                  _buildClubhousePill(context, activeVoiceRoom!),
                ],
              ],
            ),
          ],
          if (hasRoleTitle || user.hasProfileMusic) ...[
            if (achievementKeys.isNotEmpty || activeVoiceRoom != null)
              const SizedBox(height: 5),
            Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                if (hasRoleTitle) ...[
                  Flexible(
                    child: Text(
                      user.roleTitle!.trim(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: 'SF Pro Rounded',
                        fontSize: 11.5.sp,
                        fontWeight: FontWeight.w600,
                        color: const Color(0xFF8E8E93),
                      ),
                    ),
                  ),
                  if (user.hasProfileMusic) ...[
                    Padding(
                      padding: EdgeInsets.symmetric(horizontal: 5.w),
                      child: Text(
                        '•',
                        style: TextStyle(
                          fontSize: 11.sp,
                          color: const Color(0xFF8E8E93),
                        ),
                      ),
                    ),
                  ],
                ],
                if (user.hasProfileMusic)
                  ProfileMusicBadge(
                    user: user,
                    isTabActive: isTabActive,
                  ),
              ],
            ),
          ],
          for (final line in secondaryLines) ...[
            const SizedBox(height: 4),
            Text(
              line.text,
              style: TextStyle(fontFamily: 'SF Pro Rounded',
                fontSize: line.fontSize.sp,
                fontWeight: line.fontWeight,
                height: line.height,
                color: line.color,
              ),
            ),
          ],
          if (user.profileLinks.isNotEmpty) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: user.profileLinks.map((link) {
                final isDark = Theme.of(context).brightness == Brightness.dark;
                final lowerUrl = link.url.toLowerCase();

                IconData linkIcon = Icons.link_rounded;
                Color brandColor = const Color(0xFFFF7A59); // brandOrange
                String linkTitle = link.title.isNotEmpty ? link.title : 'Web Link';

                if (lowerUrl.contains('instagram.com')) {
                  linkIcon = Icons.camera_alt_rounded;
                  brandColor = const Color(0xFFE1306C);
                  if (link.title.isEmpty) linkTitle = 'Instagram';
                } else if (lowerUrl.contains('facebook.com') || lowerUrl.contains('fb.com')) {
                  linkIcon = Icons.facebook_rounded;
                  brandColor = const Color(0xFF1877F2);
                  if (link.title.isEmpty) linkTitle = 'Facebook';
                } else if (lowerUrl.contains('twitter.com') || lowerUrl.contains('x.com')) {
                  linkIcon = Icons.close_rounded;
                  brandColor = isDark ? Colors.white70 : const Color(0xFF0F1419);
                  if (link.title.isEmpty) linkTitle = 'X / Twitter';
                } else if (lowerUrl.contains('youtube.com') || lowerUrl.contains('youtu.be')) {
                  linkIcon = Icons.play_circle_fill_rounded;
                  brandColor = const Color(0xFFFF0000);
                  if (link.title.isEmpty) linkTitle = 'YouTube';
                } else if (lowerUrl.contains('github.com')) {
                  linkIcon = Icons.code_rounded;
                  brandColor = isDark ? Colors.white70 : const Color(0xFF24292E);
                  if (link.title.isEmpty) linkTitle = 'GitHub';
                } else if (lowerUrl.contains('linkedin.com')) {
                  linkIcon = Icons.work_rounded;
                  brandColor = const Color(0xFF0A66C2);
                  if (link.title.isEmpty) linkTitle = 'LinkedIn';
                } else if (lowerUrl.contains('tiktok.com')) {
                  linkIcon = Icons.music_note_rounded;
                  brandColor = const Color(0xFFFE2C55);
                  if (link.title.isEmpty) linkTitle = 'TikTok';
                } else if (lowerUrl.contains('discord.gg') || lowerUrl.contains('discord.com')) {
                  linkIcon = Icons.forum_rounded;
                  brandColor = const Color(0xFF5865F2);
                  if (link.title.isEmpty) linkTitle = 'Discord';
                } else {
                  if (link.title.isEmpty) linkTitle = 'Website';
                }

                return GestureDetector(
                  onTap: () {
                    var urlStr = link.url.trim();
                    if (!urlStr.startsWith('http://') &&
                        !urlStr.startsWith('https://')) {
                      urlStr = 'https://$urlStr';
                    }
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (context) => WebViewScreen(
                          url: urlStr,
                          title: linkTitle,
                        ),
                      ),
                    );
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    decoration: BoxDecoration(
                      color: brandColor.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(
                        color: brandColor.withValues(alpha: 0.2),
                        width: 1,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          linkIcon,
                          size: 14,
                          color: brandColor,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          linkTitle,
                          style: TextStyle(fontFamily: 'SF Pro Rounded',
                            fontSize: 12.sp,
                            fontWeight: FontWeight.bold,
                            color: brandColor,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              }).toList(),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildClubhousePill(BuildContext context, VoiceRoom room) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        HapticFeedback.lightImpact();
        ProfileMusicBadge.pauseAll();
        onOpenVoiceRoom?.call();
      },
      child: Stack(
        alignment: Alignment.centerRight,
        children: [
          Image.asset(
            'assets/klubhouse/klubhouse-lv01-gray.png',
            height: 15.h,
            fit: BoxFit.contain,
          ),
          if (room.isLocked)
            Positioned(
              right: 4.w,
              child: Icon(
                Icons.lock_rounded,
                size: 8.r,
                color: Colors.white,
              ),
            ),
        ],
      ),
    );
  }
}

class ProfileBioLine {
  const ProfileBioLine({
    required this.text,
    required this.color,
    this.fontSize = 14,
    this.fontWeight = FontWeight.w400,
    this.height = 1.33,
  });

  final String text;
  final Color color;
  final double fontSize;
  final FontWeight fontWeight;
  final double height;
}

class ProfileMetadataRow extends StatelessWidget {
  const ProfileMetadataRow({super.key, required this.user});

  static const String _locationSvg =
      '<svg width="800" height="800" viewBox="0 0 24 24" fill="none" xmlns="http://www.w3.org/2000/svg"><path d="M3.61971 8.49C5.58971-.169998 18.4197-.159997 20.3797 8.5c1.15 5.08-2.01 9.38-4.78 12.04-2.01 1.94-5.19 1.94-7.20999.0-2.76-2.66-5.92-6.97-4.77-12.05z" stroke="#292D32" stroke-width="1.5"/><path opacity=".4" d="M9.25 11.5l1.5 1.5 4-4" stroke="#292D32" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"/></svg>';
  static const String _joinedSvg =
      '<svg width="800" height="800" viewBox="0 0 24 24" fill="none" xmlns="http://www.w3.org/2000/svg"><path d="M8 2V5" stroke="#292D32" stroke-width="1.5" stroke-miterlimit="10" stroke-linecap="round" stroke-linejoin="round"/><path d="M16 2V5" stroke="#292D32" stroke-width="1.5" stroke-miterlimit="10" stroke-linecap="round" stroke-linejoin="round"/><path opacity=".4" d="M3.5 9.08984h17" stroke="#292D32" stroke-width="1.5" stroke-miterlimit="10" stroke-linecap="round" stroke-linejoin="round"/><path d="M21 8.5V17c0 3-1.5 5-5 5H8c-3.5.0-5-2-5-5V8.5c0-3 1.5-5 5-5h8c3.5.0 5 2 5 5z" stroke="#292D32" stroke-width="1.5" stroke-miterlimit="10" stroke-linecap="round" stroke-linejoin="round"/><path opacity=".4" d="M15.6947 13.7002H15.7037" stroke="#292D32" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"/><path opacity=".4" d="M15.6947 16.7002H15.7037" stroke="#292D32" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"/><path opacity=".4" d="M11.9955 13.7002H12.0045" stroke="#292D32" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"/><path opacity=".4" d="M11.9955 16.7002H12.0045" stroke="#292D32" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"/><path opacity=".4" d="M8.29431 13.7002H8.30329" stroke="#292D32" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"/><path opacity=".4" d="M8.29395 16.7002H8.30293" stroke="#292D32" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"/></svg>';

  final User user;

  @override
  Widget build(BuildContext context) {
    final location = user.profileShowLocation ? user.location?.trim() : null;
    final joinedLabel = _formatJoinedDate(user.createdAt);
    final items = <Widget>[
      if (location != null && location.isNotEmpty)
        ProfileMetadataSvgItem(
          svg: _locationSvg,
          label: location,
        ),
      if (location != null && location.isNotEmpty && joinedLabel != null)
        const SizedBox(height: 8),
      if (joinedLabel != null)
        ProfileMetadataSvgItem(
          svg: _joinedSvg,
          label: joinedLabel,
        ),
    ];

    if (items.isEmpty) {
      return const SizedBox.shrink();
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: items,
      ),
    );
  }

  String? _formatJoinedDate(String? rawCreatedAt) {
    final value = rawCreatedAt?.trim();
    if (value == null || value.isEmpty) {
      return null;
    }

    final parsed = DateTime.tryParse(value);
    if (parsed == null) {
      return null;
    }

    const monthNames = <String>[
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];

    final month = monthNames[parsed.month - 1];
    return 'Joined $month ${parsed.year}';
  }
}

class ProfileMetadataSvgItem extends StatelessWidget {
  const ProfileMetadataSvgItem({
    super.key,
    required this.svg,
    required this.label,
  });

  final String svg;
  final String label;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final iconColor = const Color(0xFFFF7A45);
    final textColor = isDark ? const Color(0xFFB0B3B8) : const Color(0xFF65676B);

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        SvgPicture.string(
          svg,
          width: 15,
          height: 15,
          colorFilter: ColorFilter.mode(iconColor, BlendMode.srcIn),
        ),
        const SizedBox(width: 5),
        Expanded(
          child: Text(
            label,
            style: TextStyle(
              fontFamily: 'SF Pro Rounded',
              fontSize: 12.sp,
              color: textColor,
              fontWeight: FontWeight.w400,
            ),
          ),
        ),
      ],
    );
  }
}

class ProfileActionRow extends StatelessWidget {
  const ProfileActionRow({
    super.key,
    required this.user,
    required this.isOwnProfile,
    required this.isUpdatingFollow,
    required this.onToggleFollow,
    required this.isOpeningMessage,
    required this.onMessage,
  });

  final User user;
  final bool isOwnProfile;
  final bool isUpdatingFollow;
  final VoidCallback onToggleFollow;
  final bool isOpeningMessage;
  final VoidCallback onMessage;

  @override
  Widget build(BuildContext context) {
    final username = user.username?.trim() ?? '';
    if (isOwnProfile || username.isEmpty) {
      return const SizedBox.shrink();
    }

    final isFollowing = user.isFollowing;
    final isRequested = user.isRequested && !isFollowing;
    final showMuted = isFollowing || isRequested;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(
        children: [
          Expanded(
            child: SizedBox(
              height: 38,
              child: FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: Theme.of(context).brightness == Brightness.dark
                      ? (showMuted ? const Color(0xFF1E1E20) : const Color(0xFFFF7A45))
                      : (showMuted ? const Color(0xFFF9FAFB) : const Color(0xFFFF7A45)),
                  foregroundColor: showMuted ? const Color(0xFFFF7A45) : Colors.white,
                  side: showMuted
                      ? const BorderSide(color: Color(0xFFFF7A45), width: 1)
                      : BorderSide.none,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(20),
                  ),
                  textStyle: TextStyle(fontFamily: 'SF Pro Rounded', fontSize: 12.5.sp, fontWeight: FontWeight.w700),
                ),
                onPressed: isUpdatingFollow ? null : onToggleFollow,
                child: isUpdatingFollow
                    ? SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: showMuted ? const Color(0xFFFF7A45) : Colors.white,
                        ),
                      )
                    : Text(
                        isFollowing
                            ? 'Following'
                            : isRequested
                                ? 'Requested'
                                : 'Follow',
                        style: TextStyle(fontFamily: 'SF Pro Rounded', fontSize: 12.5.sp, fontWeight: FontWeight.w700),
                      ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: SizedBox(
              height: 38,
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: Theme.of(context).colorScheme.onSurface,
                  side: BorderSide(
                    color: Theme.of(context).brightness == Brightness.dark
                        ? const Color(0xFF2F3031)
                        : const Color(0xFFD1D5DB),
                    width: 1,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(20),
                  ),
                  textStyle: TextStyle(fontFamily: 'SF Pro Rounded', fontSize: 12.5.sp, fontWeight: FontWeight.w700),
                ),
                onPressed: isOpeningMessage ? null : onMessage,
                icon: isOpeningMessage
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.chat_bubble_outline_rounded, size: 16),
                label: Text('Message', style: TextStyle(fontFamily: 'SF Pro Rounded', fontSize: 12.5.sp, fontWeight: FontWeight.w700)),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class ReelCoverTile extends StatelessWidget {
  const ReelCoverTile({
    super.key,
    required this.reel,
    required this.onTap,
  });

  final Post reel;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final posterUrl = reel.videoPosterUrl.trim().isNotEmpty
        ? reel.videoPosterUrl.trim()
        : reel.thumbnailUrls.isNotEmpty
            ? reel.thumbnailUrls.first.trim()
            : reel.imageUrls.isNotEmpty
                ? reel.imageUrls.first.trim()
                : '';

    return GestureDetector(
      onTap: onTap,
      child: ColoredBox(
        color: const Color(0xFF1C1E21),
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (posterUrl.isNotEmpty)
              CachedNetworkImage(
                imageUrl: ApiConfig.assetUrl(posterUrl),
                fit: BoxFit.contain,
                useOldImageOnUrlChange: true,
                fadeInDuration: Duration.zero,
                fadeOutDuration: Duration.zero,
                placeholderFadeInDuration: Duration.zero,
                memCacheWidth: 400,
                maxWidthDiskCache: 400,
                placeholder: (context, url) =>
                    const ColoredBox(color: Color(0xFF1C1E21)),
                errorWidget: (context, url, error) => const Icon(
                  Icons.video_library_outlined,
                  color: Colors.white70,
                ),
              )
            else
              const Icon(
                Icons.video_library_outlined,
                color: Colors.white70,
              ),
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Colors.transparent,
                    Colors.black.withValues(alpha: 0.55),
                  ],
                ),
              ),
            ),
            const Center(
              child: Icon(
                Icons.play_circle_outline_rounded,
                color: Colors.white,
                size: 34,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class EmptyTab extends StatelessWidget {
  const EmptyTab({super.key, required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Text(
        message,
        style: TextStyle(fontFamily: 'SF Pro Rounded',
          fontSize: 16.sp,
          color: Color(0xFF9CA3AF),
        ),
      ),
    );
  }
}
