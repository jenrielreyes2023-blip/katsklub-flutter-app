import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../services/emoji_effect_service.dart';
import '../utils/motion_prefs.dart';

/// Manages a single full-screen Telegram-style animated WebP emoji effect
/// overlay at a time.
///
/// - Fetches on demand via [EmojiEffectService] without blocking UI/scrolling;
///   shows nothing until the WebP file is ready on disk.
/// - Auto-dismisses after one play cycle (~3 seconds) even though the WebP
///   file loops infinitely.
/// - Tapping anywhere dismisses immediately without blocking list scrolling.
/// - Calling [play] while an effect is active replaces the current one.
class EmojiEffectOverlay {
  EmojiEffectOverlay._();

  static const Duration _defaultPlayDuration = Duration(milliseconds: 3000);
  static const Duration _fadeOutDuration = Duration(milliseconds: 220);

  @visibleForTesting
  static Duration? playDurationOverride;

  static OverlayEntry? _activeEntry;
  static File? _activeFile;
  static ValueNotifier<bool>? _fadeOutNotifier;
  static Timer? _dismissTimer;
  static int _generation = 0;

  @visibleForTesting
  static bool get isShowing => _activeEntry != null;

  /// Resolves and plays the emoji effect for [rawText] if it is a single emoji
  /// with an available effect on R2. Does nothing silently otherwise.
  ///
  /// When [anchor] (in global screen coordinates) is provided, the effect
  /// plays centered over that bubble position (clamped inside screen bounds).
  /// Otherwise it plays centered on screen.
  static Future<void> play(
    BuildContext context,
    String rawText, {
    Offset? anchor,
    double? maxSize,
  }) async {
    if (shouldReduceMotion(context)) return;

    final emoji = EmojiEffectService.extractSingleEmoji(rawText);
    if (emoji == null) return;

    final gen = ++_generation;
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null) return;

    final file = await EmojiEffectService.instance.resolveEffectFile(emoji);
    if (file == null || gen != _generation || !context.mounted) {
      return;
    }

    // Evict any cached multi-frame image stream so playback always starts
    // cleanly at frame 0 on repeat plays.
    await FileImage(file).evict();
    if (gen != _generation || !context.mounted) return;

    _removeActiveImmediate();

    final playDuration = playDurationOverride ?? _defaultPlayDuration;
    final fadeOutNotifier = ValueNotifier<bool>(false);

    late final OverlayEntry entry;
    entry = OverlayEntry(
      builder: (overlayContext) {
        final screenSize = MediaQuery.sizeOf(overlayContext);
        final defaultCap = anchor != null ? 220.0 : 320.0;
        final cap = maxSize ?? defaultCap;
        final size = math.min(cap, screenSize.shortestSide * 0.85);
        return _EmojiEffectOverlayView(
          key: ValueKey('emoji_effect_overlay_$gen'),
          file: file,
          size: size,
          anchor: anchor,
          fadeOutListenable: fadeOutNotifier,
          onDismissTap: () => dismiss(),
        );
      },
    );

    _activeEntry = entry;
    _activeFile = file;
    _fadeOutNotifier = fadeOutNotifier;
    overlay.insert(entry);

    final fadeLead = playDuration > _fadeOutDuration
        ? playDuration - _fadeOutDuration
        : Duration.zero;
    _dismissTimer = Timer(fadeLead, () {
      if (gen != _generation) return;
      fadeOutNotifier.value = true;
      _dismissTimer = Timer(_fadeOutDuration, () {
        if (gen != _generation) return;
        _removeActiveImmediate();
      });
    });
  }

  /// Immediately dismisses any active emoji effect overlay.
  static void dismiss() {
    _generation++;
    _removeActiveImmediate();
  }

  static void _removeActiveImmediate() {
    _dismissTimer?.cancel();
    _dismissTimer = null;
    final entry = _activeEntry;
    _activeEntry = null;
    try {
      entry?.remove();
    } catch (_) {}
    final notifier = _fadeOutNotifier;
    _fadeOutNotifier = null;
    notifier?.dispose();
    final file = _activeFile;
    _activeFile = null;
    if (file != null) {
      unawaited(FileImage(file).evict());
    }
  }
}

class _EmojiEffectOverlayView extends StatefulWidget {
  const _EmojiEffectOverlayView({
    required this.file,
    required this.size,
    required this.fadeOutListenable,
    required this.onDismissTap,
    this.anchor,
    super.key,
  });

  final File file;
  final double size;
  final Offset? anchor;
  final ValueNotifier<bool> fadeOutListenable;
  final VoidCallback onDismissTap;

  @override
  State<_EmojiEffectOverlayView> createState() =>
      _EmojiEffectOverlayViewState();
}

class _EmojiEffectOverlayViewState extends State<_EmojiEffectOverlayView> {
  bool _visible = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        setState(() => _visible = true);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final imageWidget = IgnorePointer(
      child: RepaintBoundary(
        child: Image.file(
          widget.file,
          key: const Key('emoji_effect_overlay_image'),
          width: widget.size,
          height: widget.size,
          fit: BoxFit.contain,
          gaplessPlayback: false,
          errorBuilder: (_, __, ___) => const SizedBox.shrink(),
        ),
      ),
    );

    Widget positionedEffect;
    final anchor = widget.anchor;
    if (anchor != null) {
      final screen = MediaQuery.sizeOf(context);
      final padding = MediaQuery.paddingOf(context);
      final half = widget.size / 2;
      final minLeft = 8.0;
      final maxLeft = math.max(minLeft, screen.width - widget.size - 8.0);
      final minTop = padding.top + 8.0;
      final maxTop =
          math.max(minTop, screen.height - padding.bottom - widget.size - 8.0);
      final left = (anchor.dx - half).clamp(minLeft, maxLeft).toDouble();
      final top = (anchor.dy - half).clamp(minTop, maxTop).toDouble();
      positionedEffect = Stack(
        children: [
          Positioned(left: left, top: top, child: imageWidget),
        ],
      );
    } else {
      positionedEffect = Center(child: imageWidget);
    }

    return Positioned.fill(
      child: GestureDetector(
        key: const Key('emoji_effect_overlay_tap_target'),
        // Translucent so taps anywhere dismiss the effect immediately while
        // scroll drags still pass through smoothly to the chat list underneath.
        behavior: HitTestBehavior.translucent,
        onTap: widget.onDismissTap,
        child: ValueListenableBuilder<bool>(
          valueListenable: widget.fadeOutListenable,
          builder: (context, fadingOut, child) {
            return AnimatedOpacity(
              opacity: (_visible && !fadingOut) ? 1.0 : 0.0,
              duration: fadingOut
                  ? const Duration(milliseconds: 220)
                  : const Duration(milliseconds: 140),
              curve: Curves.easeOut,
              child: child,
            );
          },
          child: positionedEffect,
        ),
      ),
    );
  }
}
