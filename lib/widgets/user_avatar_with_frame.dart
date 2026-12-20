import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:http/http.dart' as http;
import 'package:lottie/lottie.dart';
import 'package:flutter_svga/flutter_svga.dart';
import '../config/api_config.dart';
import '../utils/motion_prefs.dart';

final ValueNotifier<String> equippedAdminFrameNotifier = ValueNotifier<String>('none');

/// Bounded LRU cache for decoded base64 avatar bytes so build() never re-decodes synchronously.
final Map<String, Uint8List> _decodedDataAvatarCache = <String, Uint8List>{};
const int _maxDecodedDataAvatarEntries = 24;

Uint8List? _getOrDecodeDataAvatar(String dataUrl) {
  final existing = _decodedDataAvatarCache.remove(dataUrl);
  if (existing != null) {
    _decodedDataAvatarCache[dataUrl] = existing;
    return existing;
  }
  try {
    final commaIdx = dataUrl.indexOf(',');
    final b64Str = commaIdx != -1 ? dataUrl.substring(commaIdx + 1) : dataUrl;
    final bytes = base64Decode(b64Str);
    if (bytes.isEmpty) return null;
    if (_decodedDataAvatarCache.length >= _maxDecodedDataAvatarEntries) {
      _decodedDataAvatarCache.remove(_decodedDataAvatarCache.keys.first);
    }
    _decodedDataAvatarCache[dataUrl] = bytes;
    return bytes;
  } catch (_) {
    return null;
  }
}

class UserAvatarWithFrame extends StatelessWidget {
  const UserAvatarWithFrame({
    super.key,
    required this.avatarUrl,
    this.radius = 40.0,
    this.framePath,
    this.avatarFrame,
    this.isAdmin = false,
    this.isCurrentUser = false,
    this.initials = '',
    this.onTap,
    this.preserveLayoutFootprint = true,
    this.storyRingGradient,
    this.border,
  });

  final String avatarUrl;
  final double radius;
  final String? framePath;
  final String? avatarFrame;
  final bool isAdmin;
  final bool isCurrentUser;
  final String initials;
  final VoidCallback? onTap;
  final bool preserveLayoutFootprint;
  final Gradient? storyRingGradient;
  final Border? border;

