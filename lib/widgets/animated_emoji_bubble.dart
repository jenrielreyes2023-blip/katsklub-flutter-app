import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:visibility_detector/visibility_detector.dart';

import '../services/emoji_effect_service.dart';
import '../utils/emoji_presentation.dart';

/// Renders a single-emoji DM chat message as a large looping animated WebP
/// inside the bubble, with instant static-glyph placeholder and visibility
/// gating so off-screen bubbles stop decoding WebP frames.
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

class _AnimatedEmojiBubbleState extends State<AnimatedEmojiBubble> {
  File? _file;
  bool _isVisible = true;
  int _resolveGeneration = 0;

  @override
  void initState() {
    super.initState();
    _syncEmojiAsset();
  }

  @override
  void didUpdateWidget(covariant AnimatedEmojiBubble oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.emoji != widget.emoji) {
      _syncEmojiAsset();
    }
  }

  void _syncEmojiAsset() {
    final service = EmojiEffectService.instance;
    final cached = service.getCachedAnimatedEmojiFileSync(widget.emoji);
    if (cached != null) {
      _file = cached;
      return;
    }

    _file = null;
    if (service.isAnimatedEmojiKnownMissing(widget.emoji)) {
      return;
    }

    final gen = ++_resolveGeneration;
    unawaited(_resolveAsync(widget.emoji, gen));
  }

  Future<void> _resolveAsync(String emoji, int gen) async {
    final resolved =
        await EmojiEffectService.instance.resolveAnimatedEmojiFile(emoji);
    if (!mounted || gen != _resolveGeneration || resolved == null) {
      return;
    }
    setState(() {
      _file = resolved;
    });
  }

  void _onVisibilityChanged(VisibilityInfo info) {
    final nextVisible = info.visibleFraction > 0.05;
    if (nextVisible == _isVisible || !mounted) return;
    setState(() {
      _isVisible = nextVisible;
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
    final showAnimated = _isVisible && file != null;

    return VisibilityDetector(
      key: widget.visibilityKey,
      onVisibilityChanged: _onVisibilityChanged,
      child: SizedBox(
        width: widget.size,
        height: widget.size,
        child: showAnimated
            ? RepaintBoundary(
                child: Image.file(
                  file,
                  key: const Key('animated_emoji_webp_image'),
                  width: widget.size,
                  height: widget.size,
                  fit: BoxFit.contain,
                  gaplessPlayback: true,
                  filterQuality: FilterQuality.medium,
                  errorBuilder: (_, __, ___) => _buildStaticGlyph(),
                ),
              )
            : _buildStaticGlyph(),
      ),
    );
  }
}

/// Compact looping animated WebP emoji glyph for reaction bars, reaction
/// dropdown grids, and reaction pills.
///
/// Reuses [EmojiEffectService]'s disk/memory cache and 404 negative cache,
/// reserving a fixed [size] square so layout never jumps while downloading.
class AnimatedEmojiGlyph extends StatefulWidget {
  const AnimatedEmojiGlyph({
    required this.emoji,
    this.size = 28.0,
    super.key,
  });

  final String emoji;
  final double size;

  @override
  State<AnimatedEmojiGlyph> createState() => _AnimatedEmojiGlyphState();
}

class _AnimatedEmojiGlyphState extends State<AnimatedEmojiGlyph> {
  File? _file;
  int _gen = 0;

  @override
  void initState() {
    super.initState();
    _sync();
  }

  @override
  void didUpdateWidget(covariant AnimatedEmojiGlyph oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.emoji != widget.emoji) {
      _sync();
    }
  }

  void _sync() {
    final service = EmojiEffectService.instance;
    final cached = service.getCachedAnimatedEmojiFileSync(widget.emoji);
    if (cached != null) {
      _file = cached;
      return;
    }
    _file = null;
    if (service.isAnimatedEmojiKnownMissing(widget.emoji)) {
      return;
    }
    final gen = ++_gen;
    unawaited(_load(widget.emoji, gen));
  }

  Future<void> _load(String emoji, int gen) async {
    final file =
        await EmojiEffectService.instance.resolveAnimatedEmojiFile(emoji);
    if (!mounted || gen != _gen || file == null) return;
    setState(() => _file = file);
  }

  Widget _staticFallback() {
    return Center(
      child: Text(
        ensureEmojiPresentation(widget.emoji),
        textAlign: TextAlign.center,
        style: TextStyle(
          fontSize: widget.size * 0.72,
          height: 1.05,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final file = _file;
    return SizedBox(
      width: widget.size,
      height: widget.size,
      child: file != null
          ? RepaintBoundary(
              child: Image.file(
                file,
                width: widget.size,
                height: widget.size,
                fit: BoxFit.contain,
                gaplessPlayback: true,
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
