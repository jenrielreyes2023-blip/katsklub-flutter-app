import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';

import 'normal_video_playback_session.dart';
import 'youtube_service.dart';

typedef YouTubeTrackUrlResolver = Future<String?> Function(
  String videoId, {
  bool forceRefresh,
});

class GlobalAudioQueueItem {
  const GlobalAudioQueueItem({
    required this.id,
    required this.src,
    required this.title,
    required this.artist,
    required this.artworkUrl,
    this.playlistId,
    this.trackId,
    this.source = 'playlist',
    this.youtubeVideoId,
  });

  final String id;
  final String src;
  final String title;
  final String artist;
  final String artworkUrl;
  final int? playlistId;
  final int? trackId;
  final String source;

  /// When set and [src] is empty, [GlobalAudioPlayerService] resolves the
  /// playable audio URL on-device in a background Isolate right before playing.
  final String? youtubeVideoId;

  bool get isLazyYouTube =>
      youtubeVideoId != null && youtubeVideoId!.trim().isNotEmpty;
}

class GlobalAudioPlayerService extends ChangeNotifier {
  static const Duration _autoHideDelay = Duration(seconds: 7);
  static const Duration _ytUrlCacheTtl = Duration(hours: 2);
  static GlobalAudioPlayerService? _instance;
  static GlobalAudioPlayerService get instance =>
      _instance ??= GlobalAudioPlayerService();

  static final Set<VoidCallback> _beforePlayHooks = <VoidCallback>{};

  static void addBeforePlayHook(VoidCallback hook) {
    _beforePlayHooks.add(hook);
  }

  static void removeBeforePlayHook(VoidCallback hook) {
    _beforePlayHooks.remove(hook);
  }

  /// Optional override for tests so on-demand YouTube track resolution can be
  /// mocked without hitting the network.
  @visibleForTesting
  static YouTubeTrackUrlResolver? youtubeResolverOverride;

  static final Map<String, ({String url, DateTime cachedAt})> _ytUrlCache = {};

  GlobalAudioPlayerService() {
    _instance = this;
    _currentIndexSubscription = _player.currentIndexStream.listen((value) {
      if (_queue.isEmpty || _isTrackByTrackMode) {
        return;
      }
      final nextIndex = value ?? -1;
      if (_currentIndex == nextIndex) {
        return;
      }
      _currentIndex = nextIndex;
      _syncAutoHideTimer();
      notifyListeners();
    });

    _playerStateSubscription = _player.playerStateStream.listen((state) {
      final nextPlaying = state.playing;
      final processingStateChanged = _processingState != state.processingState;
      _processingState = state.processingState;

      if (_isTrackByTrackMode &&
          processingStateChanged &&
          state.processingState == ProcessingState.completed &&
          !_isResolvingTrack &&
          _queue.isNotEmpty) {
        unawaited(_handleTrackByTrackCompleted());
      }

      if (_playing == nextPlaying && !processingStateChanged) {
        return;
      }
      _playing = nextPlaying;
      _syncAutoHideTimer();
      notifyListeners();
    });

    _durationSubscription = _player.durationStream.listen((value) {
      final nextDuration = value ?? Duration.zero;
      if (_duration == nextDuration) {
        return;
      }
      _duration = nextDuration;
      _syncAutoHideTimer();
      notifyListeners();
    });

    // Position ticks (~5x/sec) update ONLY positionNotifier so full screens
    // and the floating mini-player do NOT rebuild on every tick.
    _positionSubscription = _player.positionStream.listen((value) {
      if (_queue.isEmpty) {
        return;
      }
      if (positionNotifier.value != value) {
        positionNotifier.value = value;
      }
    });
  }

  final AudioPlayer _player = AudioPlayer(
    handleInterruptions: false,
    handleAudioSessionActivation: false,
  );

  /// Emits playback position ticks without triggering [ChangeNotifier]
  /// rebuilds across the widget tree. Progress bars should listen to this.
  final ValueNotifier<Duration> positionNotifier =
      ValueNotifier<Duration>(Duration.zero);

  late final StreamSubscription<int?> _currentIndexSubscription;
  late final StreamSubscription<PlayerState> _playerStateSubscription;
  late final StreamSubscription<Duration?> _durationSubscription;
  late final StreamSubscription<Duration> _positionSubscription;
  Timer? _autoHideTimer;

