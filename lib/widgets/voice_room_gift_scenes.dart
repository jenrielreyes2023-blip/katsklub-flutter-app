import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:video_player/video_player.dart';

import '../models/voice_room.dart';
import '../utils/motion_prefs.dart';
import 'voice_room_gift_overlays.dart';

/// Decides which full-screen gift scene plays, one at a time.
///
/// Fast combo taps of the gift already on screen boost it instead of stacking
/// more scenes; other gifts wait for their turn.
class GiftSceneQueue {
  GiftSceneQueue({DateTime Function()? now}) : _now = now ?? DateTime.now;

  /// Gifts waiting longer than this list are dropped: the banner still shows them.
  static const int maxEntries = 4;

  /// A combo tap this late in a scene also plays the scene once more.
  static const Duration replayAfter = Duration(milliseconds: 3000);

  final DateTime Function() _now;
  final List<GiftSceneEntry> _entries = [];
  DateTime? _startedAt;

  GiftSceneEntry? get current => _entries.isEmpty ? null : _entries.first;
  int get length => _entries.length;

  void add(int token, VoiceRoomGift gift) {
    final playing = current;
    if (playing == null) {
      _entries.add(GiftSceneEntry._(gift, token));
      _startedAt = _now();
      return;
    }

    for (final waiting in _entries.skip(1)) {
      if (waiting.gift.id == gift.id) {
        waiting._tokens.add(token);
        if (playing.gift.id == gift.id) playing._boosts++;
        return;
      }
    }

    if (playing.gift.id == gift.id) {
      playing._boosts++;
      if (_now().difference(_startedAt!) < replayAfter) {
        playing._tokens.add(token);
        return;
      }
    }
    if (_entries.length < maxEntries) _entries.add(GiftSceneEntry._(gift, token));
  }

  /// The gift with this token was not sent after all.
  void undo(int? token) {
    if (token == null || _entries.isEmpty) return;
    final playing = current;
    _entries.removeWhere((e) => e._tokens.remove(token) && e._tokens.isEmpty);
    if (!identical(playing, current)) _startedAt = _now();
  }

  void finish(GiftSceneEntry entry) {
    if (_entries.remove(entry)) _startedAt = _now();
  }
}

class GiftSceneEntry {
  GiftSceneEntry._(this.gift, this.id) : _tokens = {id};

  final VoiceRoomGift gift;
  final int id;
  final Set<int> _tokens;
  int _boosts = 0;

  /// Goes up with every combo tap while this scene plays.
  int get boosts => _boosts;
}

/// Keeps the films of the big gifts on the phone, apart from feed photos.
class GiftFilmStore {
  GiftFilmStore._();

  static final CacheManager _cache = CacheManager(
    Config('giftFilms', stalePeriod: const Duration(days: 60), maxNrOfCacheObjects: 24),
  );

  static Future<File> load(String url) => _cache.getSingleFile(url);

  /// Downloads the films ahead of time, so the first big gift plays at once.
  static Future<void> warmUp() async {
    for (final gift in VoiceRoomGift.availableGifts) {
      if (gift.filmUrl.isEmpty) continue;
      try {
        await _cache.getSingleFile(gift.filmUrl);
      } catch (e) {
        debugPrint('[GiftFilmStore] ${gift.id}: $e');
      }
    }
  }
}

/// Plays a big gift's film once: the top gift over the whole room, expensive ones over
/// the seats, the others in the middle of the room, above the newest chat message.
/// Without a film (offline, slow, reduced motion) the gift floats by like a small one.
class VoiceRoomGiftSceneOverlay extends StatefulWidget {
  const VoiceRoomGiftSceneOverlay({
    super.key,
    required this.gift,
    this.boosts = 0,
    this.muted = false,
    this.onCompleted,
    this.chatBottom,
    this.loadFilm = GiftFilmStore.load,
  });

  /// Gifts from this price (for one) play a film; [maxLowCoins] and [minCoverCoins] say where.
  static const double minCoins = 600;

  /// Up to this price the film plays in the middle, above it from the top of the room.
  static const double maxLowCoins = 1200;

  /// From this price the film covers the whole room.
  static const double minCoverCoins = 30000;

  static bool playsFor(VoiceRoomGift gift) => gift.coins >= minCoins && gift.svgaUrl.isEmpty;

  final VoiceRoomGift gift;
  final int boosts;

  /// The room's speaker is off: films with sound play silently too.
  final bool muted;
  final VoidCallback? onCompleted;

  /// Where the chat ends, measured from the top of this overlay.
  final double? Function()? chatBottom;
  final Future<File> Function(String url) loadFilm;

  @override
  State<VoiceRoomGiftSceneOverlay> createState() => _VoiceRoomGiftSceneOverlayState();
}

