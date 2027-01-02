import 'dart:async';
import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:video_player/video_player.dart';
import 'package:visibility_detector/visibility_detector.dart';

import '../config/api_config.dart';
import '../services/profile_media_cache.dart';
import '../utils/animated_image_utils.dart';

/// Unified profile cover renderer supporting:
/// 1. Static cover photos (JPEG/PNG/WebP)
/// 2. Animated cover photos (GIF / animated WebP)
/// 3. Live Wallpaper looping silent videos (MP4 / MOV / WebM) — network or local file preview
class ProfileCoverMedia extends StatelessWidget {
  const ProfileCoverMedia({
    super.key,
    this.coverUrl,
    this.localVideoPath,
    this.previewBytes,
    this.fit = BoxFit.cover,
    this.width,
    this.height,
    this.placeholder,
    this.errorWidget,
  });

  final String? coverUrl;
  final String? localVideoPath;
  final Uint8List? previewBytes;
  final BoxFit fit;
  final double? width;
  final double? height;
  final Widget? placeholder;
  final Widget? errorWidget;

  @override
  Widget build(BuildContext context) {
    final fallback = placeholder ?? _defaultPlaceholder(context);

    // 1. Local video preview (e.g. Edit Profile before saving)
    final trimmedLocalVideo = localVideoPath?.trim() ?? '';
    if (trimmedLocalVideo.isNotEmpty && !kIsWeb) {
      return _LiveCoverVideoView(
        localFilePath: trimmedLocalVideo,
        fit: fit,
        width: width,
        height: height,
        placeholder: fallback,
      );
    }

    // 2. Local image bytes preview (e.g. Edit Profile static or GIF before saving)
    if (previewBytes != null && previewBytes!.isNotEmpty) {
      return Image.memory(
        previewBytes!,
        fit: fit,
        width: width,
        height: height,
        gaplessPlayback: true,
        errorBuilder: (_, __, ___) => errorWidget ?? fallback,
      );
    }

    final trimmedUrl = coverUrl?.trim() ?? '';
    if (trimmedUrl.isEmpty) {
      return fallback;
    }

    final resolvedUrl = ApiConfig.assetUrl(trimmedUrl);

    // 3. Remote Live Wallpaper video
    if (isVideoCoverUrl(trimmedUrl)) {
      return _LiveCoverVideoView(
        networkUrl: resolvedUrl,
        fit: fit,
        width: width,
        height: height,
        placeholder: fallback,
      );
    }

    // 4. Remote static image or GIF / animated WebP
    final lower = trimmedUrl.toLowerCase();
    final isAnimated = lower.contains('.gif') || lower.contains('.webp');
    return CachedNetworkImage(
      imageUrl: resolvedUrl,
      fit: fit,
      width: width,
      height: height,
      memCacheWidth: isAnimated ? null : 1080,
      placeholder: (_, __) => fallback,
      errorWidget: (_, __, ___) => errorWidget ?? fallback,
    );
  }

  Widget _defaultPlaceholder(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: isDark
              ? const [Color(0xFF1E1F28), Color(0xFF14151C)]
              : const [Color(0xFFE2E6EC), Color(0xFFEDF0F5)],
        ),
      ),
    );
  }
}

class _LiveCoverVideoView extends StatefulWidget {
  const _LiveCoverVideoView({
    this.networkUrl,
    this.localFilePath,
    required this.fit,
    this.width,
    this.height,
    required this.placeholder,
  });

  final String? networkUrl;
  final String? localFilePath;
  final BoxFit fit;
  final double? width;
  final double? height;
  final Widget placeholder;

  @override
  State<_LiveCoverVideoView> createState() => _LiveCoverVideoViewState();
}

