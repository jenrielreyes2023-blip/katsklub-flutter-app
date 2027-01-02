import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:just_audio/just_audio.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/couple_heart.dart';
import '../models/user.dart';
import '../models/voice_room.dart';
import '../config/api_config.dart';
import 'auth_service.dart';
import 'feed_service.dart';
import 'package:zego_express_engine/zego_express_engine.dart';
import 'zego_voice_service.dart';
import 'gift_jackpot_haptic.dart';
import 'global_audio_player_service.dart';
import 'voice_room_foreground_service.dart';
import 'voice_room_music_service.dart';
import 'voice_room_video_player_service.dart';
import 'youtube_service.dart';
import '../models/voice_room_music_track.dart';
import '../models/voice_room_video_state.dart';
import '../widgets/voice_room_gift_scenes.dart';
import '../widgets/voice_room_gift_sheet.dart';
import 'wallet_service.dart';

/// A gift shown right away, and what to take back if the server does not accept it.
class _PendingGift {
  _PendingGift({
    required this.sender,
    required this.playToken,
    required this.guardPoints,
    required this.messageId,
    required this.timeout,
  });

  final VoiceRoomUser sender;
  final int playToken;
  final String? messageId;
  final Timer timeout;

  /// Points added to the guard list ahead of the server; 0 once its own list arrived.
  int guardPoints;
}

enum VoiceRoomMusicLoopMode {
  listLoop,
  repeatOne,
  shuffle,
}

/// Builds the local-playback audio source for voice-room music.
@visibleForTesting
AudioSource buildVoiceRoomAudioSource({
  required Uri uri,
  Map<String, String>? headers,
  required String id,
  required String title,
  required String artist,
  required String artworkUrl,
}) {
  return AudioSource.uri(
    uri,
    headers: headers,
  );
}

/// Runs one stage of voice-room music startup with a timeout so a lost
/// platform response can never hang playback startup (and its loading UI)
/// forever. Logs breadcrumbs to pinpoint slow stages in logcat.
@visibleForTesting
Future<T> runMusicStage<T>(
  String stage,
  Future<T> Function() action, {
  Duration timeout = const Duration(seconds: 10),
}) async {
  debugPrint('[VoiceRoomController] stage start: $stage');
  try {
    final result = await action().timeout(timeout);
    debugPrint('[VoiceRoomController] stage done: $stage');
    return result;
  } catch (e) {
    debugPrint('[VoiceRoomController] stage failed: $stage ($e)');
    rethrow;
  }
}

/// Global Singleton Controller for active Voice Room state, Socket.io signaling, and UI overlays.
class VoiceRoomController extends ChangeNotifier {
  factory VoiceRoomController() => _instance;
  VoiceRoomController._internal() {
    VoiceRoomVideoPlayerService().onRequestServerSync = requestRoomVideoSync;
  }
  static final VoiceRoomController _instance = VoiceRoomController._internal();

  /// Optional hooks to silence other audio sources (profile music, media players, etc.)
  static final List<VoidCallback> _silenceAudioHooks = [];

  /// Callback registered by the active UI overlay to restore VoiceRoomScreen
  static VoidCallback? onOpenActiveRoom;

  /// Restores active room to full screen
  static void openActiveRoom() {
    final controller = VoiceRoomController();
    if (controller.currentRoom == null) return;
    controller.maximize();
    onOpenActiveRoom?.call();
  }

  static void addSilenceAudioHook(VoidCallback hook) {
    if (!_silenceAudioHooks.contains(hook)) {
      _silenceAudioHooks.add(hook);
    }
  }

  static void removeSilenceAudioHook(VoidCallback hook) {
    _silenceAudioHooks.remove(hook);
  }

  static void silenceExternalAudio() {
    try {
      GlobalAudioPlayerService.instance.setPlaying(false);
    } catch (_) {}
    for (final hook in List<VoidCallback>.from(_silenceAudioHooks)) {
      try {
        hook();
      } catch (e) {
        debugPrint('[VoiceRoomController] silenceExternalAudio error: $e');
      }
    }
  }

  VoiceRoom? _currentRoom;
  User? _currentUser;
  bool _isMinimized = false;
  int? _mySeatIndex;
  final ValueNotifier<Map<int, ({String id, String emoji})>>
      seatReactionsNotifier =
      ValueNotifier<Map<int, ({String id, String emoji})>>(const {});
  final Map<int, Timer> _seatReactionTimers = <int, Timer>{};
  int _seatReactionSeq = 0;
  DateTime? _lastSeatReactionAt;
  static const Duration _seatReactionCooldown = Duration(milliseconds: 2500);
  bool _isMuted = false;
  bool _isHostMuted = false;
  bool _isSpeakerMuted = false;
  bool _preferredMicMuted = false;
  bool _preferredSpeakerMuted = false;
  double _hostSoundLevel = 0.0;
  /// Dedicated tick notifier for 200ms Zego sound levels so only seat widgets rebuild (not the full 5k-line VoiceRoomScreen).
  final ValueNotifier<int> soundLevelTick = ValueNotifier<int>(0);
  final CoupleHeartEntranceTracker coupleHeartEntranceTracker =
      CoupleHeartEntranceTracker();
  void Function(dynamic)? _onSocketConnect;
  Timer? _flirtClearTimer;
  Timer? _chatRateLimitTimer;
  DateTime? _chatRateLimitUntil;
  final ValueNotifier<bool> isChatRateLimited = ValueNotifier<bool>(false);
  String? _lastChatErrorMessage;
  int _chatErrorToken = 0;

  /// Goes up whenever a room is entered or left, so slow work started for an earlier visit can
  /// tell that it no longer counts.
  int _visit = 0;
  ({int roomId, Future<bool> done})? _entering;

  /// Raised when the user is taken out of a room they did not choose to leave
  /// (refused, blocked, or the room closed), so the UI can close.
  int _forcedExitToken = 0;

  /// Something the user has to know even when the room screen is not open (yet).
  int _noticeToken = 0;
  String _noticeMessage = '';
  int? _dissolvingRoomId;

  /// PINs entered in this app session, sent again when the connection drops so
  /// a locked room does not shut out someone who already entered its PIN.
  final Map<int, String> _verifiedPins = <int, String>{};
  DateTime? _lastRejoinAt;

  final List<VoiceRoomMessage> _messages = [];
  int _messagesVersion = 0;
  List<VoiceRoomUser> _audienceMembers = [];
  final Map<String, DateTime> _recentJoinTimestamps = {};
  VoiceRoomGift? _activePlayingGift;
  VoiceRoomUser? _activeGiftSender;
  VoiceRoomUser? _activeGiftReceiver;
  int _giftPlayToken = 0;
  int _activeGiftComboCount = 0;
  Timer? _giftClearTimer;
  int _giftJackpotCoins = 0;
  int _giftJackpotToken = 0;
  Timer? _giftJackpotTimer;
  VoiceRoomGift? _comboGift;
  VoiceRoomUser? _comboReceiver;
  int _comboSessionToken = 0;
  double _comboRemainingCoins = 0.0;
  Timer? _comboButtonTimer;

  /// Gifts already shown but not answered by the server yet, by the id sent with them.
  final Map<String, _PendingGift> _pendingGifts = <String, _PendingGift>{};
  int? _undoneGiftToken;
  bool _coinsOutOfSync = false;
  static const Duration _giftAnswerTimeout = Duration(seconds: 15);

  Timer? _audioRetryTimer;
  static const List<Duration> _audioRetryDelays = [
    Duration(seconds: 3),
    Duration(seconds: 8),
    Duration(seconds: 20),
    Duration(seconds: 45),
  ];
  int _flirtEventToken = 0;
  VoiceRoomUser? _activeFlirtSender;
  VoiceRoomUser? _activeFlirtReceiver;
  bool _isMusicEnabled = false;
  bool _isMusicPillVisible = true;
  StreamSubscription<PlayerState>? _roomMusicPlayerStateSub;
  StreamSubscription<Duration?>? _roomMusicPlayerDurationSub;
  VoiceRoomMusicTrack? _roomCdnTrack;
  Duration? _roomMusicCurrentDuration;
  bool _isRoomMusicPlaying = false;
  bool _isRoomMusicLoading = false;
  double _roomMusicVolume = 0.85;
  bool _localPlaybackActive = false;
  int? _musicBroadcasterId;
  String? _currentPlayingTrackId;
  int _musicLoadGeneration = 0;
  int _syncedMusicPositionMs = 0;
  int _syncedMusicDurationMs = 0;
  DateTime? _syncedMusicReceivedAt;
  Timer? _hostMusicSyncTimer;
  VoiceRoomMusicLoopMode _musicLoopMode = VoiceRoomMusicLoopMode.listLoop;
  VoiceRoomVideoState _videoState = VoiceRoomVideoState.empty;

  VoiceRoom? get currentRoom => _currentRoom;
  VoiceRoomVideoState get videoState => _videoState;
  bool get isVideoMode =>
      (_currentRoom?.roomMode ?? '').trim().toLowerCase() == 'video';
  String? get lastChatErrorMessage => _lastChatErrorMessage;
  int get chatErrorToken => _chatErrorToken;
  int get forcedExitToken => _forcedExitToken;
  int get noticeToken => _noticeToken;
  String get noticeMessage => _noticeMessage;

  /// The [giftPlayToken] of the last gift that turned out not to be sent.
  int? get undoneGiftToken => _undoneGiftToken;
  bool get isChatSendLocked =>
      _chatRateLimitUntil != null && DateTime.now().isBefore(_chatRateLimitUntil!);

  void _showNotice(String message) {
    _noticeMessage = message;
    _noticeToken++;
    notifyListeners();
  }

  void triggerChatErrorToast(String message) {
    final trimmed = message.trim();
    if (trimmed.isEmpty) return;
    _lastChatErrorMessage = trimmed;
    _chatErrorToken++;
    notifyListeners();
  }

  void _startChatRateLimitLock() {
    _chatRateLimitTimer?.cancel();
    _chatRateLimitUntil = DateTime.now().add(const Duration(seconds: 5));
    isChatRateLimited.value = true;
    _chatRateLimitTimer = Timer(const Duration(seconds: 5), () {
      _chatRateLimitUntil = null;
      isChatRateLimited.value = false;
      notifyListeners();
    });
  }

  void _clearChatRateLimitLock() {
    _chatRateLimitTimer?.cancel();
    _chatRateLimitTimer = null;
    _chatRateLimitUntil = null;
    if (isChatRateLimited.value) {
      isChatRateLimited.value = false;
    }
  }
  List<VoiceRoomGuard> get roomGuards => _currentRoom?.guards ?? const [];
  List<VoiceRoomUser> get audienceMembers => List.unmodifiable(_audienceMembers);
  User? get currentUser => _currentUser ?? AuthService().currentUser;
  bool get isMinimized => _isMinimized;
  int? get mySeatIndex => _mySeatIndex;
  bool get isMuted => _isMuted;
  bool get isSpeakerMuted => _isSpeakerMuted;
  bool get isSeated => _mySeatIndex != null && _mySeatIndex != 99;

  Future<void> toggleSpeakerMute() async {
    _isSpeakerMuted = !_isSpeakerMuted;
    unawaited(_saveSpeakerPreference(_isSpeakerMuted));
    try {
      await ZegoVoiceService().setSpeakerMuted(_isSpeakerMuted);
      if (isHost || isMusicBroadcaster) {
        await ZegoVoiceService().setMediaPlayerMuteLocal(_isSpeakerMuted);
        if (!_isSpeakerMuted) {
          await ZegoVoiceService().setMusicPublishVolume(_roomMusicVolume);
        }
      }
    } catch (e) {
      debugPrint('[VoiceRoomController] toggleSpeakerMute error: $e');
    }
    VoiceRoomVideoPlayerService().applySpeakerMute(_isSpeakerMuted);
    notifyListeners();
  }
  bool get isOnMic => isHost || isSeated;
  double get hostSoundLevel => isHost ? (ZegoVoiceService().mySoundLevelNotifier.value) : _hostSoundLevel;
  bool get isHostMuted => isHost ? _isMuted : _isHostMuted;
  int get giftPlayToken => _giftPlayToken;
  bool get isMusicEnabled => _isMusicEnabled;
  bool get isMusicPillVisible => _isMusicPillVisible;
  VoiceRoomMusicLoopMode get musicLoopMode => _musicLoopMode;

  String get musicLoopModeLabel {
    switch (_musicLoopMode) {
      case VoiceRoomMusicLoopMode.listLoop:
        return 'List Loop';
      case VoiceRoomMusicLoopMode.repeatOne:
        return 'Repeat One';
      case VoiceRoomMusicLoopMode.shuffle:
        return 'Shuffle';
    }
  }

  static String _loopModeToWire(VoiceRoomMusicLoopMode mode) {
    switch (mode) {
      case VoiceRoomMusicLoopMode.listLoop:
        return 'list_loop';
      case VoiceRoomMusicLoopMode.repeatOne:
        return 'repeat_one';
      case VoiceRoomMusicLoopMode.shuffle:
        return 'shuffle';
    }
  }

  static VoiceRoomMusicLoopMode _loopModeFromWire(dynamic raw) {
    switch (raw?.toString()) {
      case 'repeat_one':
        return VoiceRoomMusicLoopMode.repeatOne;
      case 'shuffle':
        return VoiceRoomMusicLoopMode.shuffle;
      default:
        return VoiceRoomMusicLoopMode.listLoop;
    }
  }

  /// Cycles List Loop -> Repeat One -> Shuffle -> List Loop and syncs with the room (Owner & Admin only).
  void cycleMusicLoopMode() {
    if (!isRoomAdminOrOwner || _currentRoom == null) return;
    switch (_musicLoopMode) {
      case VoiceRoomMusicLoopMode.listLoop:
        _musicLoopMode = VoiceRoomMusicLoopMode.repeatOne;
        break;
      case VoiceRoomMusicLoopMode.repeatOne:
        _musicLoopMode = VoiceRoomMusicLoopMode.shuffle;
        break;
      case VoiceRoomMusicLoopMode.shuffle:
        _musicLoopMode = VoiceRoomMusicLoopMode.listLoop;
        break;
    }
    final socket = FeedService.getSocket();
    if (socket != null && socket.connected) {
      socket.emit('voice_room:music_mode', {
        'roomId': _currentRoom!.id,
        'loopMode': _loopModeToWire(_musicLoopMode),
      });
    }
    notifyListeners();
  }

  /// Toggles only the visibility of the floating Now Playing music pill UI.
  /// Restricted to Room Owner (host) and Room Admins.
  /// Does not stop or alter room music playback.
  void toggleMusicPillVisibility() {
    if (!isRoomAdminOrOwner) return;
    _isMusicPillVisible = !_isMusicPillVisible;
    notifyListeners();
  }
  VoiceRoomMusicTrack? get roomCdnTrack => _roomCdnTrack;
  Duration? get roomMusicCurrentDuration => _roomMusicCurrentDuration;

  /// Live playback position synced across both Broadcaster (via ZegoMediaPlayer) and Listeners (via socket sync).
  Duration get syncedMusicPosition {
    if (roomMusicTitle.isEmpty) return Duration.zero;
    if (isMusicBroadcaster && (_localPlaybackActive || _isRoomMusicPlaying)) {
      return ZegoVoiceService().mediaPlayerProgressNotifier.value;
    }
    int ms = _syncedMusicPositionMs;
    if (_isRoomMusicPlaying && _syncedMusicReceivedAt != null) {
      ms += DateTime.now().difference(_syncedMusicReceivedAt!).inMilliseconds;
    }
    final maxMs = syncedMusicDuration.inMilliseconds;
    if (maxMs > 0 && ms > maxMs) ms = maxMs;
    return Duration(milliseconds: ms < 0 ? 0 : ms);
  }

  /// Total track duration synced across both Broadcaster and Listeners.
  Duration get syncedMusicDuration {
    if (roomMusicTitle.isEmpty) return Duration.zero;
    if (isMusicBroadcaster && (_localPlaybackActive || _isRoomMusicPlaying)) {
      final zegoDur = ZegoVoiceService().mediaPlayerDurationNotifier.value;
      if (zegoDur.inMilliseconds > 0) return zegoDur;
      if (_roomMusicCurrentDuration != null && _roomMusicCurrentDuration!.inMilliseconds > 0) {
        return _roomMusicCurrentDuration!;
      }
    }
    if (_syncedMusicDurationMs > 0) {
      return Duration(milliseconds: _syncedMusicDurationMs);
    }
    final trackDurSec = _roomCdnTrack?.durationSeconds ?? 0;
    if (trackDurSec > 0) {
      return Duration(seconds: trackDurSec);
    }
    return Duration.zero;
  }

  void _emitHostMusicSync() {
    if (!isMusicBroadcaster || _currentRoom == null) return;
    final socket = FeedService.getSocket();
    if (socket == null || !socket.connected) return;
    final posMs = ZegoVoiceService().mediaPlayerProgressNotifier.value.inMilliseconds;
    final durMs = syncedMusicDuration.inMilliseconds;
    socket.emit('voice_room:music_sync', {
      'roomId': _currentRoom!.id,
      'positionMs': posMs,
      'durationMs': durMs,
      'isPlaying': _isRoomMusicPlaying,
    });
  }

  void _startHostMusicSyncTimer() {
    _hostMusicSyncTimer?.cancel();
    if (!isMusicBroadcaster) return;
    _hostMusicSyncTimer = Timer.periodic(const Duration(seconds: 4), (_) {
      if (!isMusicBroadcaster || !_localPlaybackActive || !_isRoomMusicPlaying || _currentRoom == null) {
        return;
      }
      _emitHostMusicSync();
    });
  }

  void _stopHostMusicSyncTimer() {
    _hostMusicSyncTimer?.cancel();
    _hostMusicSyncTimer = null;
  }
  String get roomMusicTitle {
    if (_roomCdnTrack != null && _roomCdnTrack!.title.trim().isNotEmpty) {
      return _roomCdnTrack!.title.trim();
    }
    if (_musicQueue.isNotEmpty) {
      final idx = (_currentQueueIndex >= 0 && _currentQueueIndex < _musicQueue.length)
          ? _currentQueueIndex
          : 0;
      return _musicQueue[idx].title.trim();
    }
    return '';
  }

  String get roomMusicArtist {
    if (_roomCdnTrack != null && _roomCdnTrack!.artist.trim().isNotEmpty) {
      return _roomCdnTrack!.artist.trim();
    }
    if (_musicQueue.isNotEmpty) {
      final idx = (_currentQueueIndex >= 0 && _currentQueueIndex < _musicQueue.length)
          ? _currentQueueIndex
          : 0;
      return _musicQueue[idx].artist.trim();
    }
    return '';
  }

  String get roomMusicArtwork {
    if (_roomCdnTrack != null && _roomCdnTrack!.artworkUrl.trim().isNotEmpty) {
      return _roomCdnTrack!.artworkUrl.trim();
    }
    if (_musicQueue.isNotEmpty) {
      final idx = (_currentQueueIndex >= 0 && _currentQueueIndex < _musicQueue.length)
          ? _currentQueueIndex
          : 0;
      return _musicQueue[idx].artworkUrl.trim();
    }
    return '';
  }
  bool get isRoomMusicPlaying => _isRoomMusicPlaying;
  bool get isRoomMusicLoading => _isRoomMusicLoading;
  double get roomMusicVolume => _roomMusicVolume;

  final List<VoiceRoomMusicTrack> _musicQueue = [];
  List<VoiceRoomMusicTrack> get musicQueue => List.unmodifiable(_musicQueue);
  int _currentQueueIndex = -1;
  int get currentQueueIndex => _currentQueueIndex;

  void addToQueue(VoiceRoomMusicTrack track) {
    if (_currentRoom == null || !hasActiveRoomStaff) return;
    unawaited(VoiceRoomMusicService().addRecentTrack(track));
    final socket = FeedService.getSocket();
    final user = currentUser;
    final payload = {
      'roomId': _currentRoom!.id,
      'track': track.toJson(),
      'userId': user?.id,
      'user': {
        'id': user?.id,
        'username': user?.username,
        'fullName': user?.fullName ?? user?.username,
        'avatarUrl': user?.avatarUrl ?? '',
      },
    };

    if (socket != null && socket.connected) {
      debugPrint('[VoiceRoomController] 🎵 Emitting voice_room:music_queue_add: roomId=${_currentRoom!.id}, track=${track.title}, userId=${user?.id}');
      socket.emit('voice_room:music_queue_add', payload);
    } else {
      final targetRoomId = _currentRoom!.id;
      debugPrint('[VoiceRoomController] ⚠️ Socket not yet connected for addToQueue. Hooking onSocketReady...');
      FeedService.onSocketReady((s) {
        if (s.connected && _currentRoom != null && _currentRoom!.id == targetRoomId) {
          debugPrint('[VoiceRoomController] Socket ready -> emitting queued voice_room:music_queue_add: track=${track.title}');
          s.emit('voice_room:music_queue_add', payload);
        }
      });
    }
  }

