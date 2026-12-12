import 'dart:async';
import 'package:flutter/material.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:provider/provider.dart';
import 'package:visibility_detector/visibility_detector.dart';
import '../models/post.dart'; // For LinkPreview
import '../services/global_audio_player_service.dart';
import '../services/normal_video_playback_session.dart';
import '../services/youtube_service.dart';
import 'loading_skeletons.dart'; // For SkeletonPulse

typedef YouTubeOpenCallback = Future<void> Function({String? streamUrl});
typedef YouTubeAudioStreamResolver = Future<String?> Function(String videoId);

/// Inline YouTube audio playback card for feeds.
///
/// - Tapping Play resolves the stream strictly on-device in a background
///   Isolate and plays inside the app via [GlobalAudioPlayerService] and
///   [GlobalAudioMiniPlayer] (no WebView, no external browser).
/// - Preserves all anti-stutter protections: background Isolate extraction,
///   5-minute failure cooldown, in-flight request deduplication, 2-hour URL
///   cache TTL, and 350ms scroll/visibility debounce.
/// - On extraction failure, displays an inline Error + Retry state on this
///   card only. WebView is NEVER launched automatically and is only offered
///   as an explicit last-resort button the user chooses.
class YouTubePreviewCard extends StatefulWidget {
  const YouTubePreviewCard({
    required this.preview,
    this.videoId,
    this.author,
    this.onOpenWebFallback,
    this.onTapDown,
    this.streamResolver,
    super.key,
  });

  final LinkPreview preview;
  final String? videoId;
  final String? author;

  /// Explicit last-resort WebView callback; only invoked when the user taps
  /// "Web Player" after an extraction error.
  final YouTubeOpenCallback? onOpenWebFallback;
  final VoidCallback? onTapDown;

  /// Optional resolver override for testing. Defaults to
  /// [extractYoutubeAudioUrlBackground].
  final YouTubeAudioStreamResolver? streamResolver;

  @visibleForTesting
  static void resetCacheForTesting() {
    _YouTubePreviewCardState._streamCache.clear();
    _YouTubePreviewCardState._failedCache.clear();
    _YouTubePreviewCardState._inFlightResolves.clear();
  }

  @override
  State<YouTubePreviewCard> createState() => _YouTubePreviewCardState();
}

class _YouTubePreviewCardState extends State<YouTubePreviewCard> {
  static final Map<String, ({String url, DateTime cachedAt})> _streamCache = {};
  static final Map<String, DateTime> _failedCache = {};
  static final Map<String, Future<String?>> _inFlightResolves = {};
  static const Duration _failureCooldown = Duration(minutes: 5);
  static const Duration _streamCacheTtl = Duration(hours: 2);
  static const Duration _scrollDebounceDelay = Duration(milliseconds: 350);

  Timer? _visibilityDebounceTimer;
  bool _isSettledVisible = false;
  bool _isLoadingStream = false;
  String? _errorMessage;

  String get _effectiveVideoId {
    final direct = widget.videoId?.trim() ?? '';
    if (direct.isNotEmpty) return direct;
    final match = RegExp(
      r'(?:youtu\.be\/|youtube\.com\/(?:embed\/|v\/|watch\?v=|watch\?.+&v=))([\w-]{11})',
      caseSensitive: false,
    ).firstMatch(widget.preview.url);
    return match?.group(1) ?? '';
  }

  String get _trackId => 'yt_$_effectiveVideoId';

  String get _displayTitle {
    final title = widget.preview.title.trim();
    if (title.isNotEmpty &&
        title.toLowerCase() != 'youtube video' &&
        title.toLowerCase() != 'youtube') {
      return title;
    }
    return 'YouTube Audio';
  }

  String get _displayArtist {
    final author = widget.author?.trim() ?? '';
    if (author.isNotEmpty) return author;
    final desc = widget.preview.description.trim();
    if (desc.isNotEmpty && desc.length <= 60) return desc;
    return 'YouTube';
  }