  @override
  Widget build(BuildContext context) {
    final cleanUrl = avatarUrl.trim();
    final size = radius * 2;
    final hasStoryRing = storyRingGradient != null;
    final borderWidth = border != null ? border!.top.width : 0.0;
    final innerRadius = hasStoryRing
        ? math.max(1.0, radius - 3.5.r)
        : (border != null ? math.max(1.0, radius - borderWidth) : radius);

    Widget avatarChild;
    if (cleanUrl.isEmpty) {
      avatarChild = CircleAvatar(
        radius: innerRadius,
        backgroundColor: const Color(0xFFE5E7EB),
        child: Text(
          initials,
          style: TextStyle(
            fontWeight: FontWeight.w800,
            color: const Color(0xFF111827),
            fontSize: math.max(1.0, (innerRadius * 0.7).sp),
          ),
        ),
      );
    } else if (cleanUrl.startsWith('data:')) {
      final memoryBytes = _getOrDecodeDataAvatar(cleanUrl);
      final cachePx = (innerRadius * 3.0).round().clamp(48, 250);

      if (memoryBytes != null && memoryBytes.isNotEmpty) {
        avatarChild = CircleAvatar(
          radius: innerRadius,
          backgroundColor: const Color(0xFFE5E7EB),
          backgroundImage: ResizeImage.resizeIfNeeded(
            cachePx,
            cachePx,
            MemoryImage(memoryBytes),
          ),
        );
      } else {
        avatarChild = CircleAvatar(
          radius: innerRadius,
          backgroundColor: const Color(0xFFE5E7EB),
          child: Text(
            initials,
            style: TextStyle(
              fontWeight: FontWeight.w800,
              color: const Color(0xFF111827),
              fontSize: math.max(1.0, (innerRadius * 0.7).sp),
            ),
          ),
        );
      }
    } else {
      final lowerUrl = cleanUrl.toLowerCase();
      final isAnim = lowerUrl.endsWith('.gif') ||
          lowerUrl.contains('.gif') ||
          lowerUrl.contains('animated');
      final cachePx = (innerRadius * 3.0).round().clamp(48, 250);
      final animCachePx = cachePx.clamp(48, 160);
      avatarChild = CachedNetworkImage(
        imageUrl: ApiConfig.assetUrl(cleanUrl),
        memCacheWidth: isAnim ? animCachePx : cachePx,
        memCacheHeight: isAnim ? animCachePx : cachePx,
        maxWidthDiskCache: isAnim ? null : 300,
        maxHeightDiskCache: isAnim ? null : 300,
        fadeInDuration: Duration.zero,
        fadeOutDuration: Duration.zero,
        imageBuilder: (context, imageProvider) => CircleAvatar(
          radius: innerRadius,
          backgroundColor: const Color(0xFFE5E7EB),
          backgroundImage: imageProvider,
        ),
        placeholder: (context, url) => CircleAvatar(
          radius: innerRadius,
          backgroundColor: const Color(0xFFF3F4F6),
        ),
        errorWidget: (context, url, error) => CircleAvatar(
          radius: innerRadius,
          backgroundColor: const Color(0xFFE5E7EB),
          child: Text(
            initials,
            style: TextStyle(
              fontWeight: FontWeight.w800,
              color: const Color(0xFF111827),
              fontSize: math.max(1.0, (innerRadius * 0.7).sp),
            ),
          ),
        ),
      );
    }

    final String? explicitFrame = (avatarFrame?.trim().isNotEmpty == true ? avatarFrame : framePath);

    if (!isCurrentUser || explicitFrame != null) {
      return _buildFrameContent(
        context: context,
        avatarChild: avatarChild,
        rawFrame: explicitFrame,
        size: size,
        hasStoryRing: hasStoryRing,
      );
    }

    return ValueListenableBuilder<String>(
      valueListenable: equippedAdminFrameNotifier,
      builder: (context, globalEquippedFrame, _) {
        final cleanGlobal = globalEquippedFrame.trim();
        final rawFrame = (cleanGlobal.isNotEmpty && cleanGlobal != 'none') ? cleanGlobal : null;
        return _buildFrameContent(
          context: context,
          avatarChild: avatarChild,
          rawFrame: rawFrame,
          size: size,
          hasStoryRing: hasStoryRing,
        );
      },
    );
  }