  void removeFromQueue(int index) {
    if (_currentRoom == null) return;
    if (index >= 0 && index < _musicQueue.length) {
      final track = _musicQueue[index];
      final socket = FeedService.getSocket();
      final user = currentUser;
      final payload = {
        'roomId': _currentRoom!.id,
        'trackId': track.id,
        'index': index,
        'userId': user?.id,
        'user': {
          'id': user?.id,
          'username': user?.username,
        },
      };

      if (socket != null && socket.connected) {
        debugPrint('[VoiceRoomController] 🗑️ Emitting voice_room:music_queue_remove: roomId=${_currentRoom!.id}, trackId=${track.id}, index=$index, userId=${user?.id}');
        socket.emit('voice_room:music_queue_remove', payload);
      }
    }
  }

  void clearQueue() {
    if (!isRoomAdminOrOwner || _currentRoom == null) return;
    // Immediately clear local state and stop audio on Host without waiting for socket echo
    _musicQueue.clear();
    _roomCdnTrack = null;
    _currentPlayingTrackId = null;
    _currentQueueIndex = -1;
    _isRoomMusicPlaying = false;
    _isRoomMusicLoading = false;
    _isMusicEnabled = false;
    _syncedMusicPositionMs = 0;
    _syncedMusicDurationMs = 0;
    _syncedMusicReceivedAt = null;
    if (isMusicBroadcaster || _localPlaybackActive) {
      unawaited(_stopLocalMusicInternal());
    }
    notifyListeners();

    final socket = FeedService.getSocket();
    if (socket != null && socket.connected) {
      socket.emit('voice_room:music_queue_clear', {
        'roomId': _currentRoom!.id,
      });
    }
  }

  Future<void> playQueueIndex(int index) async {
    if (_currentRoom == null || !hasActiveRoomStaff) return;
    if (index >= 0 && index < _musicQueue.length) {
      final targetTrack = _musicQueue[index];
      final isMyTrack = targetTrack.addedByUserId != null &&
          targetTrack.addedByUserId.toString() == currentUser?.id?.toString();
      if (!isRoomAdminOrOwner && !canControlCurrentTrack && !isMyTrack) return;
      _currentQueueIndex = index;
      await playCdnMusic(targetTrack, queueIndex: index);
    }
  }

  bool _isAdvancingQueue = false;

  /// Triggered automatically when Zego media player completes the track.
  Future<void> _onTrackCompleted({bool fromZego = false}) async {
    if (!isMusicBroadcaster) return;
    if (_isAdvancingQueue) return;
    _isAdvancingQueue = true;
    try {
      debugPrint('[VoiceRoomController] Host auto-advancing queue (mode=$_musicLoopMode, total=${_musicQueue.length}, index=$_currentQueueIndex)');
      await skipToNextMusic(isAutoAdvance: true);
    } catch (e) {
      debugPrint('[VoiceRoomController] _onTrackCompleted error: $e');
    } finally {
      await Future.delayed(const Duration(milliseconds: 1500));
      _isAdvancingQueue = false;
    }
  }

  Future<void> skipToNextMusic({bool isAutoAdvance = false}) async {
    if (!canControlCurrentTrack) return;
    if (_musicQueue.isEmpty) {
      await stopRoomMusic();
      return;
    }

    if (isAutoAdvance && _musicLoopMode == VoiceRoomMusicLoopMode.repeatOne) {
      final safeIdx = (_currentQueueIndex >= 0 && _currentQueueIndex < _musicQueue.length)
          ? _currentQueueIndex
          : 0;
      _currentQueueIndex = safeIdx;
      final sameTrack = _musicQueue[safeIdx];
      debugPrint('[VoiceRoomController] Repeat One -> replaying index $safeIdx: ${sameTrack.title}');
      await playCdnMusic(sameTrack, queueIndex: safeIdx);
      return;
    }

    if (_musicLoopMode == VoiceRoomMusicLoopMode.shuffle && _musicQueue.length > 1) {
      final rng = math.Random();
      int nextIdx = rng.nextInt(_musicQueue.length);
      if (nextIdx == _currentQueueIndex) {
        nextIdx = (nextIdx + 1) % _musicQueue.length;
      }
      _currentQueueIndex = nextIdx;
    } else if (_currentQueueIndex >= 0 && _currentQueueIndex + 1 < _musicQueue.length) {
      _currentQueueIndex++;
    } else {
      _currentQueueIndex = 0;
    }

    final next = _musicQueue[_currentQueueIndex];
    debugPrint('[VoiceRoomController] Skipping to next track (mode=$_musicLoopMode) -> playing index $_currentQueueIndex: ${next.title}');
    await playCdnMusic(next, queueIndex: _currentQueueIndex);
  }

  Future<void> skipToPreviousMusic() async {
    if (!canControlCurrentTrack) return;
    if (_musicQueue.isEmpty) return;

    if (_currentQueueIndex > 0) {
      _currentQueueIndex--;
    } else {
      _currentQueueIndex = _musicQueue.length - 1;
    }

    final prev = _musicQueue[_currentQueueIndex];
    debugPrint('[VoiceRoomController] Skipping to previous track -> playing index $_currentQueueIndex: ${prev.title}');
    await playCdnMusic(prev, queueIndex: _currentQueueIndex);
  }

  void toggleMusicEnabled([bool? enable]) {
    if (!isRoomAdminOrOwner || _currentRoom == null) return;
    final target = enable ?? !_isMusicEnabled;
    if (!target) {
      unawaited(_stopLocalMusicInternal());
    }
    final socket = FeedService.getSocket();
    if (socket != null && socket.connected) {
      socket.emit('voice_room:music_toggle', {
        'roomId': _currentRoom!.id,
        'isEnabled': target,
      });
    }
  }

  static final RegExp _ytStreamPathRegex = RegExp(r'/yt-stream/([A-Za-z0-9_-]{11})(?:[/?#]|$)');
  static final RegExp _ytIdRegex = RegExp(r'^yt_([A-Za-z0-9_-]{11})$');
  static final RegExp _ytSchemeRegex = RegExp(r'^youtube:([A-Za-z0-9_-]{11})$');

  /// Extracts a YouTube video ID if [track] needs client-side stream resolution
  /// via `youtube_explode_dart`. Direct CDN/COS URLs return `null` so cached
  /// tracks continue playing immediately.
  String? _extractYoutubeVideoIdForVoiceRoom(VoiceRoomMusicTrack track) {
    final rawUrl = track.streamUrl.trim();
    final schemeMatch = _ytSchemeRegex.firstMatch(rawUrl);
    if (schemeMatch != null) return schemeMatch.group(1);

    final pathMatch = _ytStreamPathRegex.firstMatch(rawUrl);
    if (pathMatch != null) return pathMatch.group(1);

    if (rawUrl.isEmpty) {
      final idMatch = _ytIdRegex.firstMatch(track.id.trim());
      if (idMatch != null) return idMatch.group(1);
    }
    return null;
  }

  Future<void> playCdnMusic(
    VoiceRoomMusicTrack track, {
    int? queueIndex,
    int startPositionMs = 0,
    bool emitToServer = true,
  }) async {
    if (!hasActiveRoomStaff) {
      debugPrint('[VoiceRoomController] ⛔ playCdnMusic blocked: no active Host or seated Admin in room');
      return;
    }

    if (!isMusicBroadcaster || (emitToServer && _playsOnAnotherPhone(track))) {
      // Not for this phone to play: ask the server, which names the phone that will (the one of
      // whoever added the song) and broadcasts music_updated.
      final user = currentUser;
      final socket = FeedService.getSocket();
      final targetQueueIndex = queueIndex ?? _currentQueueIndex;
      if (socket != null && socket.connected && _currentRoom != null) {
        debugPrint('[VoiceRoomController] ▶️ Emitting voice_room:music_play: roomId=${_currentRoom!.id}, track=${track.title}, queueIndex=$targetQueueIndex');
        socket.emit('voice_room:music_play', {
          'roomId': _currentRoom!.id,
          'track': track.toJson(),
          'queueIndex': targetQueueIndex,
          'userId': user?.id,
          'user': {
            'id': user?.id,
            'username': user?.username,
            'fullName': user?.fullName ?? user?.username,
          },
        });
      }
      return;
    }

    final int loadGen = ++_musicLoadGeneration;
    _roomCdnTrack = track;
    _currentPlayingTrackId = track.id;
    unawaited(VoiceRoomMusicService().addRecentTrack(track));
    final qIdx = queueIndex ?? _musicQueue.indexWhere((t) => t.id == track.id);
    if (qIdx != -1) {
      _currentQueueIndex = qIdx;
    } else {
      _musicQueue.add(track);
      _currentQueueIndex = _musicQueue.length - 1;
    }
    _isMusicEnabled = true;
    _isRoomMusicLoading = true;
    _isRoomMusicPlaying = false; // Do not show playing until audio path confirms success!
    notifyListeners();

    try {
      String resolvedStreamUrl = track.streamUrl.trim();
      final ytVideoId = _extractYoutubeVideoIdForVoiceRoom(track);
      bool playedFromRemoteLocalCache = false;

      if (ytVideoId != null) {
        debugPrint('[VoiceRoomController] 🎬 Downloading/resolving YouTube audio via youtube_explode_dart for videoId=$ytVideoId ("${track.title}")');
        // Download to local temp .m4a file first because ZegoMediaPlayer's native FFmpeg
        // cannot reliably stream IP/header-restricted googlevideo.com URLs directly.
        final localOrDirectUrl = await YouTubeService().getCachedOrDownloadAudio(ytVideoId);
        if (loadGen != _musicLoadGeneration || _currentRoom == null) {
          debugPrint('[VoiceRoomController] Stale YouTube resolution ignored (gen=$loadGen != $_musicLoadGeneration)');
          return;
        }
        if (localOrDirectUrl != null && localOrDirectUrl.isNotEmpty) {
          resolvedStreamUrl = localOrDirectUrl;
          debugPrint('[VoiceRoomController] ✅ youtube_explode_dart resolved playable source for $ytVideoId: $resolvedStreamUrl');
        } else {
          debugPrint('[VoiceRoomController] ⚠️ youtube_explode_dart returned null for $ytVideoId; falling back to backend streamUrl');
        }
      } else if (resolvedStreamUrl.startsWith('http://') ||
          resolvedStreamUrl.startsWith('https://')) {
        // Remote track (Cloudflare R2 or legacy COS URL): download once to local app cache
        // and play from disk on repeat plays; falls back to streaming URL if download fails.
        final cachedLocalPath = await VoiceRoomMusicService().getCachedOrDownloadRemoteTrack(
          trackId: track.id,
          streamUrl: resolvedStreamUrl,
        );
        if (loadGen != _musicLoadGeneration || _currentRoom == null) {
          debugPrint('[VoiceRoomController] Stale remote track cache ignored (gen=$loadGen != $_musicLoadGeneration)');
          return;
        }
        if (cachedLocalPath != null && cachedLocalPath.isNotEmpty) {
          resolvedStreamUrl = cachedLocalPath;
          playedFromRemoteLocalCache = true;
          debugPrint('[VoiceRoomController] ✅ Playing cached remote track from disk: $resolvedStreamUrl');
        } else {
          debugPrint('[VoiceRoomController] ⚠️ Remote track local cache unavailable for "${track.title}"; streaming remote URL');
        }
      }

      if (resolvedStreamUrl.isEmpty || resolvedStreamUrl.startsWith('youtube:')) {
        debugPrint('[VoiceRoomController] ❌ No playable stream URL resolved for "${track.title}". Aborting.');
        _localPlaybackActive = false;
        _currentPlayingTrackId = null;
        _isRoomMusicPlaying = false;
        _isRoomMusicLoading = false;
        notifyListeners();
        return;
      }

      debugPrint('[VoiceRoomController] Starting Zego Aux playback for track: "${track.title}" by "${track.artist}"');
      debugPrint('[VoiceRoomController] Stream URL: $resolvedStreamUrl');

      // Primary Host Audio Path: Play locally and mix via ZegoMediaPlayer Aux to all room members
      bool zegoSuccess = await ZegoVoiceService().playBackgroundMusic(
        resolvedStreamUrl,
        volume: _roomMusicVolume,
        playLocally: !_isSpeakerMuted,
        startPositionMs: startPositionMs,
      );

      // Fallback to original HTTP streamUrl if cached/direct file failed in ZegoMediaPlayer
      if (!zegoSuccess &&
          loadGen == _musicLoadGeneration &&
          track.streamUrl.startsWith('http') &&
          resolvedStreamUrl != track.streamUrl.trim()) {
        if (playedFromRemoteLocalCache) {
          unawaited(
            VoiceRoomMusicService().invalidateRemoteTrackCache(
              trackId: track.id,
              streamUrl: track.streamUrl.trim(),
            ),
          );
        }
        debugPrint('[VoiceRoomController] ⚠️ Local/direct audio failed in Zego; trying remote URL fallback');
        zegoSuccess = await ZegoVoiceService().playBackgroundMusic(
          track.streamUrl.trim(),
          volume: _roomMusicVolume,
          playLocally: !_isSpeakerMuted,
          startPositionMs: startPositionMs,
        );
      }

      if (loadGen != _musicLoadGeneration || _currentRoom == null) {
        if (zegoSuccess) {
          unawaited(ZegoVoiceService().stopBackgroundMusic());
        }
        return;
      }

      if (!zegoSuccess) {
        debugPrint('[VoiceRoomController] ❌ ZegoVoiceService failed to play track. Aborting.');
        _localPlaybackActive = false;
        _currentPlayingTrackId = null;
        _isRoomMusicPlaying = false;
        _isRoomMusicLoading = false;
        notifyListeners();
        return;
      }

      _localPlaybackActive = true;
      _isRoomMusicPlaying = true;
      _isRoomMusicLoading = false;
      _roomMusicCurrentDuration = ZegoVoiceService().mediaPlayerDurationNotifier.value;
      _syncedMusicPositionMs = startPositionMs > 0 ? startPositionMs : 0;
      _syncedMusicDurationMs = _roomMusicCurrentDuration?.inMilliseconds ?? (track.durationSeconds * 1000);
      _syncedMusicReceivedAt = DateTime.now();
      _startHostMusicSyncTimer();
      notifyListeners();

      // Background auto-cache to Cloudflare R2 when played from device-resolved YouTube audio
      if (ytVideoId != null &&
          (resolvedStreamUrl.startsWith('file://') ||
              resolvedStreamUrl.startsWith('/') ||
              (resolvedStreamUrl.startsWith('http') &&
                  resolvedStreamUrl != track.streamUrl.trim()))) {
        unawaited(
          VoiceRoomMusicService().cacheYoutubeTrackToR2InBackground(
            videoId: ytVideoId,
            directAudioUrl: resolvedStreamUrl,
            track: track,
          ),
        );
      }

      // Emit track change to socket ONLY when starting fresh (startPositionMs == 0) AND initiated locally.
      // When resuming after a rejoin or triggered by server music_updated, emit music_sync instead!
      if (startPositionMs > 0 || !emitToServer) {
        Future.delayed(const Duration(milliseconds: 700), _emitHostMusicSync);
      } else {
        final user = currentUser;
        final targetRoomId = _currentRoom?.id;
        void emitPlay(dynamic s) {
          if (s != null &&
              s.connected == true &&
              _currentRoom != null &&
              _currentRoom!.id == targetRoomId &&
              loadGen == _musicLoadGeneration) {
            debugPrint('[VoiceRoomController] ▶️ Emitting voice_room:music_play: roomId=${_currentRoom!.id}, track=${track.title}, queueIndex=$_currentQueueIndex, userId=${user?.id}');
            s.emit('voice_room:music_play', {
              'roomId': _currentRoom!.id,
              'track': track.toJson(),
              'queueIndex': _currentQueueIndex,
              'userId': user?.id,
              'user': {
                'id': user?.id,
                'username': user?.username,
                'fullName': user?.fullName ?? user?.username,
              },
            });
          }
        }

        final socket = FeedService.getSocket();
        if (socket != null && socket.connected) {
          emitPlay(socket);
          // Send initial duration/position sync shortly after Zego starts playing
          Future.delayed(const Duration(milliseconds: 600), _emitHostMusicSync);
        } else {
          FeedService.onSocketReady((s) => emitPlay(s));
        }
      }
    } catch (e) {
      debugPrint('[VoiceRoomController] playCdnMusic error: $e');
      _isRoomMusicPlaying = false;
      _localPlaybackActive = false;
      _currentPlayingTrackId = null;
    } finally {
      _isRoomMusicLoading = false;
      notifyListeners();
    }
  }

  Future<void> togglePauseRoomMusic() async {
    if (!canControlCurrentTrack || !hasActiveRoomStaff) return;
    if (_roomCdnTrack == null || _musicQueue.isEmpty) return;
    try {
      final targetPlaying = !_isRoomMusicPlaying;
      int? resumedAtMs;
      if (isMusicBroadcaster) {
        if (_isRoomMusicLoading) return;
        if (!targetPlaying) {
          await ZegoVoiceService().pauseBackgroundMusic();
        } else if (_localPlaybackActive) {
          await ZegoVoiceService().resumeBackgroundMusic();
        } else {
          // I became the DJ while the music was paused, so this phone has nothing loaded yet
          resumedAtMs = _syncedMusicPositionMs;
          await playCdnMusic(
            _roomCdnTrack!,
            queueIndex: _currentQueueIndex >= 0 ? _currentQueueIndex : null,
            startPositionMs: resumedAtMs,
            emitToServer: false,
          );
          if (!_localPlaybackActive) return;
        }
      } else {
        await GlobalAudioPlayerService.instance.setPlaying(targetPlaying);
      }
      _isRoomMusicPlaying = targetPlaying;
      notifyListeners();

      final socket = FeedService.getSocket();
      final user = currentUser;
      if (socket != null && socket.connected && _currentRoom != null) {
        socket.emit('voice_room:music_pause', {
          'roomId': _currentRoom!.id,
          'isPlaying': _isRoomMusicPlaying,
          if (isMusicBroadcaster)
            'positionMs': resumedAtMs ??
                ZegoVoiceService().mediaPlayerProgressNotifier.value.inMilliseconds,
          if (isMusicBroadcaster) 'durationMs': syncedMusicDuration.inMilliseconds,
          'userId': user?.id,
          'user': {
            'id': user?.id,
            'username': user?.username,
          },
        });
      }
    } catch (e) {
      debugPrint('[VoiceRoomController] togglePauseRoomMusic error: $e');
    }
  }

  Future<void> _stopLocalMusicInternal() async {
    _stopHostMusicSyncTimer();
    _musicLoadGeneration++;
    // Before waiting for anything: another phone may already be playing by the time this one is quiet
    _localPlaybackActive = false;
    _currentPlayingTrackId = null;
    _isRoomMusicPlaying = false;
    _isRoomMusicLoading = false;
    try {
      await _roomMusicPlayerStateSub?.cancel();
      _roomMusicPlayerStateSub = null;
      await _roomMusicPlayerDurationSub?.cancel();
      _roomMusicPlayerDurationSub = null;
      await ZegoVoiceService().stopBackgroundMusic();
      await GlobalAudioPlayerService.instance.stopVoiceRoomMusic();
    } catch (e) {
      debugPrint('[VoiceRoomController] _stopLocalMusicInternal error: $e');
    }
  }

  Future<void> stopRoomMusic() async {
    if (!canControlCurrentTrack) return;
    await _stopLocalMusicInternal();
    await GlobalAudioPlayerService.instance.stopVoiceRoomMusic();
    _roomCdnTrack = null;
    _currentPlayingTrackId = null;
    _currentQueueIndex = -1;
    notifyListeners();

    final socket = FeedService.getSocket();
    final user = currentUser;
    if (socket != null && socket.connected && _currentRoom != null) {
      socket.emit('voice_room:music_pause', {
        'roomId': _currentRoom!.id,
        'isPlaying': false,
        'userId': user?.id,
        'user': {
          'id': user?.id,
          'username': user?.username,
        },
      });
    }
  }

  Future<void> setRoomMusicVolume(double volume) async {
    if (!canControlCurrentTrack) return;
    _roomMusicVolume = volume.clamp(0.0, 1.0);
    try {
      if (isMusicBroadcaster) {
        await ZegoVoiceService().setMusicPublishVolume(_roomMusicVolume);
      } else {
        final socket = FeedService.getSocket();
        if (socket != null && socket.connected && _currentRoom != null) {
          socket.emit('voice_room:music_volume', {
            'roomId': _currentRoom!.id,
            'volume': _roomMusicVolume,
          });
        }
      }
    } catch (_) {}
    notifyListeners();
  }

  bool get isHost {
    try {
      final room = _currentRoom;
      if (room == null) return false;
      final user = currentUser;
      if (user == null) return false;
      final hostId = room.host.id.toString().trim();
      final myId = user.id?.toString().trim();
      return myId != null && myId.isNotEmpty && myId == hostId;
    } catch (_) {
      return false;
    }
  }

  /// True if the current user is the room Owner (host) or a Room Admin.
  bool get isRoomAdminOrOwner {
    if (isHost) return true;
    final room = _currentRoom;
    if (room == null) return false;
    final uid = int.tryParse(currentUser?.id?.toString() ?? '');
    return room.isUserHostOrAdmin(uid);
  }

