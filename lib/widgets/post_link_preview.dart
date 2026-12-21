import 'dart:async';
import 'package:flutter/material.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:video_player/video_player.dart';
import 'package:visibility_detector/visibility_detector.dart';
import '../models/post.dart'; // For LinkPreview
import '../screens/youtube_player_screen.dart';
import '../services/global_audio_player_service.dart';
import '../services/youtube_inline_playback_session.dart';
import '../services/youtube_service.dart';

typedef YouTubeOpenCallback = Future<void> Function({String? streamUrl});
typedef YouTubeVideoStreamResolver = Future<String?> Function(String videoId);
typedef YouTubeFullscreenCallback = Future<void> Function({
  required String videoId,
  required String title,
  required String author,
  required String thumbnail,
  String? streamUrl,
  Duration? initialPosition,
});

/// Inline native YouTube video playback card for feeds and post details.
///
/// - Tap-to-play: resolves a playable muxed MP4 / adaptive HLS video+audio stream
///   strictly on-device in a background Isolate (`extractYoutubeMuxedStreamsBackground`)
///   and plays natively inline via `VideoPlayer` coordinated by
///   [youtubeInlinePlaybackSession] (at most one active video controller at a time).
/// - Zero scroll lag: no stream extraction or video controller creation while scrolling;
///   automatically pauses when scrolled off screen.
/// - Preserves 5-minute failure cooldown, in-flight request deduplication, and 2-hour
///   URL cache TTL.
/// - On extraction or playback failure, shows an inline Error overlay with Retry,
///   explicit opt-in Web Player, and Open in YouTube fallback.
class YouTubePreviewCard extends StatefulWidget {
  const YouTubePreviewCard({
    required this.preview,
    this.videoId,
    this.author,
    this.onOpenWebFallback,
    this.onOpenFullscreen,
    this.onTapDown,
    this.streamResolver,
    this.videoViewBuilder,
    super.key,
  });

  final LinkPreview preview;
  final String? videoId;
  final String? author;

  /// Explicit last-resort WebView callback; only invoked when the user taps
  /// "Web Player" after an error.
  final YouTubeOpenCallback? onOpenWebFallback;

  /// Optional override when the user taps Fullscreen. Defaults to pushing
  /// [YouTubePlayerScreen] with the resolved stream URL and current position.
  final YouTubeFullscreenCallback? onOpenFullscreen;
  final VoidCallback? onTapDown;

  /// Optional resolver override for testing. Defaults to on-device
  /// [extractYoutubeMuxedStreamsBackground].
  final YouTubeVideoStreamResolver? streamResolver;

  /// Optional widget builder override for widget tests where platform
  /// [VideoPlayer] textures are unavailable.
  @visibleForTesting
  final Widget Function(VideoPlayerController controller)? videoViewBuilder;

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
  static final RegExp _youtubeIdPattern = RegExp(
    r'(?:youtu\.be\/|youtube\.com\/(?:embed\/|v\/|watch\?v=|watch\?.+&v=))([\w-]{11})',
    caseSensitive: false,
  );