  String get _artworkUrl {
    final previewImg = widget.preview.imageUrl.trim();
    if (previewImg.isNotEmpty) return previewImg;
    final vid = _effectiveVideoId;
    if (vid.isNotEmpty) {
      return 'https://img.youtube.com/vi/$vid/hqdefault.jpg';
    }
    return '';
  }

  @override
  void dispose() {
    _visibilityDebounceTimer?.cancel();
    _visibilityDebounceTimer = null;
    super.dispose();
  }

  static bool _isInFailureCooldown(String videoId) {
    final failedAt = _failedCache[videoId];
    if (failedAt == null) return false;
    if (DateTime.now().difference(failedAt) < _failureCooldown) {
      return true;
    }
    _failedCache.remove(videoId);
    return false;
  }

  static String? _getValidCachedStream(String videoId) {
    final entry = _streamCache[videoId];
    if (entry == null) return null;
    if (DateTime.now().difference(entry.cachedAt) < _streamCacheTtl &&
        entry.url.isNotEmpty) {
      return entry.url;
    }
    _streamCache.remove(videoId);
    return null;
  }

  void _handleVisibilityChanged(VisibilityInfo info) {
    final isVisible = info.visibleFraction >= 0.6;
    final isHidden = info.visibleFraction <= 0.05;

    if (isHidden) {
      _visibilityDebounceTimer?.cancel();
      _visibilityDebounceTimer = null;
      _isSettledVisible = false;
      return;
    }

    if (isVisible && !_isSettledVisible) {
      // Scroll debounce (350ms): ensures fast scrolling past YouTube posts
      // never triggers extraction or UI churn.
      _visibilityDebounceTimer?.cancel();
      _visibilityDebounceTimer = Timer(_scrollDebounceDelay, () {
        if (!mounted) return;
        _isSettledVisible = true;
      });
    }
  }

  Future<String?> _resolveAudioStream(
    String videoId, {
    bool forceRefresh = false,
  }) async {
    if (videoId.isEmpty) return null;

    if (forceRefresh) {
      _streamCache.remove(videoId);
      _failedCache.remove(videoId);
    } else {
      final cached = _getValidCachedStream(videoId);
      if (cached != null) return cached;
      if (_isInFailureCooldown(videoId)) return null;
    }

    final existing = _inFlightResolves[videoId];
    if (existing != null) return existing;

    final resolver = widget.streamResolver ?? extractYoutubeAudioUrlBackground;
    final future = resolver(videoId);
    _inFlightResolves[videoId] = future;
    try {
      final result = await future;
      if (result != null && result.isNotEmpty) {
        _streamCache[videoId] = (url: result, cachedAt: DateTime.now());
        _failedCache.remove(videoId);
        return result;
      } else {
        _failedCache[videoId] = DateTime.now();
        return null;
      }
    } catch (_) {
      _failedCache[videoId] = DateTime.now();
      return null;
    } finally {
      if (identical(_inFlightResolves[videoId], future)) {
        _inFlightResolves.remove(videoId);
      }
    }
  }

  GlobalAudioPlayerService _readAudioPlayer() {
    try {
      return Provider.of<GlobalAudioPlayerService>(context, listen: false);
    } catch (_) {
      return GlobalAudioPlayerService.instance;
    }
  }

