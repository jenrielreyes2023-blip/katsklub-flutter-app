import 'dart:async';
import 'dart:convert';

import 'package:audio_session/audio_session.dart';
import 'package:audioplayers/audioplayers.dart' as ap;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:just_audio/just_audio.dart';

import '../../config/api_config.dart';
import '../../services/conversation_theme.dart';
import '../../services/feed_service.dart';

class StandaloneVoiceTestScreen extends StatefulWidget {
  const StandaloneVoiceTestScreen({super.key});

  @override
  State<StandaloneVoiceTestScreen> createState() => _StandaloneVoiceTestScreenState();
}

class _StandaloneVoiceTestScreenState extends State<StandaloneVoiceTestScreen> {
  static const String _testUrl =
      'https://media.katsklub.co.uk/messages/message-97f4cc4c-4635-4f56-a18d-b0cc9112ab65.m4a';

  final AudioPlayer _player = AudioPlayer();
  bool _isPlaying = false;
  bool _isLoading = false;
  String _statusLog = 'Idle';
  Duration _duration = Duration.zero;
  Duration _position = Duration.zero;
  StreamSubscription? _eventSub;
  StreamSubscription? _playerStateSub;
  StreamSubscription? _durationSub;
  StreamSubscription? _positionSub;

  @override
  void initState() {
    super.initState();
    _initTestPlayer();
  }

  Future<void> _initTestPlayer() async {
    try {
      final session = await AudioSession.instance;
      await session.configure(AudioSessionConfiguration.speech());
      debugPrint('[AUDIO_TEST] AudioSession configured successfully.');
    } catch (e) {
      debugPrint('[AUDIO_TEST] AudioSession configuration error: $e');
    }
    if (!mounted) return;

    _eventSub = _player.playbackEventStream.listen((event) {
      debugPrint('[AUDIO_TEST] playbackEventStream: processingState=${event.processingState}, updatePosition=${event.updatePosition}');
    });

    _playerStateSub = _player.playerStateStream.listen((state) {
      debugPrint('[AUDIO_TEST] playerStateStream: playing=${state.playing}, processingState=${state.processingState}');
      if (mounted) {
        setState(() {
          _isPlaying = state.playing && state.processingState != ProcessingState.completed;
          _statusLog = 'playing=${state.playing}, state=${state.processingState}';
        });
      }
    });

    _durationSub = _player.durationStream.listen((d) {
      debugPrint('[AUDIO_TEST] durationStream: duration=$d');
      if (mounted && d != null) {
        setState(() => _duration = d);
      }
    });

    _positionSub = _player.positionStream.listen((p) {
      if (mounted) {
        setState(() => _position = p);
      }
    });
  }

  @override
  void dispose() {
    _eventSub?.cancel();
    _playerStateSub?.cancel();
    _durationSub?.cancel();
    _positionSub?.cancel();
    _player.dispose();
    super.dispose();
  }