  Widget _buildFrameContent({
    required BuildContext context,
    required Widget avatarChild,
    required String? rawFrame,
    required double size,
    required bool hasStoryRing,
  }) {
    final cleanRaw = (rawFrame == 'none' || rawFrame == null) ? null : rawFrame.trim();
    final effectiveFrame = cleanRaw != null ? ApiConfig.frameUrl(cleanRaw) : null;
    final hasFrame = effectiveFrame != null && effectiveFrame.isNotEmpty;
    final pathLower = (effectiveFrame ?? '').toLowerCase();

    final isRemote = pathLower.startsWith('http://') || pathLower.startsWith('https://');
    final isLottie = pathLower.endsWith('.json') || pathLower.contains('.json?');
    final isSvga = pathLower.endsWith('.svga') || pathLower.contains('.svga?');
    final isWingFrame = pathLower.contains('wing_frame');
    final isTestFrame = pathLower.contains('test_frame');
    final isNeonFrame = pathLower.contains('neon.json') ||
        pathLower.contains('neon_frame') ||
        pathLower.contains('/neon');
    final isSpringFrame = pathLower.contains('spring_blossom_frame');
    final isBeachFrame =
        pathLower.contains('beach-frame') || pathLower.contains('beach_frame');
    final isKawaiiFrame =
        pathLower.contains('kawaii2') || pathLower.contains('kawaii');
    final isOrnaFrame =
        pathLower.contains('orna');
    final isPurpleFrame =
        pathLower.contains('purpleav') || pathLower.contains('purple_av');
    final isHeartFrame =
        pathLower.contains('heart');
    final isPotionFrame =
        pathLower.contains('potion') || pathLower.contains('magical_potion');
    final isAvatarDecoration = pathLower.contains('avatar-decorations');

    final double frameSize;
    if (isWingFrame) {
      frameSize = size * 1.85;
    } else if (isTestFrame) {
      frameSize = size * 1.48;
    } else if (isNeonFrame) {
      frameSize = size * 1.70;
    } else if (isBeachFrame || isKawaiiFrame || isOrnaFrame) {
      frameSize = size * 1.50;
    } else if (isPotionFrame) {
      frameSize = size * 1.42;
    } else if (isHeartFrame) {
      frameSize = size * 1.46;
    } else if (isSpringFrame) {
      frameSize = size * 1.35;
    } else if (isPurpleFrame) {
      frameSize = size * 1.38;
    } else if (isSvga) {
      frameSize = size * 1.50;
    } else if (isAvatarDecoration) {
      frameSize = size * 1.20;
    } else {
      frameSize = size * 1.30;
    }

    final double xOffset = isBeachFrame ? (10.0 / 480.0) * frameSize : 0.0;
    final double yOffset = isBeachFrame ? (12.5 / 480.0) * frameSize : 0.0;

    final double effectiveWidth = (hasFrame && !preserveLayoutFootprint) ? frameSize : size;
    final double effectiveHeight = (hasFrame && !preserveLayoutFootprint) ? frameSize : size;

    Widget effectiveAvatar = avatarChild;
    if (hasStoryRing) {
      effectiveAvatar = Container(
        width: size,
        height: size,
        padding: EdgeInsets.all(2.0.r),
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: storyRingGradient,
        ),
        child: Container(
          padding: EdgeInsets.all(1.5.r),
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surface,
            shape: BoxShape.circle,
          ),
          child: ClipOval(
            child: avatarChild,
          ),
        ),
      );
    } else if (border != null) {
      effectiveAvatar = Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: border,
        ),
        alignment: Alignment.center,
        child: ClipOval(
          child: avatarChild,
        ),
      );
    }

    final isAnimatedImageFrame =
        pathLower.contains('.webp') || pathLower.contains('.gif');
    final widgetStack = SizedBox(
      width: effectiveWidth,
      height: effectiveHeight,
      child: Stack(
        alignment: Alignment.center,
        clipBehavior: Clip.none,
        children: [
          effectiveAvatar,
          if (hasFrame)
            Positioned(
              left: (effectiveWidth - frameSize) / 2 + xOffset,
              top: (effectiveHeight - frameSize) / 2 + yOffset,
              width: frameSize,
              height: frameSize,
              child: IgnorePointer(
                child: RepaintBoundary(
                  child: isLottie
                      ? _LottieFrameOverlay(
                          framePath: effectiveFrame,
                          frameSize: frameSize,
                        )
                      : isSvga
                          ? _SvgaFrameOverlay(
                              framePath: effectiveFrame,
                              frameSize: frameSize,
                            )
                          : isRemote
                              ? CachedNetworkImage(
                                  imageUrl: effectiveFrame,
                                  width: frameSize,
                                  height: frameSize,
                                  fadeInDuration: Duration.zero,
                                  fadeOutDuration: Duration.zero,
                                  memCacheWidth: isAnimatedImageFrame
                                      ? (frameSize * 2.0).round().clamp(80, 180)
                                      : (frameSize * 2.5).round().clamp(100, 320),
                                  memCacheHeight: isAnimatedImageFrame
                                      ? (frameSize * 2.0).round().clamp(80, 180)
                                      : (frameSize * 2.5).round().clamp(100, 320),
                                  maxWidthDiskCache: isAnimatedImageFrame ? null : 400,
                                  maxHeightDiskCache: isAnimatedImageFrame ? null : 400,
                                  fit: BoxFit.contain,
                                  errorWidget: (context, error, stackTrace) =>
                                      const SizedBox.shrink(),
                                )
                              : Image.asset(
                                  effectiveFrame,
                                  width: frameSize,
                                  height: frameSize,
                                  cacheWidth: isAnimatedImageFrame
                                      ? null
                                      : (frameSize * 2.5).round().clamp(100, 320),
                                  cacheHeight: isAnimatedImageFrame
                                      ? null
                                      : (frameSize * 2.5).round().clamp(100, 320),
                                  fit: BoxFit.contain,
                                  errorBuilder: (context, error, stackTrace) =>
                                      const SizedBox.shrink(),
                                ),
                ),
              ),
            ),
        ],
      ),
    );

    if (onTap != null) {
      return GestureDetector(
        onTap: onTap,
        child: widgetStack,
      );
    }

    return widgetStack;
  }
}

