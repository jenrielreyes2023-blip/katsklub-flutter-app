import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';
// ignore: depend_on_referenced_packages
import 'package:webview_flutter_android/webview_flutter_android.dart';

import '../services/tiktok_service.dart';

class TikTokFeedScreen extends StatefulWidget {
  const TikTokFeedScreen({
    this.initialVideos = const [],
    this.initialIndex = 0,
    this.initialCursor,
    this.initialHasMore = false,
    this.searchQuery,
    super.key,
  });

  final List<TikTokVideo> initialVideos;
  final int initialIndex;
  final String? initialCursor;
  final bool initialHasMore;
  final String? searchQuery;

  @override
  State<TikTokFeedScreen> createState() => _TikTokFeedScreenState();
}

class _TikTokFeedScreenState extends State<TikTokFeedScreen> {
  static const _topics = [
    ('trending', 'Trending'),
    ('funny', 'Funny'),
    ('pasko', 'Pasko'),
    ('pinoy', 'Pinoy'),
  ];

  final TikTokService _service = TikTokService();
  late final PageController _pageController;
  late List<TikTokVideo> _videos;
  late int _currentIndex;
  String _topic = 'trending';
  String? _nextCursor;
  bool _hasMore = false;
  bool _isLoading = false;
  bool _isLoadingMore = false;
  String? _error;
  bool _allSeen = false;
  bool _isResettingSeen = false;
  DateTime? _lastShieldToastAt;
  final Map<String, int> _reloadTokens = {};
  final Set<String> _markedSeenIds = {};
  final Set<String> _unavailableIds = {};

  bool get _isSearchMode => widget.searchQuery?.trim().isNotEmpty == true;