class _VoiceRoomGiftSceneOverlayState extends State<VoiceRoomGiftSceneOverlay>
    with TickerProviderStateMixin {
  /// A slow download must not hold up the room.
  static const Duration _filmWait = Duration(seconds: 4);
  static const Duration _fade = Duration(milliseconds: 300);

  /// Films with sound stay under the voices in the room.
  static const double _soundVolume = 0.6;

  double get _volume => widget.muted ? 0 : _soundVolume;

  late final AnimationController _shown = AnimationController(vsync: this, duration: _fade);
  late final AnimationController _boost = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 420),
    value: 1,
  );
  VideoPlayerController? _film;
  Timer? _fadeOut;
  Timer? _end;
  bool _started = false;
  bool _floating = false;
  double? _chatBottom;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (shouldReduceMotion(context) || widget.gift.filmUrl.isEmpty) {
      _floating = true;
    } else {
      _start();
    }
  }

  Future<void> _start() async {
    VideoPlayerController? film;
    try {
      final file = await widget.loadFilm(widget.gift.filmUrl).timeout(_filmWait);
      if (!mounted) return;
      // Must never take the sound away from the room's voices or music
      film = VideoPlayerController.file(
        file,
        videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true),
      );
      await film.initialize().timeout(_filmWait);
      await film.setVolume(_volume);
      if (!mounted) return unawaited(film.dispose());
      _film = film;
      await film.play();
      if (!mounted) return;
    } catch (e) {
      debugPrint('[GiftScene] ${widget.gift.id}: $e');
      if (_film == null) unawaited(film?.dispose());
      if (mounted) setState(() => _floating = true);
      return;
    }
    _chatBottom = widget.chatBottom?.call();
    // Timed here instead of by the player, so a player that stalls cannot cover the room
    final length = film.value.duration;
    _fadeOut = Timer(length - _fade, _shown.reverse);
    _end = Timer(length, () => widget.onCompleted?.call());
    setState(() {});
    unawaited(_shown.forward());
  }

  @override
  void didUpdateWidget(covariant VoiceRoomGiftSceneOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.boosts != oldWidget.boosts) _boost.forward(from: 0);
    if (widget.muted != oldWidget.muted) unawaited(_film?.setVolume(_volume));
  }

  @override
  void dispose() {
    _fadeOut?.cancel();
    _end?.cancel();
    _shown.dispose();
    _boost.dispose();
    _film?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_floating) {
      return VoiceRoomFloatingImageGiftOverlay(gift: widget.gift, onCompleted: widget.onCompleted);
    }
    final film = _film;
    if (film == null || film.value.aspectRatio <= 0) return const SizedBox.shrink();

    final low = widget.gift.coins <= VoiceRoomGiftSceneOverlay.maxLowCoins;
    final cover = widget.gift.coins >= VoiceRoomGiftSceneOverlay.minCoverCoins;
    return LayoutBuilder(
      builder: (context, room) => Padding(
        padding: EdgeInsets.only(
          top: low ? _lowTop(room.biggest, room.maxWidth / film.value.aspectRatio) : 0,
        ),
        // Always the full width, also when a short screen cuts off the bottom. A covering
        // film is as tall as the room, so on a tall phone its sides are cut off instead.
        child: OverflowBox(
          alignment: Alignment.topCenter,
          minHeight: 0,
          maxHeight: double.infinity,
          maxWidth: cover
              ? math.max(room.maxWidth, room.maxHeight * film.value.aspectRatio)
              : room.maxWidth,
          child: FadeTransition(
            opacity: _shown,
            child: ShaderMask(
              blendMode: BlendMode.dstIn,
              shaderCallback: (rect) =>
                  (low ? _lowMask : (cover ? _coverMask : _fullMask)).createShader(rect),
              child: ClipRect(
                child: AspectRatio(
                  aspectRatio: film.value.aspectRatio,
                  // A combo tap makes the picture kick
                  child: AnimatedBuilder(
                    animation: _boost,
                    builder: (_, child) => Transform.scale(
                      scale: 1 + 0.06 * math.sin(math.pi * _boost.value),
                      child: child,
                    ),
                    child: VideoPlayer(film),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  static const LinearGradient _fullMask = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [Colors.black, Colors.black, Colors.transparent],
    stops: [0, 0.74, 1],
  );

  /// The buttons at the bottom of the room stay visible.
  static const LinearGradient _coverMask = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [Colors.black, Colors.black, Colors.transparent],
    stops: [0, 0.86, 1],
  );

  /// The newest message, about one line, stays readable below the film.
  static const double _newestMessage = 40;

  double _lowTop(Size room, double filmHeight) => math.max(
      0, (_chatBottom ?? room.height * 0.92) - _newestMessage - filmHeight);

  /// Short soft edges: the gift itself stays whole.
  static const LinearGradient _lowMask = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [
      Colors.transparent,
      Color(0x28000000),
      Color(0x80000000),
      Color(0xD7000000),
      Colors.black,
      Colors.black,
      Color(0xD7000000),
      Color(0x80000000),
      Color(0x28000000),
      Colors.transparent,
    ],
    stops: [0, 0.03, 0.06, 0.09, 0.12, 0.8, 0.85, 0.9, 0.95, 1],
  );
}