  Future<void> _handlePlayTap({bool forceRetry = false}) async {
    widget.onTapDown?.call();
    final videoId = _effectiveVideoId;
    if (videoId.isEmpty) {
      if (mounted) {
        setState(() {
          _errorMessage = 'Invalid YouTube video link.';
        });
      }
      return;
    }

    final player = _readAudioPlayer();

    // If this video is already loaded in the global audio player, toggle play/pause.
    if (!forceRetry && player.currentTrack?.id == _trackId) {
      if (_errorMessage != null && mounted) {
        setState(() => _errorMessage = null);
      }
      try {
        await player.togglePlaying();
      } catch (_) {
        if (mounted) {
          setState(() {
            _errorMessage = 'Playback error. Tap retry to reload.';
          });
        }
      }
      return;
    }

    if (_isLoadingStream) return;

    // Respect failure cooldown on non-explicit retries so repeated taps on a
    // known-failing video don't hammer extraction without an explicit Retry.
    if (!forceRetry && _isInFailureCooldown(videoId)) {
      if (mounted) {
        setState(() {
          _errorMessage = 'Could not load audio stream.';
        });
      }
      return;
    }

    if (mounted) {
      setState(() {
        _isLoadingStream = true;
        _errorMessage = null;
      });
    }

    final wasCached = !forceRetry && _getValidCachedStream(videoId) != null;
    String? audioUrl = await _resolveAudioStream(
      videoId,
      forceRefresh: forceRetry,
    );

    if (audioUrl == null || audioUrl.isEmpty) {
      if (mounted) {
        setState(() {
          _isLoadingStream = false;
          _errorMessage = 'Could not load audio stream.';
        });
      }
      return;
    }

    // Pause any active feed video before starting inline YouTube audio
    if (normalVideoPlaybackSession.isPlaying) {
      normalVideoPlaybackSession.pause();
    }

    final started = await _startAudioPlayback(player, audioUrl);
    if (!started && wasCached) {
      // Cached googlevideo URL may have expired; evict and re-extract once
      audioUrl = await _resolveAudioStream(videoId, forceRefresh: true);
      if (audioUrl != null && audioUrl.isNotEmpty) {
        final retried = await _startAudioPlayback(player, audioUrl);
        if (retried) {
          if (mounted) {
            setState(() {
              _isLoadingStream = false;
              _errorMessage = null;
            });
          }
          return;
        }
      }
    }

    if (!started) {
      _streamCache.remove(videoId);
      _failedCache[videoId] = DateTime.now();
      if (mounted) {
        setState(() {
          _isLoadingStream = false;
          _errorMessage = 'Could not play audio stream.';
        });
      }
      return;
    }

    if (mounted) {
      setState(() {
        _isLoadingStream = false;
        _errorMessage = null;
      });
    }
  }

