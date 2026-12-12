import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:visibility_detector/visibility_detector.dart';

import '../services/emoji_effect_service.dart';
import '../utils/emoji_presentation.dart';

/// Renders a single-emoji DM chat message as a large animated WebP inside the
/// bubble. Plays once (~3s) on appear or emoji change, then rests on the
/// static glyph (no infinite looping). Tapping the bubble replays one cycle.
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

  static const Duration _playCycleDuration = Duration(milliseconds: 3000);

  @override
  State<AnimatedEmojiBubble> createState() => _AnimatedEmojiBubbleState();
}

class _AnimatedEmojiBubbleState extends State<AnimatedEmojiBubble> {
  File? _file;
  bool _isVisible = true;
  bool _isPlaying = false;
  int _resolveGeneration = 0;
  int _playEpoch = 0;
  Timer? _stopTimer;

  @override
  void initState() {
    super.initState();
    _syncEmojiAsset(autoPlay: true);
  }

  @override
  void didUpdateWidget(covariant AnimatedEmojiBubble oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.emoji != widget.emoji) {
      _syncEmojiAsset(autoPlay: true);
    }
  }

  @override
  void dispose() {
    _stopTimer?.cancel();
    super.dispose();
  }

  void _syncEmojiAsset({required bool autoPlay}) {
    _stopTimer?.cancel();
    final service = EmojiEffectService.instance;
    final cached = service.getCachedAnimatedEmojiFileSync(widget.emoji);
    if (cached != null) {
      _file = cached;
      if (autoPlay) {
        _startOneCycle();
      }
      return;
    }

    _file = null;
    _isPlaying = false;
    if (service.isAnimatedEmojiKnownMissing(widget.emoji)) {
      return;
    }

    final gen = ++_resolveGeneration;
    unawaited(_resolveAsync(widget.emoji, gen, autoPlay: autoPlay));
  }

  Future<void> _resolveAsync(
    String emoji,
    int gen, {
    required bool autoPlay,
  }) async {
    final resolved =
        await EmojiEffectService.instance.resolveAnimatedEmojiFile(emoji);
    if (!mounted || gen != _resolveGeneration || resolved == null) {
      return;
    }
    setState(() {
      _file = resolved;
    });
    if (autoPlay && _isVisible) {
      _startOneCycle();
    }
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
    _stopTimer = Timer(AnimatedEmojiBubble._playCycleDuration, () {
      if (!mounted) return;
      setState(() {
        _isPlaying = false;
      });
    });
  }

  void _handleTap() {
    if (_file != null) {
      _startOneCycle();
    } else if (!EmojiEffectService.instance
        .isAnimatedEmojiKnownMissing(widget.emoji)) {
      _syncEmojiAsset(autoPlay: true);
    }
  }

  void _onVisibilityChanged(VisibilityInfo info) {
    final nextVisible = info.visibleFraction > 0.05;
    if (nextVisible == _isVisible || !mounted) return;
    setState(() {
      _isVisible = nextVisible;
      if (!nextVisible) {
        _stopTimer?.cancel();
        _isPlaying = false;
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
    final file = _file;
    final showAnimated = _isVisible && _isPlaying && file != null;

    return VisibilityDetector(
      key: widget.visibilityKey,
      onVisibilityChanged: _onVisibilityChanged,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _handleTap,
        child: SizedBox(
          width: widget.size,
          height: widget.size,
          child: showAnimated
              ? RepaintBoundary(
                  child: Image.file(
                    file,
                    key: ValueKey('animated_emoji_webp_$_playEpoch'),
                    width: widget.size,
                    height: widget.size,
                    cacheWidth: 256,
                    cacheHeight: 256,
                    fit: BoxFit.contain,
                    gaplessPlayback: false,
                    filterQuality: FilterQuality.medium,
                    errorBuilder: (_, __, ___) => _buildStaticGlyph(),
                  ),
                )
              : _buildStaticGlyph(),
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
    final file = _file;
    final showAnimated = _isPlaying && file != null;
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