  Future<void> _toggleTestPlay() async {
    debugPrint('\n[AUDIO_TEST] === START PLAY ===');
    debugPrint('[AUDIO_TEST] CALL setUrl: $_testUrl');
    setState(() => _isLoading = true);

    try {
      if (_player.processingState == ProcessingState.idle || _player.duration == null) {
        final d = await _player.setUrl(_testUrl);
        debugPrint('[AUDIO_TEST] setUrl SUCCESS. Duration=$d');
      } else {
        debugPrint('[AUDIO_TEST] setUrl SKIPPED (Already loaded)');
      }

      if (_isPlaying) {
        debugPrint('[AUDIO_TEST] CALL pause');
        await _player.pause();
        debugPrint('[AUDIO_TEST] pause SUCCESS');
      } else {
        if (_player.processingState == ProcessingState.completed) {
          await _player.seek(Duration.zero);
        }
        debugPrint('[AUDIO_TEST] CALL play');
        await _player.play();
        debugPrint('[AUDIO_TEST] play SUCCESS');
      }
    } catch (e, stack) {
      debugPrint('[AUDIO_TEST] FAILED Exception: ${e.toString()}');
      debugPrintStack(stackTrace: stack);
      if (mounted) {
        setState(() => _statusLog = 'ERROR: $e');
      }
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text('Standalone Audio Player Test')),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24.0),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                'Test URL: $_testUrl',
                textAlign: TextAlign.center,
                style: TextStyle(fontFamily: 'SF Pro Rounded',fontSize: 11.sp, color: Colors.grey),
              ),
              SizedBox(height: 20),
              Text(
                'Duration: ${_duration.inSeconds}s | Position: ${_position.inSeconds}s',
                style: TextStyle(fontFamily: 'SF Pro Rounded',fontSize: 16.sp, fontWeight: FontWeight.bold),
              ),
              SizedBox(height: 10),
              Text(
                'Status: $_statusLog',
                textAlign: TextAlign.center,
                style: TextStyle(fontFamily: 'SF Pro Rounded',
                  fontSize: 13.sp,
                  color: _statusLog.startsWith('ERROR') ? Colors.red : Colors.blue,
                ),
              ),
              const SizedBox(height: 30),
              IconButton(
                iconSize: 64,
                icon: Icon(_isPlaying ? Icons.pause_circle_filled : Icons.play_circle_fill),
                onPressed: _isLoading ? null : _toggleTestPlay,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class GlobalVoicePlayerManager {
  static _VoiceNotePlayerState? _activeState;

  static void registerActive(_VoiceNotePlayerState state) {
    if (_activeState != null && _activeState != state) {
      _activeState?._pausePlayback();
    }
    _activeState = state;
  }

  static void stopAll() {
    _activeState?._pausePlayback();
    _activeState = null;
  }

  static void unregister(_VoiceNotePlayerState state) {
    if (_activeState == state) {
      _activeState = null;
    }
  }
}

typedef VoiceNotePlayerForTest = VoiceNotePlayer;

class VoiceNotePlayer extends StatefulWidget {
  const VoiceNotePlayer({
    super.key,
    required this.attachment,
    required this.sentByMe,
    required this.theme,
  });

  final DirectMessageAttachment attachment;
  final bool sentByMe;
  final ConversationTheme theme;

  @override
  State<VoiceNotePlayer> createState() => _VoiceNotePlayerState();
}

class _VoiceNotePlayerState extends State<VoiceNotePlayer> {
  static final Map<String, Duration> _positionCache = <String, Duration>{};
  static const int _maxPositionCacheEntries = 50;
  static const List<double> _waveHeights = [
    10.0, 16.0, 8.0, 18.0, 12.0, 15.0, 7.0, 19.0, 11.0,
    14.0, 9.0, 16.0, 8.0, 12.0, 15.0, 10.0, 14.0, 8.0,
  ];

  ap.AudioPlayer? _player;
  StreamSubscription? _durationSub;
  StreamSubscription? _positionSub;
  StreamSubscription? _stateSub;
  StreamSubscription? _completeSub;

  bool _isPlaying = false;
  bool _isLoading = false;
  bool _hasError = false;
  Duration _duration = Duration.zero;
  Duration _position = Duration.zero;
  Duration? _dragPosition;
  double _playbackSpeed = 1.0;
  int _playToken = 0;

  static void _cachePosition(String url, Duration pos) {
    if (url.isEmpty) return;
    _positionCache.remove(url);
    if (_positionCache.length >= _maxPositionCacheEntries) {
      _positionCache.remove(_positionCache.keys.first);
    }
    _positionCache[url] = pos;
  }

  @override
  void initState() {
    super.initState();
    if (_positionCache.containsKey(widget.attachment.url)) {
      _position = _positionCache[widget.attachment.url]!;
    }
    final regExp = RegExp(r'\((\d+)s\)');
    final match = regExp.firstMatch(widget.attachment.name);
    if (match != null) {
      final secs = int.tryParse(match.group(1) ?? '0') ?? 0;
      if (secs > 0) {
        _duration = Duration(seconds: secs);
      }
    }
  }

  ap.AudioPlayer _ensurePlayer() {
    final existing = _player;
    if (existing != null) return existing;
    final created = ap.AudioPlayer();
    _player = created;

    _stateSub = created.onPlayerStateChanged.listen((state) {
      if (mounted) {
        setState(() {
          _isPlaying = state == ap.PlayerState.playing;
          if (state == ap.PlayerState.playing ||
              state == ap.PlayerState.paused ||
              state == ap.PlayerState.completed) {
            _isLoading = false;
          }
        });
      }
    });

    _durationSub = created.onDurationChanged.listen((d) {
      if (mounted && d > Duration.zero) {
        setState(() => _duration = d);
      }
    });

    _positionSub = created.onPositionChanged.listen((p) {
      if (mounted && _dragPosition == null) {
        setState(() => _position = p);
        _cachePosition(widget.attachment.url, p);
      }
    });

    _completeSub = created.onPlayerComplete.listen((_) {
      _positionCache.remove(widget.attachment.url);
      if (mounted) {
        setState(() {
          _isPlaying = false;
          _isLoading = false;
          _position = Duration.zero;
          _dragPosition = null;
        });
      }
    });

    return created;
  }

  void _pausePlayback() {
    _playToken++;
    if (_isPlaying || _isLoading) {
      _player?.pause();
      if (mounted) {
        setState(() {
          _isPlaying = false;
          _isLoading = false;
        });
      }
    }
  }

  @override
  void dispose() {
    _playToken++;
    _durationSub?.cancel();
    _positionSub?.cancel();
    _stateSub?.cancel();
    _completeSub?.cancel();
    GlobalVoicePlayerManager.unregister(this);
    _player?.dispose();
    _player = null;
    super.dispose();
  }

  Future<void> _togglePlay() async {
    if (_isLoading) return;

    if (_isPlaying) {
      _playToken++;
      try {
        await _player?.pause();
      } catch (e) {
        debugPrint('[VoiceWidget] Pause error: $e');
      }
      return;
    }

    final token = ++_playToken;
    setState(() {
      _hasError = false;
      _isLoading = true;
    });

    GlobalVoicePlayerManager.registerActive(this);
    final player = _ensurePlayer();

    try {
      final rawUrl = widget.attachment.url.trim();
      ap.Source source;

      if (rawUrl.startsWith('data:')) {
        final commaIndex = rawUrl.indexOf(',');
        final base64Str = commaIndex != -1 ? rawUrl.substring(commaIndex + 1) : rawUrl;
        final bytes = base64Decode(base64Str);
        source = ap.BytesSource(bytes);
      } else if (!kIsWeb && (rawUrl.startsWith('file://') || rawUrl.startsWith('/data/') || rawUrl.startsWith('/storage/'))) {
        final cleanPath = rawUrl.startsWith('file://') ? Uri.parse(rawUrl).toFilePath() : rawUrl;
        source = ap.DeviceFileSource(cleanPath);
      } else {
        final resolvedUrl = ApiConfig.assetUrl(rawUrl);
        source = ap.UrlSource(resolvedUrl);
      }

      await player.setPlaybackRate(_playbackSpeed);
      if (!mounted || token != _playToken) {
        await player.pause();
        return;
      }
      await player.play(source);
      if (!mounted || token != _playToken) {
        await player.pause();
        return;
      }
      if (_position > Duration.zero) {
        await player.seek(_position);
      }
      if (mounted && token == _playToken) {
        setState(() {
          _isLoading = false;
          _isPlaying = true;
        });
      }
    } catch (e, st) {
      debugPrint('[VoiceWidget] Playback error: $e\n$st');
      if (mounted && token == _playToken) {
        setState(() {
          _hasError = true;
          _isLoading = false;
          _isPlaying = false;
        });
      }
    }
  }

  void _cycleSpeed() async {
    double nextSpeed = 1.0;
    if (_playbackSpeed == 1.0) {
      nextSpeed = 1.5;
    } else if (_playbackSpeed == 1.5) {
      nextSpeed = 2.0;
    } else {
      nextSpeed = 1.0;
    }
    setState(() => _playbackSpeed = nextSpeed);
    try {
      await _player?.setPlaybackRate(nextSpeed);
    } catch (_) {}
  }

  String _formatTime(Duration d) {
    final mins = d.inMinutes.remainder(60).toString().padLeft(1, '0');
    final secs = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$mins:$secs';
  }

  @override
  Widget build(BuildContext context) {
    final onOwn = widget.sentByMe;
    final iconColor = onOwn ? Colors.white : widget.theme.accent;
    final textColor = onOwn ? Colors.white.withValues(alpha: 0.9) : const Color(0xFF374151);
    final waveColor = onOwn ? Colors.white54 : Colors.grey[400]!;
    final activeWaveColor = onOwn ? Colors.white : widget.theme.accent;

    final effectivePos = _dragPosition ?? _position;
    final progress = _duration.inMilliseconds > 0
        ? (effectivePos.inMilliseconds / _duration.inMilliseconds).clamp(0.0, 1.0)
        : 0.0;

    return Container(
      constraints: const BoxConstraints(maxWidth: 220),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            icon: _isLoading
                ? SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.5,
                      color: iconColor,
                    ),
                  )
                : Icon(
                    _hasError
                        ? Icons.refresh_rounded
                        : (_isPlaying ? Icons.pause_circle_filled_rounded : Icons.play_circle_fill_rounded),
                    size: 34,
                    color: _hasError ? Colors.redAccent : iconColor,
                  ),
            onPressed: _togglePlay,
          ),
          const SizedBox(width: 4),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Builder(
                  builder: (ctx) {
                    return GestureDetector(
                      onTapDown: (details) {
                        if (_duration.inMilliseconds > 0) {
                          final box = ctx.findRenderObject() as RenderBox?;
                          if (box != null && box.size.width > 0) {
                            final fraction = (details.localPosition.dx / box.size.width).clamp(0.0, 1.0);
                            final seekTarget = Duration(milliseconds: (_duration.inMilliseconds * fraction).round());
                            setState(() => _position = seekTarget);
                            _player?.seek(seekTarget);
                          }
                        }
                      },
                      onHorizontalDragUpdate: (details) {
                        if (_duration.inMilliseconds > 0) {
                          final box = ctx.findRenderObject() as RenderBox?;
                          if (box != null && box.size.width > 0) {
                            final fraction = (details.localPosition.dx / box.size.width).clamp(0.0, 1.0);
                            final seekTarget = Duration(milliseconds: (_duration.inMilliseconds * fraction).round());
                            setState(() => _dragPosition = seekTarget);
                          }
                        }
                      },
                      onHorizontalDragEnd: (_) {
                        final target = _dragPosition;
                        if (target != null) {
                          setState(() {
                            _position = target;
                            _dragPosition = null;
                          });
                          _player?.seek(target);
                        }
                      },
                      child: RepaintBoundary(
                        child: SizedBox(
                          height: 20,
                          child: Row(
                            children: List.generate(_waveHeights.length, (index) {
                              final barProgress = index / _waveHeights.length;
                              final isActive = barProgress <= progress;
                              final h = _waveHeights[index];

                              return Expanded(
                                child: Container(
                                  margin: const EdgeInsets.symmetric(horizontal: 1.0),
                                  height: h,
                                  decoration: BoxDecoration(
                                    color: isActive ? activeWaveColor : waveColor,
                                    borderRadius: BorderRadius.circular(2),
                                  ),
                                ),
                              );
                            }),
                          ),
                        ),
                      ),
                    );
                  },
                ),
                const SizedBox(height: 3),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      (_isPlaying || _dragPosition != null)
                          ? _formatTime(effectivePos)
                          : _formatTime(_duration),
                      style: TextStyle(fontFamily: 'SF Pro Rounded',
                        fontSize: 10.sp,
                        fontWeight: FontWeight.w600,
                        color: textColor,
                      ),
                    ),
                    GestureDetector(
                      onTap: _cycleSpeed,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                        decoration: BoxDecoration(
                          color: onOwn ? Colors.white24 : Colors.black12,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          '${_playbackSpeed}x',
                          style: TextStyle(fontFamily: 'SF Pro Rounded',
                            fontSize: 9.sp,
                            fontWeight: FontWeight.bold,
                            color: textColor,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