  /// True if this room currently has an active Host in the room OR at least one seated Room Admin.
  bool get hasActiveRoomStaff {
    final room = _currentRoom;
    if (room == null) return false;
    if (isHostInRoom) return true;
    final adminIds = room.admins.map((a) => a.id.toString()).toSet();
    if (adminIds.isEmpty) return false;
    return room.seats.any(
      (s) => s.user != null && adminIds.contains(s.user!.id.toString()),
    );
  }

  /// True when the room is inactive (no Host in room and no seated Admin) for a normal user.
  bool get isRoomInactiveForNormalUser => !hasActiveRoomStaff && !isRoomAdminOrOwner;

  /// True if the current local user is the active Zego Aux music broadcaster for this room.
  bool get isMusicBroadcaster {
    if (_currentRoom == null) return false;
    final myId = int.tryParse(currentUser?.id?.toString() ?? '');
    if (myId == null) return false;
    if (_musicBroadcasterId != null) {
      return myId == _musicBroadcasterId;
    }
    return isHost && isHostInRoom;
  }

  /// Whether someone else here added [track]. Starting it on this phone first would let the room hear
  /// its beginning twice.
  bool _playsOnAnotherPhone(VoiceRoomMusicTrack track) {
    final addedBy = track.addedByUserId?.toString();
    if (addedBy == null || addedBy == currentUser?.id?.toString()) return false;
    if (FeedService.getSocket()?.connected != true) return false;
    final room = _currentRoom!;
    if (addedBy == room.host.id.toString()) return isHostInRoom;
    return room.seats.any((s) => s.user?.id.toString() == addedBy);
  }

  /// Fetches up to [limit] active recommended voice rooms excluding the current room.
  Future<List<VoiceRoom>> fetchRecommendedRooms({int limit = 3}) async {
    try {
      final res = await http
          .get(ApiConfig.uri('/api/voice-rooms'))
          .timeout(const Duration(seconds: 8));
      if (res.statusCode != 200) return const [];
      final data = jsonDecode(res.body);
      if (data is! Map || data['rooms'] is! List) return const [];
      final currentId = _currentRoom?.id;
      final parsed = (data['rooms'] as List)
          .whereType<Map>()
          .map((m) => VoiceRoom.fromJson(Map<String, dynamic>.from(m)))
          .where((r) => r.id != currentId && !r.isLocked && !r.hasPin && r.activeMemberCount > 0)
          .toList();

      parsed.sort((a, b) {
        return b.activeMemberCount.compareTo(a.activeMemberCount);
      });

      return parsed.take(limit).toList();
    } catch (e) {
      debugPrint('[VoiceRoomController] fetchRecommendedRooms error: $e');
      return const [];
    }
  }

  /// Whether the current local user has full playback & volume control over the currently playing track.
  /// Allowed for:
  /// 1. Room Owner or Room Admins (always)
  /// 2. Normal user ONLY while their own picked song is the currently playing track
  bool get canControlCurrentTrack {
    if (isRoomAdminOrOwner) return true;
    final currentTrack = _roomCdnTrack;
    if (currentTrack == null) return false;
    final myId = currentUser?.id?.toString().trim();
    if (myId == null || myId.isEmpty) return false;
    final ownerId = currentTrack.addedByUserId?.toString().trim();
    return ownerId != null && ownerId.isNotEmpty && ownerId == myId;
  }

  bool get isHostInRoom {
    try {
      if (_currentRoom == null) return false;
      // If the local user is the host and the room is active in this controller,
      // the host is ALWAYS in the room (even when minimized or running in background).
      if (isHost) return true;
      return _currentRoom!.isHostInRoom == true;
    } catch (_) {
      return false;
    }
  }

  Timer? _heartbeatTimer;

  void _startHeartbeat() {
    _heartbeatTimer?.cancel();
    _heartbeatTimer = Timer.periodic(const Duration(seconds: 20), (_) {
      _sendHeartbeat();
    });
  }

  static const String _prefActiveRoomId = 'active_vr_room_id';
  static const String _prefActiveRoomUserId = 'active_vr_user_id';
  static const String _prefActiveRoomSavedAt = 'active_vr_saved_at_ms';
  static const String _prefMicMutedPrefix = 'vr_pref_mic_muted_';
  static const String _prefSpeakerMutedPrefix = 'vr_pref_speaker_muted_';
  static const int _graceRestoreWindowMs = 2 * 60 * 1000; // 2 minutes

