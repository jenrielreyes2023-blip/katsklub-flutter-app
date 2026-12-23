import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:permission_handler/permission_handler.dart';
import 'package:zego_express_engine/zego_express_engine.dart';
import '../config/api_config.dart';
import 'auth_service.dart';
import 'voice_room_foreground_service.dart';

/// Lets this user into the audio of one room for a while, so the app needs no AppSign.
typedef _AudioPass = ({int appId, String token, DateTime expiresAt});

/// Global Singleton Service managing ZegoCloud RTC Engine for KatsKlub Voice Rooms.
class ZegoVoiceService {
  factory ZegoVoiceService() => _instance;
  ZegoVoiceService._internal();
  static final ZegoVoiceService _instance = ZegoVoiceService._internal();

  static const int appID = 271234787;
  static const String appSign =
      'b9feb1abb720fe6fce6dbeedbef2b34403a2315866cc193185bca423d885ebfb';

  static const String _configUrl = 'https://katsklub.co.uk/zego-config.json';

  // Katsklub Inc
  /// Fetches the current Zego credentials from the server so a credential
  /// swap needs no app rebuild. Returns null on any failure, in which case
  /// the compiled-in credentials above are used instead.
  static Future<({int appId, String appSign})?> _fetchRemoteCredentials() async {
    try {
      final url = '$_configUrl?t=${DateTime.now().millisecondsSinceEpoch}';
      final response =
          await http.get(Uri.parse(url)).timeout(const Duration(seconds: 5));
      if (response.statusCode != 200) return null;
      final data = json.decode(response.body);
      final remoteAppId = data['appId'];
      final remoteAppSign = data['appSign'];
      if (remoteAppId is int &&
          remoteAppSign is String &&
          remoteAppSign.isNotEmpty) {
        return (appId: remoteAppId, appSign: remoteAppSign);
      }
    } catch (_) {
      // Fall through to the compiled-in credentials.
    }
    return null;
  }

