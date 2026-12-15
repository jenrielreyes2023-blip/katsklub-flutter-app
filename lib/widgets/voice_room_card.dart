import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import '../models/voice_room.dart';

/// Single WePlay-style horizontal room row for the Party Rooms lobby list.
///
/// Scroll-jank notes: deliberately avoids [ClipRRect] — the rounded-square cover
/// carries its own [BorderRadius] inside [BoxDecoration] so the raster thread
/// never pays a full-row saveLayer. Images are downscaled on decode, placeholders
/// are static, and each row is wrapped in a [RepaintBoundary].
class VoiceRoomCard extends StatelessWidget {
  static const double _coverRadius = 11;

  /// Cover square is ~54dp, so 180px covers 3x screens crisply.
  static const int _coverCacheSize = 180;

  const VoiceRoomCard({
    super.key,
    required this.room,
    required this.onTap,
    this.currentUserId,
  });

  final VoiceRoom room;
  final VoidCallback onTap;
  final int? currentUserId;

  int get _activeCount => room.activeMemberCount;

  _CategoryBadgeStyle _badgeStyle() {
    if (room.isVideoMode) {
      return const _CategoryBadgeStyle(
        bg: Color(0xFFFFF3E8),
        fg: Color(0xFFFF6B2C),
        hasShield: false,
        vibeLabel: 'Watch Party',
      );
    }
    final cat = room.category.trim().toLowerCase();
    if (room.isPermanent) {
      return const _CategoryBadgeStyle(
        bg: Color(0xFFE7F9FF),
        fg: Color(0xFF0FB5EA),
        hasShield: true,
        vibeLabel: 'Good Vibe',
      );
    }
    if (cat.contains('music')) {
      return const _CategoryBadgeStyle(
        bg: Color(0xFFF3ECFF),
        fg: Color(0xFF9353D3),
        hasShield: false,
        vibeLabel: 'Music Lounge',
      );
    }
    if (cat.contains('gam')) {
      return const _CategoryBadgeStyle(
        bg: Color(0xFFEAFBF3),
        fg: Color(0xFF10B981),
        hasShield: false,
        vibeLabel: 'Game Squad',
      );
    }
    if (cat.contains('chat')) {
      return const _CategoryBadgeStyle(
        bg: Color(0xFFFFF2F7),
        fg: Color(0xFFEC4899),
        hasShield: false,
        vibeLabel: 'Open Chat',
      );
    }
    return const _CategoryBadgeStyle(
      bg: Color(0xFFFFF4E8),
      fg: Color(0xFFE08B3C),
      hasShield: false,
      vibeLabel: 'Good Vibe',
    );
  }