  List<GlobalAudioQueueItem> _queue = const <GlobalAudioQueueItem>[];
  int _currentIndex = -1;
  Duration _duration = Duration.zero;
  bool _playing = false;
  bool _hidden = false;
  bool _isResolvingTrack = false;
  bool _isTrackByTrackMode = false;
  bool _shuffleEnabled = false;
  LoopMode _loopMode = LoopMode.off;
  String? _lastError;
  int _loadGeneration = 0;
  final math.Random _random = math.Random();

  ProcessingState _processingState = ProcessingState.idle;

  bool _isVoiceRoomMode = false;
  bool get isVoiceRoomMode => _isVoiceRoomMode;

  Stream<PlayerState> get playerStateStream => _player.playerStateStream;
  Stream<Duration?> get durationStream => _player.durationStream;
  Stream<Duration> get positionStream => _player.positionStream;
  AudioPlayer get rawPlayer => _player;

  List<GlobalAudioQueueItem> get queue => _queue;
  int get currentIndex => _currentIndex;
  Duration get currentTime => positionNotifier.value;
  Duration get duration => _duration;
  bool get playing => _playing;
  bool get isResolvingTrack => _isResolvingTrack;
  bool get isBuffering =>
      _isResolvingTrack ||
      _processingState == ProcessingState.loading ||
      _processingState == ProcessingState.buffering;
  bool get hidden => _hidden;
  bool get shuffleEnabled => _shuffleEnabled;
  LoopMode get loopMode => _loopMode;
  String? get lastError => _lastError;
  bool get hasTrack => currentTrack != null;
  bool get hasPrevious {
    if (_queue.isEmpty || _currentIndex < 0) return false;
    if (_loopMode == LoopMode.all && _queue.length > 1) return true;
    return _currentIndex > 0;
  }

  bool get hasNext {
    if (_queue.isEmpty || _currentIndex < 0) return false;
    if (_loopMode == LoopMode.all && _queue.length > 1) return true;
    if (_shuffleEnabled && _queue.length > 1) return true;
    return _currentIndex < _queue.length - 1;
  }

  GlobalAudioQueueItem? get currentTrack {
    if (_currentIndex < 0 || _currentIndex >= _queue.length) {
      return null;
    }
    return _queue[_currentIndex];
  }

  double get progress {
    final total = _duration.inMilliseconds;
    if (total <= 0) {
      return 0;
    }
    return (positionNotifier.value.inMilliseconds / total)
        .clamp(0, 1)
        .toDouble();
  }

  bool queueMatches(List<GlobalAudioQueueItem> other) {
    if (_queue.length != other.length) {
      return false;
    }
    for (var i = 0; i < other.length; i++) {
      if (_queue[i].id != other[i].id) {
        return false;
      }
    }
    return true;
  }

  void _silenceOtherAudioSources() {
    unawaited(normalVideoPlaybackSession.pause());
    for (final hook in List<VoidCallback>.from(_beforePlayHooks)) {
      try {
        hook();
      } catch (_) {}
    }
  }

  Future<String?> _resolveYouTubeTrackUrl(
    String videoId, {
    bool forceRefresh = false,
  }) async {
    final override = youtubeResolverOverride;
    if (override != null) {
      return override(videoId, forceRefresh: forceRefresh);
    }

    if (!forceRefresh) {
      final cached = _ytUrlCache[videoId];
      if (cached != null &&
          DateTime.now().difference(cached.cachedAt) < _ytUrlCacheTtl) {
        return cached.url;
      }
    } else {
      _ytUrlCache.remove(videoId);
    }

    final url = await extractYoutubeAudioUrlBackground(videoId);
    if (url != null && url.isNotEmpty) {
      _ytUrlCache[videoId] = (url: url, cachedAt: DateTime.now());
    }
    return url;
  }

