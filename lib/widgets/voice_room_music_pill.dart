import 'dart:math' as math;
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import '../services/voice_room_controller.dart';
import 'marquee_text.dart';

/// Compact WePlay-style edge-docked "Now Playing / No Songs" pill docked to the right screen edge.
/// Keeps locked fixed dimensions across all states (No Songs, loading, playing, paused)
/// with a spinning circular vinyl artwork disc when music is playing.
class VoiceRoomMusicPill extends StatefulWidget {
  const VoiceRoomMusicPill({
    super.key,
    required this.controller,
    required this.onTap,
  });

  final VoiceRoomController controller;
  final VoidCallback onTap;

  @override
  State<VoiceRoomMusicPill> createState() => _VoiceRoomMusicPillState();
}

class _VoiceRoomMusicPillState extends State<VoiceRoomMusicPill>
    with SingleTickerProviderStateMixin {
  late final AnimationController _spinController;

  bool get _shouldSpin =>
      widget.controller.isRoomMusicPlaying && !widget.controller.isRoomMusicLoading;

  @override
  void initState() {
    super.initState();
    _spinController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 6),
    );
    _syncSpinState();
  }

  @override
  void didUpdateWidget(covariant VoiceRoomMusicPill oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncSpinState();
  }

  void _syncSpinState() {
    if (_shouldSpin) {
      if (!_spinController.isAnimating) {
        _spinController.repeat();
      }
    } else {
      if (_spinController.isAnimating) {
        _spinController.stop();
      }
    }
  }

  @override
  void dispose() {
    _spinController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _syncSpinState();

    final controller = widget.controller;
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
    final rawArtwork = controller.roomMusicArtwork.isNotEmpty
        ? controller.roomMusicArtwork
        : (effectiveTrack?.artworkUrl ?? '');
    // YouTube 4:3 hqdefault/sddefault thumbnails bake in black top/bottom bars,
    // making a spinning circular disc look like a rotating square. Use borderless 16:9 mqdefault.
    final musicArtwork = rawArtwork.replaceFirst(
      RegExp(r'/(?:hqdefault|sddefault)\.jpg(?=$|\?)', caseSensitive: false),
      '/mqdefault.jpg',
    );
    final hasMusic = musicTitle.isNotEmpty;
    final isLoading = controller.isRoomMusicLoading;

    // Compact, locked fixed dimensions across all states
    final discSize = 24.r;
    final barHeight = 20.h;
    final barWidth = 70.w;
    final discProtrude = 8.w;
    final totalWidth = barWidth + discProtrude;

    final discFace = Container(
      width: discSize,
      height: discSize,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: Colors.black.withValues(alpha: 0.42),
        border: Border.all(
          color: Colors.white.withValues(alpha: 0.20),
          width: 0.9,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.28),
            blurRadius: 3,
            offset: const Offset(0, 1),
          ),
        ],
      ),
      padding: EdgeInsets.all(1.5.r),
      child: ClipOval(
        clipBehavior: Clip.antiAlias,
        child: hasMusic && musicArtwork.isNotEmpty
            ? CachedNetworkImage(
                imageUrl: musicArtwork,
                width: discSize - 3.r,
                height: discSize - 3.r,
                memCacheWidth: 120,
                memCacheHeight: 120,
                fit: BoxFit.cover,
                imageBuilder: (_, imageProvider) => Container(
                  width: discSize - 3.r,
                  height: discSize - 3.r,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    image: DecorationImage(
                      image: imageProvider,
                      fit: BoxFit.cover,
                    ),
                  ),
                ),
                placeholder: (_, __) => _buildVinylFallback(discSize - 3.r),
                errorWidget: (_, __, ___) => _buildVinylFallback(discSize - 3.r),
              )
            : _buildVinylFallback(discSize - 3.r),
      ),
    );

    final spinningDisc = AnimatedBuilder(
      animation: _spinController,
      child: discFace,
      builder: (_, child) => Transform.rotate(
        angle: _spinController.value * 2 * math.pi,
        child: child,
      ),
    );

    final labelStyle = TextStyle(
      fontFamily: 'SF Pro Rounded',
      color: Colors.white,
      fontSize: 8.5.sp,
      fontWeight: FontWeight.w500,
      height: 1.0,
    );

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: widget.onTap,
      child: SizedBox(
        width: totalWidth,
        height: discSize,
        child: Stack(
          clipBehavior: Clip.none,
          alignment: Alignment.centerRight,
          children: [
            // Right-docked compact dark bar (flat on right edge, rounded on left)
            Container(
              width: barWidth,
              height: barHeight,
              padding: EdgeInsets.only(
                left: discSize - discProtrude + 3.w,
                right: 6.w,
              ),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.30),
                borderRadius: BorderRadius.only(
                  topLeft: Radius.circular(12.r),
                  bottomLeft: Radius.circular(12.r),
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
                    if (isLoading) ...[
                      SizedBox(width: 3.w),
                      SizedBox(
                        width: 10.r,
                        height: 10.r,
                        child: const CircularProgressIndicator(
                          strokeWidth: 1.4,
                          valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                        ),
                      ),
                    ],
                  ] else if (isLoading) ...[
                    SizedBox(
                      width: 10.r,
                      height: 10.r,
                      child: const CircularProgressIndicator(
                        strokeWidth: 1.4,
                        valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                      ),
                    ),
                    SizedBox(width: 4.w),
                    Expanded(
                      child: Text(
                        'Loading',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: labelStyle,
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

            // Protruding spinning circular vinyl disc on the left end
            Positioned(
              left: 0,
              child: spinningDisc,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildVinylFallback(double size) {
    return Container(
      width: size,
      height: size,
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
      ),
      alignment: Alignment.center,
      child: Container(
        width: size * 0.64,
        height: size * 0.64,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(
            color: Colors.white.withValues(alpha: 0.14),
            width: 0.8,
          ),
        ),
        alignment: Alignment.center,
        child: Icon(
          Icons.music_note_rounded,
          size: 11.r,
          color: Colors.white,
        ),
      ),
    );
  }
}
