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
    } else {
      _controller ??= AnimationController(
        vsync: this,
        duration: const Duration(seconds: 10),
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

  static const int _particleCount = 16;

  static double _smoothstep(double edge0, double edge1, double x) {
    final t = ((x - edge0) / (edge1 - edge0)).clamp(0.0, 1.0);
    return t * t * (3.0 - 2.0 * t);
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final paint = Paint()..style = PaintingStyle.fill;

    for (var i = 0; i < _particleCount; i++) {
      // Deterministic pseudo-random distribution (non-grid)
      final xSeed = ((i * 0.6180339887) + 0.07) % 1.0;
      final ySeed = ((i * 0.3819660113) + 0.19) % 1.0;

      // Integer loop multipliers guarantee 100% seamless wrap at progress 1.0 -> 0.0
      final depthTier = i % 3; // 0 = far/small, 1 = mid, 2 = near/larger
      final yLoops = depthTier == 0 ? 1.0 : 2.0;
      final swayLoops = depthTier == 2 ? 2.0 : 1.0;

      final yFrac = (progress * yLoops + ySeed) % 1.0;

      // Smooth fade-in at top (0.0 -> 0.18) and smooth fade-out near bottom (0.62 -> 1.0)
      final fadeIn = _smoothstep(0.0, 0.18, yFrac);
      final fadeOut = 1.0 - _smoothstep(0.62, 1.0, yFrac);
      final envelope = fadeIn * fadeOut;
      if (envelope <= 0.01) continue;

      final swayAmp = 4.5 + depthTier * 2.5;
      final sway = math.sin((progress * swayLoops * 2 * math.pi) + (i * 1.7)) * swayAmp;
      final x = (xSeed * size.width + sway).clamp(0.0, size.width);
      final y = yFrac * size.height;
      final radius = 1.15 + depthTier * 0.65;

      if (effect == 'snow') {
        final baseColor = isDark ? Colors.white : const Color(0xFF93C5FD);
        final peakAlpha = isDark
            ? (0.35 + depthTier * 0.18)
            : (0.40 + depthTier * 0.18);
        final alpha = (peakAlpha * envelope).clamp(0.0, 1.0);

        // Soft outer frosty halo
        paint.color = baseColor.withValues(alpha: alpha * 0.35);
        canvas.drawCircle(Offset(x, y), radius * 1.75, paint);

        // Crisp inner snow core
        paint.color = (isDark ? Colors.white : const Color(0xFFBFDBFE))
            .withValues(alpha: alpha);
        canvas.drawCircle(Offset(x, y), radius, paint);
      } else if (effect == 'confetti') {
        const colors = [
          Color(0xFFF59E0B),
          Color(0xFF7C3AED),
          Color(0xFFEC4899),
          Color(0xFF10B981),
        ];
        paint.color = colors[i % colors.length].withValues(alpha: 0.7 * envelope);
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(
              center: Offset(x, y),
              width: radius * 2.2,
              height: radius * 1.2,
            ),
            const Radius.circular(1),
          ),
          paint,
        );
      } else if (effect == 'hearts') {
        paint.color = accentColor.withValues(alpha: 0.55 * envelope);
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

/// Static, zero-lag fluffy accumulated snow cap perched on top of circular
/// Story avatars or pill bubbles when the active remote theme has `ambientEffect == 'snow'`.
class SnowCapOverlay extends StatelessWidget {
  const SnowCapOverlay({
    this.height = 14,
    super.key,
  });

  final double height;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return SizedBox(
      height: height,
      width: double.infinity,
      child: CustomPaint(
        painter: _SnowCapPainter(isDark: isDark),
      ),
    );
  }
}

class _SnowCapPainter extends CustomPainter {
  const _SnowCapPainter({required this.isDark});

  final bool isDark;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    if (w <= 0 || h <= 0) return;

    // Fluffy curved snow cap hugging the top arc of a circle with organic rounded drips
    final path = Path()
      ..moveTo(w * 0.04, h * 0.72)
      ..cubicTo(w * 0.08, h * 0.25, w * 0.28, h * 0.04, w * 0.50, h * 0.04)
      ..cubicTo(w * 0.72, h * 0.04, w * 0.92, h * 0.25, w * 0.96, h * 0.72)
      ..cubicTo(w * 0.96, h * 0.92, w * 0.84, h * 0.96, w * 0.77, h * 0.80)
      ..cubicTo(w * 0.71, h * 0.66, w * 0.64, h * 0.98, w * 0.55, h * 0.86)
      ..cubicTo(w * 0.47, h * 0.74, w * 0.41, h * 0.96, w * 0.32, h * 0.84)
      ..cubicTo(w * 0.24, h * 0.72, w * 0.16, h * 0.94, w * 0.09, h * 0.86)
      ..cubicTo(w * 0.04, h * 0.82, w * 0.04, h * 0.76, w * 0.04, h * 0.72)
      ..close();

    // Soft icy shadow underneath so snow pops cleanly on Light & Dark mode
    canvas.drawShadow(
      path,
      isDark ? const Color(0x88000000) : const Color(0x553B82F6),
      2.2,
      true,
    );

    // Subtle icy blue-white gradient fill
    final fillPaint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          Color(0xFFFFFFFF),
          Color(0xFFF0F9FF),
          Color(0xFFDBEAFE),
        ],
        stops: [0.0, 0.65, 1.0],
      ).createShader(Rect.fromLTWH(0, 0, w, h));
    canvas.drawPath(path, fillPaint);

    // Delicate frosty outline for crisp contrast on white Light Mode backgrounds
    final borderPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.8
      ..color = isDark
          ? const Color(0x55FFFFFF)
          : const Color(0xFF93C5FD);
    canvas.drawPath(path, borderPaint);

    // Tiny glossy highlight arc near the top
    final highlightPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2
      ..strokeCap = StrokeCap.round
      ..color = Colors.white.withValues(alpha: 0.9);
    final highlightPath = Path()
      ..moveTo(w * 0.28, h * 0.28)
      ..quadraticBezierTo(w * 0.46, h * 0.16, w * 0.62, h * 0.24);
    canvas.drawPath(highlightPath, highlightPaint);
  }

  @override
  bool shouldRepaint(covariant _SnowCapPainter oldDelegate) =>
      oldDelegate.isDark != isDark;
}
