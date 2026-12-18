import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:video_player/video_player.dart';
import 'package:webview_flutter/webview_flutter.dart';
import '../models/voice_room_video_state.dart';
import 'youtube_service.dart';

/// Persistent Watch Party video player service for Voice Rooms.
///
/// Keeps the [VideoPlayerController] alive across in-app minimize/maximize
/// cycles and Android background transitions (`allowBackgroundPlayback: true`),
/// while continuously resyncing playback position to the room's live clock so
/// users always stay caught up with everyone else in the room.
class VoiceRoomVideoPlayerService extends ChangeNotifier
    with WidgetsBindingObserver {
  VoiceRoomVideoPlayerService._internal() {
    WidgetsBinding.instance.addObserver(this);
  }

  static final VoiceRoomVideoPlayerService _instance =
      VoiceRoomVideoPlayerService._internal();
  factory VoiceRoomVideoPlayerService() => _instance;

  VideoPlayerController? _player;
  WebViewController? _ytWebFallback;
  VoiceRoomVideoState _state = VoiceRoomVideoState.empty;

  String? _loadedMediaKey;
  int _loadGeneration = 0;
  bool _isLoading = false;
  String? _errorMessage;
  bool _localMuted = false;
  double _localVolume = 1.0;
  double _playbackSpeed = 1.0;
  bool _speakerMuted = false;
  bool _captionsEnabled = true;
  bool _hasLoadedCaptions = false;
  bool _resolvedIsLive = false;
  bool _isDraggingSeek = false;
  bool _isSeeking = false;
  DateTime? _lastLiveCatchupAt;
  DateTime? _lastVodSeekAt;
  Timer? _driftSyncTimer;
  Timer? _resumeRecheckTimer;
  Timer? _postInitResyncTimer;
  Timer? _postInitResyncTimer2;

  /// Optional callback wired by [VoiceRoomController] to ask the server for
  /// the latest authoritative video state on resume / maximize.
  VoidCallback? onRequestServerSync;

  VideoPlayerController? get player => _player;
  WebViewController? get ytWebFallback => _ytWebFallback;
  VoiceRoomVideoState get state => _state;
  bool get isLoading => _isLoading;
  String? get errorMessage => _errorMessage;
  bool get isLocalMuted => _localMuted;
  double get localVolume => isEffectivelyMuted ? 0.0 : _localVolume;
  double get playbackSpeed => _playbackSpeed;
  bool get isSpeakerMuted => _speakerMuted;
  bool get isEffectivelyMuted => _speakerMuted || _localMuted;
  bool get captionsEnabled => _captionsEnabled;
  bool get hasCaptions => _hasLoadedCaptions || _state.subtitleUrl.isNotEmpty;
  bool get isResolvedLive => _resolvedIsLive || _state.isLive;
  bool get isInitialized => _player?.value.isInitialized == true;
  bool get _isRemoteProgressiveVod =>
      !_state.isLive &&
      !_state.isYoutube &&
      (_state.sourceType == 'mp4' || _state.url.contains('/video/relay/'));

  /// Synchronizes the persistent player with the room's current [VoiceRoomVideoState].
  void syncWithRoomState(
    VoiceRoomVideoState state, {
    required bool isVideoMode,
    required bool speakerMuted,
  }) {
    _speakerMuted = speakerMuted;

    if (!isVideoMode || !state.isActive) {
      if (_player != null ||
          _ytWebFallback != null ||
          _isLoading ||
          _errorMessage != null ||
          _state.isActive) {
        reset();
      }
      return;
    }

    final prevState = _state;
    _state = state;
    _applyCurrentVolume();

    // New video or channel -> initialize fresh player
    if (_loadedMediaKey != state.mediaKey) {
      unawaited(_loadMedia(state));
      return;
    }

    // Detect an explicit host seek (new server sync event with a meaningful position jump)
    final isExplicitHostSeek = prevState.syncedAt != state.syncedAt &&
        (prevState.livePositionMs - state.positionMs).abs() > 2500;

    // Same video -> sync play/pause state and position drift
    _syncPlaybackToState(
      forceResync: isExplicitHostSeek,
      isExplicitSeek: isExplicitHostSeek,
    );
    _ensureDriftSyncTimer();
    notifyListeners();
  }

  /// Updates room-level speaker mute immediately (works even while minimized).
  void applySpeakerMute(bool speakerMuted) {
    if (_speakerMuted == speakerMuted) return;
    _speakerMuted = speakerMuted;
    _applyCurrentVolume();
    notifyListeners();
  }

  void toggleLocalMute() {
    _localMuted = !_localMuted;
    if (!_localMuted && _localVolume <= 0.01) {
      _localVolume = 1.0;
    }
    _applyCurrentVolume();
    notifyListeners();
  }

  void setLocalVolume(double volume) {
    final clamped = volume.clamp(0.0, 1.0);
    _localVolume = clamped;
    _localMuted = clamped <= 0.005;
    _applyCurrentVolume();
    notifyListeners();
  }

  Future<void> setPlaybackSpeed(double speed) async {
    final clamped = speed.clamp(0.5, 2.0);
    _playbackSpeed = clamped;
    final p = _player;
    if (p != null && p.value.isInitialized && !isResolvedLive) {
      try {
        await p.setPlaybackSpeed(clamped);
      } catch (_) {}
    }
    notifyListeners();
  }

  void toggleCaptions() {
    _captionsEnabled = !_captionsEnabled;
    notifyListeners();
  }

  void setDraggingSeek(bool dragging) {
    _isDraggingSeek = dragging;
  }

  void retryLoad() {
    if (!_state.isActive) return;
    unawaited(_loadMedia(_state));
  }

  /// Called when the user maximizes the Voice Room from the floating pill
  /// or when [VoiceRoomVideoStage] mounts.
  void onRoomMaximized() {
    if (!_state.isActive) return;
    onRequestServerSync?.call();
    _syncPlaybackToState(forceResync: true);
    if (_ytWebFallback != null && _state.isYoutube) {
      _reloadYouTubeWebFallbackAtLivePosition(_state);
    }
    notifyListeners();
  }

  /// Explicitly snaps playback to the room's live timestamp.
  void resyncToLivePosition({bool force = true}) {
    if (!_state.isActive) return;
    _syncPlaybackToState(forceResync: force);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    if (!_state.isActive) return;

    // Fetch authoritative server state (in case host paused/seeked/switched
    // while app was backgrounded) and snap immediately to current room time.
    onRequestServerSync?.call();
    _syncPlaybackToState(forceResync: true);

    if (_ytWebFallback != null && _state.isYoutube) {
      _reloadYouTubeWebFallbackAtLivePosition(_state);
    }

    // Recheck briefly after OS decoder/surface finishes resuming.
    _resumeRecheckTimer?.cancel();
    _resumeRecheckTimer = Timer(const Duration(milliseconds: 450), () {
      if (!_state.isActive) return;
      _syncPlaybackToState(forceResync: true);
    });
  }

  /// Stops and disposes the active player and clears all state (e.g. on leave room).
  void reset() {
    _loadGeneration++;
    _driftSyncTimer?.cancel();
    _driftSyncTimer = null;
    _resumeRecheckTimer?.cancel();
    _resumeRecheckTimer = null;
    _postInitResyncTimer?.cancel();
    _postInitResyncTimer = null;
    _postInitResyncTimer2?.cancel();
    _postInitResyncTimer2 = null;
    _disposePlayer();
    _state = VoiceRoomVideoState.empty;
    _isLoading = false;
    _errorMessage = null;
    _resolvedIsLive = false;
    _isDraggingSeek = false;
    _isSeeking = false;
    _lastLiveCatchupAt = null;
    _lastVodSeekAt = null;
    _localMuted = false;
    _localVolume = 1.0;
    _playbackSpeed = 1.0;
    _hasLoadedCaptions = false;
    notifyListeners();
  }

  void _disposePlayer() {
    final old = _player;
    _player = null;
    _ytWebFallback = null;
    _loadedMediaKey = null;
    _hasLoadedCaptions = false;
    if (old != null) {
      old.removeListener(_onPlayerTick);
      old.dispose();
    }
  }

  void _applyCurrentVolume() {
    final p = _player;
    if (p == null || !p.value.isInitialized) return;
    final effectiveVolume = isEffectivelyMuted ? 0.0 : _localVolume;
    if ((p.value.volume - effectiveVolume).abs() > 0.01) {
      p.setVolume(effectiveVolume);
    }
  }

  void _onPlayerTick() {
    final p = _player;
    if (p != null && p.value.hasError && _errorMessage == null) {
      _errorMessage = 'Stream failed to load or is offline.';
      _isLoading = false;
      notifyListeners();
      return;
    }
    if (hasListeners) {
      notifyListeners();
    }
  }

  void _ensureDriftSyncTimer() {
    if (_driftSyncTimer != null && _driftSyncTimer!.isActive) return;
    _driftSyncTimer = Timer.periodic(const Duration(seconds: 3), (_) {
      if (!_state.isActive || _player == null) {
        _driftSyncTimer?.cancel();
        _driftSyncTimer = null;
        return;
      }
      _syncPlaybackToState(forceResync: false);
    });
  }

  void _syncPlaybackToState({
    required bool forceResync,
    bool isExplicitSeek = false,
  }) {
    final p = _player;
    if (p == null || !p.value.isInitialized) return;

    _applyCurrentVolume();

    final playerDurMs = p.value.duration.inMilliseconds;
    final totalMs = playerDurMs > 0 ? playerDurMs : _state.durationMs;
    final effectiveIsLive = _state.isLive || _resolvedIsLive || totalMs <= 0;

    if (!effectiveIsLive) {
      int targetMs = _state.livePositionMs;
      if (totalMs > 0 && targetMs > totalMs) {
        targetMs = totalMs;
      }
      final currentMs = p.value.position.inMilliseconds;
      final isRemoteVod = _isRemoteProgressiveVod;
      final driftThresholdMs = isExplicitSeek
          ? 1200
          : (isRemoteVod
              ? (forceResync ? 6000 : 12000)
              : (forceResync ? 1500 : 2500));
      final isAtEnd = totalMs > 0 && targetMs >= totalMs - 400;

      final now = DateTime.now();
      final cooldownSec = isRemoteVod ? 12 : 4;
      final seekCooldownElapsed = _lastVodSeekAt == null ||
          now.difference(_lastVodSeekAt!).inSeconds >= cooldownSec;
      // Never interrupt an active buffer fill with an automatic drift seek,
      // otherwise large remote MP4/MKV VODs get stuck in an infinite seek loop.
      final canSeekNow = isExplicitSeek ||
          (!p.value.isBuffering && seekCooldownElapsed);

      final isNormalSpeed = (_playbackSpeed - 1.0).abs() < 0.01;
      if ((isExplicitSeek || isNormalSpeed) &&
          !_isDraggingSeek &&
          !_isSeeking &&
          canSeekNow &&
          (currentMs - targetMs).abs() > driftThresholdMs) {
        _isSeeking = true;
        _lastVodSeekAt = now;
        p.seekTo(Duration(milliseconds: targetMs)).whenComplete(() {
          _isSeeking = false;
        });
      }

      if (_state.isPlaying) {
        if (!isAtEnd && !p.value.isPlaying) {
          p.play();
        }
      } else {
        if (p.value.isPlaying) {
          p.pause();
        }
      }
    } else {
      // Live stream (HLS / M3U / YouTube Live):
      if (_state.isPlaying) {
        if (!p.value.isPlaying) {
          p.play();
        }
        // Smart live-edge catch-up ONLY for true live streams when playback
        // genuinely fell far behind (e.g. >35s drift after a stall, or >22s on
        // explicit resume). Never seek while buffering, and preserve ~10s of
        // buffered headroom so 6-8s IPTV HLS segments never stutter/rebuffer.
        final isTrueLiveStream = _state.isLive &&
            (totalMs <= 0 ||
                _state.sourceType == 'm3u_channel' ||
                _state.sourceType == 'hls');
        if (isTrueLiveStream &&
            !_isSeeking &&
            !_isDraggingSeek &&
            !p.value.isBuffering &&
            p.value.buffered.isNotEmpty) {
          final bufferedEndMs = p.value.buffered.last.end.inMilliseconds;
          final currentMs = p.value.position.inMilliseconds;
          final lagBehindLiveMs = bufferedEndMs - currentMs;
          final thresholdMs = forceResync ? 22000 : 35000;
          final now = DateTime.now();
          final cooldownElapsed = _lastLiveCatchupAt == null ||
              now.difference(_lastLiveCatchupAt!).inSeconds >= 25;

          if (lagBehindLiveMs > thresholdMs && (forceResync || cooldownElapsed)) {
            final targetMs = (bufferedEndMs - 10000).clamp(0, bufferedEndMs);
            if (targetMs > currentMs + 5000) {
              _lastLiveCatchupAt = now;
              _isSeeking = true;
              p.seekTo(Duration(milliseconds: targetMs)).whenComplete(() {
                _isSeeking = false;
              });
            }
          }
        }
      } else {
        if (p.value.isPlaying) {
          p.pause();
        }
      }
    }
  }

  Future<void> _loadMedia(VoiceRoomVideoState state) async {
    final gen = ++_loadGeneration;
    _driftSyncTimer?.cancel();
    _driftSyncTimer = null;
    _disposePlayer();
    _loadedMediaKey = state.mediaKey;
    _resolvedIsLive = state.isLive;
    _lastLiveCatchupAt = null;
    _lastVodSeekAt = null;
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      String playableUrl = state.url.trim();
      bool resolvedLive = state.isLive;

      if (state.isYoutube) {
        final resolved =
            await YouTubeService().getVideoStreamUrl(state.youtubeId);
        if (gen != _loadGeneration) return;
        if (resolved == null || resolved.url.isEmpty) {
          _activateYouTubeWebFallback(_state.isActive ? _state : state);
          return;
        }
        playableUrl = resolved.url;
        resolvedLive = resolved.isLive || _state.isLive;
      }

      final candidateUrls = <String>[
        if (playableUrl.isNotEmpty) playableUrl,
        for (final fb in state.fallbackUrls)
          if (fb.trim().isNotEmpty && fb.trim() != playableUrl) fb.trim(),
      ];

      if (candidateUrls.isEmpty) {
        if (state.embedUrl.isNotEmpty) {
          _activateEmbedWebFallback(_state.isActive ? _state : state);
          return;
        }
        _isLoading = false;
        _errorMessage = 'Invalid stream URL.';
        notifyListeners();
        return;
      }

      VideoPlayerController? player;
      Object? lastInitErr;
      for (final candidate in candidateUrls) {
        final attempt = VideoPlayerController.networkUrl(
          Uri.parse(candidate),
          httpHeaders: state.headers,
          videoPlayerOptions: VideoPlayerOptions(
            mixWithOthers: true,
            allowBackgroundPlayback: true,
          ),
        );
        try {
          await attempt.initialize();
          if (gen != _loadGeneration) {
            await attempt.dispose();
            return;
          }
          player = attempt;
          break;
        } catch (err) {
          lastInitErr = err;
          debugPrint('[VoiceRoomVideoPlayerService] Candidate failed ($candidate): $err');
          await attempt.dispose();
          if (gen != _loadGeneration) return;
        }
      }

      if (player == null) {
        throw lastInitErr ?? Exception('All stream candidates failed');
      }

      final playerDurMs = player.value.duration.inMilliseconds;
      final totalMs = playerDurMs > 0 ? playerDurMs : _state.durationMs;
      // Never misclassify a finite-duration VOD as live when room state says isLive=false.
      final effectiveResolvedLive =
          _state.isLive || (resolvedLive && totalMs <= 0);
      _resolvedIsLive = effectiveResolvedLive;
      final effectiveVolume = isEffectivelyMuted ? 0.0 : _localVolume;
      await player.setVolume(effectiveVolume);
      _playbackSpeed = 1.0;

      if (!effectiveResolvedLive) {
        final startMs = _state.livePositionMs;
        // For newly started remote MP4/MKV VODs, skip redundant initial seek so
        // ExoPlayer plays immediately from byte 0 without waiting for another Range round-trip.
        final minInitialSeekMs = _isRemoteProgressiveVod ? 15000 : 1000;
        if (startMs > minInitialSeekMs &&
            (totalMs <= 0 || startMs < totalMs - 500)) {
          _lastVodSeekAt = DateTime.now();
          await player.seekTo(Duration(milliseconds: startMs));
        } else if (totalMs > 0 && startMs >= totalMs - 500) {
          _lastVodSeekAt = DateTime.now();
          await player.seekTo(Duration(milliseconds: totalMs));
        }
      }

      if (_state.isPlaying) {
        final isAtEnd = !effectiveResolvedLive &&
            totalMs > 0 &&
            _state.livePositionMs >= totalMs - 400;
        if (!isAtEnd) {
          await player.play();
        }
      }

      player.addListener(_onPlayerTick);
      _player = player;
      _isLoading = false;
      _errorMessage = null;
      _ensureDriftSyncTimer();
      notifyListeners();

      if (state.subtitleUrl.isNotEmpty) {
        unawaited(_loadSubtitlesAsync(player, state, gen));
      }

      // ExoPlayer HLS VOD streams occasionally reset to 0:00 once the first
      // media segment decodes; recheck at 800ms & 2000ms and snap to live time.
      // Skip for progressive MP4/MKV relay VODs so initial buffering is never aborted.
      if (!effectiveResolvedLive && !_isRemoteProgressiveVod) {
        _postInitResyncTimer?.cancel();
        _postInitResyncTimer = Timer(const Duration(milliseconds: 800), () {
          if (gen != _loadGeneration || !_state.isActive) return;
          _syncPlaybackToState(forceResync: true);
        });
        _postInitResyncTimer2?.cancel();
        _postInitResyncTimer2 = Timer(const Duration(milliseconds: 2000), () {
          if (gen != _loadGeneration || !_state.isActive) return;
          _syncPlaybackToState(forceResync: true);
        });
      }
    } catch (e) {
      debugPrint('[VoiceRoomVideoPlayerService] Load error: $e');
      if (gen != _loadGeneration) return;
      if (state.isYoutube) {
        _activateYouTubeWebFallback(_state.isActive ? _state : state);
        return;
      }
      if (state.embedUrl.isNotEmpty) {
        _activateEmbedWebFallback(_state.isActive ? _state : state);
        return;
      }
      _isLoading = false;
      _errorMessage = 'Unable to play this stream. Check if link is online.';
      notifyListeners();
    }
  }

  Future<void> _loadSubtitlesAsync(
    VideoPlayerController player,
    VoiceRoomVideoState state,
    int gen,
  ) async {
    final primary = state.subtitleUrl.trim();
    if (primary.isEmpty) return;

    final subCandidates = <String>[primary];
    try {
      final subUri = Uri.parse(primary);
      for (final fb in state.fallbackUrls) {
        final fbUri = Uri.tryParse(fb);
        if (fbUri != null && fbUri.host.isNotEmpty && fbUri.host != subUri.host) {
          final alt = subUri
              .replace(scheme: fbUri.scheme, host: fbUri.host, port: fbUri.port)
              .toString();
          if (!subCandidates.contains(alt)) subCandidates.add(alt);
        }
      }
    } catch (_) {}

    for (final subUrl in subCandidates) {
      try {
        final resp = await http
            .get(Uri.parse(subUrl), headers: state.headers)
            .timeout(const Duration(seconds: 10));
        if (gen != _loadGeneration || _player != player) return;
        if (resp.statusCode == 200 && resp.bodyBytes.isNotEmpty) {
          var vttText = utf8.decode(resp.bodyBytes, allowMalformed: true);
          if (vttText.startsWith('\uFEFF')) {
            vttText = vttText.substring(1);
          }
          if (vttText.trim().isEmpty) continue;
          final captionFile = WebVTTCaptionFile(vttText);
          await player.setClosedCaptionFile(Future.value(captionFile));
          if (gen != _loadGeneration || _player != player) return;
          _hasLoadedCaptions = true;
          notifyListeners();
          return;
        }
      } catch (e) {
        debugPrint('[VoiceRoomVideoPlayerService] Subtitle fetch failed ($subUrl): $e');
      }
    }
  }

  void _activateEmbedWebFallback(VoiceRoomVideoState state) {
    final embedUrl = state.embedUrl.trim();
    if (embedUrl.isEmpty) return;
    final webCtrl = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(Colors.black)
      ..loadRequest(
        Uri.parse(embedUrl),
        headers: const {'Referer': 'https://hianime.fm/'},
      );
    _ytWebFallback = webCtrl;
    _isLoading = false;
    _errorMessage = null;
    notifyListeners();
  }

  void _activateYouTubeWebFallback(VoiceRoomVideoState state) {
    final startSec = state.isLive ? 0 : (state.livePositionMs ~/ 1000);
    final embedUrl =
        'https://www.youtube.com/embed/${state.youtubeId}?autoplay=1&playsinline=1&rel=0&modestbranding=1&start=$startSec';
    final webCtrl = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(Colors.black)
      ..loadRequest(
        Uri.parse(embedUrl),
        headers: const {'Referer': 'https://katsklub.co.uk/'},
      );
    _ytWebFallback = webCtrl;
    _isLoading = false;
    _errorMessage = null;
    notifyListeners();
  }

  void _reloadYouTubeWebFallbackAtLivePosition(VoiceRoomVideoState state) {
    final webCtrl = _ytWebFallback;
    if (webCtrl == null || !state.isYoutube) return;
    final startSec = state.isLive ? 0 : (state.livePositionMs ~/ 1000);
    final embedUrl =
        'https://www.youtube.com/embed/${state.youtubeId}?autoplay=1&playsinline=1&rel=0&modestbranding=1&start=$startSec';
    webCtrl.loadRequest(
      Uri.parse(embedUrl),
      headers: const {'Referer': 'https://katsklub.co.uk/'},
    );
  }
}