  @override
  Widget build(BuildContext context) {
    final badge = _badgeStyle();
    final categoryLabel = room.isVideoMode
        ? 'Video'
        : (room.category.trim().isNotEmpty ? room.category.trim() : 'Chill');
    final hostLabel = room.host.fullName.trim().isNotEmpty
        ? room.host.fullName.trim()
        : room.host.username.trim();
    final vibeText = badge.vibeLabel;

    final isOwner = room.viewerRole == 'owner' ||
        (currentUserId != null && room.host.id == currentUserId);
    final isAdmin = !isOwner &&
        (room.viewerRole == 'admin' ||
            (currentUserId != null && room.isUserAdmin(currentUserId)));
    final showLockBadge = room.isLocked || room.hasPin;

    return RepaintBoundary(
      child: Material(
        color: Colors.white,
        child: InkWell(
          onTap: onTap,
          splashColor: const Color(0xFF1DBBFF).withValues(alpha: 0.08),
          highlightColor: const Color(0xFFF4F8FA),
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: 14.w, vertical: 6.5.h),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                // 1. Compact rounded-square room cover (no ClipRRect saveLayer)
                SizedBox(
                  width: 54.r,
                  height: 54.r,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      _buildCover(),
                      if (showLockBadge)
                        Positioned(
                          right: 2.r,
                          bottom: 2.r,
                          child: Container(
                            width: 17.r,
                            height: 17.r,
                            decoration: BoxDecoration(
                              color: const Color(0xFFE8ECF3),
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: Colors.white,
                                width: 1.5,
                              ),
                            ),
                            alignment: Alignment.center,
                            child: Icon(
                              Icons.lock_rounded,
                              color: const Color(0xFF8B93A7),
                              size: 9.5.r,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),

                SizedBox(width: 10.w),

                // 2. Middle column: [Category/Video Pill + Title] & [Signal Count + Now Playing / Vibe]
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Line 1: Pastel Category/Video Pill + Room Title
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          Container(
                            padding: EdgeInsets.symmetric(
                              horizontal: 6.w,
                              vertical: 2.h,
                            ),
                            decoration: BoxDecoration(
                              color: badge.bg,
                              borderRadius: BorderRadius.circular(
                                room.isVideoMode ? 8.r : 5.r,
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (badge.hasShield) ...[
                                  Container(
                                    width: 10.r,
                                    height: 10.r,
                                    decoration: BoxDecoration(
                                      color: badge.fg,
                                      borderRadius: BorderRadius.circular(3.r),
                                    ),
                                    alignment: Alignment.center,
                                    child: Icon(
                                      Icons.star_rounded,
                                      color: Colors.white,
                                      size: 7.r,
                                    ),
                                  ),
                                  SizedBox(width: 3.w),
                                ],
                                Text(
                                  categoryLabel,
                                  style: TextStyle(
                                    fontFamily: 'SF Pro Rounded',
                                    color: badge.fg,
                                    fontSize: 9.sp,
                                    fontWeight: FontWeight.w700,
                                    height: 1.05,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          SizedBox(width: 6.w),
                          Expanded(
                            child: Text(
                              room.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontFamily: 'SF Pro Rounded',
                                color: const Color(0xFF1A1D24),
                                fontSize: 11.5.sp,
                                fontWeight: FontWeight.w600,
                                letterSpacing: -0.1,
                                height: 1.2,
                              ),
                            ),
                          ),
                        ],
                      ),

                      SizedBox(height: 6.5.h),

                      // Line 2: 3-bar signal icon + active count + active video title OR vibe tag
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          const _MiniSignalBars(),
                          SizedBox(width: 4.w),
                          Text(
                            '$_activeCount',
                            style: TextStyle(
                              fontFamily: 'SF Pro Rounded',
                              color: const Color(0xFF8C93A0),
                              fontSize: 10.sp,
                              fontWeight: FontWeight.w500,
                              height: 1.0,
                            ),
                          ),
                          SizedBox(width: 8.w),
                          if (room.isVideoMode && room.hasActiveVideo) ...[
                            _buildVideoSourceIcon(),
                            SizedBox(width: 4.w),
                            Expanded(
                              child: Text(
                                room.activeVideoTitle!,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontFamily: 'SF Pro Rounded',
                                  color: const Color(0xFF8B93A7),
                                  fontSize: 9.5.sp,
                                  fontWeight: FontWeight.w500,
                                  height: 1.05,
                                ),
                              ),
                            ),
                          ] else ...[
                            Icon(
                              room.isVideoMode
                                  ? Icons.ondemand_video_rounded
                                  : Icons.local_offer_rounded,
                              color: room.isVideoMode
                                  ? const Color(0xFFFF6B2C)
                                  : const Color(0xFF1DBBFF),
                              size: 10.r,
                            ),
                            SizedBox(width: 3.w),
                            Text(
                              vibeText,
                              style: TextStyle(
                                fontFamily: 'SF Pro Rounded',
                                color: room.isVideoMode
                                    ? const Color(0xFFFF6B2C)
                                    : const Color(0xFF19B5EC),
                                fontSize: 9.5.sp,
                                fontWeight: FontWeight.w500,
                                height: 1.0,
                              ),
                            ),
                            if (hostLabel.isNotEmpty) ...[
                              SizedBox(width: 5.w),
                              Expanded(
                                child: Text(
                                  '· $hostLabel',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontFamily: 'SF Pro Rounded',
                                    color: const Color(0xFFA0A7B4),
                                    fontSize: 9.5.sp,
                                    fontWeight: FontWeight.w400,
                                    height: 1.0,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ],
                      ),
                    ],
                  ),
                ),

                // 3. Right role badge ("My Room" for owner, "Admin" for room admins)
                if (isOwner || isAdmin) ...[
                  SizedBox(width: 8.w),
                  _buildRoleTag(isOwner: isOwner),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildVideoSourceIcon() {
    final src = room.activeVideoSourceType ?? 'hls';
    if (room.activeVideoIsPrivate || src == 'private') {
      return Icon(
        Icons.lock_rounded,
        color: const Color(0xFFB4BAC6),
        size: 11.r,
      );
    }
    if (src == 'youtube') {
      return Icon(
        Icons.smart_display_rounded,
        color: const Color(0xFFC0C6D2),
        size: 13.r,
      );
    }
    return Icon(
      Icons.live_tv_rounded,
      color: const Color(0xFF19B5EC),
      size: 11.5.r,
    );
  }

  Widget _buildRoleTag({required bool isOwner}) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 8.5.w, vertical: 4.5.h),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: isOwner
              ? const [Color(0xFFFF8844), Color(0xFFFF5A2C)]
              : const [Color(0xFF38BDF8), Color(0xFF2563EB)],
        ),
        borderRadius: BorderRadius.circular(6.5.r),
      ),
      child: Text(
        isOwner ? 'My Room' : 'Admin',
        style: TextStyle(
          fontFamily: 'SF Pro Rounded',
          color: Colors.white,
          fontSize: 9.5.sp,
          fontWeight: FontWeight.w700,
          height: 1.0,
        ),
      ),
    );
  }

  Widget _buildCover() {
    final effectiveUrl = room.coverUrl.trim().isNotEmpty
        ? room.coverUrl.trim()
        : room.host.avatarUrl.trim();

    if (effectiveUrl.isEmpty) {
      return _buildFallbackCover();
    }

    return CachedNetworkImage(
      imageUrl: effectiveUrl,
      fit: BoxFit.cover,
      memCacheWidth: _coverCacheSize,
      memCacheHeight: _coverCacheSize,
      fadeInDuration: Duration.zero,
      fadeOutDuration: Duration.zero,
      imageBuilder: (context, imageProvider) => DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(_coverRadius),
          border: Border.all(
            color: const Color(0xFFECEFF3),
            width: 0.7,
          ),
          image: DecorationImage(
            image: imageProvider,
            fit: BoxFit.cover,
          ),
        ),
      ),
      placeholder: (_, __) => DecoratedBox(
        decoration: BoxDecoration(
          color: const Color(0xFFF1F5F9),
          borderRadius: BorderRadius.circular(_coverRadius),
        ),
      ),
      errorWidget: (_, __, ___) => _buildFallbackCover(),
    );
  }

  Widget _buildFallbackCover() {
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(_coverRadius),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFFE6F8FF), Color(0xFFD0F0FF)],
        ),
      ),
      alignment: Alignment.center,
      child: Icon(
        Icons.mic_rounded,
        color: const Color(0xFF1DBBFF),
        size: 21.r,
      ),
    );
  }
}

class _CategoryBadgeStyle {
  final Color bg;
  final Color fg;
  final bool hasShield;
  final String vibeLabel;

  const _CategoryBadgeStyle({
    required this.bg,
    required this.fg,
    required this.hasShield,
    required this.vibeLabel,
  });
}

class _MiniSignalBars extends StatelessWidget {
  const _MiniSignalBars();

  @override
  Widget build(BuildContext context) {
    const barColor = Color(0xFFC5CCD6);
    return SizedBox(
      width: 9.w,
      height: 8.h,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Container(
            width: 1.8.w,
            height: 3.8.h,
            decoration: BoxDecoration(
              color: barColor,
              borderRadius: BorderRadius.circular(1.2),
            ),
          ),
          Container(
            width: 1.8.w,
            height: 7.h,
            decoration: BoxDecoration(
              color: barColor,
              borderRadius: BorderRadius.circular(1.2),
            ),
          ),
          Container(
            width: 1.8.w,
            height: 5.h,
            decoration: BoxDecoration(
              color: barColor,
              borderRadius: BorderRadius.circular(1.2),
            ),
          ),
        ],
      ),
    );
  }
}
