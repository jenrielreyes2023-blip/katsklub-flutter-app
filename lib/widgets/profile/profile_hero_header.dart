import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:provider/provider.dart';
import '../../models/couple.dart';
import '../../models/daily_reward_item.dart';
import '../../models/story.dart';
import '../../models/user.dart';
import '../../models/voice_room.dart';
import '../../providers/theme_provider.dart';
import '../../screens/levels_screen.dart';
import '../../screens/shop_screen.dart';
import '../../services/daily_rewards_service.dart';
import '../../services/feed_service.dart';
import '../../theme/app_text_styles.dart';
import '../../widgets/daily_rewards_overlay.dart';
import '../../widgets/kats_top_bar.dart';
import '../../widgets/presence_avatar_dot.dart';
import '../../widgets/profile_cover_media.dart';
import '../../widgets/remote_themed_icon.dart';
import '../../widgets/special_name_text.dart';
import '../../widgets/tasks/level_badges.dart';
import '../../widgets/user_avatar_with_frame.dart';
import '../couple/couple_ring.dart';
import 'klubhouse_house.dart';

class TopInsetClipper extends CustomClipper<Rect> {
  const TopInsetClipper({required this.topInset});

  final double topInset;

  @override
  Rect getClip(Size size) {
    final safeTop = topInset.clamp(0.0, size.height);
    return Rect.fromLTRB(0, safeTop, size.width, size.height);
  }

  @override
  bool shouldReclip(TopInsetClipper oldClipper) {
    return (oldClipper.topInset - topInset).abs() > 0.5;
  }
}

class ProfileHeroSliverDelegate extends SliverPersistentHeaderDelegate {
  ProfileHeroSliverDelegate({
    required this.theme,
    required this.user,
    required this.stories,
    required this.isOwnProfile,
    required this.canGoBack,
    required this.topPadding,
    required this.pinnedBarHeight,
    required this.coverHeight,
    required this.avatarSize,
    required this.overlap,
    required this.belowCover,
    required this.bottomPad,
    required this.fadeStart,
    required this.fadeEnd,
    required this.onBack,
    required this.onOpenNotifications,
    required this.onShowMenu,
    required this.onTapStory,
    required this.onTapFollowing,
    required this.onTapFollowers,
    this.postCount,
    this.equippedAdminFrame,
    this.onChangeCover,
    this.onViewCover,
    this.isUpdatingCover = false,
    this.extraHeaderAction,
    this.voiceRoom,
    this.onOpenVoiceRoom,
    this.couple,
    this.onOpenCouple,
  });

  static const String _backSvg =
      '<svg width="800" height="800" viewBox="0 0 24 24" fill="none" xmlns="http://www.w3.org/2000/svg"><path d="M9 22h6c5 0 7-2 7-7V9c0-5-2-7-7-7H9C4 2 2 4 2 9v6c0 5 2 7 7 7z" stroke="#292D32" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"/><path opacity=".4" d="M13.2602 15.5302l-3.51997-3.53L13.2602 8.47021" stroke="#292D32" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"/></svg>';

  // Parsed once and reused; the dynamic tint is applied via ColorFiltered at
  // paint time so the header's per-frame rebuilds never re-parse the SVG.
  static final Widget _backSvgIcon = SvgPicture.string(
    _backSvg,
    width: 24,
    height: 24,
  );

  /// Compared in [shouldRebuild]: when the profile rebuilds for a theme change,
  /// the header would otherwise keep its old colors until the next scroll.
  final ThemeData theme;
  final User user;
  final List<Story> stories;
  final bool isOwnProfile;
  final bool canGoBack;
  final double topPadding;
  final double pinnedBarHeight;
  final double coverHeight;
  final double avatarSize;
  final double overlap;
  final double belowCover;
  final double bottomPad;
  final double fadeStart;
  final double fadeEnd;
  final VoidCallback onBack;
  final VoidCallback onOpenNotifications;
  final VoidCallback onShowMenu;
  final VoidCallback onTapStory;
  final VoidCallback onTapFollowing;
  final VoidCallback onTapFollowers;
  final int? postCount;
  final String? equippedAdminFrame;
  final VoidCallback? onChangeCover;
  final VoidCallback? onViewCover;
  final bool isUpdatingCover;
  final Widget? extraHeaderAction;

