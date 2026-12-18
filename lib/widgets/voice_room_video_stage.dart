import 'dart:async';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:video_player/video_player.dart';
import 'package:webview_flutter/webview_flutter.dart';
import '../models/voice_room_video_state.dart';
import '../services/voice_room_controller.dart';
import '../services/voice_room_video_player_service.dart';

/// WePlay-style 16:9 Cinema / Watch Party video stage shown inside Voice Room
/// when `room.roomMode == 'Video'`.
///
/// Playback is owned by [VoiceRoomVideoPlayerService] so the video continues
/// playing seamlessly across in-app minimize/maximize cycles and background
/// transitions while staying synced to the room's live clock.
class VoiceRoomVideoStage extends StatefulWidget {
  const VoiceRoomVideoStage({
    super.key,
    required this.controller,
    required this.onOpenPicker,
  });

  final VoiceRoomController controller;
  final VoidCallback onOpenPicker;

  @override
  State<VoiceRoomVideoStage> createState() => _VoiceRoomVideoStageState();
}

class _VoiceRoomVideoStageState extends State<VoiceRoomVideoStage> {
  final VoiceRoomVideoPlayerService _playerService =
      VoiceRoomVideoPlayerService();

  bool _showControls = true;
  bool _isDraggingSeek = false;
  double _dragSeekMs = 0;
  Timer? _hideControlsTimer;

  VoiceRoomVideoState get _videoState => widget.controller.videoState;
  bool get _canControl => widget.controller.canControlCurrentVideo;
  bool get _canOpenPicker => widget.controller.canStartOrSwitchRoomVideo;

  @override
  void initState() {
    super.initState();
    _playerService.addListener(_onPlayerServiceChanged);
    _playerService.syncWithRoomState(
      widget.controller.videoState,
      isVideoMode: widget.controller.isVideoMode,
      speakerMuted: widget.controller.isSpeakerMuted,
    );
    if (widget.controller.videoState.isActive) {
      _playerService.resyncToLivePosition(force: true);
      if (_playerService.isInitialized && widget.controller.videoState.isPlaying) {
        _scheduleHideControls();
      }
    }
  }

  @override
  void didUpdateWidget(covariant VoiceRoomVideoStage oldWidget) {
    super.didUpdateWidget(oldWidget);
    _playerService.syncWithRoomState(
      widget.controller.videoState,
      isVideoMode: widget.controller.isVideoMode,
      speakerMuted: widget.controller.isSpeakerMuted,
    );
  }

  @override
  void dispose() {
    _hideControlsTimer?.cancel();
    _playerService.setDraggingSeek(false);
    _playerService.removeListener(_onPlayerServiceChanged);
    // Intentionally do NOT dispose _playerService.player here so video
    // playback continues smoothly when the Voice Room is minimized.
    super.dispose();
  }

  void _onPlayerServiceChanged() {
    if (!mounted) return;
    setState(() {});
  }

  void _scheduleHideControls() {
    _hideControlsTimer?.cancel();
    _hideControlsTimer = Timer(const Duration(seconds: 4), () {
      if (mounted && _videoState.isPlaying && !_isDraggingSeek) {
        setState(() => _showControls = false);
      }
    });
  }

  void _toggleControls() {
    setState(() => _showControls = !_showControls);
    if (_showControls) _scheduleHideControls();
  }

  void _togglePlayPause() {
    if (!_canControl) return;
    HapticFeedback.lightImpact();
    final posMs =
        _playerService.player?.value.position.inMilliseconds ??
            _videoState.livePositionMs;
    if (_videoState.isPlaying) {
      widget.controller.pauseRoomVideo(posMs);
    } else {
      widget.controller.resumeRoomVideo(posMs);
    }
    _scheduleHideControls();
  }

  void _toggleLocalMute() {
    HapticFeedback.selectionClick();
    _playerService.toggleLocalMute();
    _scheduleHideControls();
  }

