import 'dart:async';
import 'dart:math' as math;
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:audioplayers/audioplayers.dart';

import '../config/api_config.dart';
import '../models/user.dart';
import '../services/global_audio_player_service.dart';
import '../services/voice_room_controller.dart';
import '../utils/app_route_observer.dart';

class ProfileMusicBadge extends StatefulWidget {
  const ProfileMusicBadge({
    required this.user,
    this.isTabActive = true,
    super.key,
  });

  final User user;
  final bool isTabActive;

  static final Set<_ProfileMusicBadgeState> _activeInstances = {};

  static void pauseAll() {
    for (final instance in List<_ProfileMusicBadgeState>.from(_activeInstances)) {
      instance._pauseMusic();
    }
  }

  static void stopAll() {
    for (final instance in List<_ProfileMusicBadgeState>.from(_activeInstances)) {
      instance._disposePlayer();
    }
  }

  @override
  State<ProfileMusicBadge> createState() => _ProfileMusicBadgeState();
}

class _ProfileMusicBadgeState extends State<ProfileMusicBadge>
    with SingleTickerProviderStateMixin, RouteAware, WidgetsBindingObserver {
  AudioPlayer? _player;
  StreamSubscription<PlayerState>? _stateSubscription;
  bool _isPlaying = false;
  bool _userPaused = false;
  bool _hasAttemptedAutoplay = false;
  bool _isInitializing = false;
  bool _isDisposed = false;
  bool _isRouteCovered = false;
  int _initGeneration = 0;

  late final AnimationController _discController;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    ProfileMusicBadge._activeInstances.add(this);
    VoiceRoomController.addSilenceAudioHook(ProfileMusicBadge.pauseAll);
    GlobalAudioPlayerService.addBeforePlayHook(ProfileMusicBadge.pauseAll);
    VoiceRoomController().addListener(_onVoiceRoomChanged);

    _discController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 10),
    );

    if (widget.user.hasProfileMusic && widget.isTabActive) {
      _initPlayerAndAutoplay();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (route != null) {
      appRouteObserver.subscribe(this, route);
    }
  }

  @override
  void didUpdateWidget(ProfileMusicBadge oldWidget) {
    super.didUpdateWidget(oldWidget);

    final oldMusic = oldWidget.user.profileMusicUrl?.trim();
    final newMusic = widget.user.profileMusicUrl?.trim();

    if (oldMusic != newMusic) {
      _disposePlayer();
      _hasAttemptedAutoplay = false;
      _userPaused = false;
      if (widget.user.hasProfileMusic && widget.isTabActive) {
        _initPlayerAndAutoplay();
      }
    } else if (oldWidget.isTabActive != widget.isTabActive) {
      if (!widget.isTabActive) {
        _pauseMusic();
      } else if (!_userPaused && widget.user.hasProfileMusic && !_isPlaying) {
        if (VoiceRoomController().currentRoom == null) {
          if (_player == null) {
            _initPlayerAndAutoplay();
          } else {
            _resumeMusic();
          }
        }
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.hidden) {
      _pauseMusic();
    } else if (state == AppLifecycleState.resumed) {
      final isCurrentRoute = ModalRoute.of(context)?.isCurrent ?? true;
      if (isCurrentRoute &&
          widget.isTabActive &&
          !_userPaused &&
          widget.user.hasProfileMusic &&
          !_isPlaying &&
          VoiceRoomController().currentRoom == null) {
        if (_player != null) {
          _resumeMusic();
        }
      }
    }
  }

  @override
  void dispose() {
    _isDisposed = true;
    _initGeneration++;
    WidgetsBinding.instance.removeObserver(this);
    appRouteObserver.unsubscribe(this);
    VoiceRoomController().removeListener(_onVoiceRoomChanged);
    ProfileMusicBadge._activeInstances.remove(this);
    if (ProfileMusicBadge._activeInstances.isEmpty) {
      VoiceRoomController.removeSilenceAudioHook(ProfileMusicBadge.pauseAll);
      GlobalAudioPlayerService.removeBeforePlayHook(ProfileMusicBadge.pauseAll);
    }
    _discController.dispose();
    _disposePlayer();
    super.dispose();
  }

  @override
  void didPushNext() {
    _isRouteCovered = true;
    // Route covered by another screen (e.g. VoiceRoom, Reels, PostDetail)
    _pauseMusic();
  }

  @override
  void didPopNext() {
    _isRouteCovered = false;
    // Returned back to the profile screen
    if (!_userPaused && widget.user.hasProfileMusic && !_isPlaying && widget.isTabActive) {
      if (VoiceRoomController().currentRoom == null) {
        _resumeMusic();
      }
    }
  }

  /// False while the profile is not what the user is looking at. Loading can
  /// finish after they left, and the pause hooks only act on audio that is
  /// already playing.
  bool get _isProfileInForeground {
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    return widget.isTabActive &&
        !_isRouteCovered &&
        (lifecycle == null || lifecycle == AppLifecycleState.resumed);
  }

  void _onVoiceRoomChanged() {
    // Pause automatically if user joins or enters a voice room
    if (VoiceRoomController().currentRoom != null && _isPlaying) {
      _pauseMusic();
    }
  }

  Future<void> _disposePlayer() async {
    _initGeneration++;
    _isInitializing = false;
    final player = _player;
    _player = null;
    final sub = _stateSubscription;
    _stateSubscription = null;
    await sub?.cancel();
    if (!_isDisposed) {
      _discController.stop();
    }
    if (player != null) {
      try {
        await player.stop();
      } catch (_) {}
      unawaited(player.dispose());
    }
    if (mounted && _isPlaying) {
      setState(() => _isPlaying = false);
    }
  }

  Future<void> _initPlayerAndAutoplay() async {
    if (_isDisposed || _isInitializing) return;
    final rawUrl = widget.user.profileMusicUrl?.trim();
    if (rawUrl == null || rawUrl.isEmpty) return;

    // Never autoplay profile music if the user is currently inside a voice room / Klubhouse!
    if (VoiceRoomController().currentRoom != null) {
      return;
    }

    final gen = ++_initGeneration;
    _isInitializing = true;
    final url = _resolveAudioUrl(rawUrl);

    AudioPlayer? player;
    StreamSubscription<PlayerState>? sub;
    try {
      player = AudioPlayer();
      _player = player;

      sub = player.onPlayerStateChanged.listen((state) {
        if (!mounted || _isDisposed || _player != player) return;
        final playing = (state == PlayerState.playing);
        if (playing && !_isProfileInForeground) {
          unawaited(player?.pause());
        }
        if (_isPlaying != playing) {
          setState(() => _isPlaying = playing);
          if (playing) {
            _discController.repeat();
          } else {
            _discController.stop();
          }
        }
      });
      _stateSubscription = sub;

      await player.setReleaseMode(ReleaseMode.loop);
      if (!mounted || _isDisposed || gen != _initGeneration || _player != player) {
        await sub.cancel();
        unawaited(player.dispose());
        return;
      }

      await player.setVolume(0.55);
      if (!mounted || _isDisposed || gen != _initGeneration || _player != player) {
        await sub.cancel();
        unawaited(player.dispose());
        return;
      }

      await player.setSourceUrl(url);
      if (!mounted || _isDisposed || gen != _initGeneration || _player != player) {
        await sub.cancel();
        unawaited(player.dispose());
        return;
      }

      if (_isProfileInForeground &&
          !_hasAttemptedAutoplay &&
          !_userPaused &&
          VoiceRoomController().currentRoom == null) {
        _hasAttemptedAutoplay = true;
        await player.resume();
      }
    } catch (e) {
      debugPrint('ProfileMusicBadge init error: $e');
      if (player != null && _player == player) {
        _player = null;
        await sub?.cancel();
        _stateSubscription = null;
        unawaited(player.dispose());
      }
    } finally {
      if (gen == _initGeneration) {
        _isInitializing = false;
      }
    }
  }

  String _resolveAudioUrl(String rawUrl) {
    if (!kIsWeb && (rawUrl.startsWith('http://') || rawUrl.startsWith('https://'))) {
      return rawUrl;
    }
    return ApiConfig.assetUrl(rawUrl);
  }

  Future<void> _togglePlayPause() async {
    if (VoiceRoomController().currentRoom != null) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Cannot play music while in a voice room.'),
            duration: Duration(seconds: 2),
          ),
        );
      }
      return;
    }

    final player = _player;
    if (player == null) {
      _userPaused = false;
      await _initPlayerAndAutoplay();
      return;
    }

    if (_isPlaying) {
      _userPaused = true;
      await player.pause();
    } else {
      _userPaused = false;
      await player.resume();
    }
  }

  Future<void> _pauseMusic() async {
    if (_isPlaying && _player != null) {
      await _player?.pause();
    }
  }

  Future<void> _resumeMusic() async {
    if (VoiceRoomController().currentRoom != null) {
      return;
    }
    if (!_isPlaying && _player != null && !_userPaused) {
      await _player?.resume();
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.user.hasProfileMusic) {
      return const SizedBox.shrink();
    }

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final title = widget.user.profileMusicTitle?.trim() ?? 'Song';
    final artist = widget.user.profileMusicArtist?.trim() ?? '';
    final artwork = widget.user.profileMusicArtwork?.trim();

    final displayText = artist.isNotEmpty ? '$title - $artist' : title;
    final textColor = isDark ? const Color(0xFFD1D5DB) : const Color(0xFF4B5563);
    final iconColor = isDark ? const Color(0xFF9CA3AF) : const Color(0xFF6B7280);

    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        // Small spinning circular album cover (isolated in RepaintBoundary)
        GestureDetector(
          onTap: _togglePlayPause,
          behavior: HitTestBehavior.opaque,
          child: RepaintBoundary(
            child: AnimatedBuilder(
              animation: _discController,
              builder: (context, child) {
                return Transform.rotate(
                  angle: _discController.value * 2 * math.pi,
                  child: child,
                );
              },
              child: ClipOval(
                child: artwork != null && artwork.isNotEmpty
                    ? CachedNetworkImage(
                        imageUrl: artwork,
                        width: 17.r,
                        height: 17.r,
                        memCacheWidth: 64,
                        memCacheHeight: 64,
                        fit: BoxFit.cover,
                        placeholder: (_, __) => Container(
                          width: 17.r,
                          height: 17.r,
                          color: Colors.grey.shade400,
                        ),
                        errorWidget: (_, __, ___) => Container(
                          width: 17.r,
                          height: 17.r,
                          color: const Color(0xFFFF7A45),
                          child: Icon(Icons.music_note_rounded, size: 10.r, color: Colors.white),
                        ),
                      )
                    : Container(
                        width: 17.r,
                        height: 17.r,
                        color: const Color(0xFFFF7A45),
                        child: Icon(Icons.music_note_rounded, size: 10.r, color: Colors.white),
                      ),
              ),
            ),
          ),
        ),
        SizedBox(width: 6.w),

        // Slow Running Marquee Text loop for long titles
        GestureDetector(
          onTap: _togglePlayPause,
          behavior: HitTestBehavior.opaque,
          child: _MarqueeText(
            text: displayText,
            maxWidth: 140.w,
            isPlaying: _isPlaying,
            style: TextStyle(
              fontFamily: 'SF Pro Rounded',
              fontSize: 11.5.sp,
              fontWeight: FontWeight.w500,
              color: textColor,
            ),
          ),
        ),
        SizedBox(width: 4.w),

        // Small Play / Pause button (no background, minimalist)
        GestureDetector(
          onTap: _togglePlayPause,
          behavior: HitTestBehavior.opaque,
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: 2.w, vertical: 2.h),
            child: Icon(
              _isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
              size: 16.r,
              color: iconColor,
            ),
          ),
        ),
      ],
    );
  }
}