  Future<bool> _startAudioPlayback(
    GlobalAudioPlayerService player,
    String audioUrl,
  ) async {
    try {
      final item = GlobalAudioQueueItem(
        id: _trackId,
        src: audioUrl,
        title: _displayTitle,
        artist: _displayArtist,
        artworkUrl: _artworkUrl,
        source: 'youtube',
      );
      await player.setPlaylist(
        [item],
        startIndex: 0,
        autoPlay: true,
      );
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> _handleStopTap() async {
    final player = _readAudioPlayer();
    if (player.currentTrack?.id == _trackId) {
      await player.clearPlayer();
    }
  }

  Future<void> _handleWebFallbackTap() async {
    widget.onTapDown?.call();
    final callback = widget.onOpenWebFallback;
    if (callback == null) return;
    final player = _readAudioPlayer();
    if (player.currentTrack?.id == _trackId && player.playing) {
      await player.setPlaying(false);
    }
    await callback(streamUrl: null);
  }

  @override
  Widget build(BuildContext context) {
    final imageUrl = _artworkUrl;
    final title = widget.preview.title.trim();
    final hasDisplayableTitle = title.isNotEmpty &&
        title.toLowerCase() != 'youtube video' &&
        title.toLowerCase() != 'youtube';
    final videoId = _effectiveVideoId;

    return VisibilityDetector(
      key: ValueKey('yt-feed-$videoId-${widget.preview.url.hashCode}'),
      onVisibilityChanged: _handleVisibilityChanged,
      child: Selector<GlobalAudioPlayerService,
          ({bool isActive, bool playing, bool isBuffering})>(
        selector: (_, player) {
          final isActive =
              videoId.isNotEmpty && player.currentTrack?.id == _trackId;
          return (
            isActive: isActive,
            playing: isActive && player.playing,
            isBuffering: isActive && player.isBuffering,
          );
        },
        builder: (context, playback, _) {
          final isActive = playback.isActive;
          final isPlaying = playback.playing;
          final isBusy = _isLoadingStream || (isActive && playback.isBuffering);
          final hasError = !isBusy && !isActive && _errorMessage != null;

          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapDown: (_) => widget.onTapDown?.call(),
                onTap: hasError ? null : () => _handlePlayTap(),
                child: AspectRatio(
                  aspectRatio: 16 / 9,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      if (imageUrl.isNotEmpty)
                        CachedNetworkImage(
                          imageUrl: imageUrl,
                          fit: BoxFit.cover,
                          fadeInDuration: Duration.zero,
                          fadeOutDuration: Duration.zero,
                          memCacheWidth: 800,
                          maxWidthDiskCache: 800,
                          placeholder: (_, __) =>
                              const _ImageLoadingPlaceholder(),
                          errorWidget: (_, __, ___) => _fallback(),
                        )
                      else
                        _fallback(),
                      DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: hasError
                                ? [
                                    Colors.black.withValues(alpha: 0.72),
                                    Colors.black.withValues(alpha: 0.82),
                                  ]
                                : isActive
                                    ? [
                                        Colors.black.withValues(alpha: 0.25),
                                        Colors.black.withValues(alpha: 0.20),
                                        Colors.black.withValues(alpha: 0.72),
                                      ]
                                    : [
                                        Colors.black.withValues(alpha: 0.18),
                                        Colors.black.withValues(alpha: 0.28),
                                      ],
                          ),
                        ),
                      ),
                      if (hasError)
                        _buildErrorOverlay()
                      else if (isBusy)
                        _buildLoadingOverlay()
                      else
                        Center(
                          child: Container(
                            width: 68,
                            height: 68,
                            decoration: BoxDecoration(
                              color: isPlaying
                                  ? const Color(0xCCDC2626)
                                  : Colors.black.withValues(alpha: 0.60),
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: Colors.white.withValues(alpha: 0.25),
                                width: 1.2,
                              ),
                            ),
                            child: Icon(
                              isPlaying
                                  ? Icons.pause_rounded
                                  : Icons.play_arrow_rounded,
                              color: Colors.white,
                              size: 40,
                            ),
                          ),
                        ),
                      // Top-left status badge
                      Positioned(
                        left: 12,
                        top: 12,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 9,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: isActive
                                ? const Color(0xE616A34A)
                                : const Color(0xCCDC2626),
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.2),
                              width: 0.8,
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                isPlaying
                                    ? Icons.graphic_eq_rounded
                                    : isActive
                                        ? Icons.pause_rounded
                                        : Icons.play_arrow_rounded,
                                color: Colors.white,
                                size: 13,
                              ),
                              const SizedBox(width: 4),
                              Text(
                                isPlaying
                                    ? 'Playing Audio'
                                    : isActive
                                        ? 'Paused'
                                        : 'YouTube',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 11.sp,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: 0.2,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      // Top-right Stop button when active
                      if (isActive)
                        Positioned(
                          right: 12,
                          top: 12,
                          child: Material(
                            color: Colors.black.withValues(alpha: 0.62),
                            shape: const CircleBorder(),
                            clipBehavior: Clip.antiAlias,
                            child: InkWell(
                              onTap: _handleStopTap,
                              child: const Padding(
                                padding: EdgeInsets.all(6),
                                child: Icon(
                                  Icons.close_rounded,
                                  color: Colors.white,
                                  size: 18,
                                ),
                              ),
                            ),
                          ),
                        ),
                      // Bottom inline progress & seek bar (only built while active)
                      if (isActive)
                        const Positioned(
                          left: 12,
                          right: 12,
                          bottom: 10,
                          child: _InlineAudioProgressBar(),
                        ),
                    ],
                  ),
                ),
              ),
              if (hasDisplayableTitle)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
                  child: Text(
                    title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onSurface,
                      fontSize: 14.sp,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildLoadingOverlay() {
    return Center(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.72),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: Colors.white.withValues(alpha: 0.16),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(
                strokeWidth: 2.2,
                valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
              ),
            ),
            const SizedBox(width: 10),
            Text(
              'Loading audio...',
              style: TextStyle(
                color: Colors.white,
                fontSize: 12.sp,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildErrorOverlay() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.error_outline_rounded,
              color: Colors.white,
              size: 30,
            ),
            const SizedBox(height: 6),
            Text(
              _errorMessage ?? 'Could not load audio stream.',
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: Colors.white,
                fontSize: 12.5.sp,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              alignment: WrapAlignment.center,
              children: [
                ElevatedButton.icon(
                  onPressed: () => _handlePlayTap(forceRetry: true),
                  icon: const Icon(Icons.refresh_rounded, size: 16),
                  label: const Text('Retry'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFFDC2626),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 8,
                    ),
                    minimumSize: const Size(0, 34),
                    shape: const StadiumBorder(),
                    textStyle: TextStyle(
                      fontSize: 12.sp,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                if (widget.onOpenWebFallback != null)
                  OutlinedButton.icon(
                    onPressed: _handleWebFallbackTap,
                    icon: const Icon(Icons.open_in_browser_rounded, size: 15),
                    label: const Text('Web Player'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white,
                      side: BorderSide(
                        color: Colors.white.withValues(alpha: 0.45),
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      minimumSize: const Size(0, 34),
                      shape: const StadiumBorder(),
                      textStyle: TextStyle(
                        fontSize: 12.sp,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _fallback() {
    return Container(
      color: const Color(0xFFE5E7EB),
      child: const Center(
        child: Icon(
          Icons.play_circle_outline_rounded,
          color: Color(0xFF65676B),
          size: 44,
        ),
      ),
    );
  }
}

/// Lightweight progress bar mounted ONLY for the currently active YouTube card
/// so non-playing feed cards incur zero rebuilds during audio playback ticks.
class _InlineAudioProgressBar extends StatefulWidget {
  const _InlineAudioProgressBar();

  @override
  State<_InlineAudioProgressBar> createState() =>
      _InlineAudioProgressBarState();
}

class _InlineAudioProgressBarState extends State<_InlineAudioProgressBar> {
  double? _dragValue;

  static String _formatDuration(Duration d) {
    final totalSeconds = d.inSeconds;
    if (totalSeconds < 0) return '0:00';
    final hours = totalSeconds ~/ 3600;
    final minutes = (totalSeconds % 3600) ~/ 60;
    final seconds = totalSeconds % 60;
    final paddedSeconds = seconds.toString().padLeft(2, '0');
    if (hours > 0) {
      return '$hours:${minutes.toString().padLeft(2, '0')}:$paddedSeconds';
    }
    return '$minutes:$paddedSeconds';
  }

  @override
  Widget build(BuildContext context) {
    final player = context.read<GlobalAudioPlayerService>();
    return Selector<GlobalAudioPlayerService, Duration>(
      selector: (_, p) => p.duration,
      builder: (context, duration, _) {
        final durationMs = duration.inMilliseconds;
        return ValueListenableBuilder<Duration>(
          valueListenable: player.positionNotifier,
          builder: (context, position, _) {
            final progress = durationMs <= 0
                ? 0.0
                : (position.inMilliseconds / durationMs)
                    .clamp(0.0, 1.0)
                    .toDouble();
            final sliderValue = (_dragValue ?? progress).clamp(0.0, 1.0);
            final displayPosition = _dragValue != null && durationMs > 0
                ? Duration(milliseconds: (durationMs * _dragValue!).round())
                : position;

            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () {}, // Consume taps so seeking doesn't toggle card play/pause
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SliderTheme(
                    data: SliderTheme.of(context).copyWith(
                      trackHeight: 3,
                      thumbShape: const RoundSliderThumbShape(
                        enabledThumbRadius: 6,
                      ),
                      overlayShape: const RoundSliderOverlayShape(
                        overlayRadius: 12,
                      ),
                      activeTrackColor: const Color(0xFFEF4444),
                      inactiveTrackColor: Colors.white.withValues(alpha: 0.32),
                      thumbColor: Colors.white,
                    ),
                    child: Slider(
                      value: sliderValue,
                      onChangeStart: durationMs > 0
                          ? (value) => setState(() => _dragValue = value)
                          : null,
                      onChanged: durationMs > 0
                          ? (value) => setState(() => _dragValue = value)
                          : null,
                      onChangeEnd: durationMs > 0
                          ? (value) {
                              setState(() => _dragValue = null);
                              final target = Duration(
                                milliseconds: (durationMs * value).round(),
                              );
                              unawaited(player.seek(target));
                            }
                          : null,
                    ),
                  ),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        _formatDuration(displayPosition),
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        durationMs > 0 ? _formatDuration(duration) : '--:--',
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.85),
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }
}

class LinkPreviewCard extends StatelessWidget {
  const LinkPreviewCard({
    required this.preview,
    required this.onTap,
    this.onTapDown,
    this.isYouTube = false,
    super.key,
  });

  final LinkPreview preview;
  final Future<void> Function() onTap;
  final VoidCallback? onTapDown;
  final bool isYouTube;

  @override
  Widget build(BuildContext context) {
    final imageUrl = preview.imageUrl.trim();
    final title = preview.title.trim().isNotEmpty
        ? preview.title.trim()
        : preview.domain.trim();
    final description = preview.description.trim();
    final domain = preview.domain.trim().isNotEmpty
        ? preview.domain.trim()
        : preview.url.trim();

    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Material(
      color: isDark ? const Color(0xFF242526) : const Color(0xFFF9FAFB),
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        onTapDown: (_) => onTapDown?.call(),
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Container(
          decoration: BoxDecoration(
            border: Border.all(
              color: isDark ? const Color(0xFF2F3031) : const Color(0xFFE5E7EB),
            ),
            borderRadius: BorderRadius.circular(18),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (imageUrl.isNotEmpty)
                ClipRRect(
                  borderRadius:
                      const BorderRadius.vertical(top: Radius.circular(18)),
                  child: AspectRatio(
                    aspectRatio: 1.91,
                    child: CachedNetworkImage(
                      imageUrl: imageUrl,
                      fit: BoxFit.cover,
                      fadeInDuration: Duration.zero,
                      fadeOutDuration: Duration.zero,
                      memCacheWidth: 800,
                      maxWidthDiskCache: 800,
                      placeholder: (_, __) => const _ImageLoadingPlaceholder(),
                      errorWidget: (_, __, ___) => _linkFallback(),
                    ),
                  ),
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        if (isYouTube) ...[
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 4),
                            decoration: BoxDecoration(
                              color: const Color(0xFFFEF2F2),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              'YouTube',
                              style: TextStyle(
                                color: const Color(0xFFDC2626),
                                fontSize: 11.sp,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                        ],
                        Expanded(
                          child: Text(
                            domain,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: isDark ? const Color(0xFFB0B3B8) : const Color(0xFF65676B),
                              fontSize: 12.sp,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.onSurface,
                        fontSize: 14.sp,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (description.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Text(
                        description,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: isDark ? const Color(0xFFB0B3B8) : const Color(0xFF65676B),
                          fontSize: 13.sp,
                          height: 1.3,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _linkFallback() {
    return Container(
      color: const Color(0xFFE5E7EB),
      child: Center(
        child: Icon(
          isYouTube ? Icons.play_circle_outline_rounded : Icons.link_rounded,
          color: const Color(0xFF65676B),
          size: 34,
        ),
      ),
    );
  }
}

class _ImageLoadingPlaceholder extends StatelessWidget {
  const _ImageLoadingPlaceholder();

  @override
  Widget build(BuildContext context) {
    return const SkeletonPulse(
      child: ColoredBox(
        color: Color(0xFFE6EBF2),
        child: SizedBox.expand(),
      ),
    );
  }
}
