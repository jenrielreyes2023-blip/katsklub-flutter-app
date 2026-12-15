import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import '../models/voice_room.dart';
import '../services/voice_room_controller.dart';

/// WePlay-style ultra-compact top header bar for Voice Room
/// (Back/minimize, Room Info capsule + level badge + follow button,
/// Top 3 Room Guard avatars, participant count pill, and `[...]` options).
class VoiceRoomHeader extends StatelessWidget {
  const VoiceRoomHeader({
    super.key,
    required this.room,
    required this.controller,
    required this.formatGuardPoints,
    required this.onTapMinimize,
    required this.onTapRoomInfo,
    required this.onTapFollowRoom,
    required this.onTapGuards,
    required this.onTapAudienceList,
    required this.onTapOptions,
  });

  final VoiceRoom room;
  final VoiceRoomController controller;
  final String Function(int points) formatGuardPoints;
  final VoidCallback onTapMinimize;
  final VoidCallback onTapRoomInfo;
  final VoidCallback onTapFollowRoom;
  final VoidCallback onTapGuards;
  final VoidCallback onTapAudienceList;
  final VoidCallback onTapOptions;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(left: 4.w, right: 10.w, top: 2.h, bottom: 4.h),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Back Arrow (<) at top-left - Balanced spacing from edge and capsule
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () {
              HapticFeedback.lightImpact();
              onTapMinimize();
            },
            child: Container(
              width: 28.r,
              height: 32.r,
              alignment: Alignment.center,
              child: const Icon(
                Icons.arrow_back_ios_new_rounded,
                color: Colors.white,
                size: 17,
              ),
            ),
          ),
          SizedBox(width: 4.w),

          // Room Info Capsule (Single tap target: Level + Room Name + Room ID -> Room Info sheet)
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () {
                    HapticFeedback.lightImpact();
                    onTapRoomInfo();
                  },
                  child: Container(
                    padding: EdgeInsets.symmetric(horizontal: 5.w, vertical: 2.h),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.38),
                      borderRadius: BorderRadius.circular(14.r),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.1),
                        width: 0.7,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (room.isPermanent) ...[
                          // Room Level Badge Image (transparent PNG from R2, fallback to cyan pill)
                          CachedNetworkImage(
                            imageUrl: room.levelBadgeUrl,
                            height: 14.h,
                            fit: BoxFit.contain,
                            fadeInDuration: Duration.zero,
                            fadeOutDuration: Duration.zero,
                            placeholder: (_, __) => _buildFallbackRoomLevelPill(room.level),
                            errorWidget: (_, __, ___) => _buildFallbackRoomLevelPill(room.level),
                          ),
                          SizedBox(width: 4.w),
                        ],
                        Flexible(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                room.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 9.sp,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              Text(
                                '${room.roomMode.trim().toLowerCase() == "video" ? "Video" : (room.category.isNotEmpty ? room.category : "Music")} P${10000 + room.id} Rooms',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: Colors.white.withValues(alpha: 0.6),
                                  fontSize: 7.sp,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (room.isPermanent && !controller.isHost && !room.isRoomFan) ...[
                          SizedBox(width: 6.w),
                          GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () {
                              HapticFeedback.lightImpact();
                              onTapFollowRoom();
                            },
                            child: Container(
                              width: 20.r,
                              height: 20.r,
                              decoration: const BoxDecoration(
                                color: Color(0xFF38BDF8),
                                shape: BoxShape.circle,
                              ),
                              alignment: Alignment.center,
                              child: Icon(
                                Icons.add_rounded,
                                color: Colors.white,
                                size: 13.r,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                Container(
                  margin: EdgeInsets.only(top: 2.h, left: 2.w),
                  padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.h),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.3),
                    borderRadius: BorderRadius.circular(5.r),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.bar_chart_rounded, size: 8, color: Color(0xFFFFB800)),
                      SizedBox(width: 2.w),
                      Text(
                        'Hourly Ranking',
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.75),
                          fontSize: 7.sp,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          SizedBox(width: 5.w),

          // Right Controls: [Top 3 Guard Avatars] [ 1 ] Participant, [...] Options
          Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              // 0. Top 3 Room Guard mini circular avatars with overlapping total guard pill
              _buildTopRightGuardAvatars(),

              // 1. Audience / Participant Mini Rectangle [ 1 ] (expanded invisible hitbox)
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () {
                  HapticFeedback.lightImpact();
                  onTapAudienceList();
                },
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: 3.w, vertical: 8.h),
                  child: Container(
                    height: 15.r,
                    constraints: BoxConstraints(minWidth: 18.w),
                    padding: EdgeInsets.symmetric(horizontal: 5.w),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(3.5.r),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      '${room.participantCount}',
                      style: TextStyle(
                        fontFamily: 'SF Pro Rounded',
                        color: Colors.white,
                        fontSize: 7.5.sp,
                        fontWeight: FontWeight.w600,
                        height: 1.0,
                      ),
                    ),
                  ),
                ),
              ),
              SizedBox(width: 2.w),

              // 3. More options [...] (larger dots + generous tap target)
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () {
                  HapticFeedback.lightImpact();
                  onTapOptions();
                },
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 6.h),
                  child: const Icon(
                    Icons.more_horiz_rounded,
                    color: Colors.white,
                    size: 22,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildTopRightGuardAvatars() {
    final topGuards = room.guards.take(3).toList();
    if (topGuards.isEmpty) {
      // No Daily guard yet -> show compact gray [-] mini rectangle matching online count pill
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          HapticFeedback.lightImpact();
          onTapGuards();
        },
        child: Padding(
          padding: EdgeInsets.fromLTRB(4.w, 8.h, 4.w, 8.h),
          child: Container(
            height: 15.r,
            constraints: BoxConstraints(minWidth: 18.w),
            padding: EdgeInsets.symmetric(horizontal: 5.w),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(3.5.r),
            ),
            alignment: Alignment.center,
            child: Text(
              '-',
              style: TextStyle(
                fontFamily: 'SF Pro Rounded',
                color: Colors.white.withValues(alpha: 0.85),
                fontSize: 8.5.sp,
                fontWeight: FontWeight.w600,
                height: 1.0,
              ),
            ),
          ),
        ),
      );
    }

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        HapticFeedback.lightImpact();
        onTapGuards();
      },
      child: Padding(
        padding: EdgeInsets.fromLTRB(4.w, 8.h, 5.w, 8.h),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: List.generate(topGuards.length, (index) {
            final guard = topGuards[index];
            final user = guard.user;
            final pillColors = index == 0
                ? const [Color(0xFFF59E0B), Color(0xFFEC4899)]
                : (index == 1
                    ? const [Color(0xFF64748B), Color(0xFF475569)]
                    : const [Color(0xFFB45309), Color(0xFF92400E)]);

            final avatarSize = 17.r;
            final initial = user.fullName.isNotEmpty
                ? user.fullName[0].toUpperCase()
                : (user.username.isNotEmpty ? user.username[0].toUpperCase() : '?');

            return Padding(
              padding: EdgeInsets.only(left: index == 0 ? 0 : 1.5.w),
              child: SizedBox(
                width: 18.r,
                height: 19.r,
                child: Stack(
                  clipBehavior: Clip.none,
                  alignment: Alignment.topCenter,
                  children: [
                    ClipOval(
                      child: user.avatarUrl.trim().isNotEmpty
                          ? CachedNetworkImage(
                              imageUrl: user.avatarUrl.trim(),
                              width: avatarSize,
                              height: avatarSize,
                              fit: BoxFit.cover,
                              placeholder: (_, __) => Container(
                                width: avatarSize,
                                height: avatarSize,
                                color: const Color(0xFF1F2026),
                              ),
                              errorWidget: (_, __, ___) => Container(
                                width: avatarSize,
                                height: avatarSize,
                                color: const Color(0xFF2E303A),
                                alignment: Alignment.center,
                                child: Text(
                                  initial,
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 7.sp,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            )
                          : Container(
                              width: avatarSize,
                              height: avatarSize,
                              color: const Color(0xFF2E303A),
                              alignment: Alignment.center,
                              child: Text(
                                initial,
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 7.sp,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                    ),
                    // Overlapping total guard pill at the bottom of the circle
                    Positioned(
                      bottom: -2.h,
                      child: Container(
                        padding: EdgeInsets.symmetric(
                          horizontal: 3.w,
                          vertical: 0.6.h,
                        ),
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            colors: pillColors,
                            begin: Alignment.centerLeft,
                            end: Alignment.centerRight,
                          ),
                          borderRadius: BorderRadius.circular(5.r),
                          border: Border.all(
                            color: const Color(0xFF2A2B30),
                            width: 0.8,
                          ),
                        ),
                        child: Text(
                          formatGuardPoints(guard.guardPoints),
                          maxLines: 1,
                          style: TextStyle(
                            fontFamily: 'SF Pro Rounded',
                            color: Colors.white,
                            fontSize: 5.2.sp,
                            fontWeight: FontWeight.w700,
                            height: 1.0,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          }),
        ),
      ),
    );
  }

  Widget _buildFallbackRoomLevelPill(int level) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 3.w, vertical: 1.h),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF38BDF8), Color(0xFF0284C7)],
        ),
        borderRadius: BorderRadius.circular(3.r),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.hexagon_rounded, size: 6.5, color: Colors.white),
          SizedBox(width: 1.5.w),
          Text(
            '$level',
            style: TextStyle(
              color: Colors.white,
              fontSize: 6.5.sp,
              fontWeight: FontWeight.w900,
            ),
          ),
        ],
      ),
    );
  }
}