  Future<void> _openFullscreen() async {
    final player = _playerService.player;
    if (player == null || !player.value.isInitialized) return;
    HapticFeedback.lightImpact();
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => _VoiceRoomVideoFullscreenPage(
          playerService: _playerService,
          controller: widget.controller,
          onToggleLocalMute: _toggleLocalMute,
          onTogglePlayPause: _togglePlayPause,
          onOpenPicker: widget.onOpenPicker,
        ),
      ),
    );
    if (mounted) {
      _playerService.resyncToLivePosition(force: true);
      setState(() {});
    }
  }

  String _formatDuration(Duration d) {
    final hours = d.inHours;
    final mins = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final secs = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return hours > 0 ? '$hours:$mins:$secs' : '$mins:$secs';
  }

  @override
  Widget build(BuildContext context) {
    final state = _videoState;
    final ytWebFallback = _playerService.ytWebFallback;
    final isLoading = _playerService.isLoading;
    final errorMessage = _playerService.errorMessage;

    return Padding(
      padding: EdgeInsets.symmetric(horizontal: 12.w),
      child: AspectRatio(
        aspectRatio: 16 / 9,
        child: Container(
          decoration: BoxDecoration(
            color: const Color(0xFF0B0D14),
            borderRadius: BorderRadius.circular(14.r),
            border: Border.all(
              color: Colors.white.withValues(alpha: 0.14),
              width: 1,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.45),
                blurRadius: 16,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          clipBehavior: Clip.antiAlias,
          child: !state.isActive
              ? _buildEmptyStage()
              : ytWebFallback != null
                  ? _buildVideoSurface(state)
                  : GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: _toggleControls,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          _buildVideoSurface(state),
                          _buildSubtitleOverlay(bottomOffset: _showControls ? 38.h : 10.h),
                          if (isLoading) _buildLoadingOverlay(state),
                          if (errorMessage != null) _buildErrorOverlay(errorMessage),
                          if (_showControls || errorMessage != null)
                            _buildControlsOverlay(state),
                        ],
                      ),
                    ),
        ),
      ),
    );
  }

  Widget _buildEmptyStage() {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF15192B), Color(0xFF0D101B)],
        ),
      ),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 44.r,
              height: 44.r,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: const Color(0xFF1DBBFF).withValues(alpha: 0.16),
                border: Border.all(
                  color: const Color(0xFF1DBBFF).withValues(alpha: 0.4),
                ),
              ),
              child: Icon(
                Icons.live_tv_rounded,
                color: const Color(0xFF38BDF8),
                size: 22.r,
              ),
            ),
            SizedBox(height: 8.h),
            Text(
              'Video Watch Party',
              style: TextStyle(
                color: Colors.white,
                fontSize: 13.sp,
                fontWeight: FontWeight.w700,
              ),
            ),
            SizedBox(height: 3.h),
            Text(
              widget.controller.isRoomAdminOrOwner
                  ? 'Play YouTube, Anime, M3U playlists, or HLS live streams together'
                  : 'Play YouTube videos or Anime episodes together',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.6),
                fontSize: 10.sp,
              ),
            ),
            if (_canOpenPicker) ...[
              SizedBox(height: 11.h),
              GestureDetector(
                onTap: () {
                  HapticFeedback.lightImpact();
                  widget.onOpenPicker();
                },
                child: Container(
                  padding: EdgeInsets.symmetric(horizontal: 16.w, vertical: 7.h),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [Color(0xFF1DBBFF), Color(0xFF0EA5E9)],
                    ),
                    borderRadius: BorderRadius.circular(20.r),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.play_arrow_rounded, color: Colors.white, size: 15.r),
                      SizedBox(width: 4.w),
                      Text(
                        widget.controller.isRoomAdminOrOwner
                            ? 'Play Video / Stream'
                            : 'Play YouTube / Anime',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 11.sp,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildVideoSurface(VoiceRoomVideoState state) {
    final web = _playerService.ytWebFallback;
    if (web != null) {
      return Stack(
        fit: StackFit.expand,
        children: [
          WebViewWidget(controller: web),
          if (_canOpenPicker || _canControl)
            Positioned(
              top: 6.h,
              right: 8.w,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (_canOpenPicker)
                    GestureDetector(
                      onTap: widget.onOpenPicker,
                      child: Container(
                        padding: EdgeInsets.symmetric(horizontal: 8.w, vertical: 4.h),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.65),
                          borderRadius: BorderRadius.circular(10.r),
                        ),
                        child: Text(
                          'Change',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 9.sp,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  if (_canControl) ...[
                    SizedBox(width: 5.w),
                    GestureDetector(
                      onTap: widget.controller.stopRoomVideo,
                      child: Container(
                        width: 24.r,
                        height: 24.r,
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.65),
                          shape: BoxShape.circle,
                        ),
                        child: Icon(Icons.close_rounded, color: Colors.white, size: 14.r),
                      ),
                    ),
                  ],
                ],
              ),
            ),
        ],
      );
    }
    final p = _playerService.player;
    if (p != null && p.value.isInitialized) {
      return Center(
        child: AspectRatio(
          aspectRatio: p.value.aspectRatio > 0 ? p.value.aspectRatio : (16 / 9),
          child: VideoPlayer(p),
        ),
      );
    }
    if (state.thumbnailUrl.isNotEmpty) {
      return CachedNetworkImage(
        imageUrl: state.thumbnailUrl,
        fit: BoxFit.cover,
        color: Colors.black.withValues(alpha: 0.45),
        colorBlendMode: BlendMode.darken,
        errorWidget: (_, __, ___) => const ColoredBox(color: Color(0xFF0B0D14)),
      );
    }
    return const ColoredBox(color: Color(0xFF0B0D14));
  }

  Widget _buildSubtitleOverlay({required double bottomOffset}) {
    if (!_playerService.captionsEnabled) return const SizedBox.shrink();
    final p = _playerService.player;
    if (p == null || !p.value.isInitialized) return const SizedBox.shrink();
    final captionText = p.value.caption.text.trim();
    if (captionText.isEmpty) return const SizedBox.shrink();

    return Positioned(
      left: 14.w,
      right: 14.w,
      bottom: bottomOffset,
      child: IgnorePointer(
        child: Center(
          child: Container(
            padding: EdgeInsets.symmetric(horizontal: 8.w, vertical: 3.h),
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.72),
              borderRadius: BorderRadius.circular(5.r),
            ),
            child: Text(
              captionText,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: Colors.white,
                fontSize: 10.5.sp,
                fontWeight: FontWeight.w600,
                height: 1.25,
                shadows: const [
                  Shadow(
                    color: Colors.black,
                    blurRadius: 3,
                    offset: Offset(0, 1),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildLoadingOverlay(VoiceRoomVideoState state) {
    return Container(
      color: Colors.black.withValues(alpha: 0.45),
      alignment: Alignment.center,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: 26.r,
            height: 26.r,
            child: const CircularProgressIndicator(
              strokeWidth: 2.5,
              color: Color(0xFF1DBBFF),
            ),
          ),
          SizedBox(height: 8.h),
          Text(
            'Loading ${state.title.isNotEmpty ? state.title : "stream"}...',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.85),
              fontSize: 10.sp,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildErrorOverlay(String errorMessage) {
    return Container(
      color: Colors.black.withValues(alpha: 0.72),
      alignment: Alignment.center,
      padding: EdgeInsets.symmetric(horizontal: 16.w),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.error_outline_rounded, color: const Color(0xFFF87171), size: 26.r),
          SizedBox(height: 6.h),
          Text(
            errorMessage,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: Colors.white,
              fontSize: 10.5.sp,
              fontWeight: FontWeight.w600,
            ),
          ),
          SizedBox(height: 10.h),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              GestureDetector(
                onTap: _playerService.retryLoad,
                child: Container(
                  padding: EdgeInsets.symmetric(horizontal: 12.w, vertical: 5.h),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(14.r),
                  ),
                  child: Text(
                    'Retry',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 10.sp,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
              if (_canOpenPicker) ...[
                SizedBox(width: 8.w),
                GestureDetector(
                  onTap: widget.onOpenPicker,
                  child: Container(
                    padding: EdgeInsets.symmetric(horizontal: 12.w, vertical: 5.h),
                    decoration: BoxDecoration(
                      color: const Color(0xFF1DBBFF),
                      borderRadius: BorderRadius.circular(14.r),
                    ),
                    child: Text(
                      'Switch Video',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 10.sp,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildControlsOverlay(VoiceRoomVideoState state) {
    final p = _playerService.player;
    final initialized = p != null && p.value.isInitialized;
    final duration = initialized ? p.value.duration : Duration.zero;
    final position = initialized ? p.value.position : Duration.zero;
    final isLive = _playerService.isResolvedLive || duration.inMilliseconds <= 0;
    final effectiveMuted = _playerService.isEffectivelyMuted;
    final isLoading = _playerService.isLoading;
    final errorMessage = _playerService.errorMessage;

    return Stack(
      children: [
        // Top Bar
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: Container(
            padding: EdgeInsets.fromLTRB(10.w, 7.h, 8.w, 12.h),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Colors.black.withValues(alpha: 0.72),
                  Colors.transparent,
                ],
              ),
            ),
            child: Row(
              children: [
                if (isLive)
                  GestureDetector(
                    onTap: () {
                      HapticFeedback.lightImpact();
                      _playerService.resyncToLivePosition(force: true);
                    },
                    child: Container(
                      padding: EdgeInsets.symmetric(horizontal: 5.w, vertical: 2.h),
                      margin: EdgeInsets.only(right: 6.w),
                      decoration: BoxDecoration(
                        color: const Color(0xFFEF4444),
                        borderRadius: BorderRadius.circular(4.r),
                      ),
                      child: Text(
                        'LIVE',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 8.sp,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ),
                Expanded(
                  child: Text(
                    state.title.isNotEmpty ? state.title : 'Watching Together',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 10.5.sp,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                if (_canOpenPicker) ...[
                  SizedBox(width: 6.w),
                  GestureDetector(
                    onTap: () {
                      HapticFeedback.lightImpact();
                      widget.onOpenPicker();
                    },
                    child: Container(
                      padding: EdgeInsets.symmetric(horizontal: 7.w, vertical: 3.h),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.18),
                        borderRadius: BorderRadius.circular(10.r),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.playlist_play_rounded, color: Colors.white, size: 12.r),
                          SizedBox(width: 2.w),
                          Text(
                            'Change',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 9.sp,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
                if (_canControl) ...[
                  SizedBox(width: 5.w),
                  GestureDetector(
                    onTap: () {
                      HapticFeedback.lightImpact();
                      widget.controller.stopRoomVideo();
                    },
                    child: Container(
                      width: 22.r,
                      height: 22.r,
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.5),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(Icons.close_rounded, color: Colors.white, size: 13.r),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),

        // Center Play / Pause button (Host & Admin only)
        if (_canControl && initialized && errorMessage == null && !isLoading)
          Center(
            child: GestureDetector(
              onTap: _togglePlayPause,
              child: Container(
                width: 40.r,
                height: 40.r,
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.55),
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.white.withValues(alpha: 0.35)),
                ),
                child: Icon(
                  state.isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
                  color: Colors.white,
                  size: 24.r,
                ),
              ),
            ),
          ),

        // Bottom Bar (Seekbar + Mute + Fullscreen)
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: Container(
            padding: EdgeInsets.fromLTRB(10.w, 10.h, 8.w, 6.h),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.bottomCenter,
                end: Alignment.topCenter,
                colors: [
                  Colors.black.withValues(alpha: 0.78),
                  Colors.transparent,
                ],
              ),
            ),
            child: Row(
              children: [
                if (!isLive && initialized) ...[
                  Text(
                    _formatDuration(
                      _isDraggingSeek
                          ? Duration(milliseconds: _dragSeekMs.round())
                          : position,
                    ),
                    style: TextStyle(color: Colors.white70, fontSize: 9.sp),
                  ),
                  Expanded(
                    child: SliderTheme(
                      data: SliderTheme.of(context).copyWith(
                        trackHeight: 2.5,
                        thumbShape: RoundSliderThumbShape(
                          enabledThumbRadius: _canControl ? 5.r : 0,
                        ),
                        overlayShape: const RoundSliderOverlayShape(overlayRadius: 10),
                        activeTrackColor: const Color(0xFF1DBBFF),
                        inactiveTrackColor: Colors.white24,
                        thumbColor: Colors.white,
                      ),
                      child: Slider(
                        min: 0,
                        max: duration.inMilliseconds.toDouble().clamp(1, double.infinity),
                        value: (_isDraggingSeek
                                ? _dragSeekMs
                                : position.inMilliseconds.toDouble())
                            .clamp(0, duration.inMilliseconds.toDouble().clamp(1, double.infinity)),
                        onChangeStart: _canControl
                            ? (v) {
                                _hideControlsTimer?.cancel();
                                _playerService.setDraggingSeek(true);
                                setState(() {
                                  _isDraggingSeek = true;
                                  _dragSeekMs = v;
                                });
                              }
                            : null,
                        onChanged: _canControl
                            ? (v) => setState(() => _dragSeekMs = v)
                            : null,
                        onChangeEnd: _canControl
                            ? (v) {
                                _playerService.setDraggingSeek(false);
                                setState(() => _isDraggingSeek = false);
                                widget.controller.seekRoomVideo(v.round());
                                _scheduleHideControls();
                              }
                            : null,
                      ),
                    ),
                  ),
                  Text(
                    _formatDuration(duration),
                    style: TextStyle(color: Colors.white70, fontSize: 9.sp),
                  ),
                ] else
                  Expanded(
                    child: Text(
                      state.startedByName.isNotEmpty
                          ? 'Hosted by ${state.startedByName}'
                          : 'Synced with room',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: Colors.white70, fontSize: 9.sp),
                    ),
                  ),
                SizedBox(width: 8.w),
                if (_playerService.hasCaptions) ...[
                  GestureDetector(
                    onTap: () {
                      HapticFeedback.selectionClick();
                      _playerService.toggleCaptions();
                      _scheduleHideControls();
                    },
                    child: Padding(
                      padding: EdgeInsets.all(4.r),
                      child: Icon(
                        _playerService.captionsEnabled
                            ? Icons.closed_caption_rounded
                            : Icons.closed_caption_disabled_rounded,
                        color: _playerService.captionsEnabled
                            ? const Color(0xFF1DBBFF)
                            : Colors.white70,
                        size: 16.r,
                      ),
                    ),
                  ),
                  SizedBox(width: 2.w),
                ],
                GestureDetector(
                  onTap: _toggleLocalMute,
                  child: Padding(
                    padding: EdgeInsets.all(4.r),
                    child: Icon(
                      effectiveMuted ? Icons.volume_off_rounded : Icons.volume_up_rounded,
                      color: Colors.white,
                      size: 16.r,
                    ),
                  ),
                ),
                SizedBox(width: 4.w),
                GestureDetector(
                  onTap: _openFullscreen,
                  child: Padding(
                    padding: EdgeInsets.all(4.r),
                    child: Icon(
                      Icons.fullscreen_rounded,
                      color: Colors.white,
                      size: 18.r,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

enum _FullscreenHudKind { none, brightness, volume, seek, skipBack, skipForward }

class _VoiceRoomVideoFullscreenPage extends StatefulWidget {
  const _VoiceRoomVideoFullscreenPage({
    required this.playerService,
    required this.controller,
    required this.onToggleLocalMute,
    required this.onTogglePlayPause,
    required this.onOpenPicker,
  });

  final VoiceRoomVideoPlayerService playerService;
  final VoiceRoomController controller;
  final VoidCallback onToggleLocalMute;
  final VoidCallback onTogglePlayPause;
  final VoidCallback onOpenPicker;

  @override
  State<_VoiceRoomVideoFullscreenPage> createState() =>
      _VoiceRoomVideoFullscreenPageState();
}

class _VoiceRoomVideoFullscreenPageState
    extends State<_VoiceRoomVideoFullscreenPage> {
  static const List<double> _speedOptions = [0.5, 0.75, 1.0, 1.25, 1.5, 2.0];
  static const Color _netflixRed = Color(0xFFE50914);

  bool _showOverlay = true;
  bool _isLocked = false;
  bool _showLockPrompt = false;
  bool _fillScreen = false;
  bool _showSpeedMenu = false;

  // Brightness (0.10 .. 1.0, 1.0 = full natural brightness)
  double _brightness = 1.0;

  // Seek dragging state (for both bottom slider & horizontal swipe)
  bool _isDraggingSeek = false;
  double _dragSeekMs = 0;
  double _horizontalDragStartMs = 0;
  double _horizontalDragDeltaMs = 0;

  // Vertical drag tracking (left = brightness, right = volume)
  bool _verticalDragIsLeft = true;

  // Long-press 2x boost state
  bool _isHolding2x = false;
  double _speedBeforeHold = 1.0;

  // Transient HUD indicator (brightness / volume / seek / ±10s)
  _FullscreenHudKind _hudKind = _FullscreenHudKind.none;
  Timer? _hideControlsTimer;
  Timer? _hudTimer;
  Timer? _lockPromptTimer;
  Offset? _lastTapPosition;

  bool get _canControl => widget.controller.canControlCurrentVideo;

  @override
  void initState() {
    super.initState();
    SystemChrome.setPreferredOrientations([
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ]);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    _scheduleHideControls();
  }

  @override
  void dispose() {
    _hideControlsTimer?.cancel();
    _hudTimer?.cancel();
    _lockPromptTimer?.cancel();
    if (_isHolding2x) {
      unawaited(widget.playerService.setPlaybackSpeed(_speedBeforeHold));
    }
    widget.playerService.setDraggingSeek(false);
    SystemChrome.setPreferredOrientations([
      DeviceOrientation.portraitUp,
      DeviceOrientation.portraitDown,
    ]);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    super.dispose();
  }

  String _formatDuration(Duration d) {
    final totalSecs = d.inSeconds.clamp(0, 86400 * 10);
    final h = totalSecs ~/ 3600;
    final m = (totalSecs % 3600) ~/ 60;
    final s = totalSecs % 60;
    if (h > 0) {
      return '$h:${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
    }
    return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }

  String _formatSpeed(double speed) {
    if ((speed - speed.roundToDouble()).abs() < 0.01) {
      return '${speed.toInt()}x';
    }
    return '${speed}x';
  }

  void _scheduleHideControls() {
    _hideControlsTimer?.cancel();
    if (!widget.controller.videoState.isPlaying ||
        _isDraggingSeek ||
        _showSpeedMenu) {
      return;
    }
    _hideControlsTimer = Timer(const Duration(milliseconds: 3500), () {
      if (mounted &&
          widget.controller.videoState.isPlaying &&
          !_isDraggingSeek &&
          !_showSpeedMenu) {
        setState(() => _showOverlay = false);
      }
    });
  }

  void _showHud(_FullscreenHudKind kind, {int durationMs = 950}) {
    _hudTimer?.cancel();
    setState(() => _hudKind = kind);
    _hudTimer = Timer(Duration(milliseconds: durationMs), () {
      if (mounted && !_isDraggingSeek) {
        setState(() => _hudKind = _FullscreenHudKind.none);
      }
    });
  }

  void _toggleOverlay() {
    if (_isLocked) {
      _lockPromptTimer?.cancel();
      setState(() => _showLockPrompt = !_showLockPrompt);
      if (_showLockPrompt) {
        _lockPromptTimer = Timer(const Duration(milliseconds: 2600), () {
          if (mounted) setState(() => _showLockPrompt = false);
        });
      }
      return;
    }

    setState(() {
      _showOverlay = !_showOverlay;
      if (!_showOverlay) _showSpeedMenu = false;
    });
    if (_showOverlay) {
      _scheduleHideControls();
    } else {
      _hideControlsTimer?.cancel();
    }
  }

  void _seekRelativeSeconds(int deltaSec) {
    final p = widget.playerService.player;
    final isLive = widget.playerService.isResolvedLive;
    if (isLive || !_canControl || p == null || !p.value.isInitialized) return;
    final durMs = p.value.duration.inMilliseconds;
    if (durMs <= 0) return;

    HapticFeedback.lightImpact();
    final curMs = p.value.position.inMilliseconds;
    final nextMs = (curMs + deltaSec * 1000).clamp(0, durMs);
    widget.controller.seekRoomVideo(nextMs);
    _showHud(
      deltaSec < 0
          ? _FullscreenHudKind.skipBack
          : _FullscreenHudKind.skipForward,
      durationMs: 750,
    );
    if (_showOverlay) _scheduleHideControls();
  }

  void _handleDoubleTap(double screenWidth) {
    if (_isLocked || !_canControl || widget.playerService.isResolvedLive) return;
    final tapX = _lastTapPosition?.dx ?? (screenWidth / 2);
    if (tapX < screenWidth * 0.45) {
      _seekRelativeSeconds(-10);
    } else if (tapX > screenWidth * 0.55) {
      _seekRelativeSeconds(10);
    } else {
      widget.onTogglePlayPause();
      _scheduleHideControls();
    }
  }

  void _handleVerticalDragStart(DragStartDetails details, double screenWidth) {
    if (_isLocked) return;
    _verticalDragIsLeft = details.localPosition.dx < screenWidth / 2;
    _hudTimer?.cancel();
    setState(() {
      _hudKind = _verticalDragIsLeft
          ? _FullscreenHudKind.brightness
          : _FullscreenHudKind.volume;
    });
  }

  void _handleVerticalDragUpdate(
    DragUpdateDetails details,
    double screenHeight,
  ) {
    if (_isLocked) return;
    // Full swipe over ~60% of screen height spans 0% -> 100%
    final delta = -details.delta.dy / (screenHeight * 0.58);
    if (_verticalDragIsLeft) {
      setState(() {
        _brightness = (_brightness + delta).clamp(0.10, 1.0);
        _hudKind = _FullscreenHudKind.brightness;
      });
    } else {
      final nextVol = (widget.playerService.localVolume + delta).clamp(0.0, 1.0);
      widget.playerService.setLocalVolume(nextVol);
      setState(() => _hudKind = _FullscreenHudKind.volume);
    }
  }

  void _handleVerticalDragEnd(DragEndDetails _) {
    if (_isLocked) return;
    _showHud(_hudKind, durationMs: 850);
  }

  void _handleHorizontalDragStart(DragStartDetails details) {
    final p = widget.playerService.player;
    if (_isLocked ||
        !_canControl ||
        widget.playerService.isResolvedLive ||
        p == null ||
        !p.value.isInitialized) {
      return;
    }
    final durMs = p.value.duration.inMilliseconds;
    if (durMs <= 0) return;

    _hideControlsTimer?.cancel();
    _hudTimer?.cancel();
    widget.playerService.setDraggingSeek(true);
    final curMs = p.value.position.inMilliseconds.toDouble();
    setState(() {
      _isDraggingSeek = true;
      _horizontalDragStartMs = curMs;
      _horizontalDragDeltaMs = 0;
      _dragSeekMs = curMs;
      _hudKind = _FullscreenHudKind.seek;
    });
  }

  void _handleHorizontalDragUpdate(
    DragUpdateDetails details,
    double screenWidth,
  ) {
    if (!_isDraggingSeek) return;
    final p = widget.playerService.player;
    if (p == null || !p.value.isInitialized) return;
    final durMs = p.value.duration.inMilliseconds.toDouble();
    if (durMs <= 0) return;

    // 1 full screen width swipe scrubs up to 120 seconds (or full duration if shorter)
    final maxSpanMs = durMs.clamp(10000.0, 120000.0);
    final deltaMs = (details.delta.dx / screenWidth) * maxSpanMs;
    final nextMs = (_dragSeekMs + deltaMs).clamp(0.0, durMs);
    setState(() {
      _dragSeekMs = nextMs;
      _horizontalDragDeltaMs = nextMs - _horizontalDragStartMs;
      _hudKind = _FullscreenHudKind.seek;
    });
  }

  void _handleHorizontalDragEnd(DragEndDetails _) {
    if (!_isDraggingSeek) return;
    final targetMs = _dragSeekMs.round();
    widget.playerService.setDraggingSeek(false);
    setState(() {
      _isDraggingSeek = false;
      _hudKind = _FullscreenHudKind.none;
    });
    widget.controller.seekRoomVideo(targetMs);
    _scheduleHideControls();
  }

  void _handleLongPressStart(LongPressStartDetails _) {
    if (_isLocked || widget.playerService.isResolvedLive) return;
    final p = widget.playerService.player;
    if (p == null || !p.value.isInitialized) return;
    HapticFeedback.mediumImpact();
    _speedBeforeHold = widget.playerService.playbackSpeed;
    setState(() => _isHolding2x = true);
    unawaited(widget.playerService.setPlaybackSpeed(2.0));
  }

  void _handleLongPressEnd(LongPressEndDetails _) {
    if (!_isHolding2x) return;
    setState(() => _isHolding2x = false);
    unawaited(widget.playerService.setPlaybackSpeed(_speedBeforeHold));
  }

  @override
  Widget build(BuildContext context) {
    final screenSize = MediaQuery.sizeOf(context);
    final safePad = MediaQuery.paddingOf(context);

    return Scaffold(
      backgroundColor: Colors.black,
      body: ListenableBuilder(
        listenable: Listenable.merge([widget.playerService, widget.controller]),
        builder: (_, __) {
          final p = widget.playerService.player;
          final state = widget.controller.videoState;
          final isInitialized = p != null && p.value.isInitialized;
          final isLive = widget.playerService.isResolvedLive;
          final isBuffering = isInitialized && p.value.isBuffering;
          final duration = isInitialized ? p.value.duration : Duration.zero;
          final position = isInitialized ? p.value.position : Duration.zero;
          final maxMs = duration.inMilliseconds.toDouble().clamp(1.0, double.infinity);
          final sliderMs = (_isDraggingSeek
                  ? _dragSeekMs
                  : position.inMilliseconds.toDouble())
              .clamp(0.0, maxMs);
          final volume = widget.playerService.localVolume;
          final muted = widget.playerService.isEffectivelyMuted;
          final speed = widget.playerService.playbackSpeed;

          return Stack(
            fit: StackFit.expand,
            children: [
              // 1. Video Canvas (Fit vs Fill)
              if (isInitialized)
                Center(
                  child: _fillScreen
                      ? SizedBox.expand(
                          child: FittedBox(
                            fit: BoxFit.cover,
                            clipBehavior: Clip.hardEdge,
                            child: SizedBox(
                              width: p.value.size.width > 0
                                  ? p.value.size.width
                                  : 1280,
                              height: p.value.size.height > 0
                                  ? p.value.size.height
                                  : 720,
                              child: VideoPlayer(p),
                            ),
                          ),
                        )
                      : AspectRatio(
                          aspectRatio: p.value.aspectRatio > 0
                              ? p.value.aspectRatio
                              : (16 / 9),
                          child: VideoPlayer(p),
                        ),
                )
              else
                const Center(
                  child: CircularProgressIndicator(color: _netflixRed),
                ),

              // 2. Smooth Brightness Dimmer Layer (affects video only, keeps controls crisp)
              if (_brightness < 0.995)
                IgnorePointer(
                  child: ColoredBox(
                    color: Colors.black.withValues(
                      alpha: ((1.0 - _brightness) * 0.80).clamp(0.0, 0.80),
                    ),
                  ),
                ),

              // 3. Captions / Subtitles
              if (isInitialized &&
                  widget.playerService.captionsEnabled &&
                  p.value.caption.text.trim().isNotEmpty)
                Positioned(
                  left: 36,
                  right: 36,
                  bottom: _showOverlay ? 96 : 26,
                  child: IgnorePointer(
                    child: Center(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.74),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          p.value.caption.text.trim(),
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            height: 1.3,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),

              // 4. Fullscreen Gesture Surface (Tap, Double-Tap ±10s, Vertical Drag Brightness/Volume, Horizontal Scrub, Hold 2x)
              Positioned.fill(
                child: GestureDetector(
                  behavior: HitTestBehavior.translucent,
                  onTapDown: (d) => _lastTapPosition = d.localPosition,
                  onTap: _toggleOverlay,
                  onDoubleTap: () => _handleDoubleTap(screenSize.width),
                  onVerticalDragStart: (d) =>
                      _handleVerticalDragStart(d, screenSize.width),
                  onVerticalDragUpdate: (d) =>
                      _handleVerticalDragUpdate(d, screenSize.height),
                  onVerticalDragEnd: _handleVerticalDragEnd,
                  onHorizontalDragStart: _handleHorizontalDragStart,
                  onHorizontalDragUpdate: (d) =>
                      _handleHorizontalDragUpdate(d, screenSize.width),
                  onHorizontalDragEnd: _handleHorizontalDragEnd,
                  onLongPressStart: _handleLongPressStart,
                  onLongPressEnd: _handleLongPressEnd,
                  child: const SizedBox.expand(),
                ),
              ),

              // 5. Hold-for-2x Floating Indicator Pill (top-center)
              if (_isHolding2x)
                Positioned(
                  top: safePad.top + 18,
                  left: 0,
                  right: 0,
                  child: IgnorePointer(
                    child: Center(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.72),
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.22),
                          ),
                        ),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              '2x',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 13,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            SizedBox(width: 4),
                            Icon(
                              Icons.fast_forward_rounded,
                              color: Colors.white,
                              size: 16,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),

              // 6. Gesture HUDs (Left Brightness Bar, Right Volume Bar, Center Seek / ±10s)
              if (_hudKind == _FullscreenHudKind.brightness)
                Positioned(
                  left: safePad.left + 26,
                  top: 0,
                  bottom: 0,
                  child: IgnorePointer(
                    child: Center(
                      child: _buildVerticalHudPill(
                        icon: _brightness < 0.35
                            ? Icons.brightness_low_rounded
                            : (_brightness < 0.72
                                ? Icons.brightness_medium_rounded
                                : Icons.brightness_high_rounded),
                        value: _brightness,
                        label: '${(_brightness * 100).round()}%',
                      ),
                    ),
                  ),
                ),
              if (_hudKind == _FullscreenHudKind.volume)
                Positioned(
                  right: safePad.right + 26,
                  top: 0,
                  bottom: 0,
                  child: IgnorePointer(
                    child: Center(
                      child: _buildVerticalHudPill(
                        icon: muted || volume <= 0.01
                            ? Icons.volume_off_rounded
                            : (volume < 0.5
                                ? Icons.volume_down_rounded
                                : Icons.volume_up_rounded),
                        value: volume,
                        label: '${(volume * 100).round()}%',
                      ),
                    ),
                  ),
                ),
              if (_hudKind == _FullscreenHudKind.seek)
                IgnorePointer(
                  child: Center(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 18,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.78),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.16),
                        ),
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            '${_formatDuration(Duration(milliseconds: _dragSeekMs.round()))}  /  ${_formatDuration(duration)}',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.3,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            '${_horizontalDragDeltaMs >= 0 ? '+' : '-'}${(_horizontalDragDeltaMs.abs() / 1000).round()}s',
                            style: TextStyle(
                              color: _horizontalDragDeltaMs >= 0
                                  ? const Color(0xFF4ADE80)
                                  : const Color(0xFFFCA5A5),
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              if (_hudKind == _FullscreenHudKind.skipBack ||
                  _hudKind == _FullscreenHudKind.skipForward)
                IgnorePointer(
                  child: Align(
                    alignment: _hudKind == _FullscreenHudKind.skipBack
                        ? const Alignment(-0.55, 0)
                        : const Alignment(0.55, 0),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.68),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            _hudKind == _FullscreenHudKind.skipBack
                                ? Icons.replay_10_rounded
                                : Icons.forward_10_rounded,
                            color: Colors.white,
                            size: 24,
                          ),
                          const SizedBox(width: 5),
                          Text(
                            _hudKind == _FullscreenHudKind.skipBack
                                ? '-10s'
                                : '+10s',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 13,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),

              // 7. Netflix-style Controls Overlay
              IgnorePointer(
                ignoring: !_showOverlay || _isLocked,
                child: AnimatedOpacity(
                  opacity: (_showOverlay && !_isLocked) ? 1.0 : 0.0,
                  duration: const Duration(milliseconds: 200),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      // Subtle dim scrim behind controls
                      IgnorePointer(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [
                                Colors.black.withValues(alpha: 0.72),
                                Colors.black.withValues(alpha: 0.12),
                                Colors.black.withValues(alpha: 0.12),
                                Colors.black.withValues(alpha: 0.84),
                              ],
                              stops: const [0.0, 0.25, 0.68, 1.0],
                            ),
                          ),
                        ),
                      ),

                      // Top Bar
                      Positioned(
                        top: safePad.top + 8,
                        left: safePad.left + 12,
                        right: safePad.right + 12,
                        child: Row(
                          children: [
                            IconButton(
                              onPressed: () => Navigator.of(context).pop(),
                              icon: const Icon(
                                Icons.arrow_back_ios_new_rounded,
                                color: Colors.white,
                                size: 20,
                              ),
                            ),
                            Expanded(
                              child: Row(
                                children: [
                                  Flexible(
                                    child: Text(
                                      state.title.isNotEmpty
                                          ? state.title
                                          : 'Watch Party',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 15,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                  if (isLive) ...[
                                    const SizedBox(width: 8),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 7,
                                        vertical: 2,
                                      ),
                                      decoration: BoxDecoration(
                                        color: _netflixRed,
                                        borderRadius: BorderRadius.circular(4),
                                      ),
                                      child: const Text(
                                        'LIVE',
                                        style: TextStyle(
                                          color: Colors.white,
                                          fontSize: 10,
                                          fontWeight: FontWeight.w800,
                                          letterSpacing: 0.5,
                                        ),
                                      ),
                                    ),
                                  ] else if ((speed - 1.0).abs() > 0.01) ...[
                                    const SizedBox(width: 8),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 7,
                                        vertical: 2,
                                      ),
                                      decoration: BoxDecoration(
                                        color: Colors.white
                                            .withValues(alpha: 0.18),
                                        borderRadius: BorderRadius.circular(4),
                                      ),
                                      child: Text(
                                        _formatSpeed(speed),
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 10.5,
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                            if (_canControl)
                              IconButton(
                                tooltip: 'Switch video',
                                onPressed: () {
                                  Navigator.of(context).pop();
                                  widget.onOpenPicker();
                                },
                                icon: const Icon(
                                  Icons.playlist_play_rounded,
                                  color: Colors.white,
                                  size: 24,
                                ),
                              ),
                            IconButton(
                              tooltip: 'Exit fullscreen',
                              onPressed: () => Navigator.of(context).pop(),
                              icon: const Icon(
                                Icons.fullscreen_exit_rounded,
                                color: Colors.white,
                                size: 24,
                              ),
                            ),
                          ],
                        ),
                      ),

                      // Center Playback Controls (-10s | Play/Pause | +10s)
                      Center(
                        child: isBuffering
                            ? const CircularProgressIndicator(
                                color: _netflixRed,
                                strokeWidth: 3,
                              )
                            : Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (!isLive && _canControl && isInitialized)
                                    _buildCenterCircleButton(
                                      icon: Icons.replay_10_rounded,
                                      size: 46,
                                      iconSize: 28,
                                      onTap: () => _seekRelativeSeconds(-10),
                                    ),
                                  if (!isLive && _canControl && isInitialized)
                                    const SizedBox(width: 38),
                                  if (_canControl && isInitialized)
                                    _buildCenterCircleButton(
                                      icon: state.isPlaying
                                          ? Icons.pause_rounded
                                          : Icons.play_arrow_rounded,
                                      size: 62,
                                      iconSize: 38,
                                      onTap: () {
                                        HapticFeedback.lightImpact();
                                        widget.onTogglePlayPause();
                                        _scheduleHideControls();
                                      },
                                    ),
                                  if (!isLive && _canControl && isInitialized)
                                    const SizedBox(width: 38),
                                  if (!isLive && _canControl && isInitialized)
                                    _buildCenterCircleButton(
                                      icon: Icons.forward_10_rounded,
                                      size: 46,
                                      iconSize: 28,
                                      onTap: () => _seekRelativeSeconds(10),
                                    ),
                                ],
                              ),
                      ),

                      // Inline Speed Picker Strip (Netflix style, floats right above bottom bar)
                      if (_showSpeedMenu && !isLive)
                        Positioned(
                          left: safePad.left + 20,
                          right: safePad.right + 20,
                          bottom: safePad.bottom + 94,
                          child: Center(
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 6,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xFF14151B)
                                    .withValues(alpha: 0.94),
                                borderRadius: BorderRadius.circular(999),
                                border: Border.all(
                                  color: Colors.white.withValues(alpha: 0.16),
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: _speedOptions.map((opt) {
                                  final selected = (speed - opt).abs() < 0.01;
                                  return GestureDetector(
                                    onTap: () {
                                      HapticFeedback.selectionClick();
                                      unawaited(
                                        widget.playerService
                                            .setPlaybackSpeed(opt),
                                      );
                                      setState(() => _showSpeedMenu = false);
                                      _scheduleHideControls();
                                    },
                                    child: Container(
                                      margin: const EdgeInsets.symmetric(
                                        horizontal: 3,
                                      ),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 11,
                                        vertical: 5,
                                      ),
                                      decoration: BoxDecoration(
                                        color: selected
                                            ? _netflixRed
                                            : Colors.transparent,
                                        borderRadius:
                                            BorderRadius.circular(999),
                                      ),
                                      child: Text(
                                        _formatSpeed(opt),
                                        style: TextStyle(
                                          color: selected
                                              ? Colors.white
                                              : Colors.white70,
                                          fontSize: 12,
                                          fontWeight: selected
                                              ? FontWeight.w800
                                              : FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                  );
                                }).toList(),
                              ),
                            ),
                          ),
                        ),

                      // Bottom Bar: Draggable Seekbar + Netflix Action Buttons Row
                      Positioned(
                        left: safePad.left + 18,
                        right: safePad.right + 18,
                        bottom: safePad.bottom + 10,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            // Progress / Seekbar row
                            if (!isLive && isInitialized)
                              Row(
                                children: [
                                  SizedBox(
                                    width: 52,
                                    child: Text(
                                      _formatDuration(
                                        Duration(milliseconds: sliderMs.round()),
                                      ),
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                  Expanded(
                                    child: SliderTheme(
                                      data: SliderTheme.of(context).copyWith(
                                        trackHeight: 3.5,
                                        thumbShape: RoundSliderThumbShape(
                                          enabledThumbRadius:
                                              _canControl ? 7 : 0,
                                        ),
                                        overlayShape:
                                            const RoundSliderOverlayShape(
                                          overlayRadius: 15,
                                        ),
                                        activeTrackColor: _netflixRed,
                                        inactiveTrackColor: Colors.white24,
                                        thumbColor: _netflixRed,
                                        overlayColor: _netflixRed.withValues(
                                          alpha: 0.25,
                                        ),
                                      ),
                                      child: Slider(
                                        min: 0,
                                        max: maxMs,
                                        value: sliderMs,
                                        onChangeStart: _canControl
                                            ? (v) {
                                                _hideControlsTimer?.cancel();
                                                widget.playerService
                                                    .setDraggingSeek(true);
                                                setState(() {
                                                  _isDraggingSeek = true;
                                                  _dragSeekMs = v;
                                                  _showSpeedMenu = false;
                                                });
                                              }
                                            : null,
                                        onChanged: _canControl
                                            ? (v) => setState(
                                                  () => _dragSeekMs = v,
                                                )
                                            : null,
                                        onChangeEnd: _canControl
                                            ? (v) {
                                                widget.playerService
                                                    .setDraggingSeek(false);
                                                setState(() =>
                                                    _isDraggingSeek = false);
                                                widget.controller
                                                    .seekRoomVideo(v.round());
                                                _scheduleHideControls();
                                              }
                                            : null,
                                      ),
                                    ),
                                  ),
                                  SizedBox(
                                    width: 52,
                                    child: Text(
                                      _formatDuration(duration),
                                      textAlign: TextAlign.right,
                                      style: const TextStyle(
                                        color: Colors.white70,
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                ],
                              )
                            else
                              Padding(
                                padding: const EdgeInsets.only(bottom: 6),
                                child: Row(
                                  children: [
                                    Container(
                                      width: 8,
                                      height: 8,
                                      decoration: const BoxDecoration(
                                        color: _netflixRed,
                                        shape: BoxShape.circle,
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    Text(
                                      state.startedByName.isNotEmpty
                                          ? 'Live · Hosted by ${state.startedByName}'
                                          : 'Live · Synced with room',
                                      style: const TextStyle(
                                        color: Colors.white70,
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    const Spacer(),
                                    GestureDetector(
                                      onTap: () {
                                        HapticFeedback.selectionClick();
                                        widget.playerService
                                            .resyncToLivePosition();
                                        _scheduleHideControls();
                                      },
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 9,
                                          vertical: 4,
                                        ),
                                        decoration: BoxDecoration(
                                          color: Colors.white
                                              .withValues(alpha: 0.14),
                                          borderRadius:
                                              BorderRadius.circular(999),
                                        ),
                                        child: const Text(
                                          'Sync Live',
                                          style: TextStyle(
                                            color: Colors.white,
                                            fontSize: 11,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),

                            const SizedBox(height: 2),

                            // Netflix-style Action Controls Row
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                              children: [
                                if (!isLive)
                                  _buildBottomActionPill(
                                    icon: Icons.speed_rounded,
                                    label: 'Speed (${_formatSpeed(speed)})',
                                    highlighted: _showSpeedMenu ||
                                        (speed - 1.0).abs() > 0.01,
                                    onTap: () {
                                      HapticFeedback.selectionClick();
                                      setState(
                                        () => _showSpeedMenu = !_showSpeedMenu,
                                      );
                                      if (!_showSpeedMenu) {
                                        _scheduleHideControls();
                                      } else {
                                        _hideControlsTimer?.cancel();
                                      }
                                    },
                                  ),
                                _buildBottomActionPill(
                                  icon: Icons.lock_open_rounded,
                                  label: 'Lock',
                                  onTap: () {
                                    HapticFeedback.lightImpact();
                                    _hideControlsTimer?.cancel();
                                    setState(() {
                                      _isLocked = true;
                                      _showOverlay = false;
                                      _showSpeedMenu = false;
                                      _showLockPrompt = true;
                                    });
                                    _lockPromptTimer?.cancel();
                                    _lockPromptTimer = Timer(
                                      const Duration(milliseconds: 2200),
                                      () {
                                        if (mounted) {
                                          setState(
                                            () => _showLockPrompt = false,
                                          );
                                        }
                                      },
                                    );
                                  },
                                ),
                                _buildBottomActionPill(
                                  icon: Icons.brightness_6_rounded,
                                  label: '${(_brightness * 100).round()}%',
                                  onTap: () {
                                    HapticFeedback.selectionClick();
                                    // Cycle clean brightness presets on tap (or drag left side anytime)
                                    final next = _brightness > 0.85
                                        ? 0.55
                                        : (_brightness > 0.40 ? 0.25 : 1.0);
                                    setState(() => _brightness = next);
                                    _showHud(_FullscreenHudKind.brightness);
                                    _scheduleHideControls();
                                  },
                                ),
                                _buildBottomActionPill(
                                  icon: muted || volume <= 0.01
                                      ? Icons.volume_off_rounded
                                      : (volume < 0.5
                                          ? Icons.volume_down_rounded
                                          : Icons.volume_up_rounded),
                                  label: muted
                                      ? 'Muted'
                                      : '${(volume * 100).round()}%',
                                  onTap: () {
                                    HapticFeedback.selectionClick();
                                    widget.onToggleLocalMute();
                                    _showHud(_FullscreenHudKind.volume);
                                    _scheduleHideControls();
                                  },
                                ),
                                if (widget.playerService.hasCaptions)
                                  _buildBottomActionPill(
                                    icon: widget.playerService.captionsEnabled
                                        ? Icons.closed_caption_rounded
                                        : Icons.closed_caption_disabled_rounded,
                                    label: 'Subtitles',
                                    highlighted:
                                        widget.playerService.captionsEnabled,
                                    onTap: () {
                                      HapticFeedback.selectionClick();
                                      widget.playerService.toggleCaptions();
                                      _scheduleHideControls();
                                    },
                                  ),
                                _buildBottomActionPill(
                                  icon: _fillScreen
                                      ? Icons.fit_screen_rounded
                                      : Icons.aspect_ratio_rounded,
                                  label: _fillScreen ? 'Fill' : 'Fit',
                                  highlighted: _fillScreen,
                                  onTap: () {
                                    HapticFeedback.selectionClick();
                                    setState(() => _fillScreen = !_fillScreen);
                                    _scheduleHideControls();
                                  },
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),

              // 8. Lock Screen Unlock Prompt Pill (only shown when locked & tapped)
              if (_isLocked && _showLockPrompt)
                Positioned(
                  bottom: safePad.bottom + 24,
                  left: 0,
                  right: 0,
                  child: Center(
                    child: GestureDetector(
                      onTap: () {
                        HapticFeedback.lightImpact();
                        _lockPromptTimer?.cancel();
                        setState(() {
                          _isLocked = false;
                          _showLockPrompt = false;
                          _showOverlay = true;
                        });
                        _scheduleHideControls();
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 18,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.78),
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.25),
                          ),
                        ),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.lock_rounded,
                              color: Colors.white,
                              size: 17,
                            ),
                            SizedBox(width: 8),
                            Text(
                              'Screen Locked · Tap to Unlock',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildCenterCircleButton({
    required IconData icon,
    required double size,
    required double iconSize,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.45),
          shape: BoxShape.circle,
          border: Border.all(
            color: Colors.white.withValues(alpha: 0.28),
            width: 1.2,
          ),
        ),
        child: Icon(icon, color: Colors.white, size: iconSize),
      ),
    );
  }

  Widget _buildBottomActionPill({
    required IconData icon,
    required String label,
    bool highlighted = false,
    required VoidCallback onTap,
  }) {
    final color = highlighted ? _netflixRed : Colors.white;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: color, size: 18),
            const SizedBox(width: 5),
            Text(
              label,
              style: TextStyle(
                color: color,
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildVerticalHudPill({
    required IconData icon,
    required double value,
    required String label,
  }) {
    final clamped = value.clamp(0.0, 1.0);
    return Container(
      width: 44,
      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.72),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: Colors.white.withValues(alpha: 0.16)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: Colors.white, size: 20),
          const SizedBox(height: 10),
          SizedBox(
            width: 5,
            height: 92,
            child: Stack(
              alignment: Alignment.bottomCenter,
              children: [
                Container(
                  width: 5,
                  height: 92,
                  decoration: BoxDecoration(
                    color: Colors.white24,
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
                FractionallySizedBox(
                  heightFactor: clamped,
                  child: Container(
                    width: 5,
                    decoration: BoxDecoration(
                      color: _netflixRed,
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Text(
            label,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 10,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}
