import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:video_player/video_player.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import 'global_audio_player_service.dart';
import 'normal_video_playback_session.dart';

typedef YouTubeVideoControllerFactory = VideoPlayerController Function(
  String streamUrl,
);

/// Singleton playback coordinator for inline YouTube videos in feeds & post detail.
///
/// Guarantees at most ONE native `VideoPlayerController` exists for inline YouTube
/// playback at any time, preventing codec/memory leaks on low-end devices and
/// automatically pausing conflicting feed videos or global audio playback.
final YouTubeInlinePlaybackSession youtubeInlinePlaybackSession =
    YouTubeInlinePlaybackSession();

class YouTubeInlinePlaybackSession extends ChangeNotifier {
  YouTubeInlinePlaybackSession() {
    normalVideoPlaybackSession.addListener(_onNormalVideoChanged);
  }

  String? _activeCardKey;
  String? _activeVideoId;
  String? _activeStreamUrl;
  VideoPlayerController? _controller;
  bool _isInitializing = false;
  bool _isMuted = false;
  bool _lastNotifiedInitialized = false;
  bool _lastNotifiedPlaying = false;
  bool _lastNotifiedBuffering = false;
  int _generation = 0;

  @visibleForTesting
  YouTubeVideoControllerFactory? controllerFactoryOverride;

  String? get activeCardKey => _activeCardKey;
  String? get activeVideoId => _activeVideoId;
  String? get activeStreamUrl => _activeStreamUrl;
  VideoPlayerController? get controller => _controller;
  bool get isInitializing => _isInitializing;
  bool get isInitialized => _controller?.value.isInitialized == true;
  bool get isPlaying => _controller?.value.isPlaying == true;
  bool get isBuffering => _controller?.value.isBuffering == true;
  bool get isMuted => _isMuted;
  Duration get position => _controller?.value.position ?? Duration.zero;
  Duration get duration => _controller?.value.duration ?? Duration.zero;

  bool isActiveCard(String cardKey) =>
      _activeCardKey != null && _activeCardKey == cardKey;

  void _onNormalVideoChanged() {
    if (normalVideoPlaybackSession.isPlaying && isPlaying) {
      unawaited(pause());
    }
  }

  /// Starts playing [streamUrl] inline for [cardKey] / [videoId].
  /// Returns `true` if initialization and playback succeeded, `false` otherwise.
  Future<bool> playStream({
    required String cardKey,
    required String videoId,
    required String streamUrl,
    Duration startAt = Duration.zero,
    bool? muted,
    GlobalAudioPlayerService? audioPlayer,
  }) async {
    final cleanUrl = streamUrl.trim();
    if (cleanUrl.isEmpty) return false;

    final targetMuted = muted ?? _isMuted;

    // Pause any competing feed video or background audio before starting
    if (normalVideoPlaybackSession.isPlaying) {
      unawaited(normalVideoPlaybackSession.pause());
    }
    final activeAudio = audioPlayer ?? GlobalAudioPlayerService.instance;
    if (activeAudio.playing) {
      unawaited(activeAudio.setPlaying(false));
    }

    // Reuse initialized controller if same card & same stream URL
    if (_activeCardKey == cardKey &&
        _activeStreamUrl == cleanUrl &&
        _controller != null &&
        _controller!.value.isInitialized) {
      _isMuted = targetMuted;
      try {
        await _controller!.setVolume(_isMuted ? 0.0 : 1.0);
        if (startAt > Duration.zero) {
          await _controller!.seekTo(startAt);
        }
        await _controller!.play();
        notifyListeners();
        return true;
      } catch (_) {
        // Fall through to recreate controller
      }
    }

    await _disposeControllerOnly();

    final gen = ++_generation;
    _activeCardKey = cardKey;
    _activeVideoId = videoId;
    _activeStreamUrl = cleanUrl;
    _isMuted = targetMuted;
    _isInitializing = true;
    _lastNotifiedInitialized = false;
    _lastNotifiedPlaying = false;
    _lastNotifiedBuffering = false;
    notifyListeners();

    final controller = controllerFactoryOverride != null
        ? controllerFactoryOverride!(cleanUrl)
        : VideoPlayerController.networkUrl(Uri.parse(cleanUrl));
    _controller = controller;
    controller.addListener(_handleControllerChanged);

    try {
      await controller.initialize();
      if (gen != _generation || _controller != controller) {
        return false;
      }
      await controller.setLooping(false);
      await controller.setVolume(_isMuted ? 0.0 : 1.0);
      if (startAt > Duration.zero) {
        await controller.seekTo(startAt);
      }
      _isInitializing = false;
      await controller.play();
      notifyListeners();
      return true;
    } catch (e) {
      debugPrint('[YouTubeInlineSession] failed to init $videoId: $e');
      if (gen == _generation && _controller == controller) {
        await clear();
      }
      return false;
    }
  }