class _LottieFrameOverlay extends StatefulWidget {
  const _LottieFrameOverlay({
    required this.framePath,
    required this.frameSize,
  });

  final String framePath;
  final double frameSize;

  @override
  State<_LottieFrameOverlay> createState() => _LottieFrameOverlayState();
}

class _LottieFrameOverlayState extends State<_LottieFrameOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  bool _loaded = false;
  bool _reduceMotion = false;
  bool _dependenciesReady = false;
  ValueNotifier<bool>? _scrollingNotifier;
  bool _isScrolling = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _dependenciesReady = true;
    final nextReduce = shouldReduceMotion(context);
    final notifier = Scrollable.maybeOf(context)?.position.isScrollingNotifier;
    final notifierChanged = !identical(notifier, _scrollingNotifier);
    if (notifierChanged) {
      _scrollingNotifier?.removeListener(_onScrollingChanged);
      _scrollingNotifier = notifier;
      _scrollingNotifier?.addListener(_onScrollingChanged);
      _isScrolling = _scrollingNotifier?.value ?? false;
    }
    final reduceChanged = nextReduce != _reduceMotion;
    if (reduceChanged) {
      _reduceMotion = nextReduce;
    }
    if (notifierChanged || reduceChanged) {
      _syncPlayback();
    }
  }

  void _onScrollingChanged() {
    if (!mounted) return;
    final scrolling = _scrollingNotifier?.value ?? false;
    if (scrolling == _isScrolling) return;
    _isScrolling = scrolling;
    _syncPlayback();
  }

  // TickerMode.valuesOf registers an inherited dependency, so it is only
  // consulted after didChangeDependencies; during initState tickers are
  // not muted yet.
  bool get _tickersEnabled =>
      !_dependenciesReady || TickerMode.valuesOf(context).enabled;

  @override
  void didUpdateWidget(covariant _LottieFrameOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.framePath != widget.framePath) {
      _loaded = false;
      _controller.stop();
      _controller.reset();
    }
  }

  @override
  void dispose() {
    _scrollingNotifier?.removeListener(_onScrollingChanged);
    _scrollingNotifier = null;
    _controller.dispose();
    super.dispose();
  }

  void _syncPlayback() {
    if (!_loaded) return;
    final pathLower = widget.framePath.toLowerCase();
    final isWing = pathLower.contains('wing_frame');
    if (_reduceMotion) {
      _controller.stop();
      _controller.value = isWing ? 0.5 : 0.0;
    } else if (_isScrolling) {
      // Freeze on the current frame while the feed is scrolling.
      if (_controller.isAnimating) {
        _controller.stop(canceled: false);
      }
    } else if (_tickersEnabled && !_controller.isAnimating) {
      if (isWing) {
        // Wing frame skips initial circle morph state and continuously loops expanded wings segment
        _controller.repeat(min: 0.35, max: 1.0);
      } else {
        // Full uncut animation loop for standard Lottie frames
        _controller.repeat();
      }
    }
  }

  void _onLoaded(LottieComposition composition) {
    if (!mounted) return;
    _loaded = true;
    _controller.duration = composition.duration;
    _syncPlayback();
  }

  @override
  Widget build(BuildContext context) {
    final isRemote = widget.framePath.startsWith('http://') ||
        widget.framePath.startsWith('https://');

    return isRemote
        ? RepaintBoundary(
            child: Lottie.network(
              widget.framePath,
              width: widget.frameSize,
              height: widget.frameSize,
              fit: BoxFit.contain,
              controller: _controller,
              frameRate: const FrameRate(30),
              renderCache: RenderCache.raster,
              onLoaded: _onLoaded,
              errorBuilder: (context, error, stackTrace) => const SizedBox.shrink(),
            ),
          )
        : RepaintBoundary(
            child: Lottie.asset(
              widget.framePath,
              width: widget.frameSize,
              height: widget.frameSize,
              fit: BoxFit.contain,
              controller: _controller,
              frameRate: const FrameRate(30),
              renderCache: RenderCache.raster,
              onLoaded: _onLoaded,
              errorBuilder: (context, error, stackTrace) => const SizedBox.shrink(),
            ),
          );
  }
}