  /// Asks our server for a pass. `refused` means this user may not enter the room. Without a pass
  /// (not set up yet, or unreachable) the AppSign is used instead.
  static Future<({_AudioPass? pass, bool refused})> _fetchPass(int voiceRoomId) async {
    try {
      final token = await AuthService().getToken();
      final response = await http.get(
        ApiConfig.uri('/api/voice-rooms/$voiceRoomId/audio-token'),
        headers: {if (token != null) 'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 5));
      if (response.statusCode == 403) return (pass: null, refused: true);
      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        return (
          pass: (
            appId: data['appId'] as int,
            token: data['token'] as String,
            expiresAt: DateTime.now().add(Duration(seconds: data['expiresIn'] as int)),
          ),
          refused: false,
        );
      }
    } catch (e) {
      debugPrint('[ZegoVoiceService] audio pass error: $e');
    }
    return (pass: null, refused: false);
  }

  bool _isInitialized = false;

  /// The AppID of an engine that connects with passes; null when it was started with the AppSign.
  int? _passAppId;

  /// The room our pass is for, and when it runs out; null when connected with the AppSign.
  ({int voiceRoomId, DateTime expiresAt})? _pass;
  String? _currentRoomId;
  String? _myStreamId;
  bool _isPublishing = false;
  bool _isMuted = false;
  bool _isSpeakerMuted = false;
  final Set<String> _remoteStreamIds = <String>{};
  ZegoMediaPlayer? _mediaPlayer;
  int _mediaPlayerTotalDurationMs = 0;
  int _pendingSeekPositionMs = 0;

  /// Callback fired when Zego media player completes playback of a track
  void Function()? onMusicCompleted;

  /// Fired when the room's audio is gone for good: Zego stopped trying to reconnect, or
  /// (`movedToOtherDevice`) the same account joined audio somewhere else.
  void Function({required bool movedToOtherDevice})? onAudioLost;

  bool _micAllowed = true;
  Future<bool>? _micRequest;

  /// Whether the phone let us use the microphone the last time we asked.
  bool get isMicAllowed => _micAllowed;

  /// Observable media player state (NoPlay, Playing, Pausing, PlayEnded)
  final ValueNotifier<ZegoMediaPlayerState> mediaPlayerStateNotifier =
      ValueNotifier<ZegoMediaPlayerState>(ZegoMediaPlayerState.NoPlay);

  /// Observable media player playback progress
  final ValueNotifier<Duration> mediaPlayerProgressNotifier =
      ValueNotifier<Duration>(Duration.zero);

  /// Observable media player total track duration
  final ValueNotifier<Duration> mediaPlayerDurationNotifier =
      ValueNotifier<Duration>(Duration.zero);

  int _lastLoggedProgressSec = -1;

  // StreamId -> SoundLevel (0.0 to 100.0)
  final ValueNotifier<Map<String, double>> soundLevelsNotifier =
      ValueNotifier<Map<String, double>>({});

  final ValueNotifier<double> mySoundLevelNotifier = ValueNotifier<double>(0.0);

  bool get isPublishing => _isPublishing;
  bool get isMuted => _isMuted;
  String? get currentRoomId => _currentRoomId;

  Future<bool>? _initFuture;

  /// Initializes Zego Express Engine. Safe to call multiple times concurrently.
  Future<bool> ensureInitialized() {
    if (_isInitialized) return Future.value(true);
    if (_initFuture != null) return _initFuture!;

    _initFuture = _initializeEngineInternal().whenComplete(() {
      if (!_isInitialized) {
        _initFuture = null;
      }
    });
    return _initFuture!;
  }

  Future<bool> _initializeEngineInternal() async {
    if (_isInitialized) return true;

    try {
      final passAppId = _passAppId;
      final remote = passAppId == null ? await _fetchRemoteCredentials() : null;
      final effectiveAppId = passAppId ?? remote?.appId ?? appID;
      // Zego checks the AppSign before the pass, so it is left out when there is a pass
      final effectiveAppSign = passAppId == null ? remote?.appSign ?? appSign : null;

      final profile = ZegoEngineProfile(
        effectiveAppId,
        ZegoScenario.HighQualityChatroom,
        appSign: effectiveAppSign,
      );

      // Destroy any orphaned native Zego engine/mediaPlayer left over if Android
      // reused the OS process after a recent-apps swipe-out.
      try {
        await ZegoExpressEngine.destroyEngine();
      } catch (_) {}

      await ZegoExpressEngine.createEngineWithProfile(profile);

      // High-Fidelity HD Stereo Audio Configuration (192 kbps, Full-band 48kHz Stereo)
      await ZegoExpressEngine.instance.setAudioConfig(
        ZegoAudioConfig.preset(ZegoAudioConfigPreset.HighQualityStereo),
      );
      await ZegoExpressEngine.instance.setAudioCaptureStereoMode(
        ZegoAudioCaptureStereoMode.Always,
      );
      await ZegoExpressEngine.instance.setAudioRouteToSpeaker(true);

      // Tune acoustic processing to preserve pristine music frequencies and dynamic range
      await ZegoExpressEngine.instance.setAECMode(ZegoAECMode.Soft);
      await ZegoExpressEngine.instance.setANSMode(ZegoANSMode.Soft);
      await ZegoExpressEngine.instance.enableAGC(true);

      // Register callbacks
      ZegoExpressEngine.onCapturedSoundLevelUpdate = (double soundLevel) {
        mySoundLevelNotifier.value = _isMuted ? 0.0 : soundLevel;
      };

      ZegoExpressEngine.onRemoteSoundLevelUpdate =
          (Map<String, double> soundLevels) {
        soundLevelsNotifier.value = Map<String, double>.from(soundLevels);
      };

      // Diagnostic 4: State listener logging all transitions
      ZegoExpressEngine.onMediaPlayerStateUpdate =
          (ZegoMediaPlayer mediaPlayer, ZegoMediaPlayerState state, int errorCode) {
        debugPrint('[ZegoVoiceService] [STATE-UPDATE] onMediaPlayerStateUpdate: state=$state, errorCode=$errorCode');
        mediaPlayerStateNotifier.value = state;
        if (state == ZegoMediaPlayerState.Playing && _pendingSeekPositionMs > 1000) {
          final target = _pendingSeekPositionMs;
          _pendingSeekPositionMs = 0;
          Future<void>.delayed(const Duration(milliseconds: 120), () async {
            try {
              final maxSeek = _mediaPlayerTotalDurationMs > 2000
                  ? _mediaPlayerTotalDurationMs - 1500
                  : target;
              if (target < maxSeek || _mediaPlayerTotalDurationMs == 0) {
                debugPrint('[ZegoVoiceService] [STATE-UPDATE] Executing deferred seekTo(${target}ms)...');
                await mediaPlayer.seekTo(target);
                mediaPlayerProgressNotifier.value = Duration(milliseconds: target);
              }
            } catch (e) {
              debugPrint('[ZegoVoiceService] deferred seekTo($target) failed: $e');
            }
          });
        }
        if (state == ZegoMediaPlayerState.PlayEnded) {
          debugPrint('[ZegoVoiceService] [STATE-UPDATE] Track reached PlayEnded. Firing onMusicCompleted');
          onMusicCompleted?.call();
        }
      };

      // Diagnostic 4: Network buffering event listener
      ZegoExpressEngine.onMediaPlayerNetworkEvent =
          (ZegoMediaPlayer mediaPlayer, ZegoMediaPlayerNetworkEvent networkEvent) {
        debugPrint('[ZegoVoiceService] [NETWORK-EVENT] onMediaPlayerNetworkEvent: $networkEvent (buffering: ${networkEvent == ZegoMediaPlayerNetworkEvent.BufferBegin})');
      };

      // Diagnostic 4: Playback progress listener (logs every 5 seconds)
      ZegoExpressEngine.onMediaPlayerPlayingProgress =
          (ZegoMediaPlayer mediaPlayer, int millisecond) {
        final progress = Duration(milliseconds: millisecond);
        mediaPlayerProgressNotifier.value = progress;
        final sec = progress.inSeconds;
        if (sec % 5 == 0 && sec != _lastLoggedProgressSec) {
          _lastLoggedProgressSec = sec;
          debugPrint('[ZegoVoiceService] [PROGRESS] Active playback progress: ${sec}s / ${(_mediaPlayerTotalDurationMs / 1000).toStringAsFixed(0)}s');
        }
      };

      // Diagnostic 4: First frame event listener
      ZegoExpressEngine.onMediaPlayerFirstFrameEvent =
          (ZegoMediaPlayer mediaPlayer, ZegoMediaPlayerFirstFrameEvent event) {
        debugPrint('[ZegoVoiceService] [FIRST-FRAME] onMediaPlayerFirstFrameEvent: $event (audio frame received/decoded)');
      };

      ZegoExpressEngine.onRoomStreamUpdate =
          (String roomID, ZegoUpdateType updateType, List<ZegoStream> streamList,
              Map<String, dynamic> extendedData) {
        for (final stream in streamList) {
          if (stream.streamID == _myStreamId) continue;
          if (updateType == ZegoUpdateType.Add) {
            _remoteStreamIds.add(stream.streamID);
            // Automatically play remote audio stream (voice + Aux music) through HD loudspeaker
            unawaited(() async {
              try {
                await ZegoExpressEngine.instance.startPlayingStream(stream.streamID);
                await ZegoExpressEngine.instance.mutePlayStreamAudio(stream.streamID, false);
                await ZegoExpressEngine.instance.setPlayVolume(stream.streamID, 100);
                await ZegoExpressEngine.instance.setAudioRouteToSpeaker(true);
                await ZegoExpressEngine.instance.muteSpeaker(_isSpeakerMuted);
              } catch (e) {
                debugPrint('[ZegoVoiceService] startPlayingStream(${stream.streamID}) error: $e');
              }
            }());
          } else if (updateType == ZegoUpdateType.Delete) {
            _remoteStreamIds.remove(stream.streamID);
            unawaited(ZegoExpressEngine.instance.stopPlayingStream(stream.streamID));
          }
        }
      };

      ZegoExpressEngine.onRoomTokenWillExpire = (String roomID, int remainTimeInSecond) {
        if (roomID == _currentRoomId) unawaited(_renewPass());
      };

      ZegoExpressEngine.onRoomStateChanged =
          (String roomID, ZegoRoomStateChangedReason reason, int errorCode,
              Map<String, dynamic> extendedData) {
        debugPrint('[ZegoVoiceService] onRoomStateChanged: room=$roomID reason=$reason errorCode=$errorCode');
        if (reason == ZegoRoomStateChangedReason.Reconnected && roomID == _currentRoomId) {
          unawaited(() async {
            try {
              await ZegoExpressEngine.instance.setAudioRouteToSpeaker(true);
              await ZegoExpressEngine.instance.muteSpeaker(_isSpeakerMuted);
              if (_isPublishing && _myStreamId != null) {
                await _renewPassIfOld();
                await ZegoExpressEngine.instance.enableCamera(false);
                await ZegoExpressEngine.instance.mutePublishStreamAudio(false);
                await ZegoExpressEngine.instance.startPublishingStream(_myStreamId!);
                await ZegoExpressEngine.instance.muteMicrophone(_isMuted);
              }
              for (final sid in List<String>.from(_remoteStreamIds)) {
                await ZegoExpressEngine.instance.startPlayingStream(sid);
                await ZegoExpressEngine.instance.mutePlayStreamAudio(sid, false);
                await ZegoExpressEngine.instance.setPlayVolume(sid, 100);
              }
            } catch (e) {
              debugPrint('[ZegoVoiceService] Reconnect recovery error: $e');
            }
          }());
        } else if ((reason == ZegoRoomStateChangedReason.ReconnectFailed ||
                reason == ZegoRoomStateChangedReason.KickOut) &&
            roomID == _currentRoomId) {
          unawaited(_onRoomLost(roomID,
              movedToOtherDevice: reason == ZegoRoomStateChangedReason.KickOut));
        }
      };

      _isInitialized = true;
      debugPrint('[ZegoVoiceService] Initialized successfully with AppID $effectiveAppId');
      return true;
    } catch (e) {
      debugPrint('[ZegoVoiceService] Engine init error: $e');
      return false;
    }
  }

  /// Forgets a room Zego dropped, so [joinRoom] logs in again. The music player is kept:
  /// its sound is mixed into the next stream we publish.
  Future<void> _onRoomLost(String roomId, {required bool movedToOtherDevice}) async {
    _currentRoomId = null;
    _pass = null;
    _isPublishing = false;
    _myStreamId = null;
    _remoteStreamIds.clear();
    soundLevelsNotifier.value = {};
    mySoundLevelNotifier.value = 0.0;
    await _logoutQuietly(roomId);
    onAudioLost?.call(movedToOtherDevice: movedToOtherDevice);
  }

  /// Zego keeps retrying a failed login on its own for minutes. Logging out ends that, so our next
  /// login starts clean instead of being refused as a second one.
  Future<void> _logoutQuietly(String roomId) async {
    try {
      await ZegoExpressEngine.instance.logoutRoom(roomId).timeout(const Duration(seconds: 5));
    } catch (e) {
      debugPrint('[ZegoVoiceService] logoutRoom error: $e');
    }
  }

  Future<void>? _busyWithRoom;

  /// Runs logins and logouts one after the other. Zego refuses to log in while another login is
  /// still running, and a logout during a login would leave that room's audio on.
  Future<T> _inTurn<T>(Future<T> Function() action) async {
    while (_busyWithRoom != null) {
      await _busyWithRoom;
    }
    final done = Completer<void>();
    _busyWithRoom = done.future;
    try {
      return await action();
    } finally {
      _busyWithRoom = null;
      done.complete();
    }
  }

  /// Connects to Zego once with [credentials], or with the ones the app uses now. Returns null if
  /// Zego accepts them, or else what went wrong. The next room starts the engine again.
  Future<String?> testCredentials([({int appId, String appSign})? credentials]) =>
      _inTurn(() async {
        if (_currentRoomId != null) return 'Leave the voice room first.';
        final tested = credentials ?? await _fetchRemoteCredentials();
        if (tested == null) return 'Could not read the Zego config from the server.';
        await _destroyEngine();
        final id = 'config_test_${DateTime.now().millisecondsSinceEpoch}';
        try {
          await ZegoExpressEngine.createEngineWithProfile(ZegoEngineProfile(
            tested.appId,
            ZegoScenario.HighQualityChatroom,
            appSign: tested.appSign,
          ));
          final result = await ZegoExpressEngine.instance
              .loginRoom(id, ZegoUser(id, id))
              .timeout(const Duration(seconds: 15));
          return switch (result.errorCode) {
            0 => null,
            ZegoErrorCode.EngineAppidIncorrectOrNotOnline ||
            ZegoErrorCode.EngineAppsignIncorrect ||
            ZegoErrorCode.RoomErrorAuthenticationFailed =>
              'Zego refused this AppID and AppSign (${result.errorCode}).',
            _ => 'Could not connect to Zego (${result.errorCode}).',
          };
        } on TimeoutException {
          return 'Zego did not answer. Check your internet and try again.';
        } catch (e) {
          return 'Could not start Zego with this key: $e';
        } finally {
          await _logoutQuietly(id);
          await _destroyEngine();
        }
      });

  /// Zego lets people whose pass ran out stay and keep talking, but not start talking again.
  Future<void> _renewPass() async {
    final roomId = _currentRoomId;
    final old = _pass;
    if (roomId == null || old == null) return;
    final pass = (await _fetchPass(old.voiceRoomId)).pass;
    if (pass == null || _currentRoomId != roomId) return;
    try {
      await ZegoExpressEngine.instance.renewToken(roomId, pass.token);
      _pass = (voiceRoomId: old.voiceRoomId, expiresAt: pass.expiresAt);
    } catch (e) {
      debugPrint('[ZegoVoiceService] renewToken error: $e');
    }
  }

  Future<void> _renewPassIfOld() async {
    final expiresAt = _pass?.expiresAt;
    if (expiresAt == null) return;
    if (expiresAt.difference(DateTime.now()) < const Duration(minutes: 1)) await _renewPass();
  }

  Future<void> _destroyEngine() async {
    try {
      await ZegoExpressEngine.destroyEngine();
    } catch (_) {}
    _passAppId = null;
    _isInitialized = false;
    _initFuture = null;
    _mediaPlayer = null;
  }

  /// Join a Voice Room in ZegoCloud
  Future<bool> joinRoom({
    required int voiceRoomId,
    required String roomId,
    required String userId,
    required String userName,
    bool initialSpeakerMuted = false,
  }) =>
      _inTurn(() => _joinRoom(
            voiceRoomId: voiceRoomId,
            roomId: roomId,
            userId: userId,
            userName: userName,
            initialSpeakerMuted: initialSpeakerMuted,
          ));

  Future<bool> _joinRoom({
    required int voiceRoomId,
    required String roomId,
    required String userId,
    required String userName,
    required bool initialSpeakerMuted,
  }) async {
    // Already logged into this exact Zego room -> re-assert speaker state cleanly
    if (_currentRoomId == roomId) {
      _isSpeakerMuted = initialSpeakerMuted;
      try {
        await ZegoExpressEngine.instance.setAudioRouteToSpeaker(true);
        await ZegoExpressEngine.instance.muteSpeaker(initialSpeakerMuted);
      } catch (_) {}
      return true;
    }

    // Leave existing room if any
    if (_currentRoomId != null && _currentRoomId != roomId) {
      await _leaveRoom();
    }

    final (:pass, :refused) = await _fetchPass(voiceRoomId);
    if (refused) return false;

    Future<int?> login(_AudioPass? pass) => _login(
          roomId: roomId,
          user: ZegoUser(userId, userName),
          initialSpeakerMuted: initialSpeakerMuted,
          pass: pass,
        );
    var result = await login(pass);
    if (pass != null && _passRefusals.contains(result)) {
      // Passes are set up wrong on the server. Rooms must not go silent because of that.
      debugPrint('[ZegoVoiceService] Zego refused the pass ($result), using the AppSign');
      result = await login(null);
    } else if (pass != null && result == 0) {
      _pass = (voiceRoomId: voiceRoomId, expiresAt: pass.expiresAt);
    }
    return result == 0;
  }

  static const _passRefusals = {
    ZegoErrorCode.EngineAppidIncorrectOrNotOnline,
    ZegoErrorCode.EngineAppsignIncorrect,
    ZegoErrorCode.RoomErrorAuthenticationFailed,
    ZegoErrorCode.RoomTokenExpireError,
    ZegoErrorCode.RoomTokenVersionError,
  };

  /// Returns 0 when logged in, or else Zego's error code; null if there was no answer.
  Future<int?> _login({
    required String roomId,
    required ZegoUser user,
    required bool initialSpeakerMuted,
    required _AudioPass? pass,
  }) async {
    if (_isInitialized && _passAppId != pass?.appId) await _destroyEngine();
    if (!_isInitialized) _passAppId = pass?.appId;
    if (!await ensureInitialized()) {
      debugPrint('[ZegoVoiceService] joinRoom aborted: engine failed to initialize');
      return null;
    }

    try {
      _isSpeakerMuted = initialSpeakerMuted;
      _remoteStreamIds.clear();
      await ZegoExpressEngine.instance.enableCamera(false);
      await ZegoExpressEngine.instance.muteSpeaker(initialSpeakerMuted);
      final roomConfig = ZegoRoomConfig.defaultConfig()
        ..isUserStatusNotify = true
        ..token = pass?.token ?? '';

      final result = await ZegoExpressEngine.instance
          .loginRoom(roomId, user, config: roomConfig)
          .timeout(const Duration(seconds: 15)); // the next room waits for this one

      if (result.errorCode == 0 || result.errorCode == 1002001) {
        _currentRoomId = roomId;
        // Ensure playback routes to device loudspeaker (not call receiver)
        await ZegoExpressEngine.instance.setAudioRouteToSpeaker(true);
        await ZegoExpressEngine.instance.muteSpeaker(initialSpeakerMuted);
        // Start sound level monitoring every 200ms
        await ZegoExpressEngine.instance.startSoundLevelMonitor(
          config: ZegoSoundLevelConfig(200, false),
        );
        debugPrint('[ZegoVoiceService] Logged in to room $roomId successfully (code=${result.errorCode}, speakerMuted: $initialSpeakerMuted)');
        return 0;
      } else {
        debugPrint('[ZegoVoiceService] loginRoom failed: code ${result.errorCode}');
        await _logoutQuietly(roomId);
        return result.errorCode;
      }
    } catch (e) {
      debugPrint('[ZegoVoiceService] loginRoom exception: $e');
      await _logoutQuietly(roomId);
      return null;
    }
  }

  /// Asks for the microphone if needed and says whether we may use it.
  Future<bool> requestMic() =>
      _micRequest ??= _requestMic().whenComplete(() => _micRequest = null);

  Future<bool> _requestMic() async {
    final wasAllowed = _micAllowed;
    try {
      _micAllowed = (await Permission.microphone.request()).isGranted;
    } catch (e) {
      debugPrint('[ZegoVoiceService] microphone permission error: $e');
      _micAllowed = false;
    }
    if (_micAllowed && !wasAllowed) {
      // Upgrade running Android foreground service to include MICROPHONE type
      unawaited(VoiceRoomForegroundService.refresh());
      if (_isPublishing) {
        // The stream was started without a microphone, so the device has to be opened again
        try {
          await ZegoExpressEngine.instance.enableAudioCaptureDevice(false);
          await ZegoExpressEngine.instance.enableAudioCaptureDevice(true);
        } catch (e) {
          debugPrint('[ZegoVoiceService] reopening microphone error: $e');
        }
      }
    }
    return _micAllowed;
  }

  /// Start publishing microphone audio (when taking a seat). Without microphone permission the
  /// stream still starts, muted, because it also carries the room's music (see [isMicAllowed]).
  Future<bool> startSpeaking({
    required String userId,
    required int seatIndex,
  }) async {
    if (_currentRoomId == null) return false;

    final micGranted = await requestMic();
    if (_currentRoomId == null) return false; // left while the permission dialog was open
    if (micGranted) {
      // Upgrade running Android foreground service to include MICROPHONE type
      // so voice capture keeps working even when the user turns off the screen.
      unawaited(VoiceRoomForegroundService.refresh());
    }

    try {
      // Re-assert High-Fidelity 192kbps Stereo encoding before stream publishing begins
      await ZegoExpressEngine.instance.enableCamera(false);
      await ZegoExpressEngine.instance.setAudioConfig(
        ZegoAudioConfig.preset(ZegoAudioConfigPreset.HighQualityStereo),
      );
      await ZegoExpressEngine.instance.setAudioCaptureStereoMode(
        ZegoAudioCaptureStereoMode.Always,
      );
      await ZegoExpressEngine.instance.setAudioRouteToSpeaker(true);

      _myStreamId = 'stream_${_currentRoomId}_user_${userId}_seat_$seatIndex';
      // Ensure publish stream audio channel is ALWAYS unmuted so Aux music reaches listeners
      // even while the microphone itself is muted via muteMicrophone(true).
      await ZegoExpressEngine.instance.mutePublishStreamAudio(false);
      await ZegoExpressEngine.instance.muteMicrophone(!micGranted || _isMuted);
      await _renewPassIfOld();
      if (_currentRoomId == null || _myStreamId == null) return false; // left meanwhile
      await ZegoExpressEngine.instance.startPublishingStream(_myStreamId!);
      await ZegoExpressEngine.instance.mutePublishStreamAudio(false);
      await ZegoExpressEngine.instance.muteMicrophone(!micGranted || _isMuted);
      _isPublishing = true;
      if (_isMuted || !micGranted) {
        mySoundLevelNotifier.value = 0.0;
      }
      debugPrint('[ZegoVoiceService] Started publishing stream: $_myStreamId (micGranted: $micGranted, muted: $_isMuted)');
      return true;
    } catch (e) {
      debugPrint('[ZegoVoiceService] startSpeaking error: $e');
      return false;
    }
  }

  /// Stop publishing microphone audio (when leaving a seat to become audience)
  Future<void> stopSpeaking() async {
    if (!_isPublishing) return;

    try {
      if (_myStreamId != null) {
        await ZegoExpressEngine.instance.stopPublishingStream();
        _myStreamId = null;
      }
      await ZegoExpressEngine.instance.muteMicrophone(true);
      _isPublishing = false;
      _isMuted = false;
      mySoundLevelNotifier.value = 0.0;
      debugPrint('[ZegoVoiceService] Stopped publishing stream (Audience mode)');
    } catch (e) {
      debugPrint('[ZegoVoiceService] stopSpeaking error: $e');
    }
  }

  /// Toggle microphone mute
  Future<bool> toggleMute() async {
    _isMuted = !_isMuted;
    if (_isMuted) {
      mySoundLevelNotifier.value = 0.0;
    }
    if (_isPublishing) {
      try {
        await ZegoExpressEngine.instance.muteMicrophone(_isMuted);
      } catch (e) {
        debugPrint('[ZegoVoiceService] toggleMute error: $e');
      }
    }
    return _isMuted;
  }

  /// Explicitly set microphone mute state (e.g. when muted by admin or host)
  Future<void> setMuted(bool mute) async {
    _isMuted = mute;
    if (mute) {
      mySoundLevelNotifier.value = 0.0;
    }
    if (!_isPublishing) return;

    try {
      await ZegoExpressEngine.instance.muteMicrophone(mute);
    } catch (e) {
      debugPrint('[ZegoVoiceService] setMuted error: $e');
    }
  }

  /// Leave room and reset engine state
  Future<void> leaveRoom() => _inTurn(_leaveRoom);

  Future<void> _leaveRoom() async {
    final roomToLeave = _currentRoomId;
    if (roomToLeave == null) return;
    _currentRoomId = null;
    _pass = null;

    try {
      await stopBackgroundMusic();
      if (_mediaPlayer != null) {
        try {
          await ZegoExpressEngine.instance.destroyMediaPlayer(_mediaPlayer!);
        } catch (e) {
          debugPrint('[ZegoVoiceService] destroyMediaPlayer error: $e');
        }
        _mediaPlayer = null;
      }
      await stopSpeaking();
      _remoteStreamIds.clear();
      _isSpeakerMuted = false;
      await ZegoExpressEngine.instance.muteSpeaker(false);
      await ZegoExpressEngine.instance.stopSoundLevelMonitor();
      await _logoutQuietly(roomToLeave);
      soundLevelsNotifier.value = {};
      mySoundLevelNotifier.value = 0.0;
      debugPrint('[ZegoVoiceService] Left room and cleared engine state');
    } catch (e) {
      debugPrint('[ZegoVoiceService] leaveRoom error: $e');
    }
  }

  /// Starts playing background music streamed into Aux (so participants in room hear it)
  /// and played locally so the host monitors the audio directly.
  Future<bool> playBackgroundMusic(
    String url, {
    double volume = 0.85,
    bool playLocally = true,
    int startPositionMs = 0,
  }) async {
    try {
      await ensureInitialized();

      // Diagnostic 2: Ensure ZegoMediaPlayer instance exists and log creation
      if (_mediaPlayer == null) {
        _mediaPlayer = await ZegoExpressEngine.instance.createMediaPlayer();
        debugPrint('[ZegoVoiceService] createMediaPlayer() invoked -> ${_mediaPlayer != null ? "SUCCESS (index=${_mediaPlayer!.getIndex()})" : "FAILED (null)"}');
      }
      if (_mediaPlayer == null) {
        debugPrint('[ZegoVoiceService] [DIAGNOSTIC-ERROR] Engine failed to create ZegoMediaPlayer instance!');
        return false;
      }

      final player = _mediaPlayer!;

      // Diagnostic 1: URL inspection & signed Bunny CDN signature verification
      String loadPath = url.trim();
      if (loadPath.startsWith('file://')) {
        loadPath = Uri.parse(loadPath).toFilePath();
      }

      debugPrint('================================================================');
      debugPrint('[ZegoVoiceService] [DIAGNOSTIC 1] playBackgroundMusic: URL verification');
      debugPrint('[ZegoVoiceService] Load URL: $loadPath');

      final parsedUri = Uri.tryParse(loadPath);
      if (parsedUri != null) {
        final token = parsedUri.queryParameters['token'];
        final expires = parsedUri.queryParameters['expires'];
        final isBunny = parsedUri.host.contains('b-cdn.net');
        debugPrint('[ZegoVoiceService] [DIAGNOSTIC 1] Host: ${parsedUri.host}, Path: ${parsedUri.path}');
        debugPrint('[ZegoVoiceService] [DIAGNOSTIC 1] Is Bunny CDN: $isBunny, Has Token: ${token != null}, Expires: $expires');

        if (expires != null) {
          final expInt = int.tryParse(expires);
          if (expInt != null) {
            final nowSec = DateTime.now().millisecondsSinceEpoch ~/ 1000;
            final remainingSec = expInt - nowSec;
            if (remainingSec <= 0) {
              debugPrint('[ZegoVoiceService] [DIAGNOSTIC 1] ⚠️ WARNING: Bunny CDN URL signature is EXPIRED! (${remainingSec.abs()}s ago). HTTP 403 will occur.');
            } else {
              debugPrint('[ZegoVoiceService] [DIAGNOSTIC 1] ✅ Signed Bunny URL signature is VALID (remaining: ${remainingSec}s / ${(remainingSec / 60).toStringAsFixed(1)} mins)');
            }
          }
        }
      }

      // Diagnostic 2: Verify active RTC stream publishing BEFORE configuring Aux & loading resource
      debugPrint('[ZegoVoiceService] [DIAGNOSTIC 2] Stream publishing status: isPublishing=$_isPublishing, streamId=$_myStreamId');
      if (!_isPublishing) {
        if (_currentRoomId != null) {
          final streamId = _myStreamId ?? 'stream_${_currentRoomId}_host_stream';
          _myStreamId = streamId;
          debugPrint('[ZegoVoiceService] Auto-starting stream publishing ($streamId) so Aux audio can reach room guests!');
          await ZegoExpressEngine.instance.enableCamera(false);
          await ZegoExpressEngine.instance.setAudioConfig(
            ZegoAudioConfig.preset(ZegoAudioConfigPreset.HighQualityStereo),
          );
          await ZegoExpressEngine.instance.setAudioCaptureStereoMode(
            ZegoAudioCaptureStereoMode.Always,
          );
          await ZegoExpressEngine.instance.setAudioRouteToSpeaker(true);
          await ZegoExpressEngine.instance.mutePublishStreamAudio(false);
          await ZegoExpressEngine.instance.muteMicrophone(_isMuted);
          await ZegoExpressEngine.instance.startPublishingStream(streamId);
          _isPublishing = true;
        } else {
          debugPrint('[ZegoVoiceService] [DIAGNOSTIC 2] ⚠️ WARNING: Host is NOT currently publishing an RTC stream. enableAux mixes audio into the published stream — remote guests will not hear audio until a stream is published!');
        }
      } else {
        // Ensure publish audio channel is NOT muted (only mic may be muted via muteMicrophone)
        await ZegoExpressEngine.instance.mutePublishStreamAudio(false);
      }

      // Halt any active playback before calling loadResource (required by Zego SDK)
      await player.stop();

      // Configure Aux mixing & volumes BEFORE loadResource() per Zego SDK guidelines
      // (and never mutate setAudioConfig/setAudioCaptureStereoMode while already publishing).
      final publishVol = (volume * 100).round().clamp(1, 100);
      final playVol = playLocally ? publishVol : 0;
      await player.enableRepeat(false);
      await player.enableAux(true);
      await player.setPublishVolume(publishVol);
      await player.setPlayVolume(playVol);
      await player.muteLocal(!playLocally);
      await player.setProgressInterval(1000);

      // Diagnostic 1: Call loadResource and thoroughly log the return result
      debugPrint('[ZegoVoiceService] [DIAGNOSTIC 1] Calling player.loadResource($loadPath)...');
      final res = await player.loadResource(loadPath);
      debugPrint('[ZegoVoiceService] [DIAGNOSTIC 1] loadResource result: errorCode=${res.errorCode}');

      if (res.errorCode != 0) {
        final errorMsg = _getZegoMediaPlayerErrorMessage(res.errorCode);
        debugPrint('[ZegoVoiceService] [DIAGNOSTIC 1] ❌ ERROR: loadResource FAILED with code ${res.errorCode}: $errorMsg');
        debugPrint('[ZegoVoiceService] [DIAGNOSTIC 1] Audio path failed. Playback will NOT start. UI must reflect failure.');
        debugPrint('================================================================');
        return false;
      }
      debugPrint('[ZegoVoiceService] [DIAGNOSTIC 1] ✅ loadResource SUCCEEDED (errorCode=0)');

      debugPrint('[ZegoVoiceService] Configuring audio pipeline before start():');
      debugPrint('[ZegoVoiceService] - Host plays locally (volume: $playVol), Aux ENABLED with publishVolume: $publishVol to room guests');

      await ZegoExpressEngine.instance.setAudioRouteToSpeaker(true);
      await ZegoExpressEngine.instance.setAECMode(ZegoAECMode.Soft);
      await ZegoExpressEngine.instance.setANSMode(ZegoANSMode.Soft);

      try {
        _mediaPlayerTotalDurationMs = await player.getTotalDuration();
        mediaPlayerDurationNotifier.value = Duration(milliseconds: _mediaPlayerTotalDurationMs);
      } catch (_) {
        _mediaPlayerTotalDurationMs = 0;
      }

      // Diagnostic 3: Call start() AFTER loadResource succeeds
      _pendingSeekPositionMs = startPositionMs > 1000 ? startPositionMs : 0;
      debugPrint('[ZegoVoiceService] Calling player.start()...');
      await player.start();

      // Resume from saved position (e.g., after accidental swipe-out / force close rejoin).
      // Wait briefly for Zego's native audio decoder to enter Playing before calling seekTo.
      if (_pendingSeekPositionMs > 1000) {
        await Future<void>.delayed(const Duration(milliseconds: 260));
        if (_pendingSeekPositionMs > 1000) {
          final target = _pendingSeekPositionMs;
          _pendingSeekPositionMs = 0;
          final maxSeek = _mediaPlayerTotalDurationMs > 2000
              ? _mediaPlayerTotalDurationMs - 1500
              : target;
          if (target < maxSeek || _mediaPlayerTotalDurationMs == 0) {
            try {
              debugPrint('[ZegoVoiceService] Seeking resumed track to ${target}ms...');
              await player.seekTo(target);
              mediaPlayerProgressNotifier.value = Duration(milliseconds: target);
            } catch (e) {
              debugPrint('[ZegoVoiceService] seekTo($target) failed: $e');
            }
          }
        }
      }

      // Re-apply aux, publish unmute, and volumes after start()
      await ZegoExpressEngine.instance.mutePublishStreamAudio(false);
      await player.enableAux(true);
      await player.setPublishVolume(publishVol);
      await player.setPlayVolume(playVol);
      await player.muteLocal(!playLocally);

      var verifiedState = await player.getCurrentState();
      if (verifiedState != ZegoMediaPlayerState.Playing) {
        await Future<void>.delayed(const Duration(milliseconds: 120));
        verifiedState = await player.getCurrentState();
      }
      final verifiedPublishVol = await player.getPublishVolume();
      final verifiedPlayVol = await player.getPlayVolume();

      debugPrint('[ZegoVoiceService] [DIAGNOSTIC 3 & 4] Playback pipeline initialized:');
      debugPrint('[ZegoVoiceService] - Current State: $verifiedState');
      debugPrint('[ZegoVoiceService] - Verified Publish Volume: $verifiedPublishVol (Aux to guests)');
      debugPrint('[ZegoVoiceService] - Verified Play Volume: $verifiedPlayVol (Local to host)');
      debugPrint('[ZegoVoiceService] - Total Duration: ${_mediaPlayerTotalDurationMs}ms');
      debugPrint('[ZegoVoiceService] - Play Locally: $playLocally');
      debugPrint('================================================================');

      mediaPlayerStateNotifier.value = verifiedState;
      // loadResource succeeded (errorCode=0) & start() completed cleanly; treat as success
      // unless Zego immediately reported PlayEnded (prevents false negative during async start).
      return verifiedState != ZegoMediaPlayerState.PlayEnded;
    } catch (e) {
      debugPrint('[ZegoVoiceService] playBackgroundMusic exception: $e');
      return false;
    }
  }

  /// Immediately stops local Zego audio, media player, and native engine when
  /// the Flutter Activity is swiped away from Recent Apps (`AppLifecycleState.detached`).
  /// Does NOT clear the 2-minute room restore session so reopening within 2 mins still works.
  Future<void> teardownOnAppDetached() async {
    try {
      await stopBackgroundMusic();
    } catch (_) {}
    try {
      await _leaveRoom(); // the app is closing, no time to wait for a login
    } catch (_) {}
    await _destroyEngine();
    _isPublishing = false;
    _currentRoomId = null;
  }

  /// Maps known Zego MediaPlayer error codes to human-readable explanations
  String _getZegoMediaPlayerErrorMessage(int code) {
    switch (code) {
      case 1008001:
        return 'No MediaPlayer instance (MediaPlayerNoInstance)';
      case 1008003:
        return 'No file path provided (MediaPlayerNoFilePath)';
      case 1008004:
        return 'File path exceeds 1024 bytes (MediaPlayerFilePathTooLong)';
      case 1008005:
        return 'Unsupported audio format (MediaPlayerFileFormatError)';
      case 1008006:
        return 'File path does not exist / 403 Forbidden / 404 Not Found (MediaPlayerFilePathNotExists)';
      case 1008007:
        return 'Audio decoding failed (MediaPlayerFileDecodeError)';
      case 1008008:
        return 'No supported audio stream in media (MediaPlayerFileNoSupportedStream)';
      case 1008009:
        return 'Media file expired (MediaPlayerFileExpired)';
      case 1008010:
        return 'Demux error resolving audio stream (MediaPlayerDemuxError)';
      case 1008013:
        return 'User cancelled (MediaPlayerUserCancel)';
      case 1008014:
        return 'Player already started, call stop first (MediaPlayerAlreadyStart)';
      case 1008015:
        return 'Permission denied reading resource (MediaPlayerPermissionDenied)';
      default:
        return 'Unknown Zego error code $code';
    }
  }

  /// Sets whether Zego media player plays locally on the device speaker
  Future<void> setMediaPlayerMuteLocal(bool mute) async {
    try {
      await _mediaPlayer?.muteLocal(mute);
      if (mute) {
        await _mediaPlayer?.setPlayVolume(0);
      }
      debugPrint('[ZegoVoiceService] setMediaPlayerMuteLocal: mute=$mute');
    } catch (e) {
      debugPrint('[ZegoVoiceService] setMediaPlayerMuteLocal error: $e');
    }
  }

  /// Pauses the Aux background music stream.
  Future<void> pauseBackgroundMusic() async {
    try {
      await _mediaPlayer?.pause();
      mediaPlayerStateNotifier.value = ZegoMediaPlayerState.Pausing;
      debugPrint('[ZegoVoiceService] pauseBackgroundMusic called');
    } catch (e) {
      debugPrint('[ZegoVoiceService] pauseBackgroundMusic error: $e');
    }
  }

  /// Resumes the Aux background music stream.
  Future<void> resumeBackgroundMusic() async {
    try {
      await _mediaPlayer?.resume();
      mediaPlayerStateNotifier.value = ZegoMediaPlayerState.Playing;
      debugPrint('[ZegoVoiceService] resumeBackgroundMusic called');
    } catch (e) {
      debugPrint('[ZegoVoiceService] resumeBackgroundMusic error: $e');
    }
  }

  /// Stops Aux background music and releases resource.
  Future<void> stopBackgroundMusic() async {
    _pendingSeekPositionMs = 0;
    try {
      await _mediaPlayer?.stop();
      mediaPlayerStateNotifier.value = ZegoMediaPlayerState.NoPlay;
      mediaPlayerProgressNotifier.value = Duration.zero;
      mediaPlayerDurationNotifier.value = Duration.zero;
      debugPrint('[ZegoVoiceService] stopBackgroundMusic called');
    } catch (e) {
      debugPrint('[ZegoVoiceService] stopBackgroundMusic error: $e');
    }
  }

  /// Sets speaker mute state and keeps internal Zego state synchronized.
  Future<void> setSpeakerMuted(bool muted) async {
    _isSpeakerMuted = muted;
    try {
      await ZegoExpressEngine.instance.muteSpeaker(muted);
      if (!muted) {
        await ZegoExpressEngine.instance.setAudioRouteToSpeaker(true);
      }
    } catch (e) {
      debugPrint('[ZegoVoiceService] setSpeakerMuted error: $e');
    }
  }

  /// Sets publish volume for Aux background music.
  Future<void> setMusicPublishVolume(double volume) async {
    try {
      final publishVol = (volume * 100).round().clamp(0, 100);
      final playVol = _isSpeakerMuted ? 0 : publishVol;
      await _mediaPlayer?.setPublishVolume(publishVol);
      await _mediaPlayer?.setPlayVolume(playVol);
      debugPrint('[ZegoVoiceService] setMusicPublishVolume: publish=$publishVol, play=$playVol');
    } catch (e) {
      debugPrint('[ZegoVoiceService] setMusicPublishVolume error: $e');
    }
  }

  /// Sets repeat playback for background music.
  Future<void> enableRepeat(bool enable) async {
    try {
      await _mediaPlayer?.enableRepeat(enable);
    } catch (e) {
      debugPrint('[ZegoVoiceService] enableRepeat error: $e');
    }
  }

  /// Set Voice Changer preset
  Future<void> setVoiceChanger(ZegoVoiceChangerPreset preset) async {
    try {
      await ZegoExpressEngine.instance.setVoiceChangerPreset(preset);
    } catch (e) {
      debugPrint('[ZegoVoiceService] setVoiceChanger error: $e');
    }
  }

  /// Set Reverb preset
  Future<void> setReverb(ZegoReverbPreset preset) async {
    try {
      await ZegoExpressEngine.instance.setReverbPreset(preset);
    } catch (e) {
      debugPrint('[ZegoVoiceService] setReverb error: $e');
    }
  }

  /// Apply High Quality audio mode (192kbps Stereo) vs Standard Quality
  Future<void> setHighQualityMode(bool enabled) async {
    try {
      await ZegoExpressEngine.instance.setAudioConfig(
        ZegoAudioConfig.preset(
          enabled
              ? ZegoAudioConfigPreset.HighQualityStereo
              : ZegoAudioConfigPreset.StandardQuality,
        ),
      );
      await ZegoExpressEngine.instance.setAudioCaptureStereoMode(
        enabled
            ? ZegoAudioCaptureStereoMode.Always
            : ZegoAudioCaptureStereoMode.None,
      );
    } catch (e) {
      debugPrint('[ZegoVoiceService] setHighQualityMode error: $e');
    }
  }
}
