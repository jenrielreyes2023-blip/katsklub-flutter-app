import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_svg/flutter_svg.dart';

/// Displays a remote themed icon (WebP/PNG) with disk+RAM caching and
/// automatic seamless fallback to the bundled local asset when offline or unset.
class RemoteThemedIcon extends StatelessWidget {
  const RemoteThemedIcon({
    required this.fallbackAsset,
    this.remoteUrl,
    this.size = 22,
    super.key,
  });

  final String fallbackAsset;
  final String? remoteUrl;
  final double size;

  Widget _buildFallback() {
    return Image.asset(
      fallbackAsset,
      width: size,
      height: size,
      cacheWidth: 64,
      cacheHeight: 64,
      fit: BoxFit.contain,
      filterQuality: FilterQuality.medium,
    );
  }

  @override
  Widget build(BuildContext context) {
    final url = remoteUrl?.trim();
    if (url == null || url.isEmpty) {
      return _buildFallback();
    }

    return CachedNetworkImage(
      imageUrl: url,
      width: size,
      height: size,
      memCacheWidth: 64,
      memCacheHeight: 64,
      maxWidthDiskCache: 128,
      maxHeightDiskCache: 128,
      fit: BoxFit.contain,
      filterQuality: FilterQuality.medium,
      fadeInDuration: Duration.zero,
      fadeOutDuration: Duration.zero,
      placeholder: (_, __) => _buildFallback(),
      errorWidget: (_, __, ___) => _buildFallback(),
    );
  }
}

/// Displays a remote themed nav icon (full-color 3D WebP/PNG or SVG), cached on
/// disk and in RAM, with instant fallback to [fallbackSvg] when offline or unset.
class RemoteThemedSvgIcon extends StatefulWidget {
  const RemoteThemedSvgIcon({
    required this.fallbackSvg,
    required this.color,
    this.remoteUrl,
    this.size = 26,
    this.isSelected = true,
    super.key,
  });

  final String fallbackSvg;
  final Color color;
  final String? remoteUrl;
  final double size;
  final bool isSelected;

  static final Map<String, String> _svgMemoryCache = <String, String>{};

  static bool _isRasterUrl(String url) {
    final lower = url.toLowerCase().split('?').first;
    return lower.endsWith('.webp') ||
        lower.endsWith('.png') ||
        lower.endsWith('.jpg') ||
        lower.endsWith('.jpeg');
  }

  @override
  State<RemoteThemedSvgIcon> createState() => _RemoteThemedSvgIconState();
}

class _RemoteThemedSvgIconState extends State<RemoteThemedSvgIcon> {
  String? _resolvedSvg;

  @override
  void initState() {
    super.initState();
    _loadRemoteSvg();
  }

