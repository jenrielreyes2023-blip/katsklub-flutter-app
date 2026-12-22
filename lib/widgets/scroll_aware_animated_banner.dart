import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../utils/motion_prefs.dart';

/// Animated banner that freezes while the surrounding feed is scrolling.
///
/// The image is resolved manually through [ResizeImage] wrapping a
/// [CachedNetworkImageProvider], so the [ImageStreamListener] can be detached
/// mid-scroll without flicker: when scrolling starts with a frame on screen the
/// listener is removed immediately and the current [ImageInfo] is kept frozen;
/// when no frame is loaded yet, loading is deferred entirely while
/// [Scrollable.recommendDeferredLoadingForContext] recommends it. Once scrolling
/// stops (tickers enabled, motion allowed) the listener reattaches after a short
/// debounce so animated images resume.
class ScrollAwareAnimatedBanner extends StatefulWidget {
  const ScrollAwareAnimatedBanner({
    required this.imageUrl,
    this.memCacheWidth,
    this.memCacheHeight,
    this.errorBuilder,
    this.fit = BoxFit.contain,
    this.alignment = Alignment.topRight,
    this.filterQuality = FilterQuality.low,
    super.key,
  });

  final String imageUrl;
  final int? memCacheWidth;
  final int? memCacheHeight;
  final WidgetBuilder? errorBuilder;
  final BoxFit fit;
  final Alignment alignment;
  final FilterQuality filterQuality;

  @override
  State<ScrollAwareAnimatedBanner> createState() =>
      _ScrollAwareAnimatedBannerState();
}

class _ScrollAwareAnimatedBannerState extends State<ScrollAwareAnimatedBanner> {
  static const Duration _reattachDebounce = Duration(milliseconds: 120);

  late final ImageStreamListener _listener = ImageStreamListener(
    _onImage,
    onError: _onError,
  );

  ImageStream? _imageStream;
  ImageInfo? _imageInfo;
  bool _listening = false;
  bool _firstFrameOnly = false;
  bool _failed = false;

  ValueNotifier<bool>? _scrollingNotifier;
  bool _isScrolling = false;
  bool _reduceMotion = false;
  bool _tickersEnabled = true;
  bool _dependenciesReady = false;
  Timer? _reattachTimer;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _dependenciesReady = true;
    final notifier = Scrollable.maybeOf(context)?.position.isScrollingNotifier;
    if (!identical(notifier, _scrollingNotifier)) {
      _scrollingNotifier?.removeListener(_onScrollingChanged);
      _scrollingNotifier = notifier;
      _scrollingNotifier?.addListener(_onScrollingChanged);
      _isScrolling = notifier?.value ?? false;
    }
    _reduceMotion = shouldReduceMotion(context);
    _tickersEnabled = TickerMode.valuesOf(context).enabled;
    _syncAttachment();
  }

  @override
  void didUpdateWidget(covariant ScrollAwareAnimatedBanner oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.imageUrl != widget.imageUrl ||
        oldWidget.memCacheWidth != widget.memCacheWidth ||
        oldWidget.memCacheHeight != widget.memCacheHeight) {
      _detach();
      _imageStream = null;
      _imageInfo?.dispose();
      _imageInfo = null;
      _failed = false;
      _syncAttachment();
    }
  }

  @override
  void dispose() {
    _reattachTimer?.cancel();
    _reattachTimer = null;
    _scrollingNotifier?.removeListener(_onScrollingChanged);
    _scrollingNotifier = null;
    _detach();
    _imageStream = null;
    _imageInfo?.dispose();
    _imageInfo = null;
    super.dispose();
  }

  void _onScrollingChanged() {
    if (!mounted) return;
    final scrolling = _scrollingNotifier?.value ?? false;
    if (scrolling == _isScrolling) return;
    _isScrolling = scrolling;
    _syncAttachment();
  }

  void _syncAttachment() {
    if (!_dependenciesReady || !mounted) return;
    _reattachTimer?.cancel();
    _reattachTimer = null;
    if (_isScrolling) {
      if (_imageInfo != null) {
        // Freeze on the current frame: detach immediately, keep the image alive.
        _firstFrameOnly = false;
        _detach();
      } else if (Scrollable.recommendDeferredLoadingForContext(context) &&
          !_isInMemoryCache()) {
        // Not in memory yet and the scroll view wants deferred loading: do
        // not resolve or attach until scrolling stops.
        _firstFrameOnly = false;
        _detach();
      } else {
        // Grab the first frame, then detach from onImage while still scrolling.
        _firstFrameOnly = true;
        _attach();
      }
    } else if (_tickersEnabled && !_reduceMotion) {
      _firstFrameOnly = false;
      if (_listening) return;
      if (_imageInfo != null) {
        // Reattaching after a scroll freeze: debounce so fast scroll bursts
        // do not trigger a decode.
        _reattachTimer = Timer(_reattachDebounce, () {
          _reattachTimer = null;
          if (mounted) _attach();
        });
      } else {
        _attach();
      }
    } else {
      // Reduced motion or tickers muted: keep the first frame only.
      _firstFrameOnly = true;
      if (_imageInfo != null) {
        _detach();
      } else {
        _attach();
      }
    }
  }

  void _attach() {
    if (_listening || !mounted) return;
    _resolveStream();
    // Set before addListener: a cached image calls _onImage synchronously, and
    // its first-frame-only _detach() must see the listener as attached.
    _listening = true;
    _imageStream!.addListener(_listener);
  }

  void _detach() {
    if (!_listening) return;
    _imageStream?.removeListener(_listener);
    _listening = false;
  }

  ImageProvider<Object> get _provider => ResizeImage.resizeIfNeeded(
        widget.memCacheWidth,
        widget.memCacheHeight,
        CachedNetworkImageProvider(widget.imageUrl),
      );

  /// Whether the image can be shown without a download, so fast flings do not
  /// have to leave a gap. The key future completes synchronously here.
  bool _isInMemoryCache() {
    var cached = false;
    _provider
        .obtainKey(createLocalImageConfiguration(context))
        .then<void>((key) {
      cached = PaintingBinding.instance.imageCache.containsKey(key);
    });
    return cached;
  }

  void _resolveStream() {
    _imageStream = _provider.resolve(createLocalImageConfiguration(context));
  }

  void _onImage(ImageInfo info, bool synchronousCall) {
    if (!mounted) {
      info.dispose();
      return;
    }
    _imageInfo?.dispose();
    _imageInfo = info;
    _failed = false;
    if (_firstFrameOnly) {
      _detach();
    }
    setState(() {});
  }

  void _onError(Object error, StackTrace? stack) {
    if (!mounted || widget.errorBuilder == null || _imageInfo != null) return;
    setState(() => _failed = true);
  }

  @override
  Widget build(BuildContext context) {
    final info = _imageInfo;
    if (info == null) {
      if (_failed) return widget.errorBuilder!(context);
      return const SizedBox.shrink();
    }
    return RawImage(
      image: info.image,
      scale: info.scale,
      fit: widget.fit,
      alignment: widget.alignment,
      filterQuality: widget.filterQuality,
    );
  }
}