class _LiveCoverVideoViewState extends State<_LiveCoverVideoView>
    with WidgetsBindingObserver {
  VideoPlayerController? _controller;
  bool _isInitialized = false;
  bool _hasError = false;
  bool _isVisible = true;
  bool _playbackEnabled = true;
  bool _isAppResumed = true;
  int _initGeneration = 0;

  String get _sourceKey =>
      widget.localFilePath?.isNotEmpty == true
          ? 'file:${widget.localFilePath}'
          : 'net:${widget.networkUrl ?? ''}';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _initPlayer();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _playbackEnabled = TickerMode.valuesOf(context).enabled;
    _syncPlayback();
  }

  @override
  void didUpdateWidget(covariant _LiveCoverVideoView oldWidget) {
    super.didUpdateWidget(oldWidget);
    final oldKey = oldWidget.localFilePath?.isNotEmpty == true
        ? 'file:${oldWidget.localFilePath}'
        : 'net:${oldWidget.networkUrl ?? ''}';
    if (oldKey != _sourceKey) {
      _initPlayer();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _isAppResumed = state == AppLifecycleState.resumed;
    _syncPlayback();
  }

  Future<void> _initPlayer({bool useSaved = true}) async {
    final gen = ++_initGeneration;
    final old = _controller;
    _controller = null;
    if (mounted) {
      setState(() {
        _isInitialized = false;
        _hasError = false;
      });
    }
    if (old != null) {
      old.dispose();
    }

    final networkUrl = widget.networkUrl ?? '';
    final saved = networkUrl.isEmpty || !useSaved
        ? null
        : await ProfileMediaCache.savedVideo(networkUrl);
    if (!mounted || gen != _initGeneration) return;

    final VideoPlayerController ctrl;
    final options = VideoPlayerOptions(mixWithOthers: true);
    if (widget.localFilePath != null && widget.localFilePath!.isNotEmpty) {
      ctrl = VideoPlayerController.file(
        File(widget.localFilePath!),
        videoPlayerOptions: options,
      );
    } else if (saved != null) {
      ctrl = VideoPlayerController.file(saved, videoPlayerOptions: options);
    } else if (networkUrl.isNotEmpty) {
      ctrl = VideoPlayerController.networkUrl(
        Uri.parse(networkUrl),
        videoPlayerOptions: options,
      );
    } else {
      return;
    }

    try {
      await ctrl.initialize();
      if (!mounted || gen != _initGeneration) {
        ctrl.dispose();
        return;
      }
      await ctrl.setVolume(0.0);
      await ctrl.setLooping(true);
      if (!mounted || gen != _initGeneration) {
        ctrl.dispose();
        return;
      }
      _controller = ctrl;
      setState(() {
        _isInitialized = true;
      });
      _syncPlayback();
      if (networkUrl.isNotEmpty && saved == null) {
        unawaited(ProfileMediaCache.saveVideo(networkUrl));
      }
    } catch (_) {
      ctrl.dispose();
      if (saved != null) {
        // The saved copy does not play: drop it and stream instead.
        await ProfileMediaCache.forget(networkUrl);
        if (mounted && gen == _initGeneration) {
          unawaited(_initPlayer(useSaved: false));
        }
        return;
      }
      if (mounted && gen == _initGeneration) {
        setState(() {
          _hasError = true;
        });
      }
    }
  }

  void _syncPlayback() {
    final ctrl = _controller;
    if (ctrl == null || !_isInitialized) return;
    final shouldPlay = _playbackEnabled && _isVisible && _isAppResumed;
    if (shouldPlay && !ctrl.value.isPlaying) {
      ctrl.play();
    } else if (!shouldPlay && ctrl.value.isPlaying) {
      ctrl.pause();
    }
  }

  @override
  void dispose() {
    _initGeneration++;
    WidgetsBinding.instance.removeObserver(this);
    _controller?.dispose();
    _controller = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_hasError) {
      return widget.placeholder;
    }

    final ctrl = _controller;
    final videoSize = ctrl?.value.size ?? Size.zero;
    final ready = _isInitialized &&
        ctrl != null &&
        videoSize.width > 0 &&
        videoSize.height > 0;

    return VisibilityDetector(
      key: ValueKey<String>('live_cover_${_sourceKey}_$hashCode'),
      onVisibilityChanged: (info) {
        final nextVisible = info.visibleFraction >= 0.05;
        if (nextVisible != _isVisible) {
          _isVisible = nextVisible;
          _syncPlayback();
        }
      },
      child: SizedBox(
        width: widget.width ?? double.infinity,
        height: widget.height,
        child: ready
            ? ClipRect(
                child: FittedBox(
                  fit: widget.fit,
                  child: SizedBox(
                    width: videoSize.width,
                    height: videoSize.height,
                    child: VideoPlayer(ctrl),
                  ),
                ),
              )
            : widget.placeholder,
      ),
    );
  }
}

/// Full-screen viewer for Live Wallpaper cover videos when tapped from Profile.
class LiveCoverViewerScreen extends StatelessWidget {
  const LiveCoverViewerScreen({
    super.key,
    required this.videoUrl,
    this.uploaderName,
  });

  final String videoUrl;
  final String? uploaderName;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          Center(
            child: ProfileCoverMedia(
              coverUrl: videoUrl,
              fit: BoxFit.contain,
              placeholder: const Center(
                child: CircularProgressIndicator(
                  color: Colors.white70,
                  strokeWidth: 2,
                ),
              ),
            ),
          ),
          SafeArea(
            child: Align(
              alignment: Alignment.topCenter,
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: 12.w, vertical: 8.h),
                child: Row(
                  children: [
                    IconButton(
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.close_rounded, color: Colors.white),
                      style: IconButton.styleFrom(
                        backgroundColor: Colors.black45,
                      ),
                    ),
                    SizedBox(width: 8.w),
                    if (uploaderName != null && uploaderName!.trim().isNotEmpty)
                      Expanded(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              uploaderName!,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontFamily: 'SF Pro Rounded',
                                color: Colors.white,
                                fontSize: 15.sp,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            Text(
                              'Live Wallpaper',
                              style: TextStyle(
                                fontFamily: 'SF Pro Rounded',
                                color: Colors.white70,
                                fontSize: 11.5.sp,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
