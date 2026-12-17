import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:lottie/lottie.dart';
import 'package:visibility_detector/visibility_detector.dart';

import '../services/emoji_effect_service.dart';
import '../utils/emoji_presentation.dart';
import '../utils/motion_prefs.dart';

/// Renders a single-emoji DM chat message using Google Noto Emoji Lottie
/// (`fonts.gstatic.com/s/e/notoemoji/latest/<CODE>/lottie.json`).
///
/// - Shows the large static glyph at the exact same reserved [size] while
///   downloading or parsing (zero empty frame, zero layout jump) and
///   permanently on 404.
/// - Strictly visibility-gated via [VisibilityDetector]: off-screen bubbles
///   stop their [AnimationController] and unmount [Lottie.file] so zero CPU
///   Lottie frames are decoded off-screen.
/// - Plays once on appear/emoji change; tapping the bubble replays one cycle.
class AnimatedEmojiBubble extends StatefulWidget {
  const AnimatedEmojiBubble({
    required this.emoji,
    required this.visibilityKey,
    this.size = 96.0,
    super.key,
  });

  final String emoji;
  final Key visibilityKey;
  final double size;

  @override
  State<AnimatedEmojiBubble> createState() => _AnimatedEmojiBubbleState();
}

class _AnimatedEmojiBubbleState extends State<AnimatedEmojiBubble>
    with SingleTickerProviderStateMixin {
  late final AnimationController _lottieController;
  File? _file;
  bool _isVisible = true;
  bool _lottieLoaded = false;
  bool _hasError = false;
  bool _pendingPlay = true;
  int _resolveGeneration = 0;

  @override
  void initState() {
    super.initState();
    _lottieController = AnimationController(vsync: this);
    _syncEmojiAsset();
  }

  @override
  void didUpdateWidget(covariant AnimatedEmojiBubble oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.emoji != widget.emoji) {
      _syncEmojiAsset();
    }
  }

  @override
  void dispose() {
    _lottieController.dispose();
    super.dispose();
  }

  void _syncEmojiAsset() {
    _lottieController.stop();
    _lottieLoaded = false;
    _hasError = false;
    _pendingPlay = true;

    final service = EmojiEffectService.instance;
    final cached = service.getCachedNotoLottieFileSync(widget.emoji);
    if (cached != null) {
      _file = cached;
      return;
    }

    _file = null;
    if (service.isNotoLottieKnownMissing(widget.emoji)) {
      return;
    }

    final gen = ++_resolveGeneration;
    unawaited(_resolveAsync(widget.emoji, gen));
  }

  Future<void> _resolveAsync(String emoji, int gen) async {
    final resolved =
        await EmojiEffectService.instance.resolveNotoLottieFile(emoji);
    if (!mounted || gen != _resolveGeneration || resolved == null) {
      return;
    }
    setState(() {
      _file = resolved;
      _lottieLoaded = false;
      _hasError = false;
      _pendingPlay = true;
    });
  }

  void _onLottieLoaded(LottieComposition composition) {
    if (!mounted) return;
    _lottieController.duration = composition.duration;
    setState(() {
      _lottieLoaded = true;
    });
    if (_isVisible && _pendingPlay) {
      _pendingPlay = false;
      _lottieController.forward(from: 0);
    }
  }

  void _handleTap() {
    if (_file != null && _lottieLoaded && !_hasError) {
      if (_isVisible) {
        _lottieController.forward(from: 0);
      }
      return;
    }
    if (!EmojiEffectService.instance.isNotoLottieKnownMissing(widget.emoji)) {
      _syncEmojiAsset();
    }
  }

  void _onVisibilityChanged(VisibilityInfo info) {
    final nextVisible = info.visibleFraction > 0.05;
    if (nextVisible == _isVisible || !mounted) return;
    setState(() {
      _isVisible = nextVisible;
      if (!nextVisible) {
        _lottieController.stop();
        _lottieLoaded = false;
      } else {
        _pendingPlay = false;
      }
    });
  }

  Widget _buildStaticGlyph() {
    return Center(
      key: const Key('animated_emoji_static_glyph'),
      child: Text(
        ensureEmojiPresentation(widget.emoji),
        textAlign: TextAlign.center,
        style: TextStyle(
          fontSize: widget.size * 0.68,
          height: 1.05,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final reduceMotion = shouldReduceMotion(context);
    final file = _file;
    final mountLottie =
        !reduceMotion && _isVisible && file != null && !_hasError;

    return VisibilityDetector(
      key: widget.visibilityKey,
      onVisibilityChanged: _onVisibilityChanged,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _handleTap,
        child: SizedBox(
          width: widget.size,
          height: widget.size,
          child: Stack(
            alignment: Alignment.center,
            children: [
              if (!mountLottie || !_lottieLoaded) _buildStaticGlyph(),
              if (mountLottie)
                RepaintBoundary(
                  child: Lottie.file(
                    file,
                    key: ValueKey('noto_lottie_${file.path}'),
                    controller: _lottieController,
                    width: widget.size,
                    height: widget.size,
                    fit: BoxFit.contain,
                    frameRate: const FrameRate(30),
                    renderCache: RenderCache.raster,
                    repeat: false,
                    animate: false,
                    onLoaded: _onLottieLoaded,
                    errorBuilder: (_, __, ___) {
                      if (!_hasError) {
                        WidgetsBinding.instance.addPostFrameCallback((_) {
                          if (mounted) setState(() => _hasError = true);
                        });
                      }
                      return const SizedBox.shrink();
                    },
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Compact downsampled animated WebP emoji glyph for the 6-item DM reaction
/// bar and reaction pills.
///
/// Plays **one cycle (~2.8s)** when [autoPlayOnMount] is true, when [emoji]
/// changes, or when [playTrigger] increments — then rests on the crisp static
/// glyph so it never loops infinitely or drains CPU.
class AnimatedEmojiGlyph extends StatefulWidget {
  const AnimatedEmojiGlyph({
    required this.emoji,
    this.size = 28.0,
    this.autoPlayOnMount = true,
    this.playTrigger = 0,
    this.cacheDimension = 84,
    super.key,
  });

  final String emoji;
  final double size;
  final bool autoPlayOnMount;
  final int playTrigger;
  final int cacheDimension;

  static const Duration _playCycleDuration = Duration(milliseconds: 2800);

  @override
  State<AnimatedEmojiGlyph> createState() => _AnimatedEmojiGlyphState();
}

class _AnimatedEmojiGlyphState extends State<AnimatedEmojiGlyph> {
  File? _file;
  bool _isPlaying = false;
  int _gen = 0;
  int _playEpoch = 0;
  Timer? _stopTimer;

  @override
  void initState() {
    super.initState();
    _sync(shouldPlay: widget.autoPlayOnMount);
  }

  @override
  void didUpdateWidget(covariant AnimatedEmojiGlyph oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.emoji != widget.emoji) {
      _sync(shouldPlay: true);
    } else if (oldWidget.playTrigger != widget.playTrigger) {
      if (_file != null) {
        _startOneCycle();
      } else {
        _sync(shouldPlay: true);
      }
    }
  }

  @override
  void dispose() {
    _stopTimer?.cancel();
    super.dispose();
  }

  void _sync({required bool shouldPlay}) {
    _stopTimer?.cancel();
    final service = EmojiEffectService.instance;
    final cached = service.getCachedAnimatedEmojiFileSync(widget.emoji);
    if (cached != null) {
      _file = cached;
      if (shouldPlay) {
        _startOneCycle();
      } else {
        _isPlaying = false;
      }
      return;
    }
    _file = null;
    _isPlaying = false;
    if (!shouldPlay || service.isAnimatedEmojiKnownMissing(widget.emoji)) {
      return;
    }
    final gen = ++_gen;
    unawaited(_load(widget.emoji, gen));
  }

  Future<void> _load(String emoji, int gen) async {
    final file =
        await EmojiEffectService.instance.resolveAnimatedEmojiFile(emoji);
    if (!mounted || gen != _gen || file == null) return;
    _file = file;
    _startOneCycle();
  }

  void _startOneCycle() {
    final file = _file;
    if (file == null || !mounted) return;
    _stopTimer?.cancel();
    unawaited(FileImage(file).evict());
    setState(() {
      _isPlaying = true;
      _playEpoch++;
    });
    _stopTimer = Timer(AnimatedEmojiGlyph._playCycleDuration, () {
      if (!mounted) return;
      setState(() => _isPlaying = false);
    });
  }

  Widget _staticFallback() {
    return Center(
      child: Text(
        ensureEmojiPresentation(widget.emoji),
        textAlign: TextAlign.center,
        style: TextStyle(
          fontSize: widget.size * 0.74,
          height: 1.05,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final reduceMotion = shouldReduceMotion(context);
    final file = _file;
    final showAnimated = !reduceMotion && _isPlaying && file != null;
    return SizedBox(
      width: widget.size,
      height: widget.size,
      child: showAnimated
          ? RepaintBoundary(
              child: Image.file(
                file,
                key: ValueKey('anim_glyph_${widget.emoji}_$_playEpoch'),
                width: widget.size,
                height: widget.size,
                cacheWidth: widget.cacheDimension,
                cacheHeight: widget.cacheDimension,
                fit: BoxFit.contain,
                gaplessPlayback: false,
                filterQuality: FilterQuality.medium,
                errorBuilder: (_, __, ___) => _staticFallback(),
              ),
            )
          : _staticFallback(),
    );
  }
}

/// Compact Lottie animated emoji glyph for DM reaction pills, backed by
/// gzipped Telegram Lottie JSON on R2 (`animated-emoji-lottie/<CODE>/0.json.gz`).
///
/// Mirrors [AnimatedEmojiBubble]'s performance configuration:
/// - `RenderCache.raster`, `FrameRate(30)`, and `RepaintBoundary`.
/// - Play-once non-looping (`repeat: false`, `animate: false`).
/// - Strictly visibility-gated via [VisibilityDetector] so off-screen pills
///   stop their [AnimationController] and unmount [Lottie.file].
/// - Renders the static system glyph at the exact same [size] while
///   downloading, before activation, on 404, or on parse failure.
class AnimatedEmojiLottieGlyph extends StatefulWidget {
  const AnimatedEmojiLottieGlyph({
    required this.emoji,
    required this.visibilityKey,
    this.size = 18.0,
    this.autoPlayOnMount = false,
    this.playTrigger = 0,
    super.key,
  });

  final String emoji;
  final Key visibilityKey;
  final double size;
  final bool autoPlayOnMount;
  final int playTrigger;

  @override
  State<AnimatedEmojiLottieGlyph> createState() =>
      _AnimatedEmojiLottieGlyphState();
}

class _AnimatedEmojiLottieGlyphState extends State<AnimatedEmojiLottieGlyph>
    with SingleTickerProviderStateMixin {
  late final AnimationController _lottieController;
  File? _file;
  bool _isVisible = true;
  bool _lottieLoaded = false;
  bool _hasError = false;
  bool _pendingPlay = false;
  bool _activated = false;
  int _resolveGeneration = 0;

  @override
  void initState() {
    super.initState();
    _lottieController = AnimationController(vsync: this);
    if (widget.autoPlayOnMount) {
      _activated = true;
      _syncEmojiAsset(shouldPlay: true);
    }
  }

  @override
  void didUpdateWidget(covariant AnimatedEmojiLottieGlyph oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.emoji != widget.emoji) {
      _activated = true;
      _syncEmojiAsset(shouldPlay: true);
    } else if (oldWidget.playTrigger != widget.playTrigger) {
      _activated = true;
      if (_file != null && !_hasError) {
        if (_lottieLoaded && _isVisible) {
          _pendingPlay = false;
          _lottieController.forward(from: 0);
        } else {
          _pendingPlay = true;
        }
      } else {
        _syncEmojiAsset(shouldPlay: true);
      }
    }
  }

  @override
  void dispose() {
    _lottieController.dispose();
    super.dispose();
  }

  void _syncEmojiAsset({required bool shouldPlay}) {
    _lottieController.stop();
    _lottieLoaded = false;
    _hasError = false;
    _pendingPlay = shouldPlay;

    final service = EmojiEffectService.instance;
    final cached = service.getCachedAnimatedEmojiLottieFileSync(widget.emoji);
    if (cached != null) {
      _file = cached;
      return;
    }

    _file = null;
    if (!shouldPlay || service.isAnimatedEmojiLottieKnownMissing(widget.emoji)) {
      return;
    }

    final gen = ++_resolveGeneration;
    unawaited(_resolveAsync(widget.emoji, gen));
  }

  Future<void> _resolveAsync(String emoji, int gen) async {
    final resolved =
        await EmojiEffectService.instance.resolveAnimatedEmojiLottieFile(emoji);
    if (!mounted || gen != _resolveGeneration || resolved == null) {
      return;
    }
    setState(() {
      _file = resolved;
      _lottieLoaded = false;
      _hasError = false;
      _pendingPlay = true;
    });
  }

  void _onLottieLoaded(LottieComposition composition) {
    if (!mounted) return;
    _lottieController.duration = composition.duration;
    setState(() {
      _lottieLoaded = true;
    });
    if (_isVisible && _pendingPlay) {
      _pendingPlay = false;
      _lottieController.forward(from: 0);
    }
  }

  void _onVisibilityChanged(VisibilityInfo info) {
    final nextVisible = info.visibleFraction > 0.05;
    if (nextVisible == _isVisible || !mounted) return;
    setState(() {
      _isVisible = nextVisible;
      if (!nextVisible) {
        _lottieController.stop();
        _lottieLoaded = false;
      } else {
        _pendingPlay = false;
      }
    });
  }

  Widget _buildStaticGlyph() {
    return Center(
      key: const Key('animated_emoji_lottie_glyph_static'),
      child: Text(
        ensureEmojiPresentation(widget.emoji),
        textAlign: TextAlign.center,
        style: TextStyle(
          fontSize: widget.size * 0.74,
          height: 1.05,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final reduceMotion = shouldReduceMotion(context);
    final file = _file;
    final mountLottie =
        !reduceMotion && _activated && _isVisible && file != null && !_hasError;

    return VisibilityDetector(
      key: widget.visibilityKey,
      onVisibilityChanged: _onVisibilityChanged,
      child: SizedBox(
        width: widget.size,
        height: widget.size,
        child: Stack(
          alignment: Alignment.center,
          children: [
            if (!mountLottie || !_lottieLoaded) _buildStaticGlyph(),
            if (mountLottie)
              RepaintBoundary(
                child: Lottie.file(
                  file,
                  key: ValueKey('dm_pill_lottie_${file.path}'),
                  controller: _lottieController,
                  width: widget.size,
                  height: widget.size,
                  fit: BoxFit.contain,
                  frameRate: const FrameRate(30),
                  renderCache: RenderCache.raster,
                  repeat: false,
                  animate: false,
                  onLoaded: _onLottieLoaded,
                  errorBuilder: (_, __, ___) {
                    if (!_hasError) {
                      WidgetsBinding.instance.addPostFrameCallback((_) {
                        if (mounted) setState(() => _hasError = true);
                      });
                    }
                    return const SizedBox.shrink();
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Curated list of verified R2 animated emojis for the DM reaction dropdown.
/// Every entry is verified HTTP 200 on `animated-emoji/<CODE>/0.webp`.
const List<String> kQuickReactionEmojis = <String>[
  '❤️',
  '👍',
  '😂',
  '😮',
  '😢',
  '🔥',
];

const List<String> kExtendedReactionEmojis = <String>[
  '😍', '🥰', '😘', '😭', '😡', '🤯',
  '🤔', '👏', '🙌', '🙏', '🎉', '✨',
  '💯', '💔', '😎', '🥳', '🤣', '🥺',
  '😱', '🤩', '😴', '🤮', '🤡', '💀',
  '👻', '👀', '🫡', '🤝', '💪', '🫶',
  '🌹', '⚡', '💥', '🏆', '🎵', '☕',
  '🍕', '👎', '😁', '😅', '😊', '😉',
  '😇', '😋', '😜', '🤪', '🤨', '😏',
  '😒', '🙄', '😬', '😌', '😔', '😷',
  '🤒', '🤕', '🥵', '🥶', '🥴', '😵',
  '🤠', '😈', '💩', '🙈', '🙉', '🙊',
  '💋', '💌', '💘', '💝', '💖', '💗',
  '💓', '💞', '💕', '💟', '❣️', '🧡',
  '💛', '💚', '💙', '💜', '🖤', '🤍',
  '👌', '✌️', '🤞', '🤟', '🤘', '🤙',
  '👋', '👑', '💎', '🌟', '🌈', '🎈',
];
