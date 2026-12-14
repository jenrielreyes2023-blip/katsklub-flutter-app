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
  static const double _coverRadius = 14;

  /// Cover square is ~68dp, so 220px covers 3x screens crisply.
  static const int _coverCacheSize = 220;

  const VoiceRoomCard({
    super.key,
    required this.room,
    required this.onTap,
  });

  final VoiceRoom room;
  final VoidCallback onTap;

  int get _activeCount {
    if (room.audienceCount > 0) return room.audienceCount;
    return room.occupiedSeatsCount > 0 ? room.occupiedSeatsCount : 1;
  }

  _CategoryBadgeStyle _badgeStyle() {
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
    final categoryLabel =
        room.category.trim().isNotEmpty ? room.category.trim() : 'Chill';
    final hostLabel = room.host.fullName.trim().isNotEmpty
        ? room.host.fullName.trim()
        : room.host.username.trim();
    final vibeText = badge.vibeLabel;

    return RepaintBoundary(
      child: Material(
        color: Colors.white,
        child: InkWell(
          onTap: onTap,
          splashColor: const Color(0xFF1DBBFF).withValues(alpha: 0.08),
          highlightColor: const Color(0xFFF4F8FA),
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: 16.w, vertical: 9.h),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                // 1. Rounded-square room cover (no ClipRRect saveLayer)
                SizedBox(
                  width: 68.r,
                  height: 68.r,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      _buildCover(),
                      if (room.isLocked)
                        Positioned(
                          right: 4.r,
                          bottom: 4.r,
                          child: Container(
                            width: 18.r,
                            height: 18.r,
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.62),
                              shape: BoxShape.circle,
                            ),
                            alignment: Alignment.center,
                            child: Icon(
                              Icons.lock_rounded,
                              color: Colors.white,
                              size: 10.5.r,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),

                SizedBox(width: 12.w),

                // 2. Right column: [Category Pill + Title] & [Signal Count + Vibe Tag]
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Line 1: Pastel Category Pill + Room Title
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          Container(
                            padding: EdgeInsets.symmetric(
                              horizontal: 6.5.w,
                              vertical: 2.5.h,
                            ),
                            decoration: BoxDecoration(
                              color: badge.bg,
                              borderRadius: BorderRadius.circular(6.r),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (badge.hasShield) ...[
                                  Container(
                                    width: 12.r,
                                    height: 12.r,
                                    decoration: BoxDecoration(
                                      color: badge.fg,
                                      borderRadius: BorderRadius.circular(3.5.r),
                                    ),
                                    alignment: Alignment.center,
                                    child: Icon(
                                      Icons.star_rounded,
                                      color: Colors.white,
                                      size: 8.5.r,
                                    ),
                                  ),
                                  SizedBox(width: 3.5.w),
                                ],
                                Text(
                                  categoryLabel,
                                  style: TextStyle(
                                    fontFamily: 'SF Pro Rounded',
                                    color: badge.fg,
                                    fontSize: 10.5.sp,
                                    fontWeight: FontWeight.w700,
                                    height: 1.05,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          SizedBox(width: 7.w),
                          Expanded(
                            child: Text(
                              room.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontFamily: 'SF Pro Rounded',
                                color: const Color(0xFF1A1D24),
                                fontSize: 14.5.sp,
                                fontWeight: FontWeight.w600,
                                letterSpacing: -0.15,
                                height: 1.2,
                              ),
                            ),
                          ),
                        ],
                      ),

                      SizedBox(height: 9.h),

                      // Line 2: 3-bar signal icon + active count + cyan vibe tag + host
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          const _MiniSignalBars(),
                          SizedBox(width: 5.w),
                          Text(
                            '$_activeCount',
                            style: TextStyle(
                              fontFamily: 'SF Pro Rounded',
                              color: const Color(0xFF8C93A0),
                              fontSize: 12.sp,
                              fontWeight: FontWeight.w500,
                              height: 1.0,
                            ),
                          ),
                          SizedBox(width: 10.w),
                          Icon(
                            Icons.local_offer_rounded,
                            color: const Color(0xFF1DBBFF),
                            size: 11.5.r,
                          ),
                          SizedBox(width: 3.5.w),
                          Text(
                            vibeText,
                            style: TextStyle(
                              fontFamily: 'SF Pro Rounded',
                              color: const Color(0xFF19B5EC),
                              fontSize: 11.5.sp,
                              fontWeight: FontWeight.w500,
                              height: 1.0,
                            ),
                          ),
                          if (hostLabel.isNotEmpty) ...[
                            SizedBox(width: 6.w),
                            Expanded(
                              child: Text(
                                '· $hostLabel',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontFamily: 'SF Pro Rounded',
                                  color: const Color(0xFFA0A7B4),
                                  fontSize: 11.sp,
                                  fontWeight: FontWeight.w400,
                                  height: 1.0,
                                ),
                              ),
                            ),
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
        size: 26.r,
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
      width: 11.w,
      height: 10.h,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Container(
            width: 2.2.w,
            height: 4.5.h,
            decoration: BoxDecoration(
              color: barColor,
              borderRadius: BorderRadius.circular(1.5),
            ),
          ),
          Container(
            width: 2.2.w,
            height: 8.5.h,
            decoration: BoxDecoration(
              color: barColor,
              borderRadius: BorderRadius.circular(1.5),
            ),
          ),
          Container(
            width: 2.2.w,
            height: 6.2.h,
            decoration: BoxDecoration(
              color: barColor,
              borderRadius: BorderRadius.circular(1.5),
            ),
          ),
        ],
      ),
    );
  }
}
