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

/// Static, zero-lag natural powdery snow drift perched on top of circular
/// Story avatars or pill Note bubbles when the active remote theme has
/// `ambientEffect == 'snow'`.
///
/// Pass a stable [seed] (e.g. username or note ID) so each bubble gets a
/// distinct, asymmetric snow drift shape instead of a uniform cartoon cap.
class SnowCapOverlay extends StatelessWidget {
  const SnowCapOverlay({
    this.height = 14,
    this.seed = '',
    this.isPill = false,
    super.key,
  });

  final double height;
  final String seed;
  final bool isPill;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return SizedBox(
      height: height,
      width: double.infinity,
      child: CustomPaint(
        painter: _SnowCapPainter(
          isDark: isDark,
          seedHash: _stableHash(seed),
          isPill: isPill,
        ),
      ),
    );
  }

  static int _stableHash(String s) {
    var h = 2166136261;
    for (var i = 0; i < s.length; i++) {
      h ^= s.codeUnitAt(i);
      h = (h * 16777619) & 0x7fffffff;
    }
    return h;
  }
}

class _SnowCapPainter extends CustomPainter {
  const _SnowCapPainter({
    required this.isDark,
    required this.seedHash,
    required this.isPill,
  });

  final bool isDark;
  final int seedHash;
  final bool isPill;

  /// Deterministic pseudo-random double in [0, 1) from seedHash + salt.
  double _rand(int salt) {
    var x = (seedHash ^ (salt * 2654435761)) & 0x7fffffff;
    x = ((x >> 16) ^ x) * 0x45d9f3b;
    x = ((x >> 16) ^ x) & 0x7fffffff;
    return (x % 10000) / 10000.0;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    if (w <= 0 || h <= 0) return;

    final variant = seedHash % 6;
    final flip = ((seedHash >> 4) & 1) == 1;

    canvas.save();
    if (flip) {
      canvas.translate(w, 0);
      canvas.scale(-1, 1);
    }

    final path = _buildDriftPath(w, h, variant);

    // 1. Soft ambient-occlusion shadow where snow sits on the avatar/bubble
    final contactShadow = Paint()
      ..color = isDark
          ? Colors.black.withValues(alpha: 0.42)
          : const Color(0xFF334155).withValues(alpha: 0.22)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.2);
    canvas.save();
    canvas.translate(0, 1.3);
    canvas.drawPath(path, contactShadow);
    canvas.restore();

