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
  bool _showOverlay = true;

  @override
  void initState() {
    super.initState();
    SystemChrome.setPreferredOrientations([
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ]);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  }

  @override
  void dispose() {
    SystemChrome.setPreferredOrientations([
      DeviceOrientation.portraitUp,
      DeviceOrientation.portraitDown,
    ]);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => setState(() => _showOverlay = !_showOverlay),
        child: ListenableBuilder(
          listenable: Listenable.merge([widget.playerService, widget.controller]),
          builder: (_, __) {
            final p = widget.playerService.player;
            final isInitialized = p != null && p.value.isInitialized;
            final muted = widget.playerService.isEffectivelyMuted;

            return Stack(
              fit: StackFit.expand,
              children: [
                if (isInitialized)
                  Center(
                    child: AspectRatio(
                      aspectRatio: p.value.aspectRatio > 0
                          ? p.value.aspectRatio
                          : (16 / 9),
                      child: VideoPlayer(p),
                    ),
                  )
                else
                  const Center(
                    child: CircularProgressIndicator(color: Color(0xFF1DBBFF)),
                  ),
                if (isInitialized &&
                    widget.playerService.captionsEnabled &&
                    p.value.caption.text.trim().isNotEmpty)
                  Positioned(
                    left: 36,
                    right: 36,
                    bottom: 28,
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
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                              height: 1.3,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                if (_showOverlay)
                  Positioned(
                    top: 16,
                    left: 16,
                    right: 16,
                    child: Row(
                      children: [
                        IconButton(
                          onPressed: () => Navigator.of(context).pop(),
                          icon: const Icon(Icons.arrow_back_ios_new_rounded, color: Colors.white),
                        ),
                        Expanded(
                          child: Text(
                            widget.controller.videoState.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        if (widget.playerService.hasCaptions)
                          IconButton(
                            onPressed: widget.playerService.toggleCaptions,
                            icon: Icon(
                              widget.playerService.captionsEnabled
                                  ? Icons.closed_caption_rounded
                                  : Icons.closed_caption_disabled_rounded,
                              color: widget.playerService.captionsEnabled
                                  ? const Color(0xFF1DBBFF)
                                  : Colors.white70,
                            ),
                          ),
                        IconButton(
                          onPressed: widget.onToggleLocalMute,
                          icon: Icon(
                            muted ? Icons.volume_off_rounded : Icons.volume_up_rounded,
                            color: Colors.white,
                          ),
                        ),
                        IconButton(
                          onPressed: () => Navigator.of(context).pop(),
                          icon: const Icon(Icons.fullscreen_exit_rounded, color: Colors.white),
                        ),
                      ],
                    ),
                  ),
                if (_showOverlay && widget.controller.canControlCurrentVideo)
                  Center(
                    child: IconButton(
                      iconSize: 54,
                      onPressed: widget.onTogglePlayPause,
                      icon: Icon(
                        widget.controller.videoState.isPlaying
                            ? Icons.pause_circle_filled_rounded
                            : Icons.play_circle_filled_rounded,
                        color: Colors.white.withValues(alpha: 0.9),
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}
