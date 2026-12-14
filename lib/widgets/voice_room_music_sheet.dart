import 'dart:async';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import '../models/voice_room_music_track.dart';
import '../screens/voice_room/voice_room_music_picker_screen.dart';
import '../services/voice_room_controller.dart';
import '../services/voice_room_music_service.dart';
import '../services/zego_voice_service.dart';
import 'voice_room_chat_toast.dart';
import 'voice_room_playlist_dialogs.dart';

/// WePlay-Style White & Cyan Voice Room Music Queue Bottom Sheet.
/// Displays centered "Queue (N)", circular-artwork song rows with cyan active state,
/// "Clear List", floating white bottom player card with live progress bar,
/// and overlapping circular cyan "Pick" microphone button.
class VoiceRoomMusicSheet extends StatefulWidget {
  final VoiceRoomController controller;

  const VoiceRoomMusicSheet({
    super.key,
    required this.controller,
  });

  static void show(BuildContext context, VoiceRoomController controller) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black54,
      builder: (ctx) => VoiceRoomMusicSheet(controller: controller),
    );
  }

  @override
  State<VoiceRoomMusicSheet> createState() => _VoiceRoomMusicSheetState();
}

class _VoiceRoomMusicSheetState extends State<VoiceRoomMusicSheet> {
  static const Color _cyan = Color(0xFF1DBBFF);
  static const Color _darkText = Color(0xFF1A1A1A);
  static const Color _mutedGray = Color(0xFF9E9EA7);
  static const Color _disabledGray = Color(0xFFC8CBD2);

  bool _showVolumeSlider = false;
  Timer? _progressTickTimer;
  Set<String> _favoriteTrackIds = {};