  @override
  void didUpdateWidget(covariant RemoteThemedSvgIcon oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.remoteUrl != widget.remoteUrl) {
      _resolvedSvg = null;
      _loadRemoteSvg();
    }
  }

  Future<void> _loadRemoteSvg() async {
    final url = widget.remoteUrl?.trim();
    if (url == null || url.isEmpty || RemoteThemedSvgIcon._isRasterUrl(url)) {
      return;
    }

    final cached = RemoteThemedSvgIcon._svgMemoryCache[url];
    if (cached != null) {
      if (mounted && _resolvedSvg != cached) {
        setState(() => _resolvedSvg = cached);
      }
      return;
    }

    try {
      final file = await DefaultCacheManager().getSingleFile(url);
      final svgText = await file.readAsString();
      if (svgText.trim().startsWith('<svg')) {
        RemoteThemedSvgIcon._svgMemoryCache[url] = svgText;
        if (mounted && widget.remoteUrl?.trim() == url) {
          setState(() => _resolvedSvg = svgText);
        }
      }
    } catch (_) {
      // Offline or fetch error: silently keep local fallbackSvg
    }
  }

  Widget _buildSvg() {
    final isRemote = _resolvedSvg != null;
    final svgData = _resolvedSvg ?? widget.fallbackSvg;
    return SvgPicture.string(
      svgData,
      width: widget.size,
      height: widget.size,
      colorFilter: isRemote
          ? null
          : ColorFilter.mode(
              widget.color,
              BlendMode.srcIn,
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final url = widget.remoteUrl?.trim();
    if (url != null && url.isNotEmpty && RemoteThemedSvgIcon._isRasterUrl(url)) {
      final img = CachedNetworkImage(
        imageUrl: url,
        width: widget.size + 2,
        height: widget.size + 2,
        memCacheWidth: 72,
        memCacheHeight: 72,
        maxWidthDiskCache: 128,
        maxHeightDiskCache: 128,
        fit: BoxFit.contain,
        filterQuality: FilterQuality.medium,
        fadeInDuration: Duration.zero,
        fadeOutDuration: Duration.zero,
        placeholder: (_, __) => _buildSvg(),
        errorWidget: (_, __, ___) => _buildSvg(),
      );

      return AnimatedScale(
        scale: widget.isSelected ? 1.12 : 0.94,
        duration: const Duration(milliseconds: 160),
        curve: Curves.easeOutCubic,
        child: widget.isSelected
            ? img
            : Opacity(opacity: 0.62, child: img),
      );
    }

    return _buildSvg();
  }
}

/// Ultra-lightweight ambient particle overlay for the Home header (snow / hearts / confetti).
/// Renders nothing when [effect] == 'none'. Automatically pauses when TickerMode is disabled.
class HeaderAmbientEffectOverlay extends StatefulWidget {
  const HeaderAmbientEffectOverlay({
    required this.effect,
    required this.accentColor,
    super.key,
  });

  final String effect;
  final Color accentColor;

  @override
  State<HeaderAmbientEffectOverlay> createState() =>
      _HeaderAmbientEffectOverlayState();
}

class _HeaderAmbientEffectOverlayState extends State<HeaderAmbientEffectOverlay>
    with SingleTickerProviderStateMixin {
  AnimationController? _controller;

  @override
  void initState() {
    super.initState();
    _syncController();
  }

  @override
  void didUpdateWidget(covariant HeaderAmbientEffectOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.effect != widget.effect) {
      _syncController();
    }
  }

  void _syncController() {
    if (widget.effect == 'none') {
      _controller?.dispose();
      _controller = null;
    } else if (_controller == null) {
      _controller = AnimationController(
        vsync: this,
        duration: const Duration(seconds: 7),
      )..repeat();
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.effect == 'none' || _controller == null) {
      return const SizedBox.shrink();
    }
    return IgnorePointer(
      child: RepaintBoundary(
        child: AnimatedBuilder(
          animation: _controller!,
          builder: (context, _) {
            return CustomPaint(
              painter: _HeaderAmbientPainter(
                progress: _controller!.value,
                effect: widget.effect,
                accentColor: widget.accentColor,
                isDark: Theme.of(context).brightness == Brightness.dark,
              ),
              size: Size.infinite,
            );
          },
        ),
      ),
    );
  }
}

class _HeaderAmbientPainter extends CustomPainter {
  const _HeaderAmbientPainter({
    required this.progress,
    required this.effect,
    required this.accentColor,
    required this.isDark,
  });

  final double progress;
  final String effect;
  final Color accentColor;
  final bool isDark;

  static const int _particleCount = 12;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final paint = Paint()..style = PaintingStyle.fill;

    for (var i = 0; i < _particleCount; i++) {
      final seed = (i * 0.6180339887) % 1.0;
      final speed = 0.65 + (i % 3) * 0.35;
      final yFrac = (progress * speed + seed) % 1.0;
      final sway = math.sin((progress * 2 * math.pi) + i) * 6.0;
      final x = ((i + 0.5) / _particleCount) * size.width + sway;
      final y = yFrac * size.height;
      final radius = 1.6 + (i % 3) * 0.7;

      if (effect == 'snow') {
        paint.color = (isDark ? Colors.white : const Color(0xFF93C5FD))
            .withValues(alpha: isDark ? 0.55 : 0.65);
        canvas.drawCircle(Offset(x, y), radius, paint);
      } else if (effect == 'confetti') {
        const colors = [
          Color(0xFFF59E0B),
          Color(0xFF7C3AED),
          Color(0xFFEC4899),
          Color(0xFF10B981),
        ];
        paint.color = colors[i % colors.length].withValues(alpha: 0.65);
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(center: Offset(x, y), width: radius * 2.2, height: radius * 1.2),
            const Radius.circular(1),
          ),
          paint,
        );
      } else if (effect == 'hearts') {
        paint.color = accentColor.withValues(alpha: 0.45);
        canvas.drawCircle(Offset(x, y), radius, paint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _HeaderAmbientPainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.effect != effect ||
        oldDelegate.isDark != isDark;
  }
}