  Future<void> setPlaylist(
    List<GlobalAudioQueueItem> nextQueue, {
    int startIndex = 0,
    bool autoPlay = true,
  }) async {
    _isVoiceRoomMode = false;
    _lastError = null;
    if (nextQueue.isEmpty) {
      await clearPlayer();
      return;
    }

    if (autoPlay) {
      _silenceOtherAudioSources();
    }

    final boundedIndex = startIndex.clamp(0, nextQueue.length - 1);
    final hasLazyYouTube = nextQueue.any(
      (item) => item.isLazyYouTube && item.src.trim().isEmpty,
    );

    _queue = List<GlobalAudioQueueItem>.unmodifiable(nextQueue);
    _currentIndex = boundedIndex;
    positionNotifier.value = Duration.zero;
    _duration = Duration.zero;
    _hidden = false;
    _isTrackByTrackMode = hasLazyYouTube;
    _syncAutoHideTimer();
    notifyListeners();

    if (hasLazyYouTube) {
      await _loadAndPlaySingleTrack(boundedIndex, autoPlay: autoPlay);
      return;
    }

    final generation = ++_loadGeneration;
    final source = ConcatenatingAudioSource(
      useLazyPreparation: true,
      children: nextQueue
          .map(
            (item) => AudioSource.uri(
              Uri.parse(item.src),
            ),
          )
          .toList(growable: false),
    );

    try {
      await _player.setAudioSource(
        source,
        initialIndex: boundedIndex,
        initialPosition: Duration.zero,
      );
      if (generation != _loadGeneration) return;

      await _player.setLoopMode(_loopMode);
      await _player.setShuffleModeEnabled(_shuffleEnabled);
      if (_shuffleEnabled) {
        await _player.shuffle();
      }

      if (autoPlay) {
        await _player.play();
      } else {
        await _player.pause();
      }
    } catch (e) {
      debugPrint('GlobalAudioPlayer setAudioSource failed: $e');
      if (generation != _loadGeneration) return;
      _queue = const <GlobalAudioQueueItem>[];
      _currentIndex = -1;
      positionNotifier.value = Duration.zero;
      _duration = Duration.zero;
      _playing = false;
      _processingState = ProcessingState.idle;
      _lastError = 'Unable to play audio stream.';
      notifyListeners();
      rethrow;
    }
    _syncAutoHideTimer();
  }

  Future<void> _loadAndPlaySingleTrack(
    int index, {
    bool autoPlay = true,
  }) async {
    if (_queue.isEmpty || index < 0 || index >= _queue.length) {
      return;
    }

    final generation = ++_loadGeneration;
    final item = _queue[index];

    _currentIndex = index;
    positionNotifier.value = Duration.zero;
    _duration = Duration.zero;
    _hidden = false;
    _lastError = null;
    _isResolvingTrack = item.isLazyYouTube && item.src.trim().isEmpty;
    notifyListeners();

    String? resolvedUrl = item.src.trim();
    if (resolvedUrl.isEmpty && item.isLazyYouTube) {
      resolvedUrl = await _resolveYouTubeTrackUrl(item.youtubeVideoId!.trim());
      if (generation != _loadGeneration) return;
    }

    if (resolvedUrl == null || resolvedUrl.isEmpty) {
      _isResolvingTrack = false;
      _playing = false;
      _processingState = ProcessingState.idle;
      _lastError = 'Could not load audio for "${item.title}".';
      notifyListeners();
      return;
    }

    _isResolvingTrack = false;
    notifyListeners();

    Future<void> startUrl(String url) async {
      await _player.setAudioSource(
        AudioSource.uri(Uri.parse(url)),
        initialPosition: Duration.zero,
      );
      if (generation != _loadGeneration) return;
      await _player.setLoopMode(
        _loopMode == LoopMode.one ? LoopMode.one : LoopMode.off,
      );
      if (autoPlay) {
        await _player.play();
      } else {
        await _player.pause();
      }
    }

    try {
      await startUrl(resolvedUrl);
    } catch (e) {
      if (generation != _loadGeneration) return;
      // Retry once with a fresh YouTube URL if the cached one expired.
      if (item.isLazyYouTube) {
        _isResolvingTrack = true;
        notifyListeners();
        final freshUrl = await _resolveYouTubeTrackUrl(
          item.youtubeVideoId!.trim(),
          forceRefresh: true,
        );
        if (generation != _loadGeneration) return;
        _isResolvingTrack = false;
        if (freshUrl != null && freshUrl.isNotEmpty) {
          try {
            await startUrl(freshUrl);
            _syncAutoHideTimer();
            return;
          } catch (retryErr) {
            debugPrint('GlobalAudioPlayer YouTube retry failed: $retryErr');
          }
        }
      }
      debugPrint('GlobalAudioPlayer single-track load failed: $e');
      _playing = false;
      _processingState = ProcessingState.idle;
      _lastError = 'Unable to play "${item.title}".';
      notifyListeners();
      return;
    }

    _syncAutoHideTimer();
  }