  Future<void> _loadAudioPreferences(String userId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _preferredMicMuted = prefs.getBool('$_prefMicMutedPrefix$userId') ?? false;
      _preferredSpeakerMuted = prefs.getBool('$_prefSpeakerMutedPrefix$userId') ?? false;
    } catch (_) {}
  }

  Future<void> _saveMicPreference(bool muted) async {
    _preferredMicMuted = muted;
    final uid = currentUser?.id?.toString();
    if (uid == null || uid.isEmpty) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('$_prefMicMutedPrefix$uid', muted);
    } catch (_) {}
  }

  Future<void> _saveSpeakerPreference(bool muted) async {
    _preferredSpeakerMuted = muted;
    final uid = currentUser?.id?.toString();
    if (uid == null || uid.isEmpty) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('$_prefSpeakerMutedPrefix$uid', muted);
    } catch (_) {}
  }

  void _applyGuestSeatMicPreference({
    required String userId,
    required int seatIndex,
    required bool serverMuted,
    required bool serverForceMuted,
  }) {
    final effectiveMuted = serverForceMuted ? true : _preferredMicMuted;
    _isMuted = effectiveMuted;
    if (_currentRoom != null &&
        seatIndex >= 0 &&
        seatIndex < _currentRoom!.seats.length) {
      _currentRoom!.seats[seatIndex] = _currentRoom!.seats[seatIndex].copyWith(
        isMuted: effectiveMuted,
        isForceMuted: serverForceMuted,
        soundLevel: effectiveMuted ? 0.0 : null,
      );
    }
    unawaited(_startMic(userId: userId, seatIndex: seatIndex));
    if (!serverForceMuted && effectiveMuted != serverMuted && _currentRoom != null) {
      final socket = FeedService.getSocket();
      if (socket != null && socket.connected) {
        socket.emit('voice_room:toggle_mute_seat', {
          'roomId': _currentRoom!.id,
          'seatIndex': seatIndex,
          'isMuted': effectiveMuted,
          'isForceMute': false,
        });
      }
    }
  }

  /// Opens the microphone for my seat, or shows the seat muted when that does not work.
  Future<void> _startMic({required String userId, required int seatIndex}) async {
    final zego = ZegoVoiceService();
    await zego.setMuted(_isMuted); // before publishing, so nobody hears an unwanted second
    final started = await zego.startSpeaking(userId: userId, seatIndex: seatIndex);
    if (_mySeatIndex != seatIndex) {
      // Left the seat while the permission dialog was open
      if (_mySeatIndex == null) await zego.stopSpeaking();
      return;
    }
    await zego.setMuted(_isMuted);
    if (!zego.isMicAllowed) {
      _closeMicWithoutPermission();
    } else if (!started && zego.currentRoomId != null && !_isMuted) {
      unawaited(_setOwnMute(true));
      _showNotice('Your microphone could not start. Tap the mic to try again.');
    }
  }

  /// Others must not see an open mic that cannot be heard.
  void _closeMicWithoutPermission() {
    if (_isMuted) return;
    unawaited(_setOwnMute(true));
    _showNotice(_micNotAllowed);
  }

  static const String _micNotAllowed =
      'Microphone access is off. Allow it for KatsKlub in your phone settings to speak.';

  /// Connects to the room's audio, and opens the microphone when seated.
  Future<bool> _connectAudio() async {
    final room = _currentRoom;
    final user = _currentUser;
    if (room == null || user == null) return false;
    final visit = _visit;
    final connected = await ZegoVoiceService().joinRoom(
      voiceRoomId: room.id,
      roomId: room.roomCode.isNotEmpty ? room.roomCode : 'room_${room.id}',
      userId: user.id.toString(),
      userName: user.fullName ?? user.username ?? 'User',
      initialSpeakerMuted: _isSpeakerMuted,
    );
    if (visit != _visit) return false; // left meanwhile, which also hangs up this audio
    if (connected && _mySeatIndex != null) {
      await _startMic(userId: user.id.toString(), seatIndex: _mySeatIndex!);
    }
    return connected;
  }

  /// Chat, gifts and seats keep working without audio, so say it and keep trying.
  void _retryAudio(int visit, {int attempt = 0}) {
    if (visit != _visit) return;
    _audioRetryTimer?.cancel();
    if (attempt >= _audioRetryDelays.length) {
      _showNotice('No room audio. Check your internet, then leave and join again.');
      return;
    }
    if (attempt == 0) _showNotice('Room audio is not connected. Trying again...');
    _audioRetryTimer = Timer(_audioRetryDelays[attempt], () async {
      if (await _connectAudio()) {
        if (visit == _visit) _showNotice('Room audio is connected.');
      } else {
        _retryAudio(visit, attempt: attempt + 1);
      }
    });
  }

  void _onAudioLost({required bool movedToOtherDevice}) {
    if (_currentRoom == null) return;
    if (movedToOtherDevice) {
      // Connecting again from here would only cut off the other device
      _showNotice('Room audio moved to another device. Leave and join again to use it here.');
      return;
    }
    _retryAudio(_visit);
  }

  Future<void> _persistActiveRoomSession(int roomId, String userId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(_prefActiveRoomId, roomId);
      await prefs.setString(_prefActiveRoomUserId, userId);
      await prefs.setInt(_prefActiveRoomSavedAt, DateTime.now().millisecondsSinceEpoch);
    } catch (_) {}
  }

  Future<void> _clearActiveRoomSession() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_prefActiveRoomId);
      await prefs.remove(_prefActiveRoomUserId);
      await prefs.remove(_prefActiveRoomSavedAt);
    } catch (_) {}
  }

  /// Attempts to auto-restore the user's previous voice room in minimized pill mode
  /// if the app was swiped out / force-closed within the 2-minute grace window.
  Future<void> tryRestoreActiveRoom(User user) async {
    if (_currentRoom != null) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final savedRoomId = prefs.getInt(_prefActiveRoomId);
      final savedUserId = prefs.getString(_prefActiveRoomUserId);
      final savedAtMs = prefs.getInt(_prefActiveRoomSavedAt) ?? 0;

      if (savedRoomId == null || savedUserId == null || savedAtMs <= 0) return;

      final elapsed = DateTime.now().millisecondsSinceEpoch - savedAtMs;
      if (savedUserId != user.id.toString() || elapsed < 0 || elapsed > _graceRestoreWindowMs) {
        await _clearActiveRoomSession();
        return;
      }

      final token = await AuthService().getToken();
      final res = await http.get(
        ApiConfig.uri('/api/voice-rooms/$savedRoomId'),
        headers: {
          'Content-Type': 'application/json',
          if (token != null) 'Authorization': 'Bearer $token',
        },
      );

      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        // `restricted`: a locked room this user would need the PIN for again
        if (data['ok'] == true &&
            data['room'] is Map &&
            data['room']['restricted'] != true) {
          final room = VoiceRoom.fromJson(Map<String, dynamic>.from(data['room']));
          if (_currentRoom == null && _entering == null) {
            debugPrint('[VoiceRoomController] 🔄 Auto-restoring VR $savedRoomId (minimized) after ${elapsed}ms');
            await enterRoom(room, user, minimized: true);
            return;
          }
        }
      }
      await _clearActiveRoomSession();
    } catch (e) {
      debugPrint('[VoiceRoomController] tryRestoreActiveRoom error: $e');
    }
  }

  void _sendHeartbeat() {
    if (_currentRoom == null) return;
    final socket = FeedService.getSocket();
    final user = currentUser;
    if (user != null) {
      unawaited(_persistActiveRoomSession(_currentRoom!.id, user.id.toString()));
    }
    if (socket != null && socket.connected && user != null) {
      socket.emit('voice_room:heartbeat', {
        'roomId': _currentRoom!.id,
        'userId': user.id,
        'isHost': isHost,
      });
    }
  }
  List<VoiceRoomMessage> get messages => List.unmodifiable(_messages);
  int get messagesVersion => _messagesVersion;
  VoiceRoomGift? get activePlayingGift => _activePlayingGift;
  VoiceRoomUser? get activeGiftSender => _activeGiftSender;
  VoiceRoomUser? get activeGiftReceiver => _activeGiftReceiver;
  int get activeGiftComboCount => _activeGiftComboCount;

  /// Gold of the jackpot shown on the gift banner, 0 when there is none.
  int get giftJackpotCoins => _giftJackpotCoins;

  /// Changes with every jackpot, so two in a row both animate.
  int get giftJackpotToken => _giftJackpotToken;
  VoiceRoomGift? get comboGift => _comboGift;
  VoiceRoomUser? get comboReceiver => _comboReceiver;
  int get comboSessionToken => _comboSessionToken;
  bool get isComboActive => _comboGift != null && _comboReceiver != null;
  int get flirtEventToken => _flirtEventToken;
  VoiceRoomUser? get activeFlirtSender => _activeFlirtSender;
  VoiceRoomUser? get activeFlirtReceiver => _activeFlirtReceiver;

  StreamSubscription? _soundSubscription;

  /// Dissolves the current room or specified room (Host only, temporary rooms only)
  Future<bool> dissolveRoom([int? targetRoomId]) async {
    final room = _currentRoom;
    if (room != null && room.isPermanent) {
      debugPrint('[VoiceRoomController] Permanent rooms cannot be dissolved');
      return false;
    }
    final roomId = targetRoomId ?? room?.id;
    if (roomId == null) return false;

    _dissolvingRoomId = roomId;
    try {
      final token = await AuthService().getToken();
      var res = await http.post(
        ApiConfig.uri('/api/voice-rooms/$roomId/close'),
        headers: {
          'Content-Type': 'application/json',
          if (token != null) 'Authorization': 'Bearer $token',
        },
      );

      if (res.statusCode == 404) {
        res = await http.post(
          ApiConfig.uri('/api/voice-rooms/$roomId/dissolve'),
          headers: {
            'Content-Type': 'application/json',
            if (token != null) 'Authorization': 'Bearer $token',
          },
        );
      }

      if (res.statusCode == 200) {
        if (_currentRoom?.id == roomId) {
          await leaveRoom();
        }
        return true;
      }
    } catch (e) {
      debugPrint('[VoiceRoomController] dissolveRoom error: $e');
    } finally {
      _dissolvingRoomId = null;
    }
    return false;
  }

  /// Rename room (Host only)
  Future<bool> renameRoom(String newTitle) async {
    return updateRoomInfo(title: newTitle);
  }

  /// Update room info & settings (Host only)
  Future<bool> updateRoomInfo({
    String? title,
    String? coverUrl,
    String? description,
    String? announcement,
    String? roomMode,
    String? category,
    String? theme,
    String? partnerSeatMode,
    bool? partnerSeatForOwner,
    bool? normalPartnerSeat,
    bool? highQualityMode,
    bool? banTextChat,
    bool? noImages,
    bool? isLocked,
    String? pin,
  }) async {
    if (_currentRoom == null) return false;

    try {
      final token = await AuthService().getToken();
      final body = <String, dynamic>{};
      if (title != null && title.trim().isNotEmpty) body['title'] = title.trim();
      if (coverUrl != null) body['coverUrl'] = coverUrl.trim();
      if (description != null) body['description'] = description.trim();
      if (announcement != null) body['announcement'] = announcement.trim();
      if (roomMode != null) body['roomMode'] = roomMode.trim();
      if (category != null && category.trim().isNotEmpty) body['category'] = category.trim();
      if (theme != null && theme.trim().isNotEmpty) body['theme'] = theme.trim();
      if (partnerSeatMode != null) body['partnerSeatMode'] = partnerSeatMode.trim();
      if (partnerSeatForOwner != null) body['partnerSeatForOwner'] = partnerSeatForOwner;
      if (normalPartnerSeat != null) body['normalPartnerSeat'] = normalPartnerSeat;
      if (highQualityMode != null) body['highQualityMode'] = highQualityMode;
      if (banTextChat != null) body['banTextChat'] = banTextChat;
      if (noImages != null) body['noImages'] = noImages;
      if (isLocked != null) body['isLocked'] = isLocked;
      if (pin != null) body['pin'] = pin.trim();

      final res = await http.patch(
        ApiConfig.uri('/api/voice-rooms/${_currentRoom!.id}'),
        headers: {
          'Content-Type': 'application/json',
          if (token != null) 'Authorization': 'Bearer $token',
        },
        body: jsonEncode(body),
      );

      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        if (data['ok'] == true) {
          final r = data['room'] is Map ? Map<String, dynamic>.from(data['room']) : null;
          final prevMode = _currentRoom!.roomMode.trim().toLowerCase();
          final nextMode = (r?['roomMode']?.toString() ?? (roomMode ?? _currentRoom!.roomMode)).trim().toLowerCase();
          final didModeChange = prevMode != nextMode;
          _currentRoom = _currentRoom!.copyWith(
            title: r?['title']?.toString() ??
                (title != null && title.trim().isNotEmpty ? title.trim() : _currentRoom!.title),
            coverUrl: r?['coverUrl']?.toString() ?? (coverUrl != null ? coverUrl.trim() : _currentRoom!.coverUrl),
            description: r?['description']?.toString() ??
                (description != null ? description.trim() : _currentRoom!.description),
            announcement: r?['announcement']?.toString() ??
                (announcement != null ? announcement.trim() : _currentRoom!.announcement),
            roomMode: r?['roomMode']?.toString() ?? (roomMode ?? _currentRoom!.roomMode),
            category: r?['category']?.toString() ?? (category ?? _currentRoom!.category),
            theme: r?['theme']?.toString() ?? (theme ?? _currentRoom!.theme),
            partnerSeatMode:
                r?['partnerSeatMode']?.toString() ?? (partnerSeatMode ?? _currentRoom!.partnerSeatMode),
            partnerSeatForOwner: r?['partnerSeatForOwner'] != null
                ? r!['partnerSeatForOwner'] == true
                : (partnerSeatForOwner ?? _currentRoom!.partnerSeatForOwner),
            normalPartnerSeat: r?['normalPartnerSeat'] != null
                ? r!['normalPartnerSeat'] == true
                : (normalPartnerSeat ?? _currentRoom!.normalPartnerSeat),
            highQualityMode: r?['highQualityMode'] != null
                ? r!['highQualityMode'] == true
                : (highQualityMode ?? _currentRoom!.highQualityMode),
            banTextChat: r?['banTextChat'] != null
                ? r!['banTextChat'] == true
                : (banTextChat ?? _currentRoom!.banTextChat),
            noImages: r?['noImages'] != null
                ? r!['noImages'] == true
                : (noImages ?? _currentRoom!.noImages),
            isLocked: r?['isLocked'] != null
                ? r!['isLocked'] == true
                : (isLocked ?? _currentRoom!.isLocked),
            hasPin: r?['hasPin'] != null
                ? r!['hasPin'] == true
                : (isLocked == false
                    ? false
                    : (pin != null ? pin.trim().isNotEmpty : _currentRoom!.hasPin)),
          );
          if (highQualityMode != null) {
            unawaited(ZegoVoiceService().setHighQualityMode(highQualityMode));
          }
          if (didModeChange) {
            _resetRoomMediaAndSeatsForModeChange();
          }
          notifyListeners();
          return true;
        }
      }
    } catch (e) {
      debugPrint('[VoiceRoomController] Update room info error: $e');
    }
    return false;
  }

  /// Follow this specific voice room (per-room Fans)
  Future<bool> followRoom(int roomId) async {
    try {
      final token = await AuthService().getToken();
      final res = await http.post(
        ApiConfig.uri('/api/voice-rooms/$roomId/fans'),
        headers: {
          'Content-Type': 'application/json',
          if (token != null) 'Authorization': 'Bearer $token',
        },
      );
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        if (data['ok'] == true) {
          if (_currentRoom != null && _currentRoom!.id == roomId) {
            final newCount = data['fansCount'] is int
                ? data['fansCount'] as int
                : (_currentRoom!.fansCount + 1);
            _currentRoom = _currentRoom!.copyWith(
              isRoomFan: true,
              fansCount: newCount,
            );
            notifyListeners();
          }
          return true;
        }
      }
    } catch (e) {
      debugPrint('[VoiceRoomController] followRoom error: $e');
    }
    return false;
  }

  /// Unfollow this specific voice room (per-room Fans)
  Future<bool> unfollowRoom(int roomId) async {
    try {
      final token = await AuthService().getToken();
      final res = await http.delete(
        ApiConfig.uri('/api/voice-rooms/$roomId/fans'),
        headers: {
          'Content-Type': 'application/json',
          if (token != null) 'Authorization': 'Bearer $token',
        },
      );
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        if (data['ok'] == true) {
          if (_currentRoom != null && _currentRoom!.id == roomId) {
            final newCount = data['fansCount'] is int
                ? data['fansCount'] as int
                : (_currentRoom!.fansCount > 0 ? _currentRoom!.fansCount - 1 : 0);
            _currentRoom = _currentRoom!.copyWith(
              isRoomFan: false,
              fansCount: newCount,
            );
            notifyListeners();
          }
          return true;
        }
      }
    } catch (e) {
      debugPrint('[VoiceRoomController] unfollowRoom error: $e');
    }
    return false;
  }

  /// Fetch blocked users for a room (host/admin only)
  Future<List<VoiceRoomUser>> fetchBlockedUsers(int roomId) async {
    try {
      final token = await AuthService().getToken();
      final res = await http.get(
        ApiConfig.uri('/api/voice-rooms/$roomId/blocks'),
        headers: {
          'Content-Type': 'application/json',
          if (token != null) 'Authorization': 'Bearer $token',
        },
      );
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        if (data['ok'] == true && data['blocks'] is List) {
          return (data['blocks'] as List)
              .map((b) => VoiceRoomUser.fromJson(Map<String, dynamic>.from(b)))
              .toList();
        }
      }
    } catch (e) {
      debugPrint('[VoiceRoomController] fetchBlockedUsers error: $e');
    }
    return <VoiceRoomUser>[];
  }

  /// Block a user from this room (Host only)
  Future<bool> blockUser(int roomId, int targetUserId) async {
    try {
      final token = await AuthService().getToken();
      final res = await http.post(
        ApiConfig.uri('/api/voice-rooms/$roomId/blocks'),
        headers: {
          'Content-Type': 'application/json',
          if (token != null) 'Authorization': 'Bearer $token',
        },
        body: jsonEncode({'userId': targetUserId}),
      );
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        if (data['ok'] == true) {
          if (_currentRoom != null && _currentRoom!.id == roomId) {
            _audienceMembers.removeWhere((u) => u.id == targetUserId);
            notifyListeners();
          }
          return true;
        }
      }
    } catch (e) {
      debugPrint('[VoiceRoomController] blockUser error: $e');
    }
    return false;
  }

  /// Unblock a user from this room (Host only)
  Future<bool> unblockUser(int roomId, int targetUserId) async {
    try {
      final token = await AuthService().getToken();
      final res = await http.delete(
        ApiConfig.uri('/api/voice-rooms/$roomId/blocks/$targetUserId'),
        headers: {
          'Content-Type': 'application/json',
          if (token != null) 'Authorization': 'Bearer $token',
        },
      );
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        return data['ok'] == true;
      }
    } catch (e) {
      debugPrint('[VoiceRoomController] unblockUser error: $e');
    }
    return false;
  }

  /// Fetch list of room admins
  Future<List<VoiceRoomUser>> fetchAdmins(int roomId) async {
    try {
      final res = await http.get(ApiConfig.uri('/api/voice-rooms/$roomId/admins'));
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        if (data['ok'] == true && data['admins'] is List) {
          final admins = (data['admins'] as List)
              .map((a) => VoiceRoomUser.fromJson(Map<String, dynamic>.from(a)))
              .toList();
          if (_currentRoom != null && _currentRoom!.id == roomId) {
            _currentRoom = _currentRoom!.copyWith(admins: admins);
            notifyListeners();
          }
          return admins;
        }
      }
    } catch (e) {
      debugPrint('[VoiceRoomController] fetchAdmins error: $e');
    }
    try {
      return _currentRoom?.admins ?? <VoiceRoomUser>[];
    } catch (_) {
      return <VoiceRoomUser>[];
    }
  }

  /// Add a room admin (host only, max 4 admins)
  Future<Map<String, dynamic>> addAdmin(int roomId, {int? targetUserId, String? identifier}) async {
    try {
      final token = await AuthService().getToken();
      final res = await http.post(
        ApiConfig.uri('/api/voice-rooms/$roomId/admins'),
        headers: {
          'Content-Type': 'application/json',
          if (token != null) 'Authorization': 'Bearer $token',
        },
        body: jsonEncode({
          if (targetUserId != null) 'targetUserId': targetUserId,
          if (identifier != null && identifier.trim().isNotEmpty) 'identifier': identifier.trim(),
        }),
      );

      final data = jsonDecode(res.body);
      if (res.statusCode == 200 && data['ok'] == true) {
        if (data['admins'] is List) {
          final admins = (data['admins'] as List)
              .map((a) => VoiceRoomUser.fromJson(Map<String, dynamic>.from(a)))
              .toList();
          if (_currentRoom != null && _currentRoom!.id == roomId) {
            _currentRoom = _currentRoom!.copyWith(admins: admins);
            notifyListeners();
          }
        }
        return {'ok': true, 'message': data['message'] ?? 'Admin added'};
      }
      return {'ok': false, 'error': data['error'] ?? 'Failed to add admin'};
    } catch (e) {
      debugPrint('[VoiceRoomController] addAdmin error: $e');
      return {'ok': false, 'error': e.toString()};
    }
  }

  /// Remove a room admin (host only)
  Future<bool> removeAdmin(int roomId, int targetUserId) async {
    try {
      final token = await AuthService().getToken();
      final res = await http.delete(
        ApiConfig.uri('/api/voice-rooms/$roomId/admins/$targetUserId'),
        headers: {
          if (token != null) 'Authorization': 'Bearer $token',
        },
      );

      final data = jsonDecode(res.body);
      if (res.statusCode == 200 && data['ok'] == true) {
        if (data['admins'] is List) {
          final admins = (data['admins'] as List)
              .map((a) => VoiceRoomUser.fromJson(Map<String, dynamic>.from(a)))
              .toList();
          if (_currentRoom != null && _currentRoom!.id == roomId) {
            _currentRoom = _currentRoom!.copyWith(admins: admins);
            notifyListeners();
          }
        }
        return true;
      }
    } catch (e) {
      debugPrint('[VoiceRoomController] removeAdmin error: $e');
    }
    return false;
  }

  /// Lock or unlock room (Host only, with optional 4-digit PIN)
  Future<bool> toggleRoomLock(bool isLocked, {String? pin}) async {
    if (_currentRoom == null) return false;

    try {
      final token = await AuthService().getToken();
      final res = await http.patch(
        ApiConfig.uri('/api/voice-rooms/${_currentRoom!.id}'),
        headers: {
          'Content-Type': 'application/json',
          if (token != null) 'Authorization': 'Bearer $token',
        },
        body: jsonEncode({
          'isLocked': isLocked,
          if (isLocked && pin != null) 'pin': pin.trim(),
        }),
      );

      if (res.statusCode == 200) {
        _currentRoom = _currentRoom!.copyWith(
          isLocked: isLocked,
          hasPin: isLocked && pin != null && pin.trim().isNotEmpty,
        );
        notifyListeners();
        return true;
      }
    } catch (e) {
      debugPrint('[VoiceRoomController] Toggle lock error: $e');
    }
    return false;
  }

  /// Verify 4-digit PIN to enter locked room
  Future<bool> verifyRoomPin(int roomId, String pin) async {
    try {
      final token = await AuthService().getToken();
      final res = await http.post(
        ApiConfig.uri('/api/voice-rooms/$roomId/verify-pin'),
        headers: {
          'Content-Type': 'application/json',
          if (token != null) 'Authorization': 'Bearer $token',
        },
        body: jsonEncode({'pin': pin.trim()}),
      );

      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        final verified = data['ok'] == true && data['verified'] == true;
        if (verified) _verifiedPins[roomId] = pin.trim();
        return verified;
      }
    } catch (e) {
      debugPrint('[VoiceRoomController] verifyRoomPin error: $e');
    }
    return false;
  }

  /// Refreshes room details (seats, admins, host presence) directly from the API
  Future<void> refreshRoomDetails([int? targetRoomId]) async {
    final roomId = targetRoomId ?? _currentRoom?.id;
    if (roomId == null) return;

    try {
      final token = await AuthService().getToken();
      final res = await http.get(
        ApiConfig.uri('/api/voice-rooms/$roomId'),
        headers: {
          'Content-Type': 'application/json',
          if (token != null) 'Authorization': 'Bearer $token',
        },
      );

      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        // `restricted` hides the seats, music and audio code of a locked room. While
        // reconnecting that only means the join was not processed yet, so keep what we have.
        if (data['ok'] == true &&
            data['room'] is Map &&
            data['room']['restricted'] != true &&
            _currentRoom != null &&
            _currentRoom!.id == roomId) {
          final refreshedRoom = VoiceRoom.fromJson(Map<String, dynamic>.from(data['room']));
          final liveAudience = refreshedRoom.audienceCount > 0
              ? refreshedRoom.audienceCount
              : (_currentRoom!.audienceCount > 0 ? _currentRoom!.audienceCount : 1);
          _currentRoom = refreshedRoom.copyWith(
            audienceCount: liveAudience,
            isHostInRoom: isHost ? true : refreshedRoom.isHostInRoom,
          );
          _useServerGuards(refreshedRoom.guards);

          // Re-sync Zego room if enterRoom started with an empty roomCode fallback ('room_<id>')
          // while the authoritative server room has a canonical roomCode.
          final canonicalZegoRoomId = refreshedRoom.roomCode.isNotEmpty
              ? refreshedRoom.roomCode
              : 'room_${refreshedRoom.id}';
          if (ZegoVoiceService().currentRoomId != null &&
              ZegoVoiceService().currentRoomId != canonicalZegoRoomId &&
              _currentUser != null) {
            debugPrint(
              '[VoiceRoomController] Re-syncing Zego roomId ${ZegoVoiceService().currentRoomId} -> $canonicalZegoRoomId',
            );
            final visit = _visit;
            final connected = await _connectAudio();
            if (visit != _visit) return;
            if (!connected) _retryAudio(visit);
          }

          // Re-sync local seat state
          final myId = _currentUser?.id?.toString();
          if (isHost) {
            _mySeatIndex = 99;
          } else if (myId != null) {
            int? foundSeat;
            bool foundMuted = false;
            bool foundForceMuted = false;
            for (final s in refreshedRoom.seats) {
              if (s.user?.id.toString() == myId) {
                foundSeat = s.seatIndex;
                foundMuted = s.isMuted;
                foundForceMuted = s.isForceMuted;
                break;
              }
            }
            if (foundSeat != _mySeatIndex) {
              _mySeatIndex = foundSeat;
              if (foundSeat != null) {
                _applyGuestSeatMicPreference(
                  userId: myId,
                  seatIndex: foundSeat,
                  serverMuted: foundMuted,
                  serverForceMuted: foundForceMuted,
                );
              } else {
                await ZegoVoiceService().stopSpeaking();
              }
            } else if (foundSeat != null && foundForceMuted) {
              _applyMissedForceMute();
            }
          }
          // Sync music state from HTTP snapshot if available
          if (data['room'] is Map && data['room']['musicState'] != null) {
            _handleRoomMusicUpdated(data['room']['musicState']);
          }
          if (data['room'] is Map && data['room']['videoState'] != null) {
            _handleRoomVideoUpdated(data['room']['videoState']);
          }
          // Keep the initial join Notice bubble in sync with the latest announcement
          final freshNotice = refreshedRoom.announcement.trim().isNotEmpty
              ? refreshedRoom.announcement.trim()
              : refreshedRoom.description.trim();
          final noticeIdx =
              _messages.indexWhere((m) => m.id.startsWith('sys-desc-'));
          if (noticeIdx != -1) {
            final existing = _messages[noticeIdx];
            _messages[noticeIdx] = VoiceRoomMessage(
              id: existing.id,
              message:
                  'Notice: ${freshNotice.isNotEmpty ? freshNotice : "Welcome to ${refreshedRoom.title}!"}',
              sender: existing.sender,
              createdAt: existing.createdAt,
              isSystem: true,
            );
          }
          notifyListeners();
        }
      }
    } catch (e) {
      debugPrint('[VoiceRoomController] refreshRoomDetails error: $e');
    }
  }

  void _emitJoin(dynamic socket, int roomId, User user) {
    final pin = _verifiedPins[roomId];
    socket.emit('voice_room:join', {
      'roomId': roomId,
      if (pin != null) 'pin': pin,
      'user': {
        'id': user.id,
        'username': user.username,
        'fullName': user.fullName ?? user.username,
        'avatarUrl': user.avatarUrl ?? '',
        'avatarFrame': user.avatarFrame,
        'charmPoints': user.charmPoints,
        'gender': user.gender ?? '',
      },
    });
  }

  /// The server no longer counts this connection as in the room. Join again (it
  /// answers with a refusal if the user really may not be here).
  void _rejoinCurrentRoom() {
    final room = _currentRoom;
    final user = currentUser;
    final socket = FeedService.getSocket();
    if (room == null || user == null || socket == null || !socket.connected) return;
    final now = DateTime.now();
    if (_lastRejoinAt != null && now.difference(_lastRejoinAt!).inSeconds < 5) return;
    _lastRejoinAt = now;
    _emitJoin(socket, room.id, user);
  }

  Future<String> _fetchRoomCode(int roomId) async {
    try {
      final token = await AuthService().getToken();
      final res = await http.get(
        ApiConfig.uri('/api/voice-rooms/$roomId'),
        headers: {
          'Content-Type': 'application/json',
          if (token != null) 'Authorization': 'Bearer $token',
        },
      ).timeout(const Duration(seconds: 8));
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        if (data['ok'] == true && data['room'] is Map) {
          return data['room']['roomCode']?.toString() ?? '';
        }
      }
    } catch (e) {
      debugPrint('[VoiceRoomController] fetchRoomCode error: $e');
    }
    return '';
  }

  /// Takes the user out of the room (audio included) and tells the UI why.
  Future<void> _forceExit(String message) async {
    if (_currentRoom == null) return;
    _forcedExitToken++;
    final leaving = leaveRoom();
    _showNotice(message); // closes the screen now, not after the audio has shut down
    await leaving;
  }

  /// A host or admin muted this seat while the connection was down: the event was
  /// missed, so the microphone has to be closed from the room snapshot instead.
  void _applyMissedForceMute() {
    if (_isMuted) return;
    _isMuted = true;
    unawaited(ZegoVoiceService().setMuted(true));
  }

  /// Joins a voice room, connects Zego audio, and registers socket listeners. When several rooms
  /// are tapped quickly the last one wins, and the others return false.
  Future<bool> enterRoom(VoiceRoom room, User user, {bool minimized = false}) async {
    // Already on the way into this room (e.g. a double tap): wait for that instead of starting over
    final entering = _entering;
    if (entering != null && entering.roomId == room.id && !await entering.done) return false;

    // If already in the same room, just un-minimize
    if (_currentRoom?.id == room.id) {
      _isMinimized = minimized;
      unawaited(_persistActiveRoomSession(room.id, user.id.toString()));
      unawaited(VoiceRoomForegroundService.start(
        roomId: room.id.toString(),
        title: 'In a voiceroom. ID: ${room.id}',
        text: 'Tap to return',
      ));
      if (!minimized) {
        VoiceRoomVideoPlayerService().onRoomMaximized();
      }
      notifyListeners();
      return true;
    }

    // Leave previous room if any; the audio service hangs it up before connecting to this one
    if (_currentRoom != null) unawaited(leaveRoom());

    final done = _enterRoom(room, user, ++_visit, minimized: minimized);
    _entering = (roomId: room.id, done: done);
    try {
      return await done;
    } finally {
      if (identical(_entering?.done, done)) _entering = null;
    }
  }

  Future<bool> _enterRoom(VoiceRoom room, User user, int visit, {required bool minimized}) async {
    // Silence any playing profile music, playlists, or external media
    silenceExternalAudio();

    await _loadAudioPreferences(user.id.toString());
    if (visit != _visit) return false;

    final isUserHost = room.host.id.toString() == user.id.toString();

    _currentRoom = room.copyWith(
      audienceCount: room.audienceCount > 0 ? room.audienceCount : 1,
      isHostInRoom: isUserHost ? true : room.isHostInRoom,
    );
    _currentUser = user;
    _isMinimized = minimized;
    _isMusicPillVisible = true;
    _musicBroadcasterId = null;
    unawaited(_persistActiveRoomSession(room.id, user.id.toString()));
    _mySeatIndex = null;
    _isSpeakerMuted = _preferredSpeakerMuted;
    VoiceRoomVideoPlayerService().applySpeakerMute(_isSpeakerMuted);
    _isMuted = _preferredMicMuted;
    _isHostMuted = isUserHost ? _preferredMicMuted : false;
    _hostSoundLevel = 0.0;
    coupleHeartEntranceTracker.clear();
    _messages.clear();

    bool initialSeatServerMuted = false;
    bool initialSeatForceMuted = false;
    if (isUserHost) {
      // Host automatically occupies the main Stage Seat (seat 99)
      _mySeatIndex = 99;
      _isMuted = _preferredMicMuted;
      _isHostMuted = _preferredMicMuted;
      // Ensure host is removed from any guest seats in memory
      for (int i = 0; i < room.seats.length; i++) {
        if (room.seats[i].user?.id.toString() == user.id.toString()) {
          room.seats[i] = room.seats[i].copyWith(clearUser: true, user: null);
        }
      }
    } else {
      // Check if guest is already in a seat in the room
      for (final seat in room.seats) {
        if (seat.user?.id.toString() == user.id.toString()) {
          _mySeatIndex = seat.seatIndex;
          initialSeatServerMuted = seat.isMuted;
          initialSeatForceMuted = seat.isForceMuted;
          _isMuted = seat.isForceMuted ? true : _preferredMicMuted;
          break;
        }
      }
    }

    // The lobby leaves out the audio code of a locked room; get it now that the PIN was entered
    if (room.roomCode.isEmpty) {
      final roomCode = await _fetchRoomCode(room.id);
      if (visit != _visit) return false;
      if (roomCode.isNotEmpty) {
        _currentRoom = _currentRoom!.copyWith(roomCode: roomCode);
      }
    }

    // Connect to ZegoCloud RTC with saved speaker and mic preferences applied immediately
    ZegoVoiceService().onAudioLost = _onAudioLost;
    final audioOk = await _connectAudio();
    if (visit != _visit) return false;
    if (!audioOk) _retryAudio(visit);

    // Setup Socket.io listeners
    _setupSocketListeners();

    // Fetch latest fresh room details (seats, presence, admins, musicState) before screen mounts
    try {
      await refreshRoomDetails(room.id);
    } catch (_) {}
    if (visit != _visit) return false;

    // Emit join
    void sendJoin(dynamic s) {
      if (s == null || s.connected != true) return;
      debugPrint('[VoiceRoomController] 🚪 Emitting voice_room:join: roomId=${room.id}, userId=${user.id}');
      _emitJoin(s, room.id, user);
      if (isUserHost && _isMuted) {
        s.emit('voice_room:toggle_host_mute', {
          'roomId': room.id,
          'isMuted': true,
        });
      } else if (!isUserHost &&
          _mySeatIndex != null &&
          !initialSeatForceMuted &&
          _isMuted != initialSeatServerMuted) {
        s.emit('voice_room:toggle_mute_seat', {
          'roomId': room.id,
          'seatIndex': _mySeatIndex,
          'isMuted': _isMuted,
          'isForceMute': false,
        });
      }
    }

    final socket = FeedService.getSocket();
    if (socket != null && socket.connected) {
      sendJoin(socket);
    } else {
      FeedService.onSocketReady((s) {
        if (visit != _visit) return;
        _setupSocketListeners();
        sendJoin(s);
      });
    }

    // Initial messages upon entering room (Description, Regulations & High Quality notice)
    final effectiveRoom = _currentRoom ?? room;
    final roomDesc = effectiveRoom.announcement.trim().isNotEmpty
        ? effectiveRoom.announcement.trim()
        : effectiveRoom.description.trim();
    _messages.add(
      VoiceRoomMessage(
        id: 'sys-desc-${DateTime.now().millisecondsSinceEpoch}',
        message: 'Notice: ${roomDesc.isNotEmpty ? roomDesc : "Welcome to ${effectiveRoom.title}!"}',
        sender: VoiceRoomUser(id: 0, username: 'Notice', fullName: 'Notice', avatarUrl: ''),
        createdAt: DateTime.now(),
        isSystem: true,
      ),
    );

    _messages.add(
      VoiceRoomMessage(
        id: 'sys-regulations-${DateTime.now().millisecondsSinceEpoch}',
        message: 'System: Violence, pornography, gambling, scamming, and vulgarity are strictly forbidden in the voice room. We advocate healthy gaming and internet police officers will be cruising 24/7. Please report whenever you find any violations and abide by Regulations Of The Voice Room.',
        sender: VoiceRoomUser(id: 0, username: 'System', fullName: 'System', avatarUrl: ''),
        createdAt: DateTime.now().add(const Duration(milliseconds: 50)),
        isSystem: true,
      ),
    );

    _messages.add(
      VoiceRoomMessage(
        id: 'sys-hq-${DateTime.now().millisecondsSinceEpoch}',
        message: 'System: This room applies high quality mode. The tone quality will be improved and more traffic will be consumed.',
        sender: VoiceRoomUser(id: 0, username: 'System', fullName: 'System', avatarUrl: ''),
        createdAt: DateTime.now().add(const Duration(milliseconds: 100)),
        isSystem: true,
      ),
    );

    // Bind sound levels to seats (remove first to prevent duplicate listeners on rapid re-entry)
    _soundSubscription?.cancel();
    ZegoVoiceService().soundLevelsNotifier.removeListener(_onSoundLevelsUpdated);
    ZegoVoiceService().mySoundLevelNotifier.removeListener(_onMySoundLevelUpdated);
    ZegoVoiceService().mediaPlayerStateNotifier.removeListener(_onZegoMediaPlayerStateChanged);
    ZegoVoiceService().mediaPlayerDurationNotifier.removeListener(_onZegoMediaPlayerDurationChanged);
    ZegoVoiceService().soundLevelsNotifier.addListener(_onSoundLevelsUpdated);
    ZegoVoiceService().mySoundLevelNotifier.addListener(_onMySoundLevelUpdated);
    ZegoVoiceService().onMusicCompleted = () => _onTrackCompleted(fromZego: true);
    ZegoVoiceService().mediaPlayerStateNotifier.addListener(_onZegoMediaPlayerStateChanged);
    ZegoVoiceService().mediaPlayerDurationNotifier.addListener(_onZegoMediaPlayerDurationChanged);

    // Keep host & room connection alive with periodic heartbeat
    _startHeartbeat();

    // Start ongoing foreground service to keep voice room connection & audio alive in background
    unawaited(VoiceRoomForegroundService.start(
      roomId: room.id.toString(),
      title: 'In a voiceroom. ID: ${room.id}',
      text: 'Tap to return',
    ));

    notifyListeners();
    return true;
  }

  void _onSoundLevelsUpdated() {
    if (_currentRoom == null) return;
    final levels = ZegoVoiceService().soundLevelsNotifier.value;
    bool changed = false;

    final roomCode = _currentRoom!.roomCode.isNotEmpty
        ? _currentRoom!.roomCode
        : 'room_${_currentRoom!.id}';

    // Track remote host sound level if not local host
    if (!isHost) {
      final hostStreamId =
          'stream_${roomCode}_user_${_currentRoom!.host.id}_seat_99';
      final hostLvl = levels[hostStreamId] ?? 0.0;
      if ((_hostSoundLevel - hostLvl).abs() > 2.0) {
        _hostSoundLevel = hostLvl;
        changed = true;
      }
    }

    for (final seat in _currentRoom!.seats) {
      if (seat.user != null) {
        final streamId =
            'stream_${roomCode}_user_${seat.user!.id}_seat_${seat.seatIndex}';
        final lvl = levels[streamId] ?? 0.0;
        if ((seat.soundLevel - lvl).abs() > 2.0) {
          seat.soundLevel = lvl;
          changed = true;
        }
      } else {
        if (seat.soundLevel > 0) {
          seat.soundLevel = 0;
          changed = true;
        }
      }
    }

    if (changed) {
      soundLevelTick.value++;
    }
  }

  void _onMySoundLevelUpdated() {
    if (_currentRoom == null) return;
    final lvl = ZegoVoiceService().mySoundLevelNotifier.value;
    if (isHost) {
      if ((_hostSoundLevel - lvl).abs() > 2.0) {
        _hostSoundLevel = lvl;
        soundLevelTick.value++;
      }
    } else if (_mySeatIndex != null &&
        _mySeatIndex! >= 0 &&
        _mySeatIndex! < _currentRoom!.seats.length) {
      final seat = _currentRoom!.seats[_mySeatIndex!];
      if (seat.user != null) {
        if ((seat.soundLevel - lvl).abs() > 2.0) {
          seat.soundLevel = lvl;
          soundLevelTick.value++;
        }
      } else if (seat.soundLevel != 0.0) {
        seat.soundLevel = 0.0;
        soundLevelTick.value++;
      }
    }
  }

  void _onZegoMediaPlayerStateChanged() {
    if (!isMusicBroadcaster) return;
    final state = ZegoVoiceService().mediaPlayerStateNotifier.value;
    if (_roomCdnTrack == null && _musicQueue.isEmpty) {
      if (_isRoomMusicPlaying || _localPlaybackActive) {
        _isRoomMusicPlaying = false;
        _localPlaybackActive = false;
        notifyListeners();
      }
      return;
    }
    final isPlaying = state == ZegoMediaPlayerState.Playing;
    if (isPlaying && _roomCdnTrack != null) {
      _localPlaybackActive = true;
      _currentPlayingTrackId = _roomCdnTrack!.id;
      _isRoomMusicLoading = false;
      _startHostMusicSyncTimer();
    }
    if (_isRoomMusicPlaying != isPlaying && state != ZegoMediaPlayerState.NoPlay) {
      _isRoomMusicPlaying = isPlaying;
      notifyListeners();
    }
  }

  void _onZegoMediaPlayerDurationChanged() {
    _roomMusicCurrentDuration = ZegoVoiceService().mediaPlayerDurationNotifier.value;
    notifyListeners();
  }

  void _removeSocketListeners() {
    final socket = FeedService.getSocket();
    if (socket == null) return;

    socket.off('voice_room:sync_state');
    socket.off('voice_room:host_presence');
    socket.off('voice_room:seat_updated');
    socket.off('voice_room:couple_updated');
    socket.off('voice_room:seat_reaction');
    socket.off('voice_room:seat_mute_changed');
    socket.off('voice_room:seat_lock_changed');
    socket.off('voice_room:host_mute_changed');
    socket.off('voice_room:audience_updated');
    socket.off('voice_room:new_message');
    socket.off('voice_room:error');
    socket.off('voice_room:gift_broadcast');
    socket.off('voice_room:gift_error');
    socket.off('voice_room:guards_updated');
    socket.off('voice_room:flirt_broadcast');
    socket.off('voice_room:kicked_from_seat');
    socket.off('voice_room:closed');
    socket.off('voice_room:user_joined');
    socket.off('voice_room:user_left');
    socket.off('voice_room:info_updated');
    socket.off('voice_room:fans_updated');
    socket.off('voice_room:user_blocked');
    socket.off('voice_room:admins_updated');
    socket.off('voice_room:music_updated');
    socket.off('voice_room:video_updated');
    socket.off('voice_room:music_volume');
    socket.off('voice_room:music_mode');
    socket.off('voice_room:music_sync');
    socket.off('voice_room:music_host_transferred');
    if (_onSocketConnect != null) {
      socket.off('connect', _onSocketConnect);
      _onSocketConnect = null;
    }
  }

  void _setupSocketListeners() {
    final socket = FeedService.getSocket();
    if (socket == null) {
      FeedService.onSocketReady((_) {
        if (_currentRoom != null) {
          _setupSocketListeners();
        }
      });
      return;
    }

    _removeSocketListeners();

    // On socket reconnect: re-emit voice_room:join and refresh room details
    // Store handler reference so we never clobber global FeedService/PresenceService connect listeners!
    _onSocketConnect = (_) {
      final user = currentUser;
      if (_currentRoom != null && user != null) {
        _emitJoin(socket, _currentRoom!.id, user);
        _sendHeartbeat();
        unawaited(refreshRoomDetails(_currentRoom!.id));
      }
    };
    socket.on('connect', _onSocketConnect!);

    // Complete snapshot of occupied seats and host status received from server
    socket.on('voice_room:sync_state', (data) {
      if (data is! Map || _currentRoom == null) return;
      final roomId = data['roomId'];
      if (roomId != null && roomId.toString() != _currentRoom!.id.toString()) return;

      final rawSeats = data['seats'];
      if (rawSeats is List) {
        final syncedSeats = rawSeats
            .map((s) => VoiceSeat.fromJson(Map<String, dynamic>.from(s)))
            .toList();

        // Host never occupies guest seats
        if (isHost) {
          final myId = currentUser?.id?.toString();
          for (int i = 0; i < syncedSeats.length; i++) {
            if (syncedSeats[i].user?.id.toString() == myId) {
              syncedSeats[i] = syncedSeats[i].copyWith(clearUser: true, user: null);
            }
          }
        }

        // Deduplicate seats: each user can only occupy one seat
        final seenUserIds = <String>{};
        for (int i = 0; i < syncedSeats.length; i++) {
          final u = syncedSeats[i].user;
          if (u != null) {
            final uid = u.id.toString();
            if (seenUserIds.contains(uid)) {
              syncedSeats[i] = syncedSeats[i].copyWith(clearUser: true, user: null);
            } else {
              seenUserIds.add(uid);
            }
          }
        }

        final hostPresent = isHost ? true : (data['isHostInRoom'] == true);
        if (data['guards'] is List) _useServerGuards(_parseGuards(data['guards']));
        if (data['audience'] is List) {
          _audienceMembers = (data['audience'] as List)
              .whereType<Map>()
              .map((u) => VoiceRoomUser.fromJson(Map<String, dynamic>.from(u)))
              .toList();
        }
        var updatedHost = _currentRoom!.host;
        if (data['hostCouple'] is Map) {
          final hc = Map<String, dynamic>.from(data['hostCouple']);
          final hcUserId = int.tryParse(hc['userId']?.toString() ?? '');
          if (hcUserId == null || hcUserId == updatedHost.id) {
            updatedHost = applyCouplePayloadToUser(updatedHost, hc);
          }
        }
        _currentRoom = _currentRoom!.copyWith(
          host: updatedHost,
          seats: syncedSeats,
          isHostInRoom: hostPresent,
          audienceCount: data['audienceCount'] is int ? data['audienceCount'] : _currentRoom!.audienceCount,
        );

        // Sync local mic seat state if guest
        final localUser = currentUser;
        if (!isHost && localUser != null) {
          final myId = localUser.id.toString();
          int? mySeat;
          bool myMuted = false;
          bool myForceMuted = false;
          for (final s in syncedSeats) {
            if (s.user?.id.toString() == myId) {
              mySeat = s.seatIndex;
              myMuted = s.isMuted;
              myForceMuted = s.isForceMuted;
              break;
            }
          }
          if (mySeat != _mySeatIndex) {
            _mySeatIndex = mySeat;
            if (mySeat != null) {
              _applyGuestSeatMicPreference(
                userId: myId,
                seatIndex: mySeat,
                serverMuted: myMuted,
                serverForceMuted: myForceMuted,
              );
            } else {
              ZegoVoiceService().stopSpeaking();
            }
          } else if (mySeat != null) {
            if (myForceMuted) {
              _applyMissedForceMute();
            } else if (myMuted != _isMuted) {
              // Muted or unmuted while offline: the others still see the old mic icon
              for (final seat in _currentRoom!.seats) {
                if (seat.seatIndex == mySeat) seat.isMuted = _isMuted;
              }
              socket.emit('voice_room:toggle_mute_seat', {
                'roomId': _currentRoom!.id,
                'seatIndex': mySeat,
                'isMuted': _isMuted,
                'isForceMute': false,
              });
            }
          }
        }

        notifyListeners();
      }

      // Sync room music & video state snapshots
      if (data['musicState'] != null) {
        _handleRoomMusicUpdated(data['musicState']);
      }
      if (data['videoState'] != null) {
        _handleRoomVideoUpdated(data['videoState']);
      }
    });

    // Real-time host presence changes (entered, left, disconnected)
    socket.on('voice_room:host_presence', (data) {
      if (data is! Map || _currentRoom == null) return;
      final roomId = data['roomId'];
      if (roomId != null && roomId.toString() != _currentRoom!.id.toString()) return;

      final isHostIn = isHost ? true : (data['isHostInRoom'] == true);
      _currentRoom = _currentRoom!.copyWith(isHostInRoom: isHostIn);
      notifyListeners();
    });

    socket.on('voice_room:info_updated', (data) {
      if (data is! Map || _currentRoom == null) return;
      final roomId = data['roomId'];
      if (roomId != null && roomId.toString() != _currentRoom!.id.toString()) return;

      final newTitle = data['title']?.toString();
      final coverUrl = data['coverUrl']?.toString();
      final description = data['description']?.toString();
      final announcement = data['announcement']?.toString();
      final roomMode = data['roomMode']?.toString();
      final category = data['category']?.toString();
      final theme = data['theme']?.toString();
      final partnerSeatMode = data['partnerSeatMode']?.toString();
      final partnerSeatForOwner = data['partnerSeatForOwner'] != null
          ? data['partnerSeatForOwner'] == true
          : null;
      final normalPartnerSeat = data['normalPartnerSeat'] != null
          ? data['normalPartnerSeat'] == true
          : null;
      final isLocked = data['isLocked'] == true;
      final hasPin = data['hasPin'] == true;
      final highQualityMode = data['highQualityMode'] != null
          ? data['highQualityMode'] == true
          : null;
      final banTextChat = data['banTextChat'] != null
          ? data['banTextChat'] == true
          : null;
      final noImages = data['noImages'] != null
          ? data['noImages'] == true
          : null;

      final prevMode = _currentRoom!.roomMode.trim().toLowerCase();
      final nextMode = (roomMode ?? _currentRoom!.roomMode).trim().toLowerCase();
      final didModeChange = data['modeChanged'] == true ||
          (roomMode != null && prevMode != nextMode);

      _currentRoom = _currentRoom!.copyWith(
        title: newTitle ?? _currentRoom!.title,
        coverUrl: coverUrl ?? _currentRoom!.coverUrl,
        description: description ?? _currentRoom!.description,
        announcement: announcement ?? _currentRoom!.announcement,
        roomMode: roomMode ?? _currentRoom!.roomMode,
        category: category ?? _currentRoom!.category,
        theme: theme ?? _currentRoom!.theme,
        partnerSeatMode: partnerSeatMode ?? _currentRoom!.partnerSeatMode,
        partnerSeatForOwner: partnerSeatForOwner ?? _currentRoom!.partnerSeatForOwner,
        normalPartnerSeat: normalPartnerSeat ?? _currentRoom!.normalPartnerSeat,
        highQualityMode: highQualityMode ?? _currentRoom!.highQualityMode,
        banTextChat: banTextChat ?? _currentRoom!.banTextChat,
        noImages: noImages ?? _currentRoom!.noImages,
        isLocked: data['isLocked'] != null ? isLocked : _currentRoom!.isLocked,
        hasPin: data['hasPin'] != null ? hasPin : _currentRoom!.hasPin,
      );
      if (highQualityMode != null) {
        unawaited(ZegoVoiceService().setHighQualityMode(highQualityMode));
      }
      if (didModeChange) {
        _resetRoomMediaAndSeatsForModeChange();
      } else if (roomMode != null && roomMode.trim().toLowerCase() != 'video' && _videoState.isActive) {
        _videoState = VoiceRoomVideoState.empty;
        VoiceRoomVideoPlayerService().reset();
      } else if (roomMode != null && roomMode.trim().toLowerCase() == 'video' && _videoState.isActive) {
        VoiceRoomVideoPlayerService().syncWithRoomState(
          _videoState,
          isVideoMode: true,
          speakerMuted: _isSpeakerMuted,
        );
      }
      notifyListeners();
    });

    socket.on('voice_room:error', (data) {
      if (data is! Map || _currentRoom == null) return;
      final message = data['message']?.toString().trim() ?? '';
      if (message.isEmpty) return;
      final code = data['code']?.toString() ?? '';
      if (data['joinRefused'] == true) {
        if (data['roomId']?.toString() != _currentRoom!.id.toString()) return;
        if (code == 'ROOM_PIN_REQUIRED') _verifiedPins.remove(_currentRoom!.id);
        unawaited(_forceExit(message));
        return;
      }
      if (code == 'RATE_LIMITED') {
        _startChatRateLimitLock();
      } else if (code == 'NOT_IN_ROOM') {
        _rejoinCurrentRoom();
      }
      triggerChatErrorToast(message);
    });

    socket.on('voice_room:fans_updated', (data) {
      if (data is! Map || _currentRoom == null) return;
      final roomId = data['roomId'];
      if (roomId != null && roomId.toString() != _currentRoom!.id.toString()) return;
      bool changed = false;
      final newCount = data['fansCount'] is int
          ? data['fansCount'] as int
          : int.tryParse(data['fansCount']?.toString() ?? '');
      if (newCount != null) {
        _currentRoom = _currentRoom!.copyWith(fansCount: newCount);
        changed = true;
      }
      if (data['action'] == 'follow' && data['follower'] is Map) {
        final follower = VoiceRoomUser.fromJson(
          Map<String, dynamic>.from(data['follower'] as Map),
        );
        final displayName = follower.fullName.trim().isNotEmpty
            ? follower.fullName.trim()
            : follower.username.trim();
        if (displayName.isNotEmpty) {
          _messages.add(
            VoiceRoomMessage(
              id: 'follow-${follower.id}-${DateTime.now().millisecondsSinceEpoch}',
              message: '$displayName followed the room',
              sender: follower,
              createdAt: DateTime.now(),
              isSystem: true,
            ),
          );
          if (_messages.length > 100) {
            _messages.removeAt(0);
          }
          changed = true;
        }
      }
      if (changed) {
        notifyListeners();
      }
    });

    socket.on('voice_room:user_blocked', (data) {
      if (data is! Map || _currentRoom == null) return;
      final roomId = data['roomId'];
      if (roomId != null && roomId.toString() != _currentRoom!.id.toString()) return;
      final blockedUserId = data['userId']?.toString();
      if (blockedUserId == null) return;
      _audienceMembers.removeWhere((u) => u.id.toString() == blockedUserId);
      if (_currentUser != null && _currentUser!.id.toString() == blockedUserId) {
        unawaited(_forceExit('You have been removed from this room'));
      } else {
        notifyListeners();
      }
    });

    // Real-time shared room music updates (play, pause, queue add/remove, track advance, stop)
    socket.on('voice_room:music_updated', (data) {
      if (data is! Map || _currentRoom == null) return;
      final roomId = data['roomId'];
      if (roomId != null && roomId.toString() != _currentRoom!.id.toString()) return;
      _handleRoomMusicUpdated(data);
    });

    // Real-time shared Video Mode (Watch Party) updates
    socket.on('voice_room:video_updated', (data) {
      if (data is! Map || _currentRoom == null) return;
      final roomId = data['roomId'];
      if (roomId != null && roomId.toString() != _currentRoom!.id.toString()) return;
      _handleRoomVideoUpdated(data);
    });

    // Room DJ/Host ownership transfer
    socket.on('voice_room:music_host_transferred', (data) {
      if (data is! Map || _currentRoom == null) return;
      final roomId = data['roomId'];
      if (roomId != null && roomId.toString() != _currentRoom!.id.toString()) return;
      _handleRoomMusicUpdated(data);
    });

    // Room music volume sync (when room admin adjusts volume)
    socket.on('voice_room:music_volume', (data) {
      if (data is! Map || _currentRoom == null) return;
      final roomId = data['roomId'];
      if (roomId != null && roomId.toString() != _currentRoom!.id.toString()) return;
      final vol = (data['volume'] as num?)?.toDouble();
      if (vol != null) {
        _roomMusicVolume = vol.clamp(0.0, 1.0);
        if (isMusicBroadcaster) {
          unawaited(ZegoVoiceService().setMusicPublishVolume(_roomMusicVolume));
        }
        notifyListeners();
      }
    });

    // Room music loop mode sync (list_loop / repeat_one / shuffle)
    socket.on('voice_room:music_mode', (data) {
      if (data is! Map || _currentRoom == null) return;
      final roomId = data['roomId'];
      if (roomId != null && roomId.toString() != _currentRoom!.id.toString()) return;
      _musicLoopMode = _loopModeFromWire(data['loopMode']);
      notifyListeners();
    });

    // Broadcaster playback progress sync for all listeners
    socket.on('voice_room:music_sync', (data) {
      if (data is! Map || _currentRoom == null || isMusicBroadcaster) return;
      final roomId = data['roomId'];
      if (roomId != null && roomId.toString() != _currentRoom!.id.toString()) return;
      final posMs = (data['positionMs'] as num?)?.toInt();
      final durMs = (data['durationMs'] as num?)?.toInt();
      if (posMs != null) _syncedMusicPositionMs = posMs < 0 ? 0 : posMs;
      if (durMs != null && durMs > 0) _syncedMusicDurationMs = durMs;
      if (data['isPlaying'] is bool) _isRoomMusicPlaying = data['isPlaying'] == true;
      _syncedMusicReceivedAt = DateTime.now();
      notifyListeners();
    });

    socket.on('voice_room:host_mute_changed', (data) {
      if (data is! Map || _currentRoom == null) return;
      final roomId = data['roomId'];
      if (roomId != null && roomId.toString() == _currentRoom!.id.toString()) {
        _isHostMuted = data['isMuted'] == true;
        if (isHost) {
          _isMuted = _isHostMuted;
          ZegoVoiceService().setMuted(_isMuted);
        }
        notifyListeners();
      }
    });

    socket.on('voice_room:seat_reaction', (data) {
      if (data is! Map || _currentRoom == null) return;
      final roomId = data['roomId'];
      if (roomId != null && roomId.toString() != _currentRoom!.id.toString()) {
        return;
      }
      final senderId = data['userId']?.toString() ?? '';
      // Local sender already triggered optimistically in sendSeatReaction.
      if (senderId.isNotEmpty &&
          _currentUser != null &&
          senderId == _currentUser!.id.toString()) {
        return;
      }
      final seatIndex = int.tryParse(data['seatIndex']?.toString() ?? '');
      final emoji = data['emoji']?.toString().trim() ?? '';
      final id = data['id']?.toString() ?? 'sr_${++_seatReactionSeq}';
      if (seatIndex == null || emoji.isEmpty) return;
      _showSeatReaction(seatIndex, emoji, id);
    });

    socket.on('voice_room:couple_updated', (data) {
      _handleCoupleUpdated(data);
    });

    socket.on('voice_room:seat_updated', (data) {
      if (data is! Map || _currentRoom == null) return;
      final roomId = data['roomId'];
      if (roomId != null && roomId.toString() != _currentRoom!.id.toString()) return;

      final seatIndex = data['seatIndex'] as int?;
      if (seatIndex == null || seatIndex < 0 || seatIndex >= _currentRoom!.seats.length) return;

      final userMap = data['user'] is Map ? Map<String, dynamic>.from(data['user']) : null;
      final newUser = userMap != null ? VoiceRoomUser.fromJson(userMap) : null;
      final isMuted = data['isMuted'] == true;
      final isForceMuted = data['isForceMuted'] == true;
      final isLocked = data['isLocked'] == true;

      // The room host stays exclusively on the main stage, never in guest seats (0..7)
      if (newUser != null && newUser.id.toString() == _currentRoom!.host.id.toString()) {
        return;
      }

      // Defense-in-depth: A user can only occupy ONE seat at a time!
      // If newUser is taking seatIndex, clear newUser from any other seat in the room
      if (newUser != null) {
        final newUserId = newUser.id.toString();
        for (int i = 0; i < _currentRoom!.seats.length; i++) {
          if (i != seatIndex &&
              _currentRoom!.seats[i].user != null &&
              _currentRoom!.seats[i].user!.id.toString() == newUserId) {
            _currentRoom!.seats[i] = _currentRoom!.seats[i].copyWith(
              clearUser: true,
              user: null,
              soundLevel: 0.0,
            );
          }
        }
      }

      _currentRoom!.seats[seatIndex] = _currentRoom!.seats[seatIndex].copyWith(
        user: newUser,
        clearUser: newUser == null,
        isMuted: isMuted,
        isForceMuted: isForceMuted,
        isLocked: isLocked,
        soundLevel: (newUser == null || isMuted) ? 0.0 : null,
      );

      // Check if it relates to me (guests only, host stays on stage)
      if (!isHost) {
        final meId = currentUser?.id?.toString();
        if (newUser != null && meId != null && newUser.id.toString() == meId) {
          // Clear old seat's soundLevel before switching _mySeatIndex
          if (_mySeatIndex != null &&
              _mySeatIndex != seatIndex &&
              _mySeatIndex! >= 0 &&
              _mySeatIndex! < _currentRoom!.seats.length) {
            _currentRoom!.seats[_mySeatIndex!].soundLevel = 0.0;
          }
          _mySeatIndex = seatIndex;
          _applyGuestSeatMicPreference(
            userId: meId,
            seatIndex: seatIndex,
            serverMuted: isMuted,
            serverForceMuted: isForceMuted,
          );
        } else if (_mySeatIndex == seatIndex && newUser == null) {
          _mySeatIndex = null;
          ZegoVoiceService().stopSpeaking();
        }
      }

      soundLevelTick.value++;
      notifyListeners();
    });

    socket.on('voice_room:seat_mute_changed', (data) {
      if (data is! Map || _currentRoom == null) return;
      final roomId = data['roomId'];
      if (roomId != null && roomId.toString() != _currentRoom!.id.toString()) return;
      final seatIndex = data['seatIndex'] as int?;
      final isMuted = data['isMuted'] == true;
      final isForceMuted = data['isForceMuted'] == true;

      if (seatIndex != null && seatIndex >= 0 && seatIndex < _currentRoom!.seats.length) {
        _currentRoom!.seats[seatIndex] = _currentRoom!.seats[seatIndex].copyWith(
          isMuted: isMuted,
          isForceMuted: isForceMuted,
          soundLevel: isMuted ? 0.0 : null,
        );
        if (_mySeatIndex == seatIndex) {
          _isMuted = isMuted;
          ZegoVoiceService().setMuted(isMuted);
          if (!ZegoVoiceService().isMicAllowed) _closeMicWithoutPermission();
        }
        soundLevelTick.value++;
        notifyListeners();
      }
    });

    socket.on('voice_room:seat_lock_changed', (data) {
      if (data is! Map || _currentRoom == null) return;
      final roomId = data['roomId'];
      if (roomId != null && roomId.toString() != _currentRoom!.id.toString()) return;
      final seatIndex = data['seatIndex'] as int?;
      final isLocked = data['isLocked'] == true;

      if (seatIndex != null && seatIndex >= 0 && seatIndex < _currentRoom!.seats.length) {
        _currentRoom!.seats[seatIndex] = _currentRoom!.seats[seatIndex].copyWith(
          isLocked: isLocked,
        );
        notifyListeners();
      }
    });

    socket.on('voice_room:audience_updated', (data) {
      if (data is! Map || _currentRoom == null) return;
      final roomId = data['roomId'];
      if (roomId != null && roomId.toString() != _currentRoom!.id.toString()) return;

      final count = data['audienceCount'] as int?;
      final isHostPresent = isHost ? true : (data['isHostInRoom'] == true);
      if (data['audience'] is List) {
        _audienceMembers = (data['audience'] as List)
            .whereType<Map>()
            .map((u) => VoiceRoomUser.fromJson(Map<String, dynamic>.from(u)))
            .toList();
      }
      _currentRoom = _currentRoom!.copyWith(
        audienceCount: count ?? _currentRoom!.audienceCount,
        isHostInRoom: isHost ? true : (data['isHostInRoom'] != null ? isHostPresent : _currentRoom!.isHostInRoom),
      );
      notifyListeners();
    });

    socket.on('voice_room:new_message', (data) {
      if (data is! Map || _currentRoom == null) return;
      final roomId = data['roomId'];
      if (roomId != null && roomId.toString() != _currentRoom!.id.toString()) return;
      final msg = VoiceRoomMessage.fromJson(Map<String, dynamic>.from(data));
      _messages.add(msg);
      if (_messages.length > 100) {
        _messages.removeAt(0);
      }
      notifyListeners();
    });

    socket.on('voice_room:gift_broadcast', (data) {
      if (data is! Map || _currentRoom == null) return;
      final roomId = data['roomId'];
      if (roomId != null && roomId.toString() != _currentRoom!.id.toString()) return;
      _takePendingGift(data['clientGiftId']); // sent: nothing left to undo
      _refreshCoinsWhenSettled();
      final giftMap = data['gift'] is Map ? Map<String, dynamic>.from(data['gift']) : null;
      final senderMap = data['sender'] is Map ? Map<String, dynamic>.from(data['sender']) : null;
      final receiverMap = data['receiver'] is Map ? Map<String, dynamic>.from(data['receiver']) : null;

      if (giftMap != null && senderMap != null && receiverMap != null) {
        final giftId = giftMap['id']?.toString() ?? '';
        final matchedGift = VoiceRoomGift.availableGifts.where((g) => g.id == giftId).firstOrNull;
        final qty = (data['quantity'] is int ? data['quantity'] as int : int.tryParse(data['quantity']?.toString() ?? '') ?? 1).clamp(1, 999);
        final isPrivate = data['isPrivate'] == true;
        final rebateCoins = (data['rebateCoins'] is int
                ? data['rebateCoins'] as int
                : int.tryParse(data['rebateCoins']?.toString() ?? '') ?? 0)
            .clamp(0, 999999);
        final unitCoins = matchedGift?.coins ?? (((giftMap['coins'] as num?)?.toDouble() ?? 0.0) / qty);
        final gift = VoiceRoomGift(
          id: giftId,
          name: giftMap['name']?.toString() ?? matchedGift?.name ?? '',
          coins: unitCoins,
          icon: giftMap['icon']?.toString() ?? matchedGift?.icon ?? '',
          emoji: giftMap['emoji']?.toString() ?? matchedGift?.emoji ?? '🎁',
          imageUrl: giftMap['imageUrl']?.toString() ?? matchedGift?.imageUrl ?? '',
          svgaUrl: giftMap['svgaUrl']?.toString() ?? matchedGift?.svgaUrl ?? '',
          filmUrl: matchedGift?.filmUrl ?? '',
          desc: giftMap['desc']?.toString() ?? matchedGift?.desc ?? '',
        );
        final sender = VoiceRoomUser.fromJson(senderMap);
        final receiver = VoiceRoomUser.fromJson(receiverMap);

        // Sync authoritative room guards list if included in broadcast
        bool guardsUpdated = false;
        if (data['guards'] is List) {
          _useServerGuards(_parseGuards(data['guards']));
          guardsUpdated = true;
        }

        // If not sent by me, play animation and add to messages (respecting isPrivate & quantity)
        final myId = currentUser?.id?.toString();
        final isMeReceiver = myId != null && receiver.id.toString() == myId;
        final isMeSender = myId != null && sender.id.toString() == myId;
        if (isMeReceiver && (!isMeSender || rebateCoins > 0)) {
          if (isMeSender && rebateCoins > 0) {
            _comboRemainingCoins = (_comboRemainingCoins + rebateCoins).clamp(0.0, double.infinity);
            VoiceRoomGiftSheet.syncCachedCoins(_comboRemainingCoins);
          }
          // Sync receiver's displayed coin balance (includes full gift credit + any rebate)
          WalletService().fetchBalance().then((balance) {
            final coins = balance.balanceCents / 100.0;
            if (isMeSender) {
              _comboRemainingCoins = coins;
            }
            VoiceRoomGiftSheet.syncCachedCoins(coins);
          }).catchError((_) {});
        }
        final isJackpot = isGiftJackpot(giftCost: unitCoins * qty, rebateCoins: rebateCoins);
        // The one who won the gold feels it, also for a gift to yourself
        if (isJackpot && isMeReceiver) unawaited(playGiftJackpotHaptic());
        if (myId == null || sender.id.toString() != myId) {
          _playGiftAnimation(gift, sender, receiver);
          if (!isPrivate) {
            _addOrUpdateGiftMessage(
              gift,
              sender,
              receiver,
              _activeGiftComboCount,
              quantity: qty,
              rebateCoins: rebateCoins,
            );
          }
          notifyListeners();
        } else {
          bool messageUpdated = false;
          if (!isPrivate && rebateCoins > 0) {
            for (int i = 0; i < _messages.length; i++) {
              final existing = _messages[i];
              if (existing.isGiftMessage &&
                  existing.gift?.id == gift.id &&
                  existing.sender.id == sender.id &&
                  existing.giftReceiver?.id == receiver.id &&
                  existing.rebateCoins == 0) {
                _messages[i] = VoiceRoomMessage(
                  id: existing.id,
                  message: existing.message,
                  sender: existing.sender,
                  createdAt: existing.createdAt,
                  isSystem: existing.isSystem,
                  gift: existing.gift,
                  giftReceiver: existing.giftReceiver,
                  giftQuantity: existing.giftQuantity,
                  giftComboCount: existing.giftComboCount,
                  charmGained: existing.charmGained,
                  rebateCoins: rebateCoins,
                );
                _messagesVersion++;
                messageUpdated = true;
                break;
              }
            }
          }
          if (guardsUpdated || messageUpdated) {
            notifyListeners();
          }
        }
        // After the banner of this gift is up. Private gifts show it only to the two people involved.
        if (isJackpot && (!isPrivate || isMeSender || isMeReceiver)) {
          _showGiftJackpot(gift, sender, receiver, rebateCoins);
        }
      }
    });

    socket.on('voice_room:gift_error', (data) {
      debugPrint('[VoiceRoomController] ⚠️ gift_error: $data');
      if (data is! Map || _currentRoom == null) return;
      final gift = _takePendingGift(data['clientGiftId']);
      if (gift == null) return; // from a room already left, or given up waiting
      _undoGift(gift);
      _refreshCoinsWhenSettled();
      final reason = data['message']?.toString().trim() ?? '';
      _showNotice('Gift not sent. $reason'.trim());
      if (data['code'] == 'NOT_IN_ROOM') _rejoinCurrentRoom();
    });

    socket.on('voice_room:guards_updated', (data) {
      if (data is! Map || _currentRoom == null) return;
      final roomId = data['roomId'];
      if (roomId != null && roomId.toString() != _currentRoom!.id.toString()) return;
      if (data['guards'] is List) {
        _useServerGuards(_parseGuards(data['guards']));
        notifyListeners();
      }
    });

    socket.on('voice_room:flirt_broadcast', (data) {
      if (data is! Map || _currentRoom == null) return;
      final roomId = data['roomId'];
      if (roomId != null && roomId.toString() != _currentRoom!.id.toString()) return;
      final senderMap = data['sender'] is Map ? Map<String, dynamic>.from(data['sender']) : null;
      final receiverMap = data['receiver'] is Map ? Map<String, dynamic>.from(data['receiver']) : null;
      if (senderMap == null || receiverMap == null) return;

      final sender = VoiceRoomUser.fromJson(senderMap);
      final receiver = VoiceRoomUser.fromJson(receiverMap);
      final myId = currentUser?.id?.toString();
      if (myId == null || sender.id.toString() != myId) {
        _triggerFlirtEffect(sender, receiver);
        _messages.add(
          VoiceRoomMessage(
            id: 'flirt-${DateTime.now().millisecondsSinceEpoch}',
            message: '💘 ${sender.fullName} flirted with ${receiver.fullName}!',
            sender: sender,
            createdAt: DateTime.now(),
            isSystem: true,
          ),
        );
        if (_messages.length > 100) {
          _messages.removeAt(0);
        }
        notifyListeners();
      }
    });

    socket.on('voice_room:kicked_from_seat', (data) {
      if (_currentRoom == null) return;
      if (data is Map && data['roomId'] != null && data['roomId'].toString() != _currentRoom!.id.toString()) return;
      if (_mySeatIndex != null &&
          _mySeatIndex! >= 0 &&
          _mySeatIndex! < _currentRoom!.seats.length) {
        _currentRoom!.seats[_mySeatIndex!].soundLevel = 0.0;
      }
      _mySeatIndex = null;
      ZegoVoiceService().stopSpeaking();
      soundLevelTick.value++;
      notifyListeners();
    });

    socket.on('voice_room:closed', (data) {
      if (_currentRoom == null) return;
      if (data is Map && data['roomId'] != null && data['roomId'].toString() != _currentRoom!.id.toString()) return;
      if (_dissolvingRoomId == _currentRoom!.id) {
        // This host is closing the room from the exit menu, which closes the screen itself
        unawaited(leaveRoom());
        return;
      }
      final reason = data is Map ? (data['message']?.toString().trim() ?? '') : '';
      unawaited(_forceExit(reason.isNotEmpty ? reason : 'This voice room was closed'));
    });

    socket.on('voice_room:user_joined', (data) {
      if (data is! Map || _currentRoom == null) return;
      final roomId = data['roomId'];
      if (roomId != null && roomId.toString() != _currentRoom!.id.toString()) return;

      final userMap = data['user'] is Map ? Map<String, dynamic>.from(data['user']) : null;
      if (userMap != null) {
        final user = VoiceRoomUser.fromJson(userMap);
        if (user.id.toString() == _currentRoom!.host.id.toString()) {
          _currentRoom = _currentRoom!.copyWith(isHostInRoom: true);
        }

        // Never show "joined the room" for the local user themselves (prevents spam on reconnect / minimize)
        final myId = currentUser?.id?.toString();
        if (myId != null && user.id.toString() == myId) {
          notifyListeners();
          return;
        }

        // Deduplicate join messages for the same user within 5 minutes
        final uid = user.id.toString();
        final now = DateTime.now();
        final lastJoin = _recentJoinTimestamps[uid];
        if (lastJoin != null && now.difference(lastJoin).inMinutes < 5) {
          notifyListeners();
          return;
        }
        _recentJoinTimestamps[uid] = now;

        _messages.add(
          VoiceRoomMessage(
            id: 'join-${DateTime.now().millisecondsSinceEpoch}',
            message: '${user.fullName} joined the room',
            sender: user,
            createdAt: DateTime.now(),
            isSystem: true,
          ),
        );
        if (_messages.length > 100) {
          _messages.removeAt(0);
        }
        notifyListeners();
      }
    });

    socket.on('voice_room:user_left', (data) {
      if (data is! Map || _currentRoom == null) return;
      final roomId = data['roomId'];
      if (roomId != null && roomId.toString() != _currentRoom!.id.toString()) return;

      final userMap = data['user'] is Map ? Map<String, dynamic>.from(data['user']) : null;
      if (userMap != null) {
        final user = VoiceRoomUser.fromJson(userMap);
        if (user.id.toString() == _currentRoom!.host.id.toString()) {
          // If the local user is the host, do not mark host as left
          if (!isHost) {
            _currentRoom = _currentRoom!.copyWith(isHostInRoom: false);
          }
        }
        notifyListeners();
      }
    });

    socket.on('voice_room:admins_updated', (data) {
      if (data is! Map || _currentRoom == null) return;
      final roomId = data['roomId'] as int?;
      if (roomId != null && roomId == _currentRoom!.id && data['admins'] is List) {
        final admins = (data['admins'] as List)
            .map((a) => VoiceRoomUser.fromJson(Map<String, dynamic>.from(a)))
            .toList();
        _currentRoom = _currentRoom!.copyWith(admins: admins);
        notifyListeners();
      }
    });
  }

  void _handleCoupleUpdated(dynamic data) {
    if (data is! Map || _currentRoom == null) return;
    final updated = applyCoupleUpdatesToRoom(
      _currentRoom!,
      Map<String, dynamic>.from(data),
    );
    if (updated != null) {
      _currentRoom = updated;
      soundLevelTick.value++;
      notifyListeners();
    }
  }

  void _playGiftAnimation(VoiceRoomGift gift, VoiceRoomUser sender, VoiceRoomUser receiver) {
    final isSameCombo = _activePlayingGift?.id == gift.id &&
        _activeGiftSender?.id == sender.id &&
        _activeGiftReceiver?.id == receiver.id;
    _giftPlayToken++;
    _activeGiftComboCount = isSameCombo ? (_activeGiftComboCount + 1) : 1;
    _activePlayingGift = gift;
    _activeGiftSender = sender;
    _activeGiftReceiver = receiver;
    if (!isSameCombo) _clearGiftJackpot(); // it belonged to the banner before this one
    notifyListeners();

    // Snappy 2.6s left gift banner duration (resets on every combo tap); longer over a full-screen scene
    final bannerMs = VoiceRoomGiftSceneOverlay.playsFor(gift) ? 6000 : 2600;
    _hideGiftBannerAfter(bannerMs);
  }

  void _hideGiftBannerAfter(int ms) {
    _giftClearTimer?.cancel();
    final token = _giftPlayToken;
    _giftClearTimer = Timer(Duration(milliseconds: ms), () {
      if (_giftPlayToken == token) {
        _clearPlayingGift();
        notifyListeners();
      }
    });
  }

  /// Shows the jackpot beside the combo count, if the banner of that gift is still up.
  void _showGiftJackpot(VoiceRoomGift gift, VoiceRoomUser sender, VoiceRoomUser receiver, int coins) {
    if (_activePlayingGift?.id != gift.id ||
        _activeGiftSender?.id != sender.id ||
        _activeGiftReceiver?.id != receiver.id) {
      return;
    }
    const showMs = 2800;
    _giftJackpotCoins = coins;
    _giftJackpotToken++;
    // The server answers a moment after the banner came up: keep it for the whole jackpot
    _hideGiftBannerAfter(VoiceRoomGiftSceneOverlay.playsFor(gift) ? 6000 : showMs + 200);
    _giftJackpotTimer?.cancel();
    // Gone before the end of a long combo, so it does not look like every gift won
    _giftJackpotTimer = Timer(const Duration(milliseconds: showMs), () {
      _clearGiftJackpot();
      notifyListeners();
    });
    notifyListeners();
  }

  void _clearGiftJackpot() {
    _giftJackpotTimer?.cancel();
    _giftJackpotTimer = null;
    _giftJackpotCoins = 0;
  }

  void _clearPlayingGift() {
    _clearGiftJackpot();
    _activePlayingGift = null;
    _activeGiftSender = null;
    _activeGiftReceiver = null;
    _activeGiftComboCount = 0;
  }

  String _addOrUpdateGiftMessage(
    VoiceRoomGift gift,
    VoiceRoomUser sender,
    VoiceRoomUser receiver,
    int comboCount, {
    int quantity = 1,
    int rebateCoins = 0,
  }) {
    final combo = comboCount.clamp(1, 999999);
    final qty = quantity.clamp(1, 999999);
    final perGiftCharm = (gift.coins / 5).floor().clamp(1, 999999);
    final totalCharm = perGiftCharm * qty;
    final now = DateTime.now();
    final comboSuffix = combo > 1 ? ' ($combo combo)' : '';
    // The play token also tells apart gifts sent to several people in the same millisecond
    final id = 'gift-${now.millisecondsSinceEpoch}-$_giftPlayToken';

    _messages.add(
      VoiceRoomMessage(
        id: id,
        message: 'Send ${receiver.fullName} ${gift.name} x$qty$comboSuffix, ${gift.chatCaption}',
        sender: sender,
        createdAt: now,
        isSystem: false,
        gift: gift,
        giftReceiver: receiver,
        giftQuantity: qty,
        giftComboCount: combo,
        charmGained: totalCharm,
        rebateCoins: rebateCoins,
      ),
    );
    if (_messages.length > 100) {
      _messages.removeAt(0);
    }
    return id;
  }

  _PendingGift? _takePendingGift(dynamic clientGiftId) =>
      _pendingGifts.remove(clientGiftId?.toString())?..timeout.cancel();

  /// Takes back everything shown for a gift the server did not accept.
  void _undoGift(_PendingGift gift) {
    clearCombo();
    _undoneGiftToken = gift.playToken;
    if (_giftPlayToken == gift.playToken) {
      _giftClearTimer?.cancel();
      _clearPlayingGift();
    }
    if (gift.messageId != null) {
      _messages.removeWhere((m) => m.id == gift.messageId);
      _messagesVersion++;
    }
    _applyOptimisticGuard(gift.sender, -gift.guardPoints);
    _coinsOutOfSync = true;
    notifyListeners();
  }

  /// No answer (for example, the connection dropped right after sending): it may or may not have been
  /// paid, so leave what is on screen and show the real coin balance.
  void _onGiftUnanswered(String clientGiftId) {
    if (_takePendingGift(clientGiftId) == null) return;
    clearCombo();
    _coinsOutOfSync = true;
    _refreshCoinsWhenSettled();
    _showNotice('We could not confirm your gift. Check your coins before sending it again.');
  }

  /// Gets the real balance once no gift is on its way, since the server may not have counted those yet.
  void _refreshCoinsWhenSettled() {
    if (!_coinsOutOfSync || _pendingGifts.isNotEmpty) return;
    _coinsOutOfSync = false;
    WalletService().fetchBalance().then((balance) {
      if (_pendingGifts.isNotEmpty) {
        _coinsOutOfSync = true; // another gift was sent meanwhile
        return;
      }
      _comboRemainingCoins = balance.balanceCents / 100.0;
      VoiceRoomGiftSheet.syncCachedCoins(_comboRemainingCoins);
    }).catchError((_) {});
  }

  /// Shows the server's guard list, which replaces the points added ahead of its answer.
  void _useServerGuards(List<VoiceRoomGuard> guards) {
    _currentRoom = _currentRoom!.copyWith(guards: guards);
    for (final gift in _pendingGifts.values) {
      gift.guardPoints = 0;
    }
  }

  void clearCombo() {
    _comboButtonTimer?.cancel();
    _comboButtonTimer = null;
    if (_comboGift != null || _comboReceiver != null) {
      _comboGift = null;
      _comboReceiver = null;
      notifyListeners();
    }
  }

  /// Rapid combo tap: sends the active combo gift again if balance allows.
  bool triggerComboTap() {
    final gift = _comboGift;
    final receiver = _comboReceiver;
    if (gift == null || receiver == null) return false;
    if (_comboRemainingCoins < gift.coins) {
      clearCombo();
      return false;
    }
    sendGift(gift, receiver);
    return true;
  }

  /// Request or take seat (Guests only)
  Future<void> takeSeat(int seatIndex) async {
    if (_currentRoom == null || _currentUser == null) return;
    if (isHost) {
      debugPrint('[VoiceRoomController] Host is already on the main stage mic');
      return;
    }
    if (!hasActiveRoomStaff && !isRoomAdminOrOwner) {
      debugPrint('[VoiceRoomController] ⛔ takeSeat blocked: no active Host or seated Admin');
      return;
    }
    // Clear old seat's speaking glow immediately before switching seats
    if (_mySeatIndex != null &&
        _mySeatIndex != seatIndex &&
        _mySeatIndex! >= 0 &&
        _mySeatIndex! < _currentRoom!.seats.length) {
      _currentRoom!.seats[_mySeatIndex!].soundLevel = 0.0;
      soundLevelTick.value++;
    }
    final socket = FeedService.getSocket();
    if (socket != null && socket.connected) {
      socket.emit('voice_room:take_seat', {
        'roomId': _currentRoom!.id,
        'seatIndex': seatIndex,
        'user': {
          'id': _currentUser!.id,
          'username': _currentUser!.username,
          'fullName': _currentUser!.fullName ?? _currentUser!.username,
          'avatarUrl': _currentUser!.avatarUrl ?? '',
          'avatarFrame': _currentUser!.avatarFrame,
          'charmPoints': _currentUser!.charmPoints,
          'gender': _currentUser!.gender ?? '',
        },
      });
    }
  }

  /// Leave seat to become audience (Guests only)
  Future<void> leaveSeat() async {
    if (_currentRoom == null || _mySeatIndex == null) return;
    if (isHost) {
      debugPrint('[VoiceRoomController] Host cannot leave stage seat to audience');
      return;
    }
    final socket = FeedService.getSocket();
    final seatIdx = _mySeatIndex!;
    if (seatIdx >= 0 && seatIdx < _currentRoom!.seats.length) {
      _currentRoom!.seats[seatIdx].soundLevel = 0.0;
      soundLevelTick.value++;
    }

    if (socket != null && socket.connected) {
      socket.emit('voice_room:leave_seat', {
        'roomId': _currentRoom!.id,
        'seatIndex': seatIdx,
        'userId': _currentUser?.id,
      });
    }

    if (_localPlaybackActive) {
      unawaited(_stopLocalMusicInternal());
    }
    _mySeatIndex = null;
    await ZegoVoiceService().stopSpeaking();
    notifyListeners();
  }

  /// Toggle mic mute
  Future<void> toggleMute() async {
    if (_mySeatIndex == null && !isHost) return;

    // Prevent self-unmuting when force-muted by Host or Room Admin
    if (!isHost && _mySeatIndex != null && _currentRoom != null) {
      final mySeat = _currentRoom!.seats
          .where((s) => s.seatIndex == _mySeatIndex)
          .firstOrNull;
      if (mySeat != null && mySeat.isForceMuted && _isMuted) {
        _lastChatErrorMessage = 'You are muted by the host or admin';
        _chatErrorToken++;
        notifyListeners();
        return;
      }
    }

    if (_isMuted && !await ZegoVoiceService().requestMic()) {
      _showNotice(_micNotAllowed);
      return;
    }
    if (_currentRoom == null || (_mySeatIndex == null && !isHost)) return; // left while being asked

    unawaited(_saveMicPreference(!_isMuted));
    await _setOwnMute(!_isMuted);
    if (!_isMuted && !ZegoVoiceService().isPublishing && _mySeatIndex != null) {
      await _startMic(userId: _currentUser!.id.toString(), seatIndex: _mySeatIndex!);
    }
  }

  /// Mutes or unmutes my own mic, here and on everyone's screen.
  Future<void> _setOwnMute(bool muted) async {
    _isMuted = muted;
    if (isHost) {
      _isHostMuted = _isMuted;
    } else if (_mySeatIndex != null && _currentRoom != null) {
      for (final seat in _currentRoom!.seats) {
        if (seat.seatIndex == _mySeatIndex) {
          seat.isMuted = _isMuted;
          seat.isForceMuted = false;
        }
      }
    }
    notifyListeners();

    // Sync with Zego RTC service
    await ZegoVoiceService().setMuted(_isMuted);

    final socket = FeedService.getSocket();
    if (socket != null && socket.connected && _currentRoom != null) {
      if (isHost) {
        socket.emit('voice_room:toggle_host_mute', {
          'roomId': _currentRoom!.id,
          'isMuted': _isMuted,
        });
      } else {
        socket.emit('voice_room:toggle_mute_seat', {
          'roomId': _currentRoom!.id,
          'seatIndex': _mySeatIndex,
          'isMuted': _isMuted,
          'isForceMute': false,
        });
      }
    }
  }

  /// Force-mute or unmute a guest seat (Host can mute Admins & Normal Users;
  /// Admins can mute other Admins & Normal Users, but never the Host).
  Future<void> muteSeat(int seatIndex, bool isMuted) async {
    if (_currentRoom == null || !isRoomAdminOrOwner) return;
    final targetSeat = _currentRoom!.seats
        .where((s) => s.seatIndex == seatIndex)
        .firstOrNull;
    if (targetSeat?.user?.id.toString() == _currentRoom!.host.id.toString()) {
      return;
    }
    for (final seat in _currentRoom!.seats) {
      if (seat.seatIndex == seatIndex) {
        seat.isMuted = isMuted;
        seat.isForceMuted = isMuted;
      }
    }
    if (_mySeatIndex == seatIndex) {
      _isMuted = isMuted;
      await ZegoVoiceService().setMuted(isMuted);
    }
    notifyListeners();

    final socket = FeedService.getSocket();
    if (socket != null && socket.connected) {
      socket.emit('voice_room:toggle_mute_seat', {
        'roomId': _currentRoom!.id,
        'seatIndex': seatIndex,
        'isMuted': isMuted,
        'isForceMute': true,
      });
    }
  }

  /// Lock or unlock seat (Host only)
  Future<void> lockSeat(int seatIndex, bool isLocked) async {
    if (_currentRoom == null || _currentUser == null) return;
    final socket = FeedService.getSocket();
    if (socket != null && socket.connected) {
      socket.emit('voice_room:lock_seat', {
        'roomId': _currentRoom!.id,
        'seatIndex': seatIndex,
        'isLocked': isLocked,
        'hostId': _currentUser!.id,
      });
    }
  }

  /// Kick user from seat (Host only)
  Future<void> kickSeat(int seatIndex) async {
    if (_currentRoom == null || _currentUser == null) return;
    final socket = FeedService.getSocket();
    if (socket != null && socket.connected) {
      socket.emit('voice_room:kick_seat', {
        'roomId': _currentRoom!.id,
        'seatIndex': seatIndex,
        'hostId': _currentUser!.id,
      });
    }
  }

  /// Send chat message. Returns false when blocked by local flood-control lock.
  void _showSeatReaction(int seatIndex, String emoji, String id) {
    _seatReactionTimers[seatIndex]?.cancel();
    final next = Map<int, ({String id, String emoji})>.from(
      seatReactionsNotifier.value,
    );
    next[seatIndex] = (id: id, emoji: emoji);
    seatReactionsNotifier.value = Map.unmodifiable(next);

    _seatReactionTimers[seatIndex] = Timer(
      const Duration(milliseconds: 3200),
      () {
        _seatReactionTimers.remove(seatIndex);
        final current = seatReactionsNotifier.value;
        if (current[seatIndex]?.id != id) return;
        final updated = Map<int, ({String id, String emoji})>.from(current)
          ..remove(seatIndex);
        seatReactionsNotifier.value = Map.unmodifiable(updated);
      },
    );
  }

  /// Sends an ephemeral Noto Lottie reaction displayed on the user's own seat
  /// avatar circle (does NOT post a chat message bubble).
  bool sendSeatReaction(String emoji) {
    final clean = emoji.trim();
    if (_currentRoom == null || _currentUser == null || clean.isEmpty) {
      return false;
    }
    final now = DateTime.now();
    if (_lastSeatReactionAt != null &&
        now.difference(_lastSeatReactionAt!) < _seatReactionCooldown) {
      triggerChatErrorToast('Sending too frequently, please wait');
      return false;
    }
    final seatIdx = isHost ? 99 : _mySeatIndex;
    if (seatIdx == null || (!isHost && seatIdx < 0)) {
      return false;
    }
    _lastSeatReactionAt = now;
    final localId = 'local_${++_seatReactionSeq}';
    _showSeatReaction(seatIdx, clean, localId);

    final socket = FeedService.getSocket();
    if (socket != null && socket.connected) {
      socket.emit('voice_room:seat_reaction', {
        'roomId': _currentRoom!.id,
        'seatIndex': seatIdx,
        'emoji': clean,
      });
    }
    return true;
  }

  bool sendChatMessage(String text) {
    if (_currentRoom == null || _currentUser == null || text.trim().isEmpty) {
      return false;
    }
    if (isChatSendLocked) {
      triggerChatErrorToast('Sending too frequently. Take a break');
      return false;
    }
    final socket = FeedService.getSocket();
    if (socket != null && socket.connected) {
      socket.emit('voice_room:chat', {
        'roomId': _currentRoom!.id,
        'message': text.trim(),
        'sender': {
          'id': _currentUser!.id,
          'username': _currentUser!.username,
          'fullName': _currentUser!.fullName ?? _currentUser!.username,
          'avatarUrl': _currentUser!.avatarUrl ?? '',
          'avatarFrame': _currentUser!.avatarFrame ?? '',
          'charmPoints': _currentUser!.charmPoints,
          'charmLevel': _currentUser!.charmLevel,
        },
      });
      return true;
    }
    return false;
  }

  /// Trigger floating heart burst effect for a flirt event
  void _triggerFlirtEffect(VoiceRoomUser sender, VoiceRoomUser receiver) {
    _flirtEventToken++;
    final currentToken = _flirtEventToken;
    _activeFlirtSender = sender;
    _activeFlirtReceiver = receiver;
    notifyListeners();

    _flirtClearTimer?.cancel();
    _flirtClearTimer = Timer(const Duration(milliseconds: 2800), () {
      if (_flirtEventToken == currentToken) {
        _activeFlirtSender = null;
        _activeFlirtReceiver = null;
        notifyListeners();
      }
    });
  }

  /// Send a flirt alert + floating heart effect to a user in the room
  void sendFlirt(VoiceRoomUser receiver) {
    if (_currentRoom == null || _currentUser == null) return;

    final sender = VoiceRoomUser(
      id: int.tryParse(_currentUser!.id ?? '') ?? 0,
      username: _currentUser!.username ?? '',
      fullName: _currentUser!.fullName ?? _currentUser!.username ?? 'User',
      avatarUrl: _currentUser!.avatarUrl ?? '',
      avatarFrame: _currentUser!.avatarFrame,
      coverUrl: _currentUser!.coverUrl,
      location: _currentUser!.location,
    );

    _triggerFlirtEffect(sender, receiver);
    _messages.add(
      VoiceRoomMessage(
        id: 'flirt-${DateTime.now().millisecondsSinceEpoch}',
        message: '💘 ${sender.fullName} flirted with ${receiver.fullName}!',
        sender: sender,
        createdAt: DateTime.now(),
        isSystem: true,
      ),
    );
    if (_messages.length > 100) {
      _messages.removeAt(0);
    }
    notifyListeners();

    final socket = FeedService.getSocket();
    if (socket != null && socket.connected) {
      socket.emit('voice_room:flirt', {
        'roomId': _currentRoom!.id,
        'sender': sender.toJson(),
        'receiver': receiver.toJson(),
      });
    }
  }

  /// Shows the gift at once and sends it. Returns false when it could not be sent at all;
  /// a gift the server refuses is taken back when its answer arrives.
  Future<bool> sendGift(
    VoiceRoomGift gift,
    VoiceRoomUser receiver, {
    double? knownBalanceCoins,
    int quantity = 1,
    bool isPrivate = false,
  }) async {
    if (_currentRoom == null || _currentUser == null) return false;

    // Block gifting the room owner when they are currently out/away from the room
    if (receiver.id.toString() == _currentRoom!.host.id.toString() && !isHostInRoom) {
      clearCombo();
      _showNotice('Gift not sent. The room owner is out of the room.');
      return false;
    }

    final socket = FeedService.getSocket();
    if (socket == null || !socket.connected) {
      clearCombo();
      _showNotice('Gift not sent. You are offline, please try again.');
      return false;
    }

    final qty = quantity.clamp(1, 999999);
    final totalCost = gift.coins * qty;

    if (knownBalanceCoins != null) {
      _comboRemainingCoins = (knownBalanceCoins - totalCost).clamp(0.0, double.infinity);
    } else {
      _comboRemainingCoins = (_comboRemainingCoins - totalCost).clamp(0.0, double.infinity);
    }
    VoiceRoomGiftSheet.syncCachedCoins(_comboRemainingCoins);

    final sender = VoiceRoomUser(
      id: int.tryParse(_currentUser!.id ?? '') ?? 0,
      username: _currentUser!.username ?? '',
      fullName: _currentUser!.fullName ?? _currentUser!.username ?? 'User',
      avatarUrl: _currentUser!.avatarUrl ?? '',
      avatarFrame: _currentUser!.avatarFrame,
      charmPoints: _currentUser!.charmPoints,
      explicitCharmLevel: _currentUser!.charmLevel,
      gender: _currentUser!.gender,
    );

    // Play immediately on sender's screen for zero-latency instant feedback
    _playGiftAnimation(gift, sender, receiver);

    // Optimistically update sender's Room Guard points immediately for any gift
    final optimisticCharm = (totalCost / 5).floor().clamp(1, 999999);
    _applyOptimisticGuard(sender, optimisticCharm);

    // Add gift bubble to public room chat unless sent privately
    final messageId = isPrivate
        ? null
        : _addOrUpdateGiftMessage(
            gift,
            sender,
            receiver,
            _activeGiftComboCount,
            quantity: qty,
          );

    final clientGiftId =
        '${sender.id}-${DateTime.now().millisecondsSinceEpoch}-$_giftPlayToken';
    _pendingGifts[clientGiftId] = _PendingGift(
      sender: sender,
      playToken: _giftPlayToken,
      guardPoints: optimisticCharm,
      messageId: messageId,
      timeout: Timer(_giftAnswerTimeout, () => _onGiftUnanswered(clientGiftId)),
    );

    // Activate / reset 5-second floating Combo button
    _comboGift = gift;
    _comboReceiver = receiver;
    _comboSessionToken++;
    final comboToken = _comboSessionToken;
    _comboButtonTimer?.cancel();
    _comboButtonTimer = Timer(const Duration(seconds: 5), () {
      if (_comboSessionToken == comboToken) {
        _comboGift = null;
        _comboReceiver = null;
        notifyListeners();
      }
    });
    notifyListeners();

    socket.emit('voice_room:gift', {
      'roomId': _currentRoom!.id,
      'clientGiftId': clientGiftId,
      'sender': sender.toJson(),
      'receiver': receiver.toJson(),
      'quantity': qty,
      'isPrivate': isPrivate,
      'gift': {
        'id': gift.id,
        'name': gift.name,
        'coins': totalCost,
        'icon': gift.icon,
        'emoji': gift.emoji,
        'imageUrl': gift.imageUrl,
        'svgaUrl': gift.svgaUrl,
        'desc': gift.desc,
      },
    });
    return true;
  }

  /// Minimize to floating mini player
  void minimize() {
    _isMinimized = true;
    notifyListeners();
  }

  /// Maximize from mini player
  void maximize() {
    _isMinimized = false;
    VoiceRoomVideoPlayerService().onRoomMaximized();
    notifyListeners();
  }

  Future<List<VoiceRoomGuard>> fetchRoomGuards(int roomId, {String period = 'total'}) async {
    try {
      final token = await AuthService().getToken();
      final res = await http.get(
        ApiConfig.uri('/api/voice-rooms/$roomId/guards?period=$period'),
        headers: {
          'Content-Type': 'application/json',
          if (token != null) 'Authorization': 'Bearer $token',
        },
      );
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        if (data['ok'] == true && data['guards'] is List) {
          return _parseGuards(data['guards']);
        }
      }
    } catch (e) {
      debugPrint('[VoiceRoomController] fetchRoomGuards($period) error: $e');
    }
    return const [];
  }

  Future<List<VoiceRoomUser>> fetchRoomFans(int roomId) async {
    try {
      final token = await AuthService().getToken();
      final res = await http.get(
        ApiConfig.uri('/api/voice-rooms/$roomId/fans'),
        headers: {
          'Content-Type': 'application/json',
          if (token != null) 'Authorization': 'Bearer $token',
        },
      );
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        if (data['ok'] == true && data['fans'] is List) {
          final fans = (data['fans'] as List)
              .whereType<Map>()
              .map((u) => VoiceRoomUser.fromJson(Map<String, dynamic>.from(u)))
              .toList();
          if (_currentRoom != null && _currentRoom!.id == roomId) {
            _currentRoom = _currentRoom!.copyWith(fansCount: fans.length);
            notifyListeners();
          }
          return fans;
        }
      }
    } catch (e) {
      debugPrint('[VoiceRoomController] fetchRoomFans error: $e');
    }
    return const [];
  }

  List<VoiceRoomGuard> _parseGuards(dynamic raw) {
    if (raw is! List) return const [];
    final list = raw
        .whereType<Map>()
        .map((g) => VoiceRoomGuard.fromJson(Map<String, dynamic>.from(g)))
        .where((g) => g.guardPoints > 0)
        .toList();
    list.sort((a, b) => b.guardPoints.compareTo(a.guardPoints));
    return list;
  }

  /// Adds points to the guard list ahead of the server's answer, or takes them back (negative).
  void _applyOptimisticGuard(VoiceRoomUser sender, int charmGained) {
    if (_currentRoom == null || charmGained == 0) return;
    final current = List<VoiceRoomGuard>.from(_currentRoom!.guards);
    final idx = current.indexWhere((g) => g.user.id == sender.id);
    if (idx >= 0) {
      current[idx] = current[idx].copyWith(
        user: sender,
        guardPoints: current[idx].guardPoints + charmGained,
        updatedAt: DateTime.now(),
      );
    } else {
      current.add(
        VoiceRoomGuard(
          user: sender,
          guardPoints: charmGained,
          updatedAt: DateTime.now(),
        ),
      );
    }
    current.removeWhere((g) => g.guardPoints <= 0);
    current.sort((a, b) => b.guardPoints.compareTo(a.guardPoints));
    _currentRoom = _currentRoom!.copyWith(guards: current);
  }

  /// Leave room completely and reset all room state. The state is cleared before the first await:
  /// the next room may open while this one's audio is still shutting down.
  Future<void> leaveRoom() async {
    _visit++;
    _entering = null;
    final room = _currentRoom;
    final user = currentUser;

    _flirtClearTimer?.cancel();
    _flirtClearTimer = null;
    _clearChatRateLimitLock();
    _giftClearTimer?.cancel();
    _giftClearTimer = null;
    clearCombo();
    for (final gift in _pendingGifts.values) {
      gift.timeout.cancel();
    }
    _pendingGifts.clear();
    _coinsOutOfSync = false;
    _audioRetryTimer?.cancel();
    _audioRetryTimer = null;
    _heartbeatTimer?.cancel();
    _heartbeatTimer = null;
    _stopHostMusicSyncTimer();

    if (room != null) {
      // Clear all seats' soundLevel immediately so no empty seat keeps a stale speaking glow
      for (final s in room.seats) {
        s.soundLevel = 0.0;
      }
      try {
        final socket = FeedService.getSocket();
        if (socket != null && socket.connected && user != null) {
          socket.emit('voice_room:leave', {
            'roomId': room.id,
            'user': {
              'id': user.id,
              'username': user.username,
            },
          });
        }
      } catch (e) {
        debugPrint('[VoiceRoomController] leaveRoom socket error: $e');
      }
    }
    try {
      _removeSocketListeners();
    } catch (_) {}

    final zego = ZegoVoiceService();
    zego.onAudioLost = null;
    zego.onMusicCompleted = null;
    zego.soundLevelsNotifier.removeListener(_onSoundLevelsUpdated);
    zego.mySoundLevelNotifier.removeListener(_onMySoundLevelUpdated);
    zego.mediaPlayerStateNotifier.removeListener(_onZegoMediaPlayerStateChanged);
    zego.mediaPlayerDurationNotifier.removeListener(_onZegoMediaPlayerDurationChanged);

    // Stop voice room foreground service
    unawaited(VoiceRoomForegroundService.stop());
    unawaited(_clearActiveRoomSession());

    _currentRoom = null;
    _currentUser = null;
    _isMinimized = false;
    _audienceMembers = [];
    _mySeatIndex = null;
    _isMuted = _preferredMicMuted;
    _isSpeakerMuted = _preferredSpeakerMuted;
    _isHostMuted = false;
    _hostSoundLevel = 0.0;
    coupleHeartEntranceTracker.clear();
    soundLevelTick.value++;
    _messages.clear();
    _recentJoinTimestamps.clear();
    _clearPlayingGift();
    _videoState = VoiceRoomVideoState.empty;
    VoiceRoomVideoPlayerService().reset();
    _musicLoadGeneration++;
    _localPlaybackActive = false;
    _currentPlayingTrackId = null;
    _isAdvancingQueue = false;
    _isMusicEnabled = false;
    _isMusicPillVisible = true;
    _musicBroadcasterId = null;
    _musicLoopMode = VoiceRoomMusicLoopMode.listLoop;
    _roomCdnTrack = null;
    _syncedMusicPositionMs = 0;
    _syncedMusicDurationMs = 0;
    _syncedMusicReceivedAt = null;
    _musicQueue.clear();
    _currentQueueIndex = -1;
    _isRoomMusicPlaying = false;
    _isRoomMusicLoading = false;
    final playerStateSub = _roomMusicPlayerStateSub;
    final playerDurationSub = _roomMusicPlayerDurationSub;
    final soundSub = _soundSubscription;
    _roomMusicPlayerStateSub = null;
    _roomMusicPlayerDurationSub = null;
    _soundSubscription = null;

    // Started now and only waited for below, so none of it can stop the next room's music
    final shutdown = Future.wait<void>([
      if (playerStateSub != null) playerStateSub.cancel(),
      if (playerDurationSub != null) playerDurationSub.cancel(),
      if (soundSub != null) soundSub.cancel(),
      GlobalAudioPlayerService.instance.stopVoiceRoomMusic(),
      zego.stopBackgroundMusic(),
      if (room != null) zego.leaveRoom(),
    ]);
    notifyListeners();

    try {
      // On a bad connection a login may still be running. It is hung up when it ends, without
      // keeping the user waiting here.
      await shutdown.timeout(const Duration(seconds: 3));
    } catch (e) {
      debugPrint('[VoiceRoomController] leaveRoom audio error: $e');
    }
  }

  /// Handles incoming shared Video Mode (Watch Party) state updates from Socket.IO.
  void _handleRoomVideoUpdated(dynamic rawData) {
    if (rawData is! Map || _currentRoom == null) return;
    final parsed = VoiceRoomVideoState.fromJson(Map<String, dynamic>.from(rawData));
    _videoState = parsed;
    VoiceRoomVideoPlayerService().syncWithRoomState(
      _videoState,
      isVideoMode: isVideoMode,
      speakerMuted: _isSpeakerMuted,
    );
    notifyListeners();
  }

  /// Requests the latest authoritative video playback position from the server
  /// (e.g. after returning from background or maximizing the floating pill).
  void requestRoomVideoSync() {
    if (_currentRoom == null || !isVideoMode) return;
    final socket = FeedService.getSocket();
    if (socket == null || !socket.connected) return;
    socket.emit('voice_room:video_sync_request', {
      'roomId': _currentRoom!.id,
    });
  }

  /// True if the current user can open the video picker and start/switch a stream.
  /// Host & Room Admins can always start/override any source (YT, Anime, M3U, Xtream).
  /// Normal users can start/switch YouTube & Anime whenever a Host/Admin isn't hosting.
  bool get canStartOrSwitchRoomVideo {
    if (isRoomAdminOrOwner) return true;
    return !_videoState.isActive || !_videoState.startedByStaff;
  }

  /// True if the current user can pause, resume, seek, or stop the active video.
  /// Host & Room Admins can control any active video; normal users can control
  /// their own active YouTube/Anime video.
  bool get canControlCurrentVideo {
    if (isRoomAdminOrOwner) return true;
    if (!_videoState.isActive || _videoState.startedByStaff) return false;
    final uid = int.tryParse(currentUser?.id?.toString() ?? '');
    return uid != null && _videoState.startedByUserId == uid;
  }

  /// Starts or switches the shared Video Mode stream.
  /// - Owner & Room Admins: YouTube, Anime, M3U / HLS, Xtream API
  /// - Normal users: YouTube & Anime only (when no Host/Admin video is active)
  void playRoomVideo({
    required String sourceType,
    String url = '',
    required String title,
    String thumbnailUrl = '',
    String youtubeId = '',
    String subtitleUrl = '',
    String embedUrl = '',
    List<String> fallbackUrls = const [],
    bool isLive = false,
    int durationMs = 0,
    Map<String, String> headers = const {},
    bool allowDirect = false,
  }) {
    if (_currentRoom == null) return;
    if (!isRoomAdminOrOwner) {
      if (sourceType != 'youtube' && sourceType != 'anime') return;
      if (!canStartOrSwitchRoomVideo) return;
    }
    final socket = FeedService.getSocket();
    if (socket == null || !socket.connected) return;
    socket.emit('voice_room:video_play', {
      'roomId': _currentRoom!.id,
      'sourceType': sourceType,
      'url': url,
      'title': title,
      'thumbnailUrl': thumbnailUrl,
      'youtubeId': youtubeId,
      if (subtitleUrl.isNotEmpty) 'subtitleUrl': subtitleUrl,
      if (embedUrl.isNotEmpty) 'embedUrl': embedUrl,
      if (fallbackUrls.isNotEmpty) 'fallbackUrls': fallbackUrls,
      'isLive': isLive,
      'durationMs': durationMs,
      'headers': headers,
      'allowDirect': allowDirect,
    });
  }

  void pauseRoomVideo(int positionMs) {
    if (!canControlCurrentVideo || _currentRoom == null || !_videoState.isActive) return;
    FeedService.getSocket()?.emit('voice_room:video_pause', {
      'roomId': _currentRoom!.id,
      'positionMs': positionMs,
    });
  }

  void resumeRoomVideo(int positionMs) {
    if (!canControlCurrentVideo || _currentRoom == null || !_videoState.isActive) return;
    FeedService.getSocket()?.emit('voice_room:video_resume', {
      'roomId': _currentRoom!.id,
      'positionMs': positionMs,
    });
  }

  void seekRoomVideo(int positionMs) {
    if (!canControlCurrentVideo || _currentRoom == null || !_videoState.isActive || _videoState.isLive) return;
    FeedService.getSocket()?.emit('voice_room:video_seek', {
      'roomId': _currentRoom!.id,
      'positionMs': positionMs,
    });
  }

  void stopRoomVideo() {
    if (!canControlCurrentVideo || _currentRoom == null) return;
    FeedService.getSocket()?.emit('voice_room:video_stop', {
      'roomId': _currentRoom!.id,
    });
  }

  /// Handles incoming shared room music state updates from Socket.io
  /// Clears all seated guests, stops & clears all room music/queue, and resets
  /// active video playback whenever the room switches between modes (e.g. Normal <-> Video).
  void _resetRoomMediaAndSeatsForModeChange() {
    if (_currentRoom != null) {
      for (int i = 0; i < _currentRoom!.seats.length; i++) {
        if (_currentRoom!.seats[i].user != null) {
          _currentRoom!.seats[i] = _currentRoom!.seats[i].copyWith(
            clearUser: true,
            user: null,
            isMuted: false,
            isForceMuted: false,
            soundLevel: 0.0,
          );
        }
      }
    }
    if (!isHost && _mySeatIndex != null) {
      _mySeatIndex = null;
      ZegoVoiceService().stopSpeaking();
    }

    final wasBroadcaster = isMusicBroadcaster;
    _musicQueue.clear();
    _roomCdnTrack = null;
    _currentPlayingTrackId = null;
    _currentQueueIndex = -1;
    _isRoomMusicPlaying = false;
    _isRoomMusicLoading = false;
    _isMusicEnabled = false;
    _syncedMusicPositionMs = 0;
    _syncedMusicDurationMs = 0;
    _syncedMusicReceivedAt = null;
    _musicBroadcasterId = null;
    if (wasBroadcaster || _localPlaybackActive || isHost) {
      unawaited(_stopLocalMusicInternal());
    }
    unawaited(GlobalAudioPlayerService.instance.stopVoiceRoomMusic());

    if (_videoState.isActive) {
      _videoState = VoiceRoomVideoState.empty;
      VoiceRoomVideoPlayerService().reset();
    }
    soundLevelTick.value++;
  }

  void _handleRoomMusicUpdated(dynamic rawData) {
    if (rawData is! Map || _currentRoom == null) return;
    final data = Map<String, dynamic>.from(rawData);

    final roomId = data['roomId'];
    if (roomId != null && roomId.toString() != _currentRoom!.id.toString()) return;

    final action = data['action']?.toString();
    final wasBroadcaster = isMusicBroadcaster;
    final rawBroadcaster = data['broadcasterId'];
    if (rawBroadcaster != null) {
      _musicBroadcasterId = int.tryParse(rawBroadcaster.toString());
    } else if (action == 'stop' || action == 'queue_clear' || action == 'disable') {
      _musicBroadcasterId = null;
    }
    final isEnabled = data['isEnabled'] == true;
    final isPlaying = data['isPlaying'] == true;
    final currentQueueIndex = (data['currentQueueIndex'] as num?)?.toInt() ?? -1;
    if (data['loopMode'] != null) {
      _musicLoopMode = _loopModeFromWire(data['loopMode']);
    }

    VoiceRoomMusicTrack? track;
    final rawTrack = data['currentTrack'];
    if (rawTrack is Map) {
      try {
        track = VoiceRoomMusicTrack.fromJson(Map<String, dynamic>.from(rawTrack));
      } catch (_) {}
    } else if (rawTrack is String && rawTrack.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawTrack);
        if (decoded is Map) {
          track = VoiceRoomMusicTrack.fromJson(Map<String, dynamic>.from(decoded));
        }
      } catch (_) {}
    }

    final newQueue = <VoiceRoomMusicTrack>[];
    final rawQueue = data['queue'];
    if (rawQueue is List) {
      for (final item in rawQueue) {
        if (item is Map) {
          try {
            newQueue.add(VoiceRoomMusicTrack.fromJson(Map<String, dynamic>.from(item)));
          } catch (e) {
            debugPrint('[VoiceRoomController] ⚠️ Error parsing queued track: $e');
          }
        }
      }
    }

    _musicQueue.clear();
    _musicQueue.addAll(newQueue);
    _isMusicEnabled = isEnabled || track != null || _musicQueue.isNotEmpty;

    final isQueueAdd = action == 'queue_add';
    final isClearOrStop = action == 'queue_clear' ||
        action == 'stop' ||
        action == 'disable' ||
        (track == null && _musicQueue.isEmpty);

    // ----------------------------------------------------
    // IMMEDIATE FULL CLEANUP ON CLEAR LIST / STOP / DISABLE
    // ----------------------------------------------------
    if (isClearOrStop) {
      _roomCdnTrack = null;
      _currentPlayingTrackId = null;
      _currentQueueIndex = -1;
      _isRoomMusicPlaying = false;
      _isRoomMusicLoading = false;
      _isMusicEnabled = false;
      _syncedMusicPositionMs = 0;
      _syncedMusicDurationMs = 0;
      _syncedMusicReceivedAt = null;
      if (wasBroadcaster || isMusicBroadcaster || _localPlaybackActive) {
        // Unconditionally stop ZegoMediaPlayer even if _localPlaybackActive drifted
        unawaited(_stopLocalMusicInternal());
      } else {
        unawaited(GlobalAudioPlayerService.instance.stopVoiceRoomMusic());
      }
      _musicBroadcasterId = null;
      notifyListeners();
      return;
    }

    // If this device was previously broadcasting music but another user is now broadcaster,
    // stop our local ZegoMediaPlayer immediately to prevent duplicate audio.
    if (_localPlaybackActive && !isMusicBroadcaster) {
      unawaited(_stopLocalMusicInternal());
    }

    // ----------------------------------------------------
    // PRESERVE CURRENT PLAYBACK ON QUEUE ADD
    // ----------------------------------------------------
    // If local broadcaster is ALREADY playing, paused, or loading a song, and this update is merely a queue addition,
    // NEVER disrupt, restart, or switch the currently playing track!
    if (isMusicBroadcaster && (_localPlaybackActive || _isRoomMusicLoading || _isRoomMusicPlaying) && isQueueAdd) {
      debugPrint('[VoiceRoomController] 🎵 Queue updated (+1 track) while active. Active playback preserved.');
      if (_currentPlayingTrackId != null) {
        final idx = _musicQueue.indexWhere((t) => t.id == _currentPlayingTrackId);
        if (idx != -1) {
          _currentQueueIndex = idx;
        }
      }
      notifyListeners();
      return;
    }

    // Track resolution:
    if (track != null) {
      _roomCdnTrack = track;
    } else if (currentQueueIndex >= 0 && currentQueueIndex < _musicQueue.length) {
      _roomCdnTrack = _musicQueue[currentQueueIndex];
    } else if (_currentPlayingTrackId != null && _musicQueue.any((t) => t.id == _currentPlayingTrackId)) {
      _roomCdnTrack = _musicQueue.firstWhere((t) => t.id == _currentPlayingTrackId);
    } else if (_musicQueue.isNotEmpty) {
      _roomCdnTrack = _musicQueue.first;
    }

    if (_currentPlayingTrackId != null) {
      final activeIdx = _musicQueue.indexWhere((t) => t.id == _currentPlayingTrackId);
      if (activeIdx != -1) {
        _currentQueueIndex = activeIdx;
      } else {
        _currentQueueIndex = currentQueueIndex;
      }
    } else {
      _currentQueueIndex = currentQueueIndex;
    }

    // The DJ's own player knows the position, unless nothing is loaded in it yet
    if (!isMusicBroadcaster || !_localPlaybackActive) {
      final posMs = (data['positionMs'] as num?)?.toInt();
      final durMs = (data['durationMs'] as num?)?.toInt();
      if (action == 'queue_clear' || action == 'stop' || action == 'disable' || _roomCdnTrack == null) {
        _syncedMusicPositionMs = 0;
        _syncedMusicDurationMs = 0;
        _syncedMusicReceivedAt = null;
      } else {
        if (posMs != null) _syncedMusicPositionMs = posMs < 0 ? 0 : posMs;
        if (durMs != null && durMs > 0) {
          _syncedMusicDurationMs = durMs;
        } else if ((_roomCdnTrack?.durationSeconds ?? 0) > 0 && _syncedMusicDurationMs == 0) {
          _syncedMusicDurationMs = _roomCdnTrack!.durationSeconds * 1000;
        }
        _syncedMusicReceivedAt = DateTime.now();
      }
    }

    debugPrint('[VoiceRoomController] 🎵 _handleRoomMusicUpdated: roomId=${_currentRoom?.id}, action=$action, enabled=$_isMusicEnabled, playing=$isPlaying, track=${_roomCdnTrack?.title}, queueLen=${_musicQueue.length}, isBroadcaster=$isMusicBroadcaster (broadcasterId=$_musicBroadcasterId), localActive=$_localPlaybackActive');

    // ==========================================
    // ACTIVE BROADCASTER PLAYBACK PIPELINE (Host or Seated DJ/Admin)
    // ==========================================
    if (isMusicBroadcaster) {
      // 1. If music is disabled, stopped, or cleared:
      if (!_isMusicEnabled || (!isPlaying && _roomCdnTrack == null && _musicQueue.isEmpty) || action == 'queue_clear' || action == 'stop' || action == 'disable') {
        if (_localPlaybackActive) {
          unawaited(_stopLocalMusicInternal());
        }
        _isRoomMusicPlaying = false;
        notifyListeners();
        return;
      }

      // 1.5. If the currently loaded track was removed while paused (e.g. its DJ left),
      // unload it from Zego so resuming later cannot play the departed user's track.
      if (data['wasPlayingRemoved'] == true && !isPlaying) {
        unawaited(_stopLocalMusicInternal());
        _isRoomMusicPlaying = false;
        notifyListeners();
        return;
      }

      // 2. If a track is marked as actively playing in the room (e.g. started by admin/DJ or handed off):
      if (isPlaying && _roomCdnTrack != null) {
        final currentZegoTrack = _roomCdnTrack!;
        if ((!_localPlaybackActive && !_isRoomMusicLoading) ||
            _currentPlayingTrackId != currentZegoTrack.id) {
          final resumePosMs = (data['positionMs'] as num?)?.toInt() ?? 0;
          debugPrint('[VoiceRoomController] Broadcaster starting Zego Aux playback for track: "${currentZegoTrack.title}" (resumePosMs=$resumePosMs)');
          _currentPlayingTrackId = currentZegoTrack.id;
          unawaited(playCdnMusic(
            currentZegoTrack,
            queueIndex: _currentQueueIndex,
            startPositionMs: resumePosMs > 1000 ? resumePosMs : 0,
            emitToServer: false,
          ));
          return;
        }
      }

      // 3. Paused with nothing loaded here (e.g. I just became the DJ): stay paused until someone
      // resumes. A pause while the song is still loading cancels it.
      if (!isPlaying && !_localPlaybackActive && (!_isRoomMusicLoading || action == 'pause')) {
        if (_isRoomMusicLoading) unawaited(_stopLocalMusicInternal());
        _isRoomMusicPlaying = false;
        notifyListeners();
        return;
      }

      // 4. If music was explicitly paused via socket (and NOT a queue_add event):
      if (!isPlaying && _localPlaybackActive && !isQueueAdd) {
        debugPrint('[VoiceRoomController] Broadcaster pausing Zego Aux playback');
        unawaited(ZegoVoiceService().pauseBackgroundMusic());
        _isRoomMusicPlaying = false;
        notifyListeners();
        return;
      }

      // 5. If resumed via socket:
      if (isPlaying && _localPlaybackActive && !_isRoomMusicPlaying) {
        debugPrint('[VoiceRoomController] Broadcaster resuming Zego Aux playback');
        unawaited(ZegoVoiceService().resumeBackgroundMusic());
        _isRoomMusicPlaying = true;
        notifyListeners();
        return;
      }
    }

    // ==========================================
    // REMOTE LISTENER PIPELINE
    // ==========================================
    if (!isMusicBroadcaster) {
      // Listeners hear audio DIRECTLY through Zego RTC stream (Aux mixing from active broadcaster).
      // Ensure local audio player is stopped so it doesn't conflict with Zego.
      unawaited(GlobalAudioPlayerService.instance.stopVoiceRoomMusic());
      _isRoomMusicPlaying = isPlaying;
      notifyListeners();
    }

    notifyListeners();
  }
}