class _MarqueeText extends StatefulWidget {
  const _MarqueeText({
    required this.text,
    required this.style,
    this.maxWidth = 140.0,
    this.isPlaying = true,
  });

  final String text;
  final TextStyle style;
  final double maxWidth;
  final bool isPlaying;

  @override
  State<_MarqueeText> createState() => _MarqueeTextState();
}

class _MarqueeTextState extends State<_MarqueeText>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  double _textWidth = 0.0;
  bool _needsMarquee = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this);
    _calculateWidth();
  }

  @override
  void didUpdateWidget(_MarqueeText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.text != widget.text ||
        oldWidget.maxWidth != widget.maxWidth ||
        oldWidget.style != widget.style) {
      _calculateWidth();
    } else if (oldWidget.isPlaying != widget.isPlaying) {
      _syncAnimation();
    }
  }

  void _calculateWidth() {
    final painter = TextPainter(
      text: TextSpan(text: widget.text, style: widget.style),
      maxLines: 1,
      textDirection: TextDirection.ltr,
    )..layout();

    _textWidth = painter.width;
    painter.dispose();
    _needsMarquee = _textWidth > widget.maxWidth;

    if (_needsMarquee) {
      // Gentle, slow scroll: roughly 26 pixels per second
      final durationMs = ((_textWidth + 36) / 26.0 * 1000).toInt().clamp(3000, 24000);
      _controller.duration = Duration(milliseconds: durationMs);
    }
    _syncAnimation();
  }

  void _syncAnimation() {
    if (_needsMarquee && widget.isPlaying) {
      if (!_controller.isAnimating) {
        _controller.repeat();
      }
    } else {
      if (_controller.isAnimating) {
        _controller.stop();
      }
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_needsMarquee) {
      return Text(
        widget.text,
        style: widget.style,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      );
    }

    const spacing = 36.0;
    final totalSpan = _textWidth + spacing;

    return RepaintBoundary(
      child: SizedBox(
        width: widget.maxWidth,
        height: (widget.style.fontSize ?? 12.0) * 1.45,
        child: ClipRect(
          child: OverflowBox(
            maxWidth: double.infinity,
            alignment: Alignment.centerLeft,
            child: AnimatedBuilder(
              animation: _controller,
              builder: (context, child) {
                final offset = -(_controller.value * totalSpan);
                return Transform.translate(
                  offset: Offset(offset, 0),
                  child: child,
                );
              },
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(widget.text, style: widget.style, maxLines: 1, softWrap: false),
                  const SizedBox(width: spacing),
                  Text(widget.text, style: widget.style, maxLines: 1, softWrap: false),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