  Future<void> _handleTrackByTrackCompleted() async {
    if (_queue.isEmpty) return;
    if (_loopMode == LoopMode.one) {
      await _player.seek(Duration.zero);
      await _player.play();
      return;
    }
    final next = _nextIndexForStep(1);
    if (next != null) {
      await _loadAndPlaySingleTrack(next, autoPlay: true);
    }
  }

  int? _nextIndexForStep(int step) {
    if (_queue.isEmpty || _currentIndex < 0) return null;
    if (_queue.length == 1) {
      return _loopMode == LoopMode.all ? 0 : null;
    }
    if (_shuffleEnabled && step > 0) {
      var candidate = _random.nextInt(_queue.length);
      if (candidate == _currentIndex) {
        candidate = (candidate + 1) % _queue.length;
      }
      return candidate;
    }
    final target = _currentIndex + step;
    if (target >= 0 && target < _queue.length) {
      return target;
    }
    if (_loopMode == LoopMode.all) {
      return (target % _queue.length + _queue.length) % _queue.length;
    }
    return null;
  }

  Future<void> playTrack(int index) async {
    if (_queue.isEmpty || index < 0 || index >= _queue.length) {
      return;
    }

    _silenceOtherAudioSources();

    if (_isTrackByTrackMode) {
      await _loadAndPlaySingleTrack(index, autoPlay: true);
      return;
    }

    _currentIndex = index;
    positionNotifier.value = Duration.zero;
    _duration = Duration.zero;
    _hidden = false;
    _lastError = null;
    _syncAutoHideTimer();
    notifyListeners();

    await _player.seek(Duration.zero, index: index);
    await _player.play();
    _syncAutoHideTimer();
  }

  Future<void> playRelative(int step) async {
    if (_queue.isEmpty || _currentIndex < 0) return;

    if (!_isTrackByTrackMode && _shuffleEnabled) {
      if (step > 0 && _player.hasNext) {
        await _player.seekToNext();
        await _player.play();
        return;
      }
      if (step < 0 && _player.hasPrevious) {
        await _player.seekToPrevious();
        await _player.play();
        return;
      }
    }

    final nextIndex = _nextIndexForStep(step);
    if (nextIndex == null) {
      return;
    }
    await playTrack(nextIndex);
  }

  Future<void> toggleShuffle() async {
    _shuffleEnabled = !_shuffleEnabled;
    if (!_isTrackByTrackMode) {
      try {
        await _player.setShuffleModeEnabled(_shuffleEnabled);
        if (_shuffleEnabled) {
          await _player.shuffle();
        }
      } catch (_) {}
    }
    notifyListeners();
  }

  Future<void> cycleLoopMode() async {
    switch (_loopMode) {
      case LoopMode.off:
        _loopMode = LoopMode.all;
        break;
      case LoopMode.all:
        _loopMode = LoopMode.one;
        break;
      case LoopMode.one:
        _loopMode = LoopMode.off;
        break;
    }
    try {
      await _player.setLoopMode(
        _isTrackByTrackMode
            ? (_loopMode == LoopMode.one ? LoopMode.one : LoopMode.off)
            : _loopMode,
      );
    } catch (_) {}
    notifyListeners();
  }

  Future<void> setPlaying(bool nextPlaying) async {
    if (_queue.isEmpty) {
      return;
    }

    if (nextPlaying) {
      _silenceOtherAudioSources();
      _hidden = false;
      _lastError = null;
      if (_player.processingState == ProcessingState.completed &&
          _currentIndex >= 0) {
        await _player.seek(
          Duration.zero,
          index: _isTrackByTrackMode ? null : _currentIndex,
        );
      }
      await _player.play();
    } else {
      await _player.pause();
    }
    _syncAutoHideTimer();
  }

  Future<void> togglePlaying() async {
    await setPlaying(!_playing);
  }