  @override
  void initState() {
    super.initState();
    _videos = List<TikTokVideo>.of(widget.initialVideos);
    _currentIndex = _videos.isEmpty
        ? 0
        : widget.initialIndex.clamp(0, _videos.length - 1).toInt();
    _nextCursor = widget.initialCursor;
    _hasMore = widget.initialHasMore;
    _pageController = PageController(initialPage: _currentIndex);
    if (_videos.isEmpty) {
      _loadInitial();
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _markActiveSeen();
        if (_hasMore && _currentIndex >= _videos.length - 4) _loadMore();
      });
    }
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  Future<void> _loadInitial() async {
    if (_isLoading) return;
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      final page = _isSearchMode
          ? await _service.search(query: widget.searchQuery!.trim())
          : await _service.loadFeed(topic: _topic);
      if (!mounted) return;
      setState(() {
        _videos = _dedupe(page.videos);
        _currentIndex = 0;
        _nextCursor = page.nextCursor;
        _hasMore = page.hasMore;
        _allSeen = page.allSeen;
        _isLoading = false;
      });
      if (_pageController.hasClients) _pageController.jumpToPage(0);
      _markActiveSeen();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _error = e.toString();
      });
    }
  }

  Future<void> _loadMore() async {
    if (_isLoading || _isLoadingMore || !_hasMore || _nextCursor == null) {
      return;
    }
    setState(() => _isLoadingMore = true);
    try {
      final page = _isSearchMode
          ? await _service.search(
              query: widget.searchQuery!.trim(),
              cursor: _nextCursor,
            )
          : await _service.loadFeed(topic: _topic, cursor: _nextCursor);
      if (!mounted) return;
      setState(() {
        _videos = _dedupe([..._videos, ...page.videos]);
        _nextCursor = page.nextCursor;
        _hasMore = page.hasMore && page.videos.isNotEmpty;
        _isLoadingMore = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isLoadingMore = false;
        _hasMore = false;
      });
    }
  }

  List<TikTokVideo> _dedupe(List<TikTokVideo> videos) {
    final seen = <String>{};
    return [
      for (final video in videos)
        if (seen.add(video.id)) video,
    ];
  }

  void _selectTopic(String topic) {
    if (_isSearchMode || topic == _topic || _isLoading) return;
    HapticFeedback.lightImpact();
    setState(() {
      _topic = topic;
      _videos = [];
      _currentIndex = 0;
      _nextCursor = null;
      _hasMore = false;
      _allSeen = false;
      _error = null;
    });
    _loadInitial();
  }

  void _onPageChanged(int index) {
    setState(() => _currentIndex = index);
    _markActiveSeen();
    if (index >= _videos.length - 4) _loadMore();
  }

  void _markActiveSeen() {
    if (_videos.isEmpty) return;
    final video = _videos[_currentIndex.clamp(0, _videos.length - 1).toInt()];
    if (!_markedSeenIds.add(video.id)) return;
    unawaited(
      _service.markSeen(video.id).catchError((_) {
        _markedSeenIds.remove(video.id);
        return 0;
      }),
    );
  }

  Future<void> _resetSeenAndReload() async {
    if (_isResettingSeen || _isLoading) return;
    setState(() => _isResettingSeen = true);
    try {
      await _service.resetSeen();
      if (!mounted) return;
      _markedSeenIds.clear();
      setState(() {
        _videos = [];
        _currentIndex = 0;
        _nextCursor = null;
        _hasMore = false;
        _allSeen = false;
        _error = null;
        _isResettingSeen = false;
      });
      await _loadInitial();
    } catch (e) {
      if (!mounted) return;
      setState(() => _isResettingSeen = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString())),
      );
    }
  }

  void _handleUnavailable(TikTokVideo video) {
    if (!_unavailableIds.add(video.id)) return;
    unawaited(_service.markUnavailable(video.id).catchError((_) {}));
    unawaited(_service.markSeen(video.id).catchError((_) => 0));
    final index = _videos.indexWhere((v) => v.id == video.id);
    if (index < 0) return;
    setState(() {
      _videos = [..._videos]..removeAt(index);
      if (_videos.isEmpty) {
        _currentIndex = 0;
      } else if (_currentIndex >= _videos.length) {
        _currentIndex = _videos.length - 1;
      }
    });
    if (_videos.isEmpty) {
      if (_hasMore) {
        _loadMore();
      } else {
        _loadInitial();
      }
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_pageController.hasClients) return;
      _pageController.jumpToPage(_currentIndex);
      _markActiveSeen();
      if (_currentIndex >= _videos.length - 4) _loadMore();
    });
  }

  void _showShieldToast() {
    final now = DateTime.now();
    if (_lastShieldToastAt != null &&
        now.difference(_lastShieldToastAt!) < const Duration(seconds: 3)) {
      return;
    }
    _lastShieldToastAt = now;
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Dito lang sa Katsklub'),
        duration: Duration(seconds: 2),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _openSearch() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const _TikTokSearchSheet(),
    );
  }

  Future<void> _openInTikTok(TikTokVideo video) async {
    final uri = Uri.tryParse(video.url);
    if (uri == null) return;
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.light,
        systemNavigationBarColor: Colors.black,
        systemNavigationBarIconBrightness: Brightness.light,
      ),
      child: Scaffold(
        backgroundColor: Colors.black,
        body: Stack(
          children: [
            Positioned.fill(child: _buildBody()),
            if (_videos.isNotEmpty) _buildTopOverlay(),
            if (_videos.isNotEmpty && !_isSearchMode) _buildTopicChips(),
            if (_videos.isNotEmpty) _buildBottomOverlay(),
            if (_isLoadingMore)
              const Positioned(
                left: 0,
                right: 0,
                bottom: 18,
                child: Center(
                  child: SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.4,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildBody() {
    if (_isLoading && _videos.isEmpty) {
      return const Center(
        child: CircularProgressIndicator(color: Colors.white),
      );
    }
    if (_videos.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.music_video_outlined,
                  color: Colors.white70, size: 48),
              const SizedBox(height: 14),
              Text(
                _error ??
                    (_allSeen
                        ? 'Napanood mo na lahat ng videos dito. Reset mo seen list para mapanood ulit sila.'
                        : 'No TikTok videos yet.'),
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white, fontSize: 15),
              ),
              const SizedBox(height: 16),
              if (_allSeen)
                FilledButton.icon(
                  onPressed: _isResettingSeen ? null : _resetSeenAndReload,
                  icon: _isResettingSeen
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.restart_alt_rounded),
                  label: const Text('Reset seen videos'),
                )
              else
                FilledButton.icon(
                  onPressed: _loadInitial,
                  icon: const Icon(Icons.refresh_rounded),
                  label: const Text('Try again'),
                ),
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Back'),
              ),
            ],
          ),
        ),
      );
    }

    return PageView.builder(
      controller: _pageController,
      scrollDirection: Axis.vertical,
      allowImplicitScrolling: false,
      itemCount: _videos.length,
      onPageChanged: _onPageChanged,
      itemBuilder: (context, index) {
        final video = _videos[index];
        return _TikTokVideoPage(
          key: ValueKey('${video.id}-${_reloadTokens[video.id] ?? 0}'),
          video: video,
          isActive: index == _currentIndex,
          onShieldTap: _showShieldToast,
          onUnavailable: _handleUnavailable,
        );
      },
    );
  }

  Widget _buildTopOverlay() {
    return Positioned(
      top: 0,
      left: 0,
      right: 0,
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 6, 12, 0),
          child: Row(
            children: [
              _OverlayIconButton(
                icon: Icons.arrow_back_rounded,
                tooltip: 'Back',
                onPressed: () => Navigator.of(context).pop(),
              ),
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                  _isSearchMode ? 'TikTok search' : 'TikTok',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    shadows: [Shadow(color: Colors.black54, blurRadius: 8)],
                  ),
                ),
              ),
              Text(
                '${_currentIndex + 1}/${_videos.length}${_hasMore ? '+' : ''}',
                style: const TextStyle(
                  color: Colors.white70,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(width: 8),
              if (!_isSearchMode) ...[
                _OverlayIconButton(
                  icon: Icons.restart_alt_rounded,
                  tooltip: 'Reset seen videos',
                  onPressed: _isResettingSeen ? () {} : _resetSeenAndReload,
                ),
                const SizedBox(width: 8),
              ],
              _OverlayIconButton(
                icon: Icons.search_rounded,
                tooltip: 'Search TikTok',
                onPressed: _openSearch,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTopicChips() {
    return Positioned(
      top: MediaQuery.paddingOf(context).top + 58,
      left: 12,
      right: 12,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            for (final topic in _topics) ...[
              ChoiceChip(
                label: Text(topic.$2),
                selected: _topic == topic.$1,
                onSelected: (_) => _selectTopic(topic.$1),
                selectedColor: Colors.white,
                backgroundColor: Colors.black.withValues(alpha: 0.45),
                labelStyle: TextStyle(
                  color: _topic == topic.$1 ? Colors.black : Colors.white,
                  fontWeight: FontWeight.w700,
                  fontSize: 12,
                ),
                side: BorderSide(color: Colors.white.withValues(alpha: 0.35)),
                visualDensity: VisualDensity.compact,
              ),
              const SizedBox(width: 8),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildBottomOverlay() {
    final video = _videos[_currentIndex.clamp(0, _videos.length - 1).toInt()];
    return Positioned(
      left: 14,
      right: 96,
      bottom: 28,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            '@${video.displayHandle}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 16,
              fontWeight: FontWeight.w800,
              shadows: [Shadow(color: Colors.black54, blurRadius: 8)],
            ),
          ),
          if (video.caption.isNotEmpty) ...[
            const SizedBox(height: 5),
            Text(
              video.caption,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 13.5,
                height: 1.25,
                shadows: [Shadow(color: Colors.black54, blurRadius: 8)],
              ),
            ),
          ],
          const SizedBox(height: 8),
          Wrap(
            spacing: 10,
            runSpacing: 4,
            children: [
              _StatText(Icons.visibility_outlined, video.views),
              _StatText(Icons.favorite_border_rounded, video.likes),
              _StatText(Icons.mode_comment_outlined, video.comments),
              _StatText(Icons.share_outlined, video.shares),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            children: [
              _OverlayActionButton(
                icon: Icons.refresh_rounded,
                label: 'Reload',
                onPressed: () {
                  setState(() {
                    _reloadTokens[video.id] =
                        (_reloadTokens[video.id] ?? 0) + 1;
                  });
                },
              ),
              _OverlayActionButton(
                icon: Icons.open_in_new_rounded,
                label: 'TikTok',
                onPressed: () => _openInTikTok(video),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _TikTokVideoPage extends StatefulWidget {
  const _TikTokVideoPage({
    required this.video,
    required this.isActive,
    required this.onShieldTap,
    required this.onUnavailable,
    super.key,
  });

  final TikTokVideo video;
  final bool isActive;
  final VoidCallback onShieldTap;
  final ValueChanged<TikTokVideo> onUnavailable;

  @override
  State<_TikTokVideoPage> createState() => _TikTokVideoPageState();
}

class _TikTokVideoPageState extends State<_TikTokVideoPage> {
  WebViewController? _controller;
  bool _isLoading = true;
  String? _error;
  final List<Timer> _unMuteTimers = [];
  final List<Timer> _interstitialTimers = [];
  bool _reportedUnavailable = false;

  @override
  void initState() {
    super.initState();
    if (widget.isActive) _createController();
  }

  @override
  void didUpdateWidget(covariant _TikTokVideoPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isActive && _controller == null) {
      _createController();
    } else if (!widget.isActive && _controller != null) {
      _destroyController();
    }
  }

  @override
  void dispose() {
    _cancelUnMuteTimers();
    _cancelInterstitialTimers();
    _controller?.loadRequest(Uri.parse('about:blank'));
    super.dispose();
  }

  void _destroyController() {
    _cancelUnMuteTimers();
    _cancelInterstitialTimers();
    final controller = _controller;
    _controller = null;
    _isLoading = true;
    _error = null;
    controller?.loadRequest(Uri.parse('about:blank'));
    if (mounted) setState(() {});
  }

  void _createController() {
    final controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(Colors.black)
      // TikTok sometimes serves a mobile WebView the "Watch this video on
      // TikTok / Watch now" app-install interstitial instead of the player.
      // A desktop Chrome UA keeps the official embed player in web mode.
      ..setUserAgent(
        'Mozilla/5.0 (Windows NT 10.0; Win64; x64) '
        'AppleWebKit/537.36 (KHTML, like Gecko) '
        'Chrome/131.0.0.0 Safari/537.36',
      )
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageStarted: (_) {
            if (mounted) {
              setState(() {
                _isLoading = true;
                _error = null;
              });
            }
          },
          onPageFinished: (_) {
            if (mounted) setState(() => _isLoading = false);
            _scheduleUnMute();
            _scheduleInterstitialCheck();
          },
          onWebResourceError: (error) {
            if (error.isForMainFrame == true && mounted) {
              setState(() {
                _isLoading = false;
                _error = 'Could not load this TikTok video.';
              });
            }
          },
          onNavigationRequest: (request) {
            final uri = Uri.tryParse(request.url);
            if (uri == null) return NavigationDecision.prevent;
            if (uri.scheme == 'about') return NavigationDecision.navigate;
            final isTikTokPlayer = uri.host == 'www.tiktok.com' &&
                uri.path.startsWith('/player/v1/');
            return isTikTokPlayer
                ? NavigationDecision.navigate
                : NavigationDecision.prevent;
          },
        ),
      );

    final platform = controller.platform;
    if (platform is AndroidWebViewController) {
      platform.setMediaPlaybackRequiresUserGesture(false);
      platform.setVerticalScrollBarEnabled(false);
      platform.setHorizontalScrollBarEnabled(false);
      platform.setOverScrollMode(WebViewOverScrollMode.never);
    }

    _controller = controller;
    _isLoading = true;
    _error = null;
    controller.loadRequest(widget.video.playerUri);
    _scheduleUnMute();
  }

  void _scheduleUnMute() {
    _cancelUnMuteTimers();
    for (final delay in const [
      Duration(milliseconds: 500),
      Duration(milliseconds: 1500),
      Duration(milliseconds: 3000),
    ]) {
      _unMuteTimers.add(Timer(delay, _sendUnMute));
    }
  }

  void _scheduleInterstitialCheck() {
    _cancelInterstitialTimers();
    for (final delay in const [
      Duration(milliseconds: 700),
      Duration(milliseconds: 1800),
      Duration(milliseconds: 3500),
    ]) {
      _interstitialTimers.add(Timer(delay, _checkInterstitial));
    }
  }

  void _cancelInterstitialTimers() {
    for (final timer in _interstitialTimers) {
      timer.cancel();
    }
    _interstitialTimers.clear();
  }

  Future<void> _checkInterstitial() async {
    final controller = _controller;
    if (controller == null || !widget.isActive || _reportedUnavailable) {
      return;
    }
    try {
      final result = await controller.runJavaScriptReturningResult(
        "(() => { const t = (document.body && document.body.innerText) || ''; "
        "return t.includes('Watch this video on TikTok') || "
        "t.includes('Experience faster loading and higher quality'); })()",
      );
      final detected = result == true || result.toString() == 'true';
      if (!detected || !mounted || !widget.isActive) return;
      _reportedUnavailable = true;
      _cancelInterstitialTimers();
      widget.onUnavailable(widget.video);
    } catch (_) {}
  }

  void _cancelUnMuteTimers() {
    for (final timer in _unMuteTimers) {
      timer.cancel();
    }
    _unMuteTimers.clear();
  }

  Future<void> _sendUnMute() async {
    final controller = _controller;
    if (controller == null || !widget.isActive) return;
    try {
      await controller.runJavaScript(
        "window.postMessage({type:'unMute',value:null,'x-tiktok-player':true},'*');",
      );
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    return Stack(
      fit: StackFit.expand,
      children: [
        // Do not keep a full-screen thumbnail composited behind the playing
        // WebView. It is only needed while inactive, loading, or on error.
        if (!widget.isActive || _isLoading || _error != null)
          _Thumbnail(video: widget.video)
        else
          const ColoredBox(color: Colors.black),
        if (widget.isActive && controller != null)
          // Crop TikTok's author header above the visible screen. The
          // taller player viewport keeps the video and social rail anchored
          // to the bottom without showing the avatar/name header.
          Positioned(
            top: -84,
            left: 0,
            right: 0,
            bottom: 0,
            child: RepaintBoundary(
              child: WebViewWidget(controller: controller),
            ),
          ),
        if (widget.isActive && _isLoading)
          const Center(
            child: CircularProgressIndicator(color: Colors.white),
          ),
        if (widget.isActive && _error != null)
          Center(
            child: Container(
              margin: const EdgeInsets.all(28),
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.72),
                borderRadius: BorderRadius.circular(16),
              ),
              child: Text(
                _error!,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white),
              ),
            ),
          ),
        if (widget.isActive) ...[
          // Top author header shield. Our own top overlay sits above this.
          Positioned(
            top: 0,
            left: 0,
            right: 92,
            height: 92,
            child: _ClickShield(onTap: widget.onShieldTap),
          ),
          // Right heart/comment/save/share rail shield.
          Positioned(
            top: MediaQuery.sizeOf(context).height * 0.28,
            right: 0,
            bottom: 24,
            width: 82,
            child: _ClickShield(onTap: widget.onShieldTap),
          ),
          // Bottom player-label/link shield. Our caption and actions sit
          // above this in the parent stack and remain tappable.
          Positioned(
            left: 0,
            right: 92,
            bottom: 0,
            height: 64,
            child: _ClickShield(onTap: widget.onShieldTap),
          ),
        ],
      ],
    );
  }
}

class _ClickShield extends StatelessWidget {
  const _ClickShield({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: const SizedBox.expand(),
    );
  }
}

class _Thumbnail extends StatelessWidget {
  const _Thumbnail({required this.video});

  final TikTokVideo video;

  @override
  Widget build(BuildContext context) {
    if (video.thumbnailUrl.isEmpty) {
      return const ColoredBox(
        color: Colors.black,
        child: Center(
          child:
              Icon(Icons.music_video_outlined, color: Colors.white38, size: 54),
        ),
      );
    }
    return CachedNetworkImage(
      imageUrl: video.thumbnailUrl,
      fit: BoxFit.cover,
      memCacheWidth: 540,
      placeholder: (_, __) => const ColoredBox(color: Colors.black),
      errorWidget: (_, __, ___) => const ColoredBox(
        color: Colors.black,
        child: Center(
          child:
              Icon(Icons.music_video_outlined, color: Colors.white38, size: 54),
        ),
      ),
    );
  }
}

class _OverlayIconButton extends StatelessWidget {
  const _OverlayIconButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      icon: Icon(icon, color: Colors.white),
      style: IconButton.styleFrom(
        backgroundColor: Colors.black.withValues(alpha: 0.38),
      ),
    );
  }
}

class _OverlayActionButton extends StatelessWidget {
  const _OverlayActionButton({
    required this.icon,
    required this.label,
    required this.onPressed,
  });

  final IconData icon;
  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return FilledButton.icon(
      onPressed: onPressed,
      icon: Icon(icon, size: 16),
      label: Text(label),
      style: FilledButton.styleFrom(
        backgroundColor: Colors.black.withValues(alpha: 0.55),
        foregroundColor: Colors.white,
        visualDensity: VisualDensity.compact,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      ),
    );
  }
}

class _StatText extends StatelessWidget {
  const _StatText(this.icon, this.value);

  final IconData icon;
  final int value;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, color: Colors.white, size: 16),
        const SizedBox(width: 4),
        Text(
          _compact(value),
          style: const TextStyle(
            color: Colors.white,
            fontSize: 12.5,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    );
  }

  static String _compact(int value) {
    if (value >= 1000000) {
      return '${(value / 1000000).toStringAsFixed(value >= 10000000 ? 0 : 1)}M';
    }
    if (value >= 1000) {
      return '${(value / 1000).toStringAsFixed(value >= 10000 ? 0 : 1)}K';
    }
    return value.toString();
  }
}

