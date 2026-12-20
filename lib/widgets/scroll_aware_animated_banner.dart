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
    this.memCacheHeight,
    this.fit = BoxFit.contain,
    this.alignment = Alignment.topRight,
    this.filterQuality = FilterQuality.low,
    super.key,
  });

  final String imageUrl;
  final int? memCacheHeight;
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
        oldWidget.memCacheHeight != widget.memCacheHeight) {
      _detach();
      _imageStream = null;
      _imageInfo?.dispose();
      _imageInfo = null;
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
      } else if (Scrollable.recommendDeferredLoadingForContext(context)) {
        // No frame yet and the scroll view wants deferred loading: do not
        // resolve or attach until scrolling stops.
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
    _imageStream!.addListener(_listener);
    _listening = true;
  }

  void _detach() {
    if (!_listening) return;
    _imageStream?.removeListener(_listener);
    _listening = false;
  }

  void _resolveStream() {
    final provider = ResizeImage.resizeIfNeeded(
      null,
      widget.memCacheHeight,
      CachedNetworkImageProvider(widget.imageUrl),
    );
    _imageStream = provider.resolve(createLocalImageConfiguration(context));
  }

  void _onImage(ImageInfo info, bool synchronousCall) {
    if (!mounted) {
      info.dispose();
      return;
    }
    _imageInfo?.dispose();
    _imageInfo = info;
    if (_firstFrameOnly) {
      _detach();
    }
    setState(() {});
  }

  void _onError(Object error, StackTrace? stack) {}

  @override
  Widget build(BuildContext context) {
    final info = _imageInfo;
    if (info == null) {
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
