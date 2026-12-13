import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import '../services/voice_room_controller.dart';
import 'marquee_text.dart';

/// WePlay-style edge-docked "Now Playing / No Songs" pill docked to the right screen edge.
/// Keeps locked fixed dimensions across all states (No Songs, loading, playing, paused).
class VoiceRoomMusicPill extends StatelessWidget {
  const VoiceRoomMusicPill({
    super.key,
    required this.controller,
    required this.onTap,
  });

  final VoiceRoomController controller;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final effectiveTrack = controller.roomCdnTrack ??
        (controller.musicQueue.isNotEmpty
            ? (controller.currentQueueIndex >= 0 &&
                    controller.currentQueueIndex < controller.musicQueue.length
                ? controller.musicQueue[controller.currentQueueIndex]
                : controller.musicQueue.first)
            : null);
    final musicTitle = controller.roomMusicTitle.isNotEmpty
        ? controller.roomMusicTitle
        : (effectiveTrack?.title ?? '');
    final musicArtwork = controller.roomMusicArtwork.isNotEmpty
        ? controller.roomMusicArtwork
        : (effectiveTrack?.artworkUrl ?? '');
    final hasMusic = musicTitle.isNotEmpty;
    final isLoading = controller.isRoomMusicLoading;

    // Fixed, locked dimensions across all states (No Songs / loading / playing / paused)
    final discSize = 28.r;
    final barHeight = 23.h;
    final barWidth = 104.w;
    final discProtrude = 10.w;
    final totalWidth = barWidth + discProtrude;

    final discWidget = Container(
      width: discSize,
      height: discSize,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: const Color(0xFF121318),
        border: Border.all(
          color: Colors.white.withValues(alpha: 0.22),
          width: 1.0,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.45),
            blurRadius: 4,
            offset: const Offset(0, 1),
          ),
        ],
      ),
      child: ClipOval(
        child: hasMusic && musicArtwork.isNotEmpty
            ? CachedNetworkImage(
                imageUrl: musicArtwork,
                width: discSize,
                height: discSize,
                fit: BoxFit.cover,
                errorWidget: (_, __, ___) => _buildVinylFallback(discSize),
              )
            : _buildVinylFallback(discSize),
      ),
    );

    final labelStyle = TextStyle(
      fontFamily: 'SF Pro Rounded',
      color: Colors.white,
      fontSize: 9.5.sp,
      fontWeight: FontWeight.w500,
      height: 1.0,
    );

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: SizedBox(
        width: totalWidth,
        height: discSize,
        child: Stack(
          clipBehavior: Clip.none,
          alignment: Alignment.centerRight,
          children: [
            // Right-docked dark bar (flat on right edge, rounded on left)
            Container(
              width: barWidth,
              height: barHeight,
              padding: EdgeInsets.only(
                left: discSize - discProtrude + 4.w,
                right: 6.w,
              ),
              decoration: BoxDecoration(
                color: const Color(0xFF121318).withValues(alpha: 0.78),
                borderRadius: BorderRadius.only(
                  topLeft: Radius.circular(14.r),
                  bottomLeft: Radius.circular(14.r),
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.max,
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  if (hasMusic) ...[
                    Expanded(
                      child: LayoutBuilder(
                        builder: (_, constraints) => Align(
                          alignment: Alignment.centerLeft,
                          child: MarqueeText(
                            text: musicTitle,
                            maxWidth: constraints.maxWidth,
                            isPlaying: controller.isRoomMusicPlaying && !isLoading,
                            style: labelStyle,
                          ),
                        ),
                      ),
                    ),
                    SizedBox(width: 3.w),
                    SizedBox(
                      width: 17.w,
                      height: barHeight,
                      child: Center(
                        child: isLoading
                            ? SizedBox(
                                width: 11.r,
                                height: 11.r,
                                child: const CircularProgressIndicator(
                                  strokeWidth: 1.5,
                                  valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                                ),
                              )
                            : GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onTap: () {
                                  HapticFeedback.lightImpact();
                                  controller.togglePauseRoomMusic();
                                },
                                child: SizedBox(
                                  width: 17.w,
                                  height: barHeight,
                                  child: Center(
                                    child: Icon(
                                      controller.isRoomMusicPlaying
                                          ? Icons.pause_rounded
                                          : Icons.play_arrow_rounded,
                                      size: 14.r,
                                      color: Colors.white,
                                    ),
                                  ),
                                ),
                              ),
                      ),
                    ),
                  ] else if (isLoading) ...[
                    Expanded(
                      child: Text(
                        'Loading...',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: labelStyle,
                      ),
                    ),
                    SizedBox(width: 3.w),
                    SizedBox(
                      width: 17.w,
                      height: barHeight,
                      child: Center(
                        child: SizedBox(
                          width: 11.r,
                          height: 11.r,
                          child: const CircularProgressIndicator(
                            strokeWidth: 1.5,
                            valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                          ),
                        ),
                      ),
                    ),
                  ] else ...[
                    Expanded(
                      child: Text(
                        'No Songs',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: labelStyle,
                      ),
                    ),
                  ],
                ],
              ),
            ),

            // Protruding circular vinyl disc on the left end
            Positioned(
              left: 0,
              child: discWidget,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildVinylFallback(double discSize) {
    return Container(
      width: discSize,
      height: discSize,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: const RadialGradient(
          colors: [
            Color(0xFF2B2D38),
            Color(0xFF14151B),
            Color(0xFF0A0B0E),
          ],
          stops: [0.0, 0.55, 1.0],
        ),
        border: Border.all(
          color: Colors.white.withValues(alpha: 0.22),
          width: 1.0,
        ),
      ),
      alignment: Alignment.center,
      child: Container(
        width: discSize * 0.62,
        height: discSize * 0.62,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(
            color: Colors.white.withValues(alpha: 0.12),
            width: 0.8,
          ),
        ),
        alignment: Alignment.center,
        child: Icon(
          Icons.music_note_rounded,
          size: 12.r,
          color: Colors.white,
        ),
      ),
    );
  }
}