    // Subtle soft atmospheric edge on Light Mode so white snow separates cleanly
    // from white backgrounds without any hard cartoon outline.
    if (!isDark) {
      final softEdge = Paint()
        ..color = const Color(0xFF94A3B8).withValues(alpha: 0.28)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 1.1);
      canvas.drawPath(path, softEdge);
    }

    // 2. Realistic snow body: cool-white shaded underside + pure snow crest
    final bodyPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: isDark
            ? const [
                Color(0xFFFFFFFF),
                Color(0xFFF1F5F9),
                Color(0xFFCBD5E1),
              ]
            : const [
                Color(0xFFFFFFFF),
                Color(0xFFF4F8FC),
                Color(0xFFDCE8F6),
              ],
        stops: const [0.0, 0.58, 1.0],
      ).createShader(Rect.fromLTWH(0, 0, w, h));
    canvas.drawPath(path, bodyPaint);

    // 3. Soft blurred top powder highlight clipped inside the drift for 3D fluffiness
    canvas.save();
    canvas.clipPath(path);

    final crestPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.92)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.0);
    canvas.save();
    canvas.translate(0, -h * 0.22);
    canvas.drawPath(path, crestPaint);
    canvas.restore();

    // Soft cool blue-gray underside shading along the bottom lip
    final shadePaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          Colors.transparent,
          (isDark ? const Color(0xFF64748B) : const Color(0xFF93B4D8))
              .withValues(alpha: 0.32),
        ],
        stops: const [0.55, 1.0],
      ).createShader(Rect.fromLTWH(0, 0, w, h));
    canvas.drawRect(Rect.fromLTWH(0, 0, w, h), shadePaint);

    canvas.restore();

    // 4. Tiny natural powdery snow flecks near the drift shoulders (non-uniform)
    final fleckCount = 2 + (seedHash % 3); // 2 to 4 micro flecks
    for (var i = 0; i < fleckCount; i++) {
      final fx = w * (0.12 + _rand(i + 11) * 0.76);
      final fy = h * (0.14 + _rand(i + 29) * 0.52);
      final fr = 0.65 + _rand(i + 47) * 0.75;
      final fleckPaint = Paint()
        ..color = Colors.white.withValues(alpha: 0.55 + _rand(i + 63) * 0.4)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 0.4);
      canvas.drawCircle(Offset(fx, fy), fr, fleckPaint);
    }

    canvas.restore();
  }

  /// Builds 6 genuinely different asymmetric snowdrift silhouettes.
  /// Circular avatars get a slightly curved base hugging the top arc;
  /// pill bubbles get a flatter base hugging the straight top edge.
  Path _buildDriftPath(double w, double h, int variant) {
    final baseDip = isPill ? 0.0 : h * 0.14;
    final path = Path();

    switch (variant) {
      case 0:
        // Left-heavy windswept mound tapering softly to the right
        path
          ..moveTo(w * 0.05, h * 0.76 + baseDip)
          ..cubicTo(w * 0.08, h * 0.24, w * 0.22, h * 0.06, w * 0.36, h * 0.10)
          ..cubicTo(w * 0.50, h * 0.14, w * 0.58, h * 0.30, w * 0.72, h * 0.34)
          ..cubicTo(w * 0.84, h * 0.37, w * 0.93, h * 0.52, w * 0.95, h * 0.74 + baseDip)
          ..cubicTo(w * 0.90, h * 0.86, w * 0.76, h * 0.76, w * 0.62, h * 0.82)
          ..cubicTo(w * 0.46, h * 0.89, w * 0.34, h * 0.74, w * 0.20, h * 0.86)
          ..cubicTo(w * 0.11, h * 0.92, w * 0.04, h * 0.84 + baseDip, w * 0.05, h * 0.76 + baseDip);
      case 1:
        // Low wide powdery blanket with a subtle right crest & tiny dip
        path
          ..moveTo(w * 0.08, h * 0.78 + baseDip)
          ..cubicTo(w * 0.16, h * 0.44, w * 0.30, h * 0.36, w * 0.44, h * 0.40)
          ..cubicTo(w * 0.56, h * 0.43, w * 0.66, h * 0.14, w * 0.80, h * 0.20)
          ..cubicTo(w * 0.90, h * 0.25, w * 0.95, h * 0.52, w * 0.94, h * 0.76 + baseDip)
          ..cubicTo(w * 0.86, h * 0.90, w * 0.72, h * 0.84, w * 0.56, h * 0.80)
          ..cubicTo(w * 0.40, h * 0.76, w * 0.24, h * 0.88, w * 0.08, h * 0.78 + baseDip);
      case 2:
        // Soft twin-mound snowdrift (unequal natural peaks)
        path
          ..moveTo(w * 0.04, h * 0.78 + baseDip)
          ..cubicTo(w * 0.09, h * 0.34, w * 0.24, h * 0.16, w * 0.35, h * 0.22)
          ..cubicTo(w * 0.44, h * 0.27, w * 0.49, h * 0.40, w * 0.56, h * 0.32)
          ..cubicTo(w * 0.64, h * 0.22, w * 0.74, h * 0.08, w * 0.84, h * 0.22)
          ..cubicTo(w * 0.92, h * 0.34, w * 0.96, h * 0.58, w * 0.95, h * 0.76 + baseDip)
          ..cubicTo(w * 0.86, h * 0.84, w * 0.74, h * 0.92, w * 0.60, h * 0.80)
          ..cubicTo(w * 0.46, h * 0.70, w * 0.30, h * 0.90, w * 0.16, h * 0.84)
          ..cubicTo(w * 0.08, h * 0.82, w * 0.04, h * 0.82, w * 0.04, h * 0.78 + baseDip);
      case 3:
        // Corner-perched drift (partial coverage, very organic & minimal)
        path
          ..moveTo(w * 0.06, h * 0.76 + baseDip)
          ..cubicTo(w * 0.10, h * 0.22, w * 0.26, h * 0.08, w * 0.44, h * 0.16)
          ..cubicTo(w * 0.58, h * 0.22, w * 0.68, h * 0.46, w * 0.76, h * 0.66)
          ..cubicTo(w * 0.78, h * 0.74, w * 0.70, h * 0.82, w * 0.58, h * 0.78)
          ..cubicTo(w * 0.44, h * 0.74, w * 0.32, h * 0.92, w * 0.18, h * 0.84)
          ..cubicTo(w * 0.08, h * 0.80, w * 0.05, h * 0.80, w * 0.06, h * 0.76 + baseDip);
      case 4:
        // Thick cozy off-center pillow of fresh snow with gentle overhang
        path
          ..moveTo(w * 0.10, h * 0.78 + baseDip)
          ..cubicTo(w * 0.15, h * 0.36, w * 0.34, h * 0.06, w * 0.54, h * 0.08)
          ..cubicTo(w * 0.74, h * 0.10, w * 0.88, h * 0.36, w * 0.92, h * 0.74 + baseDip)
          ..cubicTo(w * 0.88, h * 0.88, w * 0.76, h * 0.80, w * 0.66, h * 0.88)
          ..cubicTo(w * 0.54, h * 0.96, w * 0.44, h * 0.78, w * 0.30, h * 0.84)
          ..cubicTo(w * 0.18, h * 0.88, w * 0.10, h * 0.84, w * 0.10, h * 0.78 + baseDip);
      default:
        // Thin wind-swept snow ridge with small right-side puff
        path
          ..moveTo(w * 0.12, h * 0.76 + baseDip)
          ..cubicTo(w * 0.24, h * 0.46, w * 0.44, h * 0.28, w * 0.62, h * 0.30)
          ..cubicTo(w * 0.76, h * 0.32, w * 0.86, h * 0.22, w * 0.93, h * 0.50)
          ..cubicTo(w * 0.96, h * 0.64, w * 0.94, h * 0.80, w * 0.86, h * 0.86)
          ..cubicTo(w * 0.72, h * 0.94, w * 0.58, h * 0.78, w * 0.40, h * 0.82)
          ..cubicTo(w * 0.26, h * 0.86, w * 0.14, h * 0.84, w * 0.12, h * 0.76 + baseDip);
    }

    path.close();
    return path;
  }

  @override
  bool shouldRepaint(covariant _SnowCapPainter oldDelegate) =>
      oldDelegate.isDark != isDark ||
      oldDelegate.seedHash != seedHash ||
      oldDelegate.isPill != isPill;
}