/// Bounded reference-counted LRU in-memory cache for parsed SVGA animation entities.
/// Prevents redundant zip decompression/protobuf parsing while bounding GPU texture memory.
class _SvgaCacheManager {
  static const int _maxEntries = 8;
  static final Map<String, MovieEntity> _cache = {};
  static final Map<String, int> _refCounts = {};
  static final Map<String, Future<MovieEntity?>> _inFlight = {};

  static MovieEntity? get(String path) {
    final entity = _cache.remove(path);
    if (entity != null) {
      _cache[path] = entity; // mark most-recently-used
    }
    return entity;
  }

  static void acquire(String path) {
    _refCounts[path] = (_refCounts[path] ?? 0) + 1;
  }

  static void release(String path) {
    final count = (_refCounts[path] ?? 0) - 1;
    if (count <= 0) {
      _refCounts.remove(path);
      _evictIfNeeded();
    } else {
      _refCounts[path] = count;
    }
  }

  static void put(String path, MovieEntity entity) {
    // Keep autorelease = false so individual controller disposal does not free shared textures.
    entity.autorelease = false;
    final previous = _cache.remove(path);
    if (previous != null && !identical(previous, entity) && (_refCounts[path] ?? 0) <= 0) {
      try {
        previous.dispose();
      } catch (_) {}
    }
    _cache[path] = entity;
    _evictIfNeeded();
  }

  static void _evictIfNeeded() {
    if (_cache.length <= _maxEntries) return;
    final keys = _cache.keys.toList(growable: false);
    for (final key in keys) {
      if (_cache.length <= _maxEntries) break;
      if ((_refCounts[key] ?? 0) > 0) continue;
      final evicted = _cache.remove(key);
      if (evicted != null) {
        try {
          evicted.dispose();
        } catch (_) {}
      }
    }
  }
}

class _SvgaFrameOverlay extends StatefulWidget {
  const _SvgaFrameOverlay({
    required this.framePath,
    required this.frameSize,
  });

  final String framePath;
  final double frameSize;

  @override
  State<_SvgaFrameOverlay> createState() => _SvgaFrameOverlayState();
}