  Future<void> togglePlayPause({GlobalAudioPlayerService? audioPlayer}) async {
    final c = _controller;
    if (c == null || !c.value.isInitialized) return;
    if (c.value.isPlaying) {
      await c.pause();
    } else {
      if (normalVideoPlaybackSession.isPlaying) {
        unawaited(normalVideoPlaybackSession.pause());
      }
      final activeAudio = audioPlayer ?? GlobalAudioPlayerService.instance;
      if (activeAudio.playing) {
        unawaited(activeAudio.setPlaying(false));
      }
      // If video reached the end, restart from beginning on Play tap
      final dur = c.value.duration;
      if (dur > Duration.zero &&
          c.value.position >= dur - const Duration(milliseconds: 300)) {
        await c.seekTo(Duration.zero);
      }
      await c.play();
    }
    notifyListeners();
  }

  Future<void> pause() async {
    final c = _controller;
    if (c == null || !c.value.isInitialized) return;
    if (c.value.isPlaying) {
      await c.pause();
      notifyListeners();
    }
  }

  Future<void> pauseIfCard(String cardKey) async {
    if (!isActiveCard(cardKey)) return;
    await pause();
  }

  Future<void> setMuted(bool muted) async {
    _isMuted = muted;
    final c = _controller;
    if (c != null && c.value.isInitialized) {
      await c.setVolume(_isMuted ? 0.0 : 1.0);
    }
    notifyListeners();
  }

  Future<void> toggleMute() => setMuted(!_isMuted);

  Future<void> seekTo(Duration target) async {
    final c = _controller;
    if (c == null || !c.value.isInitialized) return;
    await c.seekTo(target);
    notifyListeners();
  }

  Future<void> clearIfCard(String cardKey) async {
    if (!isActiveCard(cardKey)) return;
    await clear();
  }

  Future<void> clear() async {
    await _disposeControllerOnly();
    _activeCardKey = null;
    _activeVideoId = null;
    _activeStreamUrl = null;
    _isInitializing = false;
    _lastNotifiedInitialized = false;
    _lastNotifiedPlaying = false;
    _lastNotifiedBuffering = false;
    notifyListeners();
  }

  Future<void> _disposeControllerOnly() async {
    final c = _controller;
    _controller = null;
    _isInitializing = false;
    _generation++;

    WakelockPlus.disable().catchError((_) {});

    if (c != null) {
      c.removeListener(_handleControllerChanged);
      try {
        await c.dispose();
      } catch (_) {}
    }
  }

  void _handleControllerChanged() {
    final c = _controller;
    final initialized = c?.value.isInitialized == true;
    final playing = c?.value.isPlaying == true;
    final buffering = c?.value.isBuffering == true;

    if (playing != _lastNotifiedPlaying) {
      if (playing) {
        WakelockPlus.enable().catchError((_) {});
      } else {
        WakelockPlus.disable().catchError((_) {});
      }
    }

    if (initialized == _lastNotifiedInitialized &&
        playing == _lastNotifiedPlaying &&
        buffering == _lastNotifiedBuffering) {
      return;
    }

    _lastNotifiedInitialized = initialized;
    _lastNotifiedPlaying = playing;
    _lastNotifiedBuffering = buffering;
    notifyListeners();
  }
}
