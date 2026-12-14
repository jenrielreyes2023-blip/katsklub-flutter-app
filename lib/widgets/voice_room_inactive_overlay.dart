import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import '../models/voice_room.dart';

/// WePlay-style dark translucent overlay shown over the seat area when
/// neither the Room Owner (Host) nor any Room Admin is active on mic.
class VoiceRoomInactiveOverlay extends StatelessWidget {
  const VoiceRoomInactiveOverlay({
    super.key,
    required this.recommendedRooms,
    required this.isLoading,
    required this.onSelectRoom,
  });

  final List<VoiceRoom> recommendedRooms;
  final bool isLoading;
  final ValueChanged<VoiceRoom> onSelectRoom;

  @override
  Widget build(BuildContext context) {
    final roomsToShow = recommendedRooms.take(3).toList();

    return Container(
      margin: EdgeInsets.symmetric(horizontal: 10.w),
      padding: EdgeInsets.symmetric(horizontal: 14.w, vertical: 18.h),
      decoration: BoxDecoration(
        color: const Color(0xCC060913),
        borderRadius: BorderRadius.circular(14.r),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            'The room owner has exited from the room. Cannot use the mic\nHere are some recommended rooms',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: 'SF Pro Rounded',
              color: Colors.white,
              fontSize: 11.5.sp,
              fontWeight: FontWeight.w500,
              height: 1.45,
            ),
          ),
          SizedBox(height: 18.h),
          if (isLoading && roomsToShow.isEmpty)
            SizedBox(
              height: 82.h,
              child: const Center(
                child: SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 1.8,
                    color: Colors.white54,
                  ),
                ),
              ),
            )
          else if (roomsToShow.isNotEmpty)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final r in roomsToShow)
                  Expanded(
                    child: _RecommendedRoomTile(
                      room: r,
                      onTap: () {
                        HapticFeedback.lightImpact();
                        onSelectRoom(r);
                      },
                    ),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

class _RecommendedRoomTile extends StatelessWidget {
  const _RecommendedRoomTile({
    required this.room,
    required this.onTap,
  });

  final VoiceRoom room;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final avatarUrl = room.coverUrl.trim().isNotEmpty
        ? room.coverUrl.trim()
        : room.host.avatarUrl.trim();
    final onlineCount = room.audienceCount > 0
        ? room.audienceCount
        : (room.occupiedSeatsCount + (room.isHostInRoom ? 1 : 0));
    final displayOnline = onlineCount > 0 ? onlineCount : 1;
    final initial = room.title.trim().isNotEmpty
        ? room.title.trim().characters.first.toUpperCase()
        : 'R';

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: 4.w),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 60.w,
              height: 60.w,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: Colors.white.withValues(alpha: 0.18),
                  width: 1.0,
                ),
              ),
              child: ClipOval(
                child: avatarUrl.isNotEmpty
                    ? CachedNetworkImage(
                        imageUrl: avatarUrl,
                        fit: BoxFit.cover,
                        fadeInDuration: Duration.zero,
                        fadeOutDuration: Duration.zero,
                        placeholder: (_, __) => _buildFallbackAvatar(initial),
                        errorWidget: (_, __, ___) =>
                            _buildFallbackAvatar(initial),
                      )
                    : _buildFallbackAvatar(initial),
              ),
            ),
            SizedBox(height: 6.h),
            Text(
              room.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontFamily: 'SF Pro Rounded',
                color: Colors.white,
                fontSize: 10.5.sp,
                fontWeight: FontWeight.w500,
                height: 1.2,
              ),
            ),
            SizedBox(height: 2.5.h),
            Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  '$displayOnline online',
                  style: TextStyle(
                    fontFamily: 'SF Pro Rounded',
                    color: Colors.white.withValues(alpha: 0.85),
                    fontSize: 9.5.sp,
                    fontWeight: FontWeight.w400,
                    height: 1.1,
                  ),
                ),
                SizedBox(width: 3.w),
                const _MiniOnlineBars(),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFallbackAvatar(String initial) {
    return Container(
      color: const Color(0xFF1F2937),
      alignment: Alignment.center,
      child: Text(
        initial,
        style: TextStyle(
          color: Colors.white70,
          fontSize: 18.sp,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

class _MiniOnlineBars extends StatelessWidget {
  const _MiniOnlineBars();

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        _bar(4.h),
        SizedBox(width: 1.2.w),
        _bar(7.h),
        SizedBox(width: 1.2.w),
        _bar(5.h),
      ],
    );
  }

  Widget _bar(double height) {
    return Container(
      width: 1.7.w,
      height: height,
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.9),
        borderRadius: BorderRadius.circular(1.r),
      ),
    );
  }
}