class _TikTokSearchSheet extends StatefulWidget {
  const _TikTokSearchSheet();

  @override
  State<_TikTokSearchSheet> createState() => _TikTokSearchSheetState();
}

class _TikTokSearchSheetState extends State<_TikTokSearchSheet> {
  final TikTokService _service = TikTokService();
  final TextEditingController _controller = TextEditingController();
  Timer? _debounce;
  List<TikTokVideo> _results = [];
  String? _nextCursor;
  bool _hasMore = false;
  bool _isLoading = false;
  String? _error;
  String _query = '';

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _onChanged(String value) {
    _debounce?.cancel();
    final query = value.trim();
    if (query.length < 2) {
      setState(() {
        _query = query;
        _results = [];
        _error = null;
        _isLoading = false;
      });
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 500), () {
      _search(query);
    });
  }

  Future<void> _search(String query) async {
    setState(() {
      _query = query;
      _isLoading = true;
      _error = null;
    });
    try {
      final page = await _service.search(query: query);
      if (!mounted || _query != query) return;
      setState(() {
        _results = page.videos;
        _nextCursor = page.nextCursor;
        _hasMore = page.hasMore;
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted || _query != query) return;
      setState(() {
        _isLoading = false;
        _error = e.toString();
      });
    }
  }

  void _openResult(int index) {
    Navigator.of(context).pop();
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => TikTokFeedScreen(
          initialVideos: _results,
          initialIndex: index,
          initialCursor: _nextCursor,
          initialHasMore: _hasMore,
          searchQuery: _query,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: Container(
        height: MediaQuery.sizeOf(context).height * 0.86,
        decoration: BoxDecoration(
          color: Theme.of(context).scaffoldBackgroundColor,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: SafeArea(
          top: false,
          child: Column(
            children: [
              const SizedBox(height: 10),
              Container(
                width: 42,
                height: 4,
                decoration: BoxDecoration(
                  color: Colors.grey.withValues(alpha: 0.45),
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
                child: TextField(
                  controller: _controller,
                  autofocus: true,
                  textInputAction: TextInputAction.search,
                  onChanged: _onChanged,
                  onSubmitted: (value) {
                    final query = value.trim();
                    if (query.length >= 2) _search(query);
                  },
                  decoration: InputDecoration(
                    hintText: 'Search TikTok videos',
                    prefixIcon: const Icon(Icons.search_rounded),
                    suffixIcon: _controller.text.isEmpty
                        ? null
                        : IconButton(
                            icon: const Icon(Icons.close_rounded),
                            onPressed: () {
                              _controller.clear();
                              _onChanged('');
                            },
                          ),
                    filled: true,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(999),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
              ),
              Expanded(child: _buildResults()),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildResults() {
    if (_isLoading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null) {
      return _SearchMessage(
        icon: Icons.error_outline_rounded,
        text: _error!,
        actionLabel: 'Try again',
        onAction: () => _search(_query),
      );
    }
    if (_query.length < 2) {
      return const _SearchMessage(
        icon: Icons.search_rounded,
        text: 'Search creator, caption, or hashtag.',
      );
    }
    if (_results.isEmpty) {
      return const _SearchMessage(
        icon: Icons.music_video_outlined,
        text: 'No videos found. Try another search.',
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 24),
      itemCount: _results.length,
      separatorBuilder: (_, __) => const Divider(height: 18),
      itemBuilder: (context, index) {
        final video = _results[index];
        return InkWell(
          onTap: () => _openResult(index),
          borderRadius: BorderRadius.circular(14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: SizedBox(
                  width: 64,
                  height: 88,
                  child: _Thumbnail(video: video),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '@${video.displayHandle}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      video.caption.isEmpty ? 'TikTok video' : video.caption,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '${_StatText._compact(video.views)} views • '
                      '${_StatText._compact(video.likes)} likes',
                      style: TextStyle(
                        color: Theme.of(context).hintColor,
                        fontSize: 12.5,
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

class _SearchMessage extends StatelessWidget {
  const _SearchMessage({
    required this.icon,
    required this.text,
    this.actionLabel,
    this.onAction,
  });

  final IconData icon;
  final String text;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 44, color: Theme.of(context).hintColor),
            const SizedBox(height: 12),
            Text(text, textAlign: TextAlign.center),
            if (actionLabel != null && onAction != null) ...[
              const SizedBox(height: 14),
              FilledButton(onPressed: onAction, child: Text(actionLabel!)),
            ],
          ],
        ),
      ),
    );
  }
}