  /// The Klubhouse of this person, if there is one.
  final VoiceRoom? voiceRoom;
  final ValueChanged<VoiceRoom>? onOpenVoiceRoom;

  /// The couple ring, once it is known.
  final CoupleState? couple;
  final ValueChanged<CoupleState>? onOpenCouple;
  Widget? _cachedStaticCover;
  String? _cachedStaticCoverKey;

  @override
  double get minExtent => pinnedBarHeight;

  @override
  double get maxExtent => coverHeight + belowCover + bottomPad;

  Widget _staticCoverMediaWidget(bool isDark) {
    final cacheKey = '${user.coverUrl}|$coverHeight|$isDark';
    if (_cachedStaticCoverKey != cacheKey) {
      _cachedStaticCoverKey = cacheKey;
      _cachedStaticCover = RepaintBoundary(
        child: ProfileCoverMedia(
          coverUrl: user.coverUrl?.trim() ?? '',
          fit: BoxFit.cover,
          width: double.infinity,
          height: coverHeight,
          placeholder: Container(
            color: isDark ? const Color(0xFF1E1F28) : const Color(0xFFE5E7EB),
            child: const Center(
              child: SizedBox(
                width: 24,
                height: 24,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  valueColor:
                      AlwaysStoppedAnimation<Color>(Color(0xFFFF7A45)),
                ),
              ),
            ),
          ),
          errorWidget: Container(
            color: isDark ? const Color(0xFF1E1F28) : const Color(0xFFE5E7EB),
            child: Center(
              child: Icon(
                Icons.image_not_supported_outlined,
                color: isDark ? Colors.white24 : Colors.black26,
                size: 28,
              ),
            ),
          ),
        ),
      );
    }
    return _cachedStaticCover!;
  }

  String _formatCount(int value) {
    if (value >= 1000000) {
      return '${(value / 1000000).toStringAsFixed(1)}M';
    }
    if (value >= 1000) {
      return '${(value / 1000).toStringAsFixed(1)}K';
    }
    return value.toString();
  }

  Widget _buildStatItem(
    BuildContext context, {
    required String value,
    required String label,
    VoidCallback? onTap,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final content = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontFamily: 'SF Pro Rounded',
            fontSize: 14.5.sp,
            fontWeight: FontWeight.w800,
            color: Theme.of(context).colorScheme.onSurface,
            height: 1.15,
            letterSpacing: -0.2,
          ),
        ),
        SizedBox(height: 1.h),
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontFamily: 'SF Pro Rounded',
            fontSize: 11.sp,
            fontWeight: FontWeight.w500,
            color: isDark ? const Color(0xFF9CA3AF) : const Color(0xFF6B7280),
            height: 1.15,
          ),
        ),
      ],
    );
    if (onTap == null) return content;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: content,
    );
  }

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final remoteTheme = context.watch<ThemeProvider>().remoteTheme;
    final scaffoldBg = Theme.of(context).scaffoldBackgroundColor;
    final surfaceColor = Theme.of(context).colorScheme.surface;
    final coverUrl = user.coverUrl?.trim() ?? '';
    final hasCover = coverUrl.isNotEmpty;

    final currentExtent =
        (maxExtent - shrinkOffset).clamp(minExtent, maxExtent);
    final rawT =
        ((shrinkOffset - fadeStart) / (fadeEnd - fadeStart)).clamp(0.0, 1.0);
    final collapseT = Curves.easeOut.transform(rawT);
    final anchorY = currentExtent - belowCover - bottomPad;
    final coverVisibleHeight = anchorY.clamp(minExtent, coverHeight);
    final coverParallax = ((coverHeight - coverVisibleHeight) * 0.35)
        .clamp(0.0, coverHeight * 0.4);
    final avatarTop = anchorY - overlap;
    final identityTop = anchorY - 20.h;
    // Uses free space below the avatar, so showing it later moves nothing
    final houseSize = 27.r;
    final houseTop = anchorY +
        math.min(
          avatarSize - overlap + 7.r,
          belowCover + bottomPad - houseSize - 2,
        );
    // On the lower left edge of the avatar when proposing; compact Blessing
    // banner locked directly to avatarTop so it scrolls and fades with the avatar.
    final ringSize = 29.r;
    final bannerHeight = 29.r;
    final bannerWidth = bannerHeight * 3.35;
    final bannerTop = avatarTop + 6.r;
    final double coverBottomSolidHeight =
        math.min(20.h + 2.0, coverVisibleHeight * 0.28);
    final double coverBottomFadeHeight =
        math.min(32.h, math.max(0.0, coverVisibleHeight - coverBottomSolidHeight));
    final double coverBottomOverlayHeight =
        coverBottomSolidHeight + coverBottomFadeHeight;
    final double coverFadeEndStop = coverBottomOverlayHeight > 0
        ? (coverBottomFadeHeight / coverBottomOverlayHeight).clamp(0.0, 1.0)
        : 0.0;
    final double coverFadeMidStop = coverFadeEndStop * 0.55;
    final heroContentOpacity =
        ((currentExtent - minExtent) / (belowCover + 24.0)).clamp(0.0, 1.0);
    final dividerAlpha = ((collapseT - 0.85) / 0.15).clamp(0.0, 1.0);
    final dividerColor = isDark
        ? Colors.white.withValues(alpha: 0.08 * dividerAlpha)
        : Colors.black.withValues(alpha: 0.07 * dividerAlpha);

    final baseTitleStyle = KatsText.profileName(context);
    final resolvedTitleColor =
        baseTitleStyle.color ?? Theme.of(context).colorScheme.onSurface;
    final postsLabel = postCount == null ? '...' : _formatCount(postCount!);
    final usernameText = (user.username ?? '').trim();

    return SizedBox(
      height: currentExtent,
      width: double.infinity,
      child: Stack(
        fit: StackFit.expand,
        children: [
          // 0. Base page background below cover horizon
          Positioned.fill(
            child: ColoredBox(color: scaffoldBg),
          ),

          // 1. Sleek Edge-to-Edge Cover Photo (extends behind status bar, dissolves softly into page)
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: coverVisibleHeight,
            child: RepaintBoundary(
              child: GestureDetector(
                onTap: isOwnProfile
                    ? onChangeCover
                    : (hasCover ? onViewCover : null),
                child: ClipRect(
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      if (hasCover) ...[
                        // Inset media clip 2px above the bottom horizon so no
                        // fractional-pixel TextureLayer bleed can appear at the seam.
                        Positioned(
                          top: 0,
                          left: 0,
                          right: 0,
                          bottom: 2.0,
                          child: ClipRect(
                            child: Stack(
                              fit: StackFit.expand,
                              children: [
                                Positioned(
                                  top: -coverParallax,
                                  left: 0,
                                  right: 0,
                                  height: coverHeight,
                                  child: _staticCoverMediaWidget(isDark),
                                ),
                              ],
                            ),
                          ),
                        ),
                        // Top scrim for crisp status bar & floating icons
                        Positioned.fill(
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                stops: const [0.0, 0.24, 0.44],
                                colors: [
                                  Colors.black.withValues(alpha: 0.42),
                                  Colors.black.withValues(alpha: 0.14),
                                  Colors.black.withValues(alpha: 0.0),
                                ],
                              ),
                            ),
                          ),
                        ),
                        // Smooth bottom dissolve finishing into a solid scaffoldBg
                        // band above Name so no live wallpaper slit shows between
                        // Name and @username.
                        Positioned(
                          left: 0,
                          right: 0,
                          bottom: 0,
                          height: coverBottomOverlayHeight,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                stops: [
                                  0.0,
                                  coverFadeMidStop,
                                  coverFadeEndStop,
                                  1.0,
                                ],
                                colors: [
                                  scaffoldBg.withValues(alpha: 0.0),
                                  scaffoldBg.withValues(alpha: 0.48),
                                  scaffoldBg,
                                  scaffoldBg,
                                ],
                              ),
                            ),
                          ),
                        ),
                      ] else ...[
                        // Ambient placeholder gradient extending behind status bar
                        DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              stops: const [0.0, 0.42, 0.78, 1.0],
                              colors: isDark
                                  ? [
                                      const Color(0xFF262734),
                                      const Color(0xFF1D1E27),
                                      scaffoldBg.withValues(alpha: 0.78),
                                      scaffoldBg,
                                    ]
                                  : [
                                      const Color(0xFFE2E6EC),
                                      const Color(0xFFEDF0F5),
                                      scaffoldBg.withValues(alpha: 0.78),
                                      scaffoldBg,
                                    ],
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),

          // 1b. Seam-bury band behind the Name + @username strip. Painted after
          // the cover (outside its ClipRect) so any live-wallpaper TextureLayer
          // bleed past the cover horizon is buried under solid scaffoldBg and
          // can never read as a line between Name and @username.
          Positioned(
            left: 0,
            right: 0,
            top: math.max(0.0, coverVisibleHeight - 8.h),
            height: 8.h + 26.h,
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  stops: const [0.0, 0.18, 1.0],
                  colors: [
                    scaffoldBg.withValues(alpha: 0.0),
                    scaffoldBg,
                    scaffoldBg,
                  ],
                ),
              ),
            ),
          ),

          // 2. Updating Cover Loading Overlay
          if (isUpdatingCover)
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              height: coverVisibleHeight,
              child: Container(
                color: Colors.black.withValues(alpha: 0.45),
                padding: EdgeInsets.only(top: topPadding),
                child: Center(
                  child: Container(
                    padding: EdgeInsets.symmetric(
                      horizontal: 14.w,
                      vertical: 8.h,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.75),
                      borderRadius: BorderRadius.circular(20.r),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SizedBox(
                          width: 16.r,
                          height: 16.r,
                          child: const CircularProgressIndicator(
                            strokeWidth: 2,
                            valueColor: AlwaysStoppedAnimation<Color>(
                              Color(0xFFFF7A45),
                            ),
                          ),
                        ),
                        SizedBox(width: 8.w),
                        Text(
                          'Uploading cover...',
                          style: TextStyle(
                            fontFamily: 'SF Pro Rounded',
                            fontSize: 12.sp,
                            fontWeight: FontWeight.w600,
                            color: Colors.white,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),

          // 3. Left Identity + Compact Stats Column (TikTok Option A layout)
          Positioned(
            left: 16.w,
            right: 16.w + avatarSize + 14.w,
            top: identityTop,
            child: IgnorePointer(
              ignoring: heroContentOpacity < 0.15,
              child: heroContentOpacity <= 0.01
                  ? const SizedBox.shrink()
                  : Opacity(
                opacity: heroContentOpacity,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Flexible(
                          child: SpecialNameText(
                            username: usernameText,
                            displayName: user.displayName,
                            style: TextStyle(
                              fontFamily: 'SF Pro Rounded',
                              fontSize: 18.sp,
                              fontWeight: FontWeight.w800,
                              color: Theme.of(context).colorScheme.onSurface,
                              letterSpacing: -0.35,
                              height: 1.15,
                            ),
                            isAdmin: user.isAdmin,
                            isAuthor: user.isAuthor,
                            roleTitle: user.roleTitle,
                          ),
                        ),
                        if (user.isVerified) ...[
                          const SizedBox(width: 4),
                          const Icon(
                            Icons.verified,
                            size: 16,
                            color: Color(0xFF1D9BF0),
                          ),
                        ],
                      ],
                    ),
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => LevelsScreen(user: user),
                        ),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(0, 5, 12, 5),
                        child: CharmPill(
                          level: user.charmLevel,
                          points: user.charmPoints,
                          height: 9.5.r,
                        ),
                      ),
                    ),
                    SizedBox(height: 3.h),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _buildStatItem(
                            context,
                            value: _formatCount(user.followingCount),
                            label: 'Following',
                            onTap: onTapFollowing,
                          ),
                          SizedBox(width: 18.w),
                          _buildStatItem(
                            context,
                            value: _formatCount(user.followersCount),
                            label: 'Followers',
                            onTap: onTapFollowers,
                          ),
                          SizedBox(width: 18.w),
                          _buildStatItem(
                            context,
                            value: postsLabel,
                            label: 'Posts',
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),

          // 4. Right-Side Overlapping Avatar (glides cleanly underneath opaque pinned bar on scroll)
          Positioned(
            right: 16.w,
            top: avatarTop,
            child: IgnorePointer(
              ignoring: heroContentOpacity < 0.15,
              child: heroContentOpacity <= 0.01
                  ? const SizedBox.shrink()
                  : Opacity(
                      opacity: heroContentOpacity,
                      child: RepaintBoundary(
                        child: Container(
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            boxShadow: heroContentOpacity < 0.99
                                ? null
                                : [
                                    BoxShadow(
                                      color: Colors.black.withValues(
                                          alpha: isDark ? 0.35 : 0.16),
                                      blurRadius: 10,
                                      spreadRadius: 1,
                                      offset: const Offset(0, 3),
                                    ),
                                  ],
                          ),
                          child: ProfileAvatar(
                            user: user,
                            stories: stories,
                            isOwnProfile: isOwnProfile,
                            onTapStory: onTapStory,
                            equippedAdminFrame: equippedAdminFrame,
                          ),
                        ),
                      ),
                    ),
            ),
          ),

          if (voiceRoom case final room? when heroContentOpacity > 0.15)
            Positioned(
              right: 16.w,
              top: houseTop - 4,
              width: avatarSize,
              height: houseSize + 8,
              child: Opacity(
                opacity: heroContentOpacity,
                child: KlubhouseHouse(
                  user: user,
                  room: room,
                  size: houseSize,
                  onTap: () => onOpenVoiceRoom?.call(room),
                ),
              ),
            ),

          if (couple case final couple?
              when !couple.isEmpty && heroContentOpacity > 0.01)
            couple.couple != null
                ? Positioned(
                    right: 16.w + avatarSize + 6.w,
                    top: bannerTop,
                    width: bannerWidth,
                    height: bannerHeight,
                    child: IgnorePointer(
                      ignoring: heroContentOpacity < 0.15,
                      child: Opacity(
                        opacity: heroContentOpacity,
                        child: CoupleRingButton(
                          state: couple,
                          size: bannerHeight,
                          onTap: () => onOpenCouple?.call(couple),
                        ),
                      ),
                    ),
                  )
                : Positioned(
                    right: 16.w + avatarSize - ringSize * .72,
                    top: avatarTop + avatarSize - ringSize * 1.02,
                    width: ringSize,
                    height: ringSize * 1.15,
                    child: IgnorePointer(
                      ignoring: heroContentOpacity < 0.15,
                      child: Opacity(
                        opacity: heroContentOpacity,
                        child: CoupleRingButton(
                          state: couple,
                          size: ringSize,
                          onTap: () => onOpenCouple?.call(couple),
                        ),
                      ),
                    ),
                  ),

          // 5. Floating -> Pinned Top Bar (TikTok style over slim cover photo)
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: pinnedBarHeight,
            child: Container(
              padding: EdgeInsets.only(top: topPadding, left: 10, right: 10),
              decoration: BoxDecoration(
                color: surfaceColor.withValues(alpha: collapseT),
                border: dividerAlpha > 0
                    ? Border(
                        bottom: BorderSide(
                          color: dividerColor,
                          width: 0.5,
                        ),
                      )
                    : null,
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  if (canGoBack) ...[
                    Material(
                      color: hasCover
                          ? Colors.black
                              .withValues(alpha: 0.38 * (1.0 - collapseT))
                          : Colors.transparent,
                      shape: CircleBorder(
                        side: hasCover && collapseT < 0.95
                            ? BorderSide(
                                color: Colors.white
                                    .withValues(alpha: 0.16 * (1.0 - collapseT)),
                                width: 0.8,
                              )
                            : BorderSide.none,
                      ),
                      child: InkWell(
                        customBorder: const CircleBorder(),
                        onTap: onBack,
                        child: SizedBox(
                          width: 36,
                          height: 36,
                          child: Center(
                            child: ColorFiltered(
                              colorFilter: ColorFilter.mode(
                                hasCover
                                    ? Color.lerp(
                                          Colors.white,
                                          const Color(0xFFFF7A45),
                                          collapseT,
                                        ) ??
                                        const Color(0xFFFF7A45)
                                    : const Color(0xFFFF7A45),
                                BlendMode.srcIn,
                              ),
                              child: _backSvgIcon,
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                  ] else
                    const SizedBox(width: 6),
                  Expanded(
                    child: Opacity(
                      opacity: collapseT,
                      child: Text(
                        user.username ?? user.displayName,
                        overflow: TextOverflow.ellipsis,
                        style: baseTitleStyle.copyWith(
                          color: resolvedTitleColor,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 2),
                    decoration: BoxDecoration(
                      color: hasCover
                          ? Colors.black
                              .withValues(alpha: 0.34 * (1.0 - collapseT))
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(999),
                      border: hasCover && collapseT < 0.95
                          ? Border.all(
                              color: Colors.white
                                  .withValues(alpha: 0.15 * (1.0 - collapseT)),
                              width: 0.8,
                            )
                          : null,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (isOwnProfile && onChangeCover != null)
                          IconButton(
                            onPressed: isUpdatingCover ? null : onChangeCover,
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(
                              minWidth: 36,
                              minHeight: 36,
                            ),
                            splashRadius: 18,
                            tooltip: hasCover ? 'Edit Cover' : 'Add Cover',
                            icon: RemoteThemedIcon(
                              remoteUrl: remoteTheme.iconUrl('camera'),
                              size: remoteTheme.headerIconSize,
                              fallback: Icon(
                                Icons.photo_camera_outlined,
                                color: hasCover
                                    ? Color.lerp(
                                          Colors.white,
                                          remoteTheme.accentColor,
                                          collapseT,
                                        ) ??
                                        remoteTheme.accentColor
                                    : remoteTheme.accentColor,
                                size: 20,
                              ),
                            ),
                          ),
                        if (isOwnProfile)
                          ValueListenableBuilder<DailyRewardsStatus?>(
                            valueListenable:
                                DailyRewardsService.statusNotifier,
                            builder: (context, status, _) {
                              final canClaim = status?.canClaimToday ?? false;
                              return IconButton(
                                onPressed: () {
                                  DailyRewardsOverlay.show(
                                    context,
                                    initialStatus: status,
                                  );
                                },
                                padding: EdgeInsets.zero,
                                constraints: const BoxConstraints(
                                  minWidth: 36,
                                  minHeight: 36,
                                ),
                                splashRadius: 18,
                                tooltip: canClaim
                                    ? 'Claim Daily Reward'
                                    : 'Daily Streak',
                                icon: Stack(
                                  clipBehavior: Clip.none,
                                  children: [
                                    RemoteThemedIcon(
                                      fallbackAsset: canClaim
                                          ? 'assets/icons/3d/gift_box.webp'
                                          : 'assets/icons/3d/fire_streak.webp',
                                      remoteUrl: remoteTheme.iconUrl(
                                        canClaim ? 'gift' : 'streak',
                                      ),
                                      size: remoteTheme.headerIconSize,
                                    ),
                                    if (canClaim)
                                      Positioned(
                                        right: -2,
                                        top: -2,
                                        child: Container(
                                          width: 8,
                                          height: 8,
                                          decoration: BoxDecoration(
                                            color: const Color(0xFFE11D48),
                                            shape: BoxShape.circle,
                                            border: Border.all(
                                              color: surfaceColor,
                                              width: 1.2,
                                            ),
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              );
                            },
                          ),
                        IconButton(
                          onPressed: () {
                            Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) => const ShopScreen(),
                              ),
                            );
                          },
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(
                            minWidth: 36,
                            minHeight: 36,
                          ),
                          splashRadius: 18,
                          tooltip: 'KatShop',
                          icon: RemoteThemedIcon(
                            fallbackAsset: 'assets/icons/3d/shop_store.webp',
                            remoteUrl: remoteTheme.iconUrl('shop'),
                            size: remoteTheme.headerIconSize,
                          ),
                        ),
                        ValueListenableBuilder<int>(
                          valueListenable:
                              FeedService.unreadNotificationsNotifier,
                          builder: (context, count, _) {
                            return NotificationBellButton(
                              unreadNotifications: count,
                              remoteBellUrl: remoteTheme.iconUrl('bell'),
                              iconSize: remoteTheme.headerIconSize,
                              onPressed: onOpenNotifications,
                            );
                          },
                        ),
                        if (isOwnProfile)
                          IconButton(
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(
                              minWidth: 36,
                              minHeight: 36,
                            ),
                            splashRadius: 18,
                            icon: Icon(
                              Icons.more_horiz,
                              color: hasCover
                                  ? Color.lerp(
                                        Colors.white,
                                        remoteTheme.accentColor,
                                        collapseT,
                                      ) ??
                                      remoteTheme.accentColor
                                  : remoteTheme.accentColor,
                              size: 23,
                            ),
                            onPressed: onShowMenu,
                          )
                        else if (extraHeaderAction != null)
                          extraHeaderAction!,
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  bool shouldRebuild(ProfileHeroSliverDelegate oldDelegate) {
    return oldDelegate.theme != theme ||
        oldDelegate.user != user ||
        oldDelegate.stories != stories ||
        oldDelegate.isOwnProfile != isOwnProfile ||
        oldDelegate.canGoBack != canGoBack ||
        oldDelegate.postCount != postCount ||
        oldDelegate.equippedAdminFrame != equippedAdminFrame ||
        oldDelegate.isUpdatingCover != isUpdatingCover ||
        oldDelegate.topPadding != topPadding ||
        oldDelegate.pinnedBarHeight != pinnedBarHeight ||
        oldDelegate.coverHeight != coverHeight ||
        oldDelegate.avatarSize != avatarSize ||
        oldDelegate.overlap != overlap ||
        oldDelegate.belowCover != belowCover ||
        oldDelegate.bottomPad != bottomPad ||
        oldDelegate.extraHeaderAction != extraHeaderAction ||
        oldDelegate.voiceRoom != voiceRoom ||
        oldDelegate.couple != couple;
  }
}

class ProfileAvatar extends StatelessWidget {
  const ProfileAvatar({
    super.key,
    required this.user,
    required this.stories,
    required this.isOwnProfile,
    required this.onTapStory,
    this.equippedAdminFrame,
  });

  final User user;
  final List<Story> stories;
  final bool isOwnProfile;
  final VoidCallback onTapStory;
  final String? equippedAdminFrame;

  @override
  Widget build(BuildContext context) {
    final Widget avatar;

    final profileUsername = user.username?.trim().toLowerCase() ?? '';
    final hasStories = stories.any((s) => s.authorUsername.trim().toLowerCase() == profileUsername);

    final String? activeFrame;
    final userFrame = user.avatarFrame?.trim();
    if (userFrame != null && userFrame.isNotEmpty) {
      activeFrame = userFrame == 'none' ? null : userFrame;
    } else if (isOwnProfile &&
        equippedAdminFrame != null &&
        equippedAdminFrame != 'none' &&
        equippedAdminFrame!.trim().isNotEmpty) {
      activeFrame = equippedAdminFrame!.trim();
    } else {
      activeFrame = null;
    }

    avatar = UserAvatarWithFrame(
      avatarUrl: user.avatarUrl ?? '',
      initials: user.initials,
      radius: 38.0.r,
      framePath: activeFrame,
      preserveLayoutFootprint: true,
      animateWhileScrolling: true,
    );

    final surfaceColor = Theme.of(context).colorScheme.surface;

    return GestureDetector(
      onTap: hasStories ? onTapStory : null,
      child: PresenceAvatarDot(
        userId: user.id,
        size: 16.5,
        borderColor: surfaceColor,
        right: 2.5,
        bottom: 2.5,
        child: avatar,
      ),
    );
  }
}