  static const BoxDecoration _idleScrimDecoration = BoxDecoration(
    gradient: LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [Color(0x2E000000), Color(0x4D000000)],
    ),
  );
  static const BoxDecoration _activeScrimDecoration = BoxDecoration(
    gradient: LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [Color(0x6B000000), Color(0x00000000), Color(0xB8000000)],
    ),
  );
  static const BoxDecoration _errorScrimDecoration = BoxDecoration(
    gradient: LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [Color(0xB8000000), Color(0xD6000000)],
    ),
  );
  static const BoxDecoration _idlePlayButtonDecoration = BoxDecoration(
    color: Color(0xCCDC2626),
    shape: BoxShape.circle,
    border: Border.fromBorderSide(
      BorderSide(color: Color(0x47FFFFFF), width: 1.2),
    ),
  );
  static const BoxDecoration _playingButtonDecoration = BoxDecoration(
    color: Color(0x8F000000),
    shape: BoxShape.circle,
    border: Border.fromBorderSide(
      BorderSide(color: Color(0x47FFFFFF), width: 1.2),
    ),
  );
  static const BoxDecoration _ytBadgeDecoration = BoxDecoration(
    color: Color(0xCCDC2626),
    borderRadius: BorderRadius.all(Radius.circular(999)),
    border: Border.fromBorderSide(
      BorderSide(color: Color(0x33FFFFFF), width: 0.8),
    ),
  );

  static final Map<String, ({String url, DateTime cachedAt})> _streamCache = {};
  static final Map<String, DateTime> _failedCache = {};
  static final Map<String, Future<String?>> _inFlightResolves = {};
  static const Duration _failureCooldown = Duration(minutes: 5);
  static const Duration _streamCacheTtl = Duration(hours: 2);
  static const Duration _controlsAutoHideDelay = Duration(seconds: 3);

  late final String _cardKey =
      'yt_inline_${_effectiveVideoId}_${identityHashCode(this)}';

  bool _isLoadingStream = false;
  bool _showControls = true;
  bool _wasActiveCard = false;
  bool _isOpeningFullscreen = false;
  String? _errorMessage;
  Timer? _controlsHideTimer;

  String get _effectiveVideoId {
    final direct = widget.videoId?.trim() ?? '';
    if (direct.isNotEmpty) return direct;
    final match = _youtubeIdPattern.firstMatch(widget.preview.url);
    return match?.group(1) ?? '';
  }

  String get _displayTitle {
    final title = widget.preview.title.trim();
    if (title.isNotEmpty &&
        title.toLowerCase() != 'youtube video' &&
        title.toLowerCase() != 'youtube') {
      return title;
    }
    return 'YouTube Video';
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
  void initState() {
    super.initState();
    _wasActiveCard = youtubeInlinePlaybackSession.isActiveCard(_cardKey);
    youtubeInlinePlaybackSession.addListener(_handleSessionChanged);
  }

  @override
  void dispose() {
    _controlsHideTimer?.cancel();
    _controlsHideTimer = null;
    youtubeInlinePlaybackSession.removeListener(_handleSessionChanged);
    if (!_isOpeningFullscreen &&
        youtubeInlinePlaybackSession.isActiveCard(_cardKey)) {
      unawaited(youtubeInlinePlaybackSession.clearIfCard(_cardKey));
    }
    super.dispose();
  }

  void _handleSessionChanged() {
    if (!mounted) return;
    final isNowActive = youtubeInlinePlaybackSession.isActiveCard(_cardKey);
    if (isNowActive || _wasActiveCard) {
      _wasActiveCard = isNowActive;
      if (!isNowActive) {
        _controlsHideTimer?.cancel();
        _showControls = true;
      } else if (!youtubeInlinePlaybackSession.isPlaying) {
        _controlsHideTimer?.cancel();
        _showControls = true;
      }
      setState(() {});
    }
  }

  void _scheduleControlsAutoHide() {
    _controlsHideTimer?.cancel();
    if (!youtubeInlinePlaybackSession.isActiveCard(_cardKey) ||
        !youtubeInlinePlaybackSession.isPlaying) {
      return;
    }
    _controlsHideTimer = Timer(_controlsAutoHideDelay, () {
      if (!mounted) return;
      if (youtubeInlinePlaybackSession.isActiveCard(_cardKey) &&
          youtubeInlinePlaybackSession.isPlaying) {
        setState(() => _showControls = false);
      }
    });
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

  static Future<String?> _defaultVideoStreamResolver(String videoId) async {
    final res = await extractYoutubeMuxedStreamsBackground(
      videoId,
      timeout: const Duration(seconds: 10),
    );
    return res.bestUrl;
  }

  void _handleVisibilityChanged(VisibilityInfo info) {
    if (info.visibleFraction <= 0.15) {
      if (youtubeInlinePlaybackSession.isActiveCard(_cardKey) &&
          youtubeInlinePlaybackSession.isPlaying) {
        unawaited(youtubeInlinePlaybackSession.pauseIfCard(_cardKey));
      }
    }
  }

  Future<String?> _resolveVideoStream(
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

    final resolver = widget.streamResolver ?? _defaultVideoStreamResolver;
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

    // If this card already owns the initialized inline video player, toggle play/pause
    if (!forceRetry &&
        youtubeInlinePlaybackSession.isActiveCard(_cardKey) &&
        youtubeInlinePlaybackSession.isInitialized) {
      if (_errorMessage != null && mounted) {
        setState(() => _errorMessage = null);
      }
      await youtubeInlinePlaybackSession.togglePlayPause(
        audioPlayer: _readAudioPlayer(),
      );
      if (mounted) {
        setState(() => _showControls = true);
        _scheduleControlsAutoHide();
      }
      return;
    }

    if (_isLoadingStream) return;

    // Respect failure cooldown on non-explicit retries
    if (!forceRetry && _isInFailureCooldown(videoId)) {
      if (mounted) {
        setState(() {
          _errorMessage = 'Could not load video stream.';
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
    String? videoUrl = await _resolveVideoStream(
      videoId,
      forceRefresh: forceRetry,
    );

    if (!mounted) return;

    if (videoUrl == null || videoUrl.isEmpty) {
      setState(() {
        _isLoadingStream = false;
        _errorMessage = 'Could not load video stream.';
      });
      return;
    }

    final audioPlayer = _readAudioPlayer();
    var started = await youtubeInlinePlaybackSession.playStream(
      cardKey: _cardKey,
      videoId: videoId,
      streamUrl: videoUrl,
      audioPlayer: audioPlayer,
    );

    if (!started && wasCached && mounted) {
      // Cached googlevideo URL may have expired; evict and re-extract once
      videoUrl = await _resolveVideoStream(videoId, forceRefresh: true);
      if (!mounted) return;
      if (videoUrl != null && videoUrl.isNotEmpty) {
        started = await youtubeInlinePlaybackSession.playStream(
          cardKey: _cardKey,
          videoId: videoId,
          streamUrl: videoUrl,
          audioPlayer: audioPlayer,
        );
      }
    }

    if (!mounted) return;

    if (!started) {
      _streamCache.remove(videoId);
      _failedCache[videoId] = DateTime.now();
      setState(() {
        _isLoadingStream = false;
        _errorMessage = 'Could not play video stream.';
      });
      return;
    }

    setState(() {
      _isLoadingStream = false;
      _errorMessage = null;
      _showControls = true;
    });
    _scheduleControlsAutoHide();
  }

  void _handleVideoSurfaceTap() {
    widget.onTapDown?.call();
    if (!youtubeInlinePlaybackSession.isActiveCard(_cardKey) ||
        !youtubeInlinePlaybackSession.isInitialized) {
      unawaited(_handlePlayTap());
      return;
    }
    setState(() => _showControls = !_showControls);
    if (_showControls) {
      _scheduleControlsAutoHide();
    } else {
      _controlsHideTimer?.cancel();
    }
  }

  Future<void> _handleStopTap() async {
    widget.onTapDown?.call();
    _controlsHideTimer?.cancel();
    await youtubeInlinePlaybackSession.clearIfCard(_cardKey);
  }

  Future<void> _handleFullscreenTap() async {
    widget.onTapDown?.call();
    final videoId = _effectiveVideoId;
    if (videoId.isEmpty) return;

    final isThisActive = youtubeInlinePlaybackSession.isActiveCard(_cardKey);
    final currentPos =
        isThisActive ? youtubeInlinePlaybackSession.position : Duration.zero;
    final currentUrl =
        isThisActive ? youtubeInlinePlaybackSession.activeStreamUrl : null;

    _isOpeningFullscreen = true;
    _controlsHideTimer?.cancel();
    if (isThisActive) {
      await youtubeInlinePlaybackSession.pauseIfCard(_cardKey);
    }

    try {
      if (widget.onOpenFullscreen != null) {
        await widget.onOpenFullscreen!(
          videoId: videoId,
          title: _displayTitle,
          author: _displayArtist,
          thumbnail: _artworkUrl,
          streamUrl: currentUrl,
          initialPosition: currentPos,
        );
      } else if (mounted) {
        await Navigator.of(context).push(
          YouTubePlayerScreen.route(
            videoId: videoId,
            title: _displayTitle,
            author: _displayArtist,
            thumbnail: _artworkUrl,
            streamUrl: currentUrl,
            initialPosition: currentPos,
          ),
        );
      }
    } finally {
      _isOpeningFullscreen = false;
    }
  }

  Future<void> _handleWebFallbackTap() async {
    widget.onTapDown?.call();
    final callback = widget.onOpenWebFallback;
    if (callback == null) return;
    if (youtubeInlinePlaybackSession.isActiveCard(_cardKey)) {
      await youtubeInlinePlaybackSession.pauseIfCard(_cardKey);
    }
    await callback(streamUrl: null);
  }

  Future<void> _handleOpenExternalYouTube() async {
    widget.onTapDown?.call();
    final videoId = _effectiveVideoId;
    if (videoId.isEmpty) return;
    if (youtubeInlinePlaybackSession.isActiveCard(_cardKey)) {
      await youtubeInlinePlaybackSession.pauseIfCard(_cardKey);
    }
    final uri = Uri.parse('https://www.youtube.com/watch?v=$videoId');
    try {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final imageUrl = _artworkUrl;
    final title = widget.preview.title.trim();
    final hasDisplayableTitle = title.isNotEmpty &&
        title.toLowerCase() != 'youtube video' &&
        title.toLowerCase() != 'youtube';
    final videoId = _effectiveVideoId;

    final session = youtubeInlinePlaybackSession;
    final isActive = session.isActiveCard(_cardKey);
    final controller = isActive ? session.controller : null;
    final isInitialized = isActive && session.isInitialized && controller != null;
    final isPlaying = isInitialized && session.isPlaying;
    final isBusy =
        _isLoadingStream || (isActive && (session.isInitializing || session.isBuffering));
    final hasError = !isBusy && !isInitialized && _errorMessage != null;
    final controlsVisible = !isInitialized || !isPlaying || _showControls;

    final Widget cardBody = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (_) => widget.onTapDown?.call(),
            onTap: hasError
                ? null
                : (isInitialized ? _handleVideoSurfaceTap : () => _handlePlayTap()),
            child: AspectRatio(
              aspectRatio: 16 / 9,
              child: ClipRect(
                child: ColoredBox(
                  color: Colors.black,
                  child: RepaintBoundary(
                    child: Stack(
                    fit: StackFit.expand,
                    children: [
                      if (isInitialized)
                        Center(
                          child: AspectRatio(
                            aspectRatio: controller.value.aspectRatio > 0
                                ? controller.value.aspectRatio
                                : 16 / 9,
                            child: widget.videoViewBuilder != null
                                ? widget.videoViewBuilder!(controller)
                                : VideoPlayer(controller),
                          ),
                        )
                      else if (imageUrl.isNotEmpty)
                        Image(
                          image: ResizeImage.resizeIfNeeded(
                            480,
                            null,
                            CachedNetworkImageProvider(imageUrl),
                          ),
                          fit: BoxFit.cover,
                          gaplessPlayback: true,
                          filterQuality: FilterQuality.low,
                          frameBuilder:
                              (context, child, frame, wasSynchronouslyLoaded) {
                            if (frame != null || wasSynchronouslyLoaded) {
                              return child;
                            }
                            return const ColoredBox(
                              color: Color(0xFFE6EBF2),
                              child: SizedBox.expand(),
                            );
                          },
                          errorBuilder: (_, __, ___) => _fallback(),
                        )
                      else
                        _fallback(),

                      // Gradient scrim when showing thumbnail, error, or controls
                      if (!isInitialized || hasError || controlsVisible)
                        DecoratedBox(
                          decoration: hasError
                              ? _errorScrimDecoration
                              : isInitialized
                                  ? _activeScrimDecoration
                                  : _idleScrimDecoration,
                        ),

                      // Center status / Play-Pause control
                      if (hasError)
                        _buildErrorOverlay()
                      else if (isBusy)
                        _buildLoadingOverlay()
                      else if (controlsVisible)
                        Center(
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () => _handlePlayTap(),
                            child: Container(
                              key: const Key('yt_inline_play_pause_btn'),
                              width: 60,
                              height: 60,
                              decoration: isPlaying
                                  ? _playingButtonDecoration
                                  : _idlePlayButtonDecoration,
                              child: Icon(
                                isPlaying
                                    ? Icons.pause_rounded
                                    : Icons.play_arrow_rounded,
                                color: Colors.white,
                                size: 36,
                              ),
                            ),
                          ),
                        ),

                      // Top-left YouTube badge
                      if (controlsVisible && !hasError)
                        Positioned(
                          left: 12,
                          top: 10,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 9,
                              vertical: 4,
                            ),
                            decoration: _ytBadgeDecoration,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  Icons.play_arrow_rounded,
                                  color: Colors.white,
                                  size: 13,
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  'YouTube',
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

                      // Top-right Close/Stop button when inline video is active & controls visible
                      if (isInitialized && controlsVisible)
                        Positioned(
                          right: 12,
                          top: 10,
                          child: Material(
                            color: Colors.black.withValues(alpha: 0.62),
                            shape: const CircleBorder(),
                            clipBehavior: Clip.antiAlias,
                            child: InkWell(
                              key: const Key('yt_inline_close_btn'),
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

                      // Bottom inline video controls (seek bar + mute + fullscreen)
                      if (isInitialized && controlsVisible)
                        Positioned(
                          left: 8,
                          right: 8,
                          bottom: 6,
                          child: _InlineVideoControlsBar(
                            controller: controller,
                            isMuted: session.isMuted,
                            onInteraction: _scheduleControlsAutoHide,
                            onToggleMute: () {
                              unawaited(session.toggleMute());
                              _scheduleControlsAutoHide();
                            },
                            onFullscreen: _handleFullscreenTap,
                          ),
                        ),
                    ],
                    ),
                  ),
                ),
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
    if (isPlaying) {
      return VisibilityDetector(
        key: ValueKey('yt-feed-$videoId-${widget.preview.url.hashCode}-$_cardKey'),
        onVisibilityChanged: _handleVisibilityChanged,
        child: cardBody,
      );
    }
    return cardBody;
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
              'Loading video...',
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
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.error_outline_rounded,
              color: Colors.white,
              size: 28,
            ),
            const SizedBox(height: 6),
            Text(
              _errorMessage ?? 'Could not load video stream.',
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: Colors.white,
                fontSize: 12.sp,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              alignment: WrapAlignment.center,
              children: [
                ElevatedButton.icon(
                  onPressed: () => _handlePlayTap(forceRetry: true),
                  icon: const Icon(Icons.refresh_rounded, size: 15),
                  label: const Text('Retry'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFFDC2626),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 6,
                    ),
                    minimumSize: const Size(0, 32),
                    shape: const StadiumBorder(),
                    textStyle: TextStyle(
                      fontSize: 11.5.sp,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                if (widget.onOpenWebFallback != null)
                  OutlinedButton.icon(
                    onPressed: _handleWebFallbackTap,
                    icon: const Icon(Icons.open_in_browser_rounded, size: 14),
                    label: const Text('Web Player'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white,
                      side: BorderSide(
                        color: Colors.white.withValues(alpha: 0.45),
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 11,
                        vertical: 6,
                      ),
                      minimumSize: const Size(0, 32),
                      shape: const StadiumBorder(),
                      textStyle: TextStyle(
                        fontSize: 11.5.sp,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                OutlinedButton.icon(
                  onPressed: _handleOpenExternalYouTube,
                  icon: const Icon(Icons.play_circle_outline_rounded, size: 14),
                  label: const Text('YouTube'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.white,
                    side: BorderSide(
                      color: Colors.white.withValues(alpha: 0.45),
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 11,
                      vertical: 6,
                    ),
                    minimumSize: const Size(0, 32),
                    shape: const StadiumBorder(),
                    textStyle: TextStyle(
                      fontSize: 11.5.sp,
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

/// Lightweight inline video seek + mute + fullscreen bar mounted ONLY while this
/// card's native `VideoPlayer` is active and controls are visible.
class _InlineVideoControlsBar extends StatefulWidget {
  const _InlineVideoControlsBar({
    required this.controller,
    required this.isMuted,
    required this.onInteraction,
    required this.onToggleMute,
    required this.onFullscreen,
  });

  final VideoPlayerController controller;
  final bool isMuted;
  final VoidCallback onInteraction;
  final VoidCallback onToggleMute;
  final VoidCallback onFullscreen;

  @override
  State<_InlineVideoControlsBar> createState() =>
      _InlineVideoControlsBarState();
}

class _InlineVideoControlsBarState extends State<_InlineVideoControlsBar> {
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
    return ValueListenableBuilder<VideoPlayerValue>(
      valueListenable: widget.controller,
      builder: (context, value, _) {
        final duration = value.duration;
        final position = value.position;
        final durationMs = duration.inMilliseconds;
        final progress = durationMs <= 0
            ? 0.0
            : (position.inMilliseconds / durationMs).clamp(0.0, 1.0).toDouble();
        final sliderValue = (_dragValue ?? progress).clamp(0.0, 1.0);
        final displayPosition = _dragValue != null && durationMs > 0
            ? Duration(milliseconds: (durationMs * _dragValue!).round())
            : position;

        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () {}, // Consume taps so bar interactions don't hide controls
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SliderTheme(
                data: SliderTheme.of(context).copyWith(
                  trackHeight: 2.8,
                  thumbShape: const RoundSliderThumbShape(
                    enabledThumbRadius: 5.5,
                  ),
                  overlayShape: const RoundSliderOverlayShape(
                    overlayRadius: 11,
                  ),
                  activeTrackColor: const Color(0xFFEF4444),
                  inactiveTrackColor: Colors.white.withValues(alpha: 0.32),
                  thumbColor: Colors.white,
                ),
                child: Slider(
                  value: sliderValue,
                  onChangeStart: durationMs > 0
                      ? (v) {
                          widget.onInteraction();
                          setState(() => _dragValue = v);
                        }
                      : null,
                  onChanged: durationMs > 0
                      ? (v) {
                          widget.onInteraction();
                          setState(() => _dragValue = v);
                        }
                      : null,
                  onChangeEnd: durationMs > 0
                      ? (v) {
                          setState(() => _dragValue = null);
                          final target = Duration(
                            milliseconds: (durationMs * v).round(),
                          );
                          unawaited(youtubeInlinePlaybackSession.seekTo(target));
                          widget.onInteraction();
                        }
                      : null,
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: Row(
                  children: [
                    Text(
                      '${_formatDuration(displayPosition)} / ${durationMs > 0 ? _formatDuration(duration) : '--:--'}',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const Spacer(),
                    InkWell(
                      key: const Key('yt_inline_mute_btn'),
                      onTap: widget.onToggleMute,
                      borderRadius: BorderRadius.circular(999),
                      child: Padding(
                        padding: const EdgeInsets.all(6),
                        child: Icon(
                          widget.isMuted
                              ? Icons.volume_off_rounded
                              : Icons.volume_up_rounded,
                          color: Colors.white,
                          size: 19,
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    InkWell(
                      key: const Key('yt_inline_fullscreen_btn'),
                      onTap: widget.onFullscreen,
                      borderRadius: BorderRadius.circular(999),
                      child: const Padding(
                        padding: EdgeInsets.all(6),
                        child: Icon(
                          Icons.fullscreen_rounded,
                          color: Colors.white,
                          size: 21,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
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
                    child: Image(
                      image: ResizeImage.resizeIfNeeded(
                        640,
                        null,
                        CachedNetworkImageProvider(imageUrl),
                      ),
                      fit: BoxFit.cover,
                      gaplessPlayback: true,
                      filterQuality: FilterQuality.low,
                      frameBuilder:
                          (context, child, frame, wasSynchronouslyLoaded) {
                        if (frame != null || wasSynchronouslyLoaded) {
                          return child;
                        }
                        return const ColoredBox(
                          color: Color(0xFFE6EBF2),
                          child: SizedBox.expand(),
                        );
                      },
                      errorBuilder: (_, __, ___) => _linkFallback(),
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