class _SvgaFrameOverlayState extends State<_SvgaFrameOverlay>
    with SingleTickerProviderStateMixin {
  SVGAAnimationController? _controller;
  String? _loadedPath;
  String? _acquiredPath;
  bool _reduceMotion = false;
  bool _dependenciesReady = false;
  ValueNotifier<bool>? _scrollingNotifier;
  bool _isScrolling = false;

  @override
  void initState() {
    super.initState();
    _controller = SVGAAnimationController(vsync: this);
    _loadSvga(fromInitState: true);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _dependenciesReady = true;
    final nextReduce = shouldReduceMotion(context);
    final notifier = Scrollable.maybeOf(context)?.position.isScrollingNotifier;
    final notifierChanged = !identical(notifier, _scrollingNotifier);
    if (notifierChanged) {
      _scrollingNotifier?.removeListener(_onScrollingChanged);
      _scrollingNotifier = notifier;
      _scrollingNotifier?.addListener(_onScrollingChanged);
      _isScrolling = _scrollingNotifier?.value ?? false;
    }
    final reduceChanged = nextReduce != _reduceMotion;
    if (reduceChanged) {
      _reduceMotion = nextReduce;
    }
    if (notifierChanged || reduceChanged) {
      _syncSvgaPlayback();
    }
  }

  void _onScrollingChanged() {
    if (!mounted) return;
    final scrolling = _scrollingNotifier?.value ?? false;
    if (scrolling == _isScrolling) return;
    _isScrolling = scrolling;
    _syncSvgaPlayback();
  }

  // TickerMode.valuesOf registers an inherited dependency, so it is only
  // consulted after didChangeDependencies; during initState tickers are
  // not muted yet.
  bool get _tickersEnabled =>
      !_dependenciesReady || TickerMode.valuesOf(context).enabled;

  void _syncSvgaPlayback() {
    final controller = _controller;
    if (controller == null || controller.videoItem == null) return;
    if (_reduceMotion) {
      controller.stop();
      controller.value = 0.0;
    } else if (_isScrolling) {
      // Freeze on the current frame while the feed is scrolling.
      if (controller.isAnimating) {
        controller.stop(canceled: false);
      }
    } else if (_tickersEnabled && !controller.isAnimating) {
      controller.repeat();
    }
  }

  @override
  void didUpdateWidget(covariant _SvgaFrameOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.framePath != widget.framePath) {
      _detachCurrentItem();
      _loadSvga();
    }
  }

  void _attachItem(String path, MovieEntity videoItem) {
    if (_acquiredPath != path) {
      if (_acquiredPath != null) {
        _SvgaCacheManager.release(_acquiredPath!);
      }
      _SvgaCacheManager.acquire(path);
      _acquiredPath = path;
    }
    _controller?.videoItem = videoItem;
    _syncSvgaPlayback();
  }

  void _detachCurrentItem() {
    _controller?.stop();
    _controller?.videoItem = null;
    if (_acquiredPath != null) {
      final prev = _acquiredPath!;
      _acquiredPath = null;
      _SvgaCacheManager.release(prev);
    }
  }

  Future<void> _loadSvga({bool fromInitState = false}) async {
    final targetPath = widget.framePath;
    _loadedPath = targetPath;

    // 1. Instant check from static in-memory cache (0ms)
    final cached = _SvgaCacheManager.get(targetPath);
    if (cached != null) {
      if (mounted && _loadedPath == targetPath) {
        if (fromInitState) {
          _attachItem(targetPath, cached);
        } else {
          setState(() {
            _attachItem(targetPath, cached);
          });
        }
      }
      return;
    }

    // 2. If already loading, wait for existing future to prevent duplicate decodes
    if (_SvgaCacheManager._inFlight.containsKey(targetPath)) {
      try {
        final videoItem = await _SvgaCacheManager._inFlight[targetPath];
        if (videoItem != null && mounted && _loadedPath == targetPath) {
          setState(() {
            _attachItem(targetPath, videoItem);
          });
        }
      } catch (_) {}
      return;
    }

    final completer = Completer<MovieEntity?>();
    _SvgaCacheManager._inFlight[targetPath] = completer.future;

    try {
      final isRemote = targetPath.startsWith('http://') ||
          targetPath.startsWith('https://');

      Uint8List? bytes;
      if (isRemote) {
        try {
          final file = await DefaultCacheManager().getSingleFile(targetPath);
          bytes = await file.readAsBytes();
        } catch (_) {
          try {
            final res = await http
                .get(Uri.parse(targetPath))
                .timeout(const Duration(seconds: 10));
            if (res.statusCode == 200) bytes = res.bodyBytes;
          } catch (_) {}
        }
      } else {
        try {
          final byteData = await rootBundle.load(targetPath);
          bytes = byteData.buffer
              .asUint8List(byteData.offsetInBytes, byteData.lengthInBytes);
        } catch (_) {
          // If local asset is not yet in bundle (e.g. newly added and user only hot-restarted),
          // fallback gracefully to CDN URL
          final fileName = targetPath.split('/').last;
          try {
            final cdnUrl = 'https://media.katsklub.co.uk/frames/$fileName';
            final file = await DefaultCacheManager().getSingleFile(cdnUrl);
            bytes = await file.readAsBytes();
          } catch (_) {
            try {
              final res = await http
                  .get(Uri.parse(
                      'https://media.katsklub.co.uk/frames/$fileName?t=${DateTime.now().millisecondsSinceEpoch}'))
                  .timeout(const Duration(seconds: 10));
              if (res.statusCode == 200) bytes = res.bodyBytes;
            } catch (_) {}
          }
        }
      }

      if (bytes == null || bytes.isEmpty) {
        completer.complete(null);
        return;
      }

      MovieEntity videoItem;
      try {
        videoItem = await SVGAParser.shared.decodeFromBuffer(bytes);
      } catch (decodeErr) {
        debugPrint(
            'SVGA decode error for $targetPath: $decodeErr. Attempting fresh recovery...');
        if (isRemote) {
          try {
            await DefaultCacheManager().removeFile(targetPath);
          } catch (_) {}
          final fileName = targetPath.split('/').last;
          try {
            final byteData = await rootBundle.load('assets/frames/$fileName');
            bytes = byteData.buffer
                .asUint8List(byteData.offsetInBytes, byteData.lengthInBytes);
            videoItem = await SVGAParser.shared.decodeFromBuffer(bytes);
          } catch (_) {
            final freshRes = await http
                .get(Uri.parse(
                    '$targetPath?t=${DateTime.now().millisecondsSinceEpoch}'))
                .timeout(const Duration(seconds: 10));
            if (freshRes.statusCode != 200 || freshRes.bodyBytes.isEmpty) {
              throw Exception('HTTP ${freshRes.statusCode}');
            }
            bytes = freshRes.bodyBytes;
            videoItem = await SVGAParser.shared.decodeFromBuffer(bytes);
          }
        } else {
          final fileName = targetPath.split('/').last;
          final freshRes = await http
              .get(Uri.parse(
                  'https://media.katsklub.co.uk/frames/$fileName?t=${DateTime.now().millisecondsSinceEpoch}'))
              .timeout(const Duration(seconds: 10));
          if (freshRes.statusCode != 200 || freshRes.bodyBytes.isEmpty) {
            throw Exception('HTTP ${freshRes.statusCode}');
          }
          bytes = freshRes.bodyBytes;
          videoItem = await SVGAParser.shared.decodeFromBuffer(bytes);
        }
      }

      // Explicitly hide stray or unclipped layers from SVGA
      videoItem.dynamicItem.setHidden(true, 'shim');
      videoItem.dynamicItem.setHidden(true, 'glint');
      videoItem.dynamicItem.setHidden(true, 'spark');

      _SvgaCacheManager.put(targetPath, videoItem);
      completer.complete(videoItem);

      if (mounted && _loadedPath == targetPath) {
        setState(() {
          _attachItem(targetPath, videoItem);
        });
      }
    } catch (e) {
      debugPrint('Error loading SVGA frame $targetPath: $e');
      if (!completer.isCompleted) {
        completer.complete(null);
      }
    } finally {
      _SvgaCacheManager._inFlight.remove(targetPath);
    }
  }

  @override
  void dispose() {
    _scrollingNotifier?.removeListener(_onScrollingChanged);
    _scrollingNotifier = null;
    _detachCurrentItem();
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_controller?.videoItem == null) {
      return SizedBox(
        width: widget.frameSize,
        height: widget.frameSize,
      );
    }
    return SizedBox(
      width: widget.frameSize,
      height: widget.frameSize,
      child: SVGAImage(
        _controller!,
        fit: BoxFit.contain,
        allowDrawingOverflow: false,
        clearsAfterStop: false,
      ),
    );
  }
}