  @override
  void initState() {
    super.initState();
    _loadFavoriteIds();
    // Smooth 1s UI tick while sheet is open so listeners' synced progress bar advances live
    _progressTickTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && widget.controller.isRoomMusicPlaying) {
        setState(() {});
      }
    });
  }

  Future<void> _loadFavoriteIds() async {
    final ids = await VoiceRoomMusicService().getFavoriteTrackIds();
    if (mounted) {
      setState(() => _favoriteTrackIds = ids);
    }
  }

  @override
  void dispose() {
    _progressTickTimer?.cancel();
    super.dispose();
  }

  String _formatDuration(Duration d) {
    final totalSeconds = d.inSeconds.clamp(0, 35999);
    final minutes = (totalSeconds ~/ 60).toString().padLeft(2, '0');
    final seconds = (totalSeconds % 60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.controller,
      builder: (context, _) {
        final isMusicPlaying = widget.controller.isRoomMusicPlaying;
        final hasActiveMusic = widget.controller.roomMusicTitle.isNotEmpty;
        final queue = widget.controller.musicQueue;
        final bottomSafe = MediaQuery.of(context).padding.bottom;

        return Container(
          height: MediaQuery.of(context).size.height * 0.68,
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.vertical(top: Radius.circular(22.r)),
          ),
          padding: EdgeInsets.only(
            bottom: bottomSafe > 0 ? bottomSafe + 6.h : 12.h,
          ),
          child: Column(
            children: [
              // Drag handle
              SizedBox(height: 8.h),
              Container(
                width: 34.w,
                height: 3.5.h,
                decoration: BoxDecoration(
                  color: const Color(0xFFDADCE0),
                  borderRadius: BorderRadius.circular(999.r),
                ),
              ),
              SizedBox(height: 12.h),

              // Centered Title: Queue (N)
              Text(
                'Queue (${queue.length})',
                style: TextStyle(
                  fontFamily: 'SF Pro Rounded',
                  color: _darkText,
                  fontSize: 13.sp,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.2,
                ),
              ),
              SizedBox(height: 8.h),

              // Scrollable Queue List + Clear List
              Expanded(
                child: queue.isEmpty
                    ? _buildEmptyQueueView()
                    : ListView.builder(
                        padding: EdgeInsets.fromLTRB(16.w, 4.h, 12.w, 24.h),
                        physics: const BouncingScrollPhysics(
                          parent: AlwaysScrollableScrollPhysics(),
                        ),
                        itemCount: queue.length + 1,
                        itemBuilder: (context, index) {
                          if (index == queue.length) {
                            return _buildClearListFooter();
                          }
                          return _buildQueueItem(queue[index], index);
                        },
                      ),
              ),

              // Optional inline volume slider popover above bottom card (Owner, Admin, or current song DJ)
              if (_showVolumeSlider && widget.controller.canControlCurrentTrack)
                _buildVolumePopup(),

              // Floating White Bottom Player Card + Overlapping Cyan "Pick" Button
              Padding(
                padding: EdgeInsets.symmetric(horizontal: 12.w),
                child: _buildBottomPlayerCard(
                  isMusicPlaying: isMusicPlaying,
                  hasActiveMusic: hasActiveMusic,
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildEmptyQueueView() {
    return Center(
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: 28.w),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.queue_music_rounded,
              color: const Color(0xFFD0D2D8),
              size: 40.r,
            ),
            SizedBox(height: 8.h),
            Text(
              'No Songs in Queue',
              style: TextStyle(
                fontFamily: 'SF Pro Rounded',
                color: const Color(0xFF6B7280),
                fontSize: 11.5.sp,
                fontWeight: FontWeight.w600,
              ),
            ),
            SizedBox(height: 2.h),
            Text(
              'Tap Pick below to add songs to the room',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontFamily: 'SF Pro Rounded',
                color: _mutedGray,
                fontSize: 9.5.sp,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildQueueItem(VoiceRoomMusicTrack track, int index) {
    final currentTrackId = widget.controller.roomCdnTrack?.id;
    final isThisPlaying = track.id == currentTrackId ||
        (currentTrackId == null && index == widget.controller.currentQueueIndex);
    final isPlaying = widget.controller.isRoomMusicPlaying;
    final canManage = widget.controller.isRoomAdminOrOwner;
    final isMyTrack = track.addedByUserId != null &&
        track.addedByUserId.toString() == widget.controller.currentUser?.id?.toString();
    final canControlThis = canManage;

    final subtitleParts = <String>[];
    if (track.artist.trim().isNotEmpty) {
      subtitleParts.add(track.artist.trim());
    }
    if (track.addedByUsername != null && track.addedByUsername!.trim().isNotEmpty) {
      subtitleParts.add('Uploaded by: ${track.addedByUsername!.trim()}');
    }
    final subtitleText =
        subtitleParts.isNotEmpty ? subtitleParts.join(' | ') : 'Room Track';

    return InkWell(
      onTap: canControlThis
          ? () {
              HapticFeedback.lightImpact();
              if (isThisPlaying) {
                widget.controller.togglePauseRoomMusic();
              } else {
                widget.controller.playQueueIndex(index);
              }
            }
          : null,
      borderRadius: BorderRadius.circular(12.r),
      child: Padding(
        padding: EdgeInsets.symmetric(vertical: 5.5.h),
        child: Row(
          children: [
            // Circular artwork
            ClipOval(
              child: track.artworkUrl.isNotEmpty
                  ? CachedNetworkImage(
                      imageUrl: track.artworkUrl,
                      width: 36.r,
                      height: 36.r,
                      memCacheWidth: 104,
                      memCacheHeight: 104,
                      fadeInDuration: Duration.zero,
                      fadeOutDuration: Duration.zero,
                      fit: BoxFit.cover,
                      errorWidget: (_, __, ___) => _buildArtworkFallback(),
                    )
                  : _buildArtworkFallback(),
            ),
            SizedBox(width: 10.w),

            // Title + cyan equalizer + subtitle
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          track.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: 'SF Pro Rounded',
                            color: isThisPlaying ? _cyan : _darkText,
                            fontSize: 11.5.sp,
                            fontWeight: FontWeight.w600,
                            height: 1.2,
                          ),
                        ),
                      ),
                      if (isThisPlaying) ...[
                        SizedBox(width: 5.w),
                        _CyanEqualizerBars(isPlaying: isPlaying),
                      ],
                    ],
                  ),
                  SizedBox(height: 2.h),
                  Text(
                    subtitleText,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: 'SF Pro Rounded',
                      color: isThisPlaying ? _cyan : _mutedGray,
                      fontSize: 9.5.sp,
                      fontWeight: FontWeight.w400,
                      height: 1.2,
                    ),
                  ),
                ],
              ),
            ),

            SizedBox(width: 6.w),

            // Right actions:
            // - Owner & Admin: Trash delete + 3 vertical dots
            // - Normal User: '+' (Add to Playlist) + Heart (Like / Favorites), matching WePlay
            if (canManage) ...[
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () {
                  HapticFeedback.lightImpact();
                  widget.controller.removeFromQueue(index);
                },
                child: Padding(
                  padding: EdgeInsets.all(6.r),
                  child: Icon(
                    Icons.delete_outline_rounded,
                    color: const Color(0xFFC2C5CC),
                    size: 19.r,
                  ),
                ),
              ),
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () {
                  HapticFeedback.selectionClick();
                  if (isThisPlaying) {
                    widget.controller.togglePauseRoomMusic();
                  } else {
                    widget.controller.playQueueIndex(index);
                  }
                },
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 6.h),
                  child: Icon(
                    Icons.more_vert_rounded,
                    color: const Color(0xFFD0D3DA),
                    size: 18.r,
                  ),
                ),
              ),
            ] else ...[
              if (isMyTrack)
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () {
                    HapticFeedback.lightImpact();
                    widget.controller.removeFromQueue(index);
                  },
                  child: Padding(
                    padding: EdgeInsets.all(6.r),
                    child: Icon(
                      Icons.delete_outline_rounded,
                      color: const Color(0xFFC2C5CC),
                      size: 19.r,
                    ),
                  ),
                ),
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () {
                  HapticFeedback.lightImpact();
                  showAddToVoiceRoomPlaylistSheet(
                    context,
                    track,
                    onUpdated: _loadFavoriteIds,
                  );
                },
                child: Padding(
                  padding: EdgeInsets.all(6.r),
                  child: Icon(
                    Icons.add_rounded,
                    color: const Color(0xFFD0D3DA),
                    size: 20.r,
                  ),
                ),
              ),
              SizedBox(width: 2.w),
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () async {
                  HapticFeedback.lightImpact();
                  final isNowFav = await VoiceRoomMusicService().toggleFavorite(track);
                  await _loadFavoriteIds();
                  if (mounted) {
                    VoiceRoomChatToast.show(
                      context,
                      isNowFav ? 'Added to Favorites' : 'Removed from Favorites',
                    );
                  }
                },
                child: Padding(
                  padding: EdgeInsets.all(6.r),
                  child: Icon(
                    _favoriteTrackIds.contains(track.id)
                        ? Icons.favorite_rounded
                        : Icons.favorite_border_rounded,
                    color: _favoriteTrackIds.contains(track.id)
                        ? const Color(0xFFFF3B7F)
                        : const Color(0xFFD0D3DA),
                    size: 18.r,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildArtworkFallback() {
    return Container(
      width: 36.r,
      height: 36.r,
      color: const Color(0xFFF0F2F5),
      alignment: Alignment.center,
      child: Icon(
        Icons.music_note_rounded,
        color: _mutedGray,
        size: 17.r,
      ),
    );
  }

  Widget _buildClearListFooter() {
    if (!widget.controller.isRoomAdminOrOwner) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: EdgeInsets.only(top: 14.h, bottom: 8.h),
      child: Center(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () {
            HapticFeedback.lightImpact();
            widget.controller.clearQueue();
          },
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: 12.w, vertical: 6.h),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.delete_outline_rounded,
                  color: const Color(0xFFB4B7BF),
                  size: 13.5.r,
                ),
                SizedBox(width: 3.5.w),
                Text(
                  'Clear List',
                  style: TextStyle(
                    fontFamily: 'SF Pro Rounded',
                    color: const Color(0xFFB4B7BF),
                    fontSize: 10.5.sp,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildVolumePopup() {
    return Container(
      margin: EdgeInsets.fromLTRB(16.w, 0, 16.w, 8.h),
      padding: EdgeInsets.symmetric(horizontal: 12.w, vertical: 4.h),
      decoration: BoxDecoration(
        color: const Color(0xFFF6F7F9),
        borderRadius: BorderRadius.circular(12.r),
      ),
      child: Row(
        children: [
          Icon(Icons.volume_down_rounded, color: _mutedGray, size: 16.r),
          Expanded(
            child: SliderTheme(
              data: SliderTheme.of(context).copyWith(
                trackHeight: 2.5,
                thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 5),
                overlayShape: const RoundSliderOverlayShape(overlayRadius: 10),
              ),
              child: Slider(
                value: widget.controller.roomMusicVolume,
                min: 0.0,
                max: 1.0,
                activeColor: _cyan,
                inactiveColor: const Color(0xFFE0E3E8),
                onChanged: (val) => widget.controller.setRoomMusicVolume(val),
              ),
            ),
          ),
          Icon(Icons.volume_up_rounded, color: _cyan, size: 16.r),
        ],
      ),
    );
  }

  Widget _buildBottomPlayerCard({
    required bool isMusicPlaying,
    required bool hasActiveMusic,
  }) {
    final canControl = widget.controller.canControlCurrentTrack;
    final iconColor = canControl ? _darkText : _disabledGray;
    final zego = ZegoVoiceService();

    return Stack(
      clipBehavior: Clip.none,
      children: [
        // White elevated player control card
        Container(
          width: double.infinity,
          padding: EdgeInsets.fromLTRB(12.w, 12.h, 12.w, 10.h),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16.r),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.08),
                blurRadius: 18,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Top row: 5 controls (enabled for Owner/Admin; grayed out & disabled for normal users)
              Row(
                children: [
                  // 1. Play / Pause circle button
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: canControl
                        ? () {
                            HapticFeedback.lightImpact();
                            if (hasActiveMusic) {
                              widget.controller.togglePauseRoomMusic();
                            } else if (widget.controller.musicQueue.isNotEmpty) {
                              widget.controller.playQueueIndex(0);
                            }
                          }
                        : null,
                    child: Container(
                      width: 32.r,
                      height: 32.r,
                      decoration: BoxDecoration(
                        color: canControl
                            ? const Color(0xFFF5F6F8)
                            : const Color(0xFFF8F9FA),
                        shape: BoxShape.circle,
                      ),
                      alignment: Alignment.center,
                      child: Icon(
                        isMusicPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
                        color: iconColor,
                        size: 18.r,
                      ),
                    ),
                  ),
                  SizedBox(width: 18.w),

                  // 2. Skip Next
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: canControl
                        ? () {
                            HapticFeedback.lightImpact();
                            widget.controller.skipToNextMusic();
                          }
                        : null,
                    child: Padding(
                      padding: EdgeInsets.all(4.r),
                      child: Icon(
                        Icons.skip_next_rounded,
                        color: iconColor,
                        size: 22.r,
                      ),
                    ),
                  ),
                  SizedBox(width: 14.w),

                  // 3. Loop / Repeat / Shuffle mode toggle (Owner & Room Admin only)
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: widget.controller.isRoomAdminOrOwner
                        ? () {
                            HapticFeedback.selectionClick();
                            widget.controller.cycleMusicLoopMode();
                            VoiceRoomChatToast.show(
                              context,
                              widget.controller.musicLoopModeLabel,
                            );
                          }
                        : null,
                    child: Padding(
                      padding: EdgeInsets.all(4.r),
                      child: Icon(
                        widget.controller.musicLoopMode == VoiceRoomMusicLoopMode.repeatOne
                            ? Icons.repeat_one_rounded
                            : (widget.controller.musicLoopMode == VoiceRoomMusicLoopMode.shuffle
                                ? Icons.shuffle_rounded
                                : Icons.repeat_rounded),
                        color: widget.controller.isRoomAdminOrOwner ? _darkText : _disabledGray,
                        size: 19.r,
                      ),
                    ),
                  ),
                  SizedBox(width: 14.w),

                  // 4. Volume toggle (Owner & Admin only)
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: canControl
                        ? () {
                            HapticFeedback.selectionClick();
                            setState(() => _showVolumeSlider = !_showVolumeSlider);
                          }
                        : null,
                    child: Padding(
                      padding: EdgeInsets.all(4.r),
                      child: Icon(
                        widget.controller.roomMusicVolume <= 0.01
                            ? Icons.volume_off_outlined
                            : Icons.volume_up_outlined,
                        color: canControl && _showVolumeSlider ? _cyan : iconColor,
                        size: 20.r,
                      ),
                    ),
                  ),
                  SizedBox(width: 14.w),

                  // 5. Lyrics toggle (Owner & Admin only)
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: canControl
                        ? () {
                            HapticFeedback.selectionClick();
                            VoiceRoomChatToast.show(context, 'Lyrics coming soon');
                          }
                        : null,
                    child: Padding(
                      padding: EdgeInsets.all(4.r),
                      child: Icon(
                        Icons.speaker_notes_off_outlined,
                        color: iconColor,
                        size: 19.r,
                      ),
                    ),
                  ),

                  const Spacer(),
                  SizedBox(width: 58.w),
                ],
              ),

              SizedBox(height: 10.h),

              // Bottom row: Live Synced Cyan Progress Bar (visible & live for ALL users)
              AnimatedBuilder(
                animation: Listenable.merge([
                  zego.mediaPlayerProgressNotifier,
                  zego.mediaPlayerDurationNotifier,
                ]),
                builder: (_, __) {
                  final pos = hasActiveMusic
                      ? widget.controller.syncedMusicPosition
                      : Duration.zero;
                  final total = hasActiveMusic
                      ? widget.controller.syncedMusicDuration
                      : Duration.zero;
                  final progress = total.inMilliseconds > 0
                      ? (pos.inMilliseconds / total.inMilliseconds).clamp(0.0, 1.0)
                      : 0.0;

                  return Row(
                    children: [
                      Text(
                        _formatDuration(pos),
                        style: TextStyle(
                          fontFamily: 'SF Pro Rounded',
                          color: _cyan,
                          fontSize: 8.5.sp,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      SizedBox(width: 8.w),
                      Expanded(
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(999.r),
                          child: LinearProgressIndicator(
                            value: progress,
                            minHeight: 2.6.h,
                            backgroundColor: const Color(0xFFECEEF2),
                            valueColor: const AlwaysStoppedAnimation<Color>(_cyan),
                          ),
                        ),
                      ),
                      SizedBox(width: 8.w),
                      Text(
                        _formatDuration(total),
                        style: TextStyle(
                          fontFamily: 'SF Pro Rounded',
                          color: _cyan,
                          fontSize: 8.5.sp,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  );
                },
              ),
            ],
          ),
        ),

        // Overlapping Floating Cyan Circular "Pick" Button (Top-Right)
        Positioned(
          top: -15.h,
          right: 10.w,
          child: GestureDetector(
            onTap: () {
              HapticFeedback.mediumImpact();
              if (!widget.controller.isOnMic) {
                VoiceRoomChatToast.show(context, 'Take your seat first');
                return;
              }
              VoiceRoomMusicPickerScreen.open(context, widget.controller);
            },
            child: Container(
              width: 48.r,
              height: 48.r,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: const LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Color(0xFF56D4FF), Color(0xFF1BB5FF)],
                ),
                border: Border.all(
                  color: const Color(0xFFC5F0FF),
                  width: 2.0,
                ),
                boxShadow: [
                  BoxShadow(
                    color: _cyan.withValues(alpha: 0.35),
                    blurRadius: 10,
                    offset: const Offset(0, 3),
                  ),
                ],
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    Icons.mic_rounded,
                    color: Colors.white,
                    size: 18.r,
                  ),
                  SizedBox(height: 1.h),
                  Text(
                    'Pick',
                    style: TextStyle(
                      fontFamily: 'SF Pro Rounded',
                      color: Colors.white,
                      fontSize: 9.5.sp,
                      fontWeight: FontWeight.w700,
                      height: 1.0,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Animated 3-bar cyan equalizer shown beside the currently playing track title.
class _CyanEqualizerBars extends StatefulWidget {
  const _CyanEqualizerBars({required this.isPlaying});

  final bool isPlaying;

  @override
  State<_CyanEqualizerBars> createState() => _CyanEqualizerBarsState();
}

class _CyanEqualizerBarsState extends State<_CyanEqualizerBars>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 700),
    );
    if (widget.isPlaying) {
      _controller.repeat(reverse: true);
    }
  }

  @override
  void didUpdateWidget(covariant _CyanEqualizerBars oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isPlaying && !_controller.isAnimating) {
      _controller.repeat(reverse: true);
    } else if (!widget.isPlaying && _controller.isAnimating) {
      _controller.stop();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (_, __) {
        final v = widget.isPlaying ? _controller.value : 0.35;
        final h1 = (4.0 + 7.0 * v).h;
        final h2 = (4.0 + 7.0 * (1.0 - v)).h;
        final h3 = (3.5 + 6.0 * ((v - 0.5).abs() * 2)).h;
        return SizedBox(
          height: 12.h,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              _bar(h1),
              SizedBox(width: 1.8.w),
              _bar(h2),
              SizedBox(width: 1.8.w),
              _bar(h3),
            ],
          ),
        );
      },
    );
  }

  Widget _bar(double height) {
    return Container(
      width: 2.w,
      height: height,
      decoration: BoxDecoration(
        color: const Color(0xFF1DBBFF),
        borderRadius: BorderRadius.circular(1.r),
      ),
    );
  }
}