  Future<void> seek(Duration position) async {
    if (_queue.isEmpty) {
      return;
    }
    final safePosition = position < Duration.zero ? Duration.zero : position;
    positionNotifier.value = safePosition;
    await _player.seek(safePosition);
  }

  Future<void> clearPlayer() async {
    _loadGeneration++;
    _isVoiceRoomMode = false;
    _isTrackByTrackMode = false;
    _isResolvingTrack = false;
    _lastError = null;
    _cancelAutoHideTimer();
    _queue = const <GlobalAudioQueueItem>[];
    _currentIndex = -1;
    positionNotifier.value = Duration.zero;
    _duration = Duration.zero;
    _playing = false;
    _hidden = false;
    _processingState = ProcessingState.idle;
    try {
      await _player.stop();
    } catch (_) {}
    notifyListeners();
  }

  /// Dedicated playback method for KatsKlub Voice Room CDN tracks.
  ///
  /// Reuses the singleton [AudioPlayer] for local room music monitoring.
  /// The VoiceRoomForegroundService keeps the Android process alive quietly
  /// in the background without media session controls.
  Future<void> playVoiceRoomTrack({
    required String id,
    required String title,
    required String artist,
    required String artworkUrl,
    required String streamUrl,
    double volume = 0.85,
  }) async {
    _loadGeneration++;
    _cancelAutoHideTimer();
    _isTrackByTrackMode = false;
    _isResolvingTrack = false;
    _lastError = null;

    _isVoiceRoomMode = true;
    _hidden = true; // Never show floating disc mini player in Voice Room mode

    final queueItem = GlobalAudioQueueItem(
      id: id,
      src: streamUrl,
      title: title.isNotEmpty ? title : 'Unknown Track',
      artist: artist.isNotEmpty ? artist : 'KatsKlub Voice Room',
      artworkUrl: artworkUrl,
      source: 'voice_room',
    );

    _queue = List<GlobalAudioQueueItem>.unmodifiable([queueItem]);
    _currentIndex = 0;
    positionNotifier.value = Duration.zero;
    _duration = Duration.zero;
    _playing = true;
    _processingState = ProcessingState.loading;
    notifyListeners();

    final source = AudioSource.uri(
      Uri.parse(streamUrl),
    );

    try {
      // preload: false enables immediate non-blocking start in native ExoPlayer
      await _player.setAudioSource(
        source,
        preload: false,
        initialPosition: Duration.zero,
      );
      await _player.setVolume(volume.clamp(0.0, 1.0));
      await _player.setLoopMode(LoopMode.off);
      await _player.play();
    } catch (e) {
      debugPrint('[GlobalAudioPlayerService] playVoiceRoomTrack error: $e');
      rethrow;
    }
  }

  Future<void> stopVoiceRoomMusic() async {
    if (!_isVoiceRoomMode) return;
    _isVoiceRoomMode = false;
    await clearPlayer();
  }

  Future<void> setVolume(double volume) async {
    try {
      await _player.setVolume(volume.clamp(0.0, 1.0));
    } catch (_) {}
  }

  void _syncAutoHideTimer() {
    if (_queue.isEmpty) {
      _cancelAutoHideTimer();
      return;
    }

    final isLoadingPlayback = _isResolvingTrack ||
        _processingState == ProcessingState.loading ||
        _processingState == ProcessingState.buffering;
    final isActivelyPlaying = _playing &&
        (isLoadingPlayback ||
            _processingState == ProcessingState.ready ||
            positionNotifier.value > Duration.zero ||
            _duration > Duration.zero);

    if (isActivelyPlaying) {
      _hidden = false;
      _cancelAutoHideTimer();
      return;
    }

    _autoHideTimer ??= Timer(_autoHideDelay, () {
      _autoHideTimer = null;
      if (_queue.isEmpty || _playing) {
        return;
      }
      _hidden = true;
      notifyListeners();
    });
  }

  void _cancelAutoHideTimer() {
    _autoHideTimer?.cancel();
    _autoHideTimer = null;
  }

  @override
  void dispose() {
    _cancelAutoHideTimer();
    _currentIndexSubscription.cancel();
    _playerStateSubscription.cancel();
    _durationSubscription.cancel();
    _positionSubscription.cancel();
    positionNotifier.dispose();
    unawaited(_player.dispose());
    super.dispose();
  }
}
