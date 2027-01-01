import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../utils/motion_prefs.dart';

/// Displays a remote themed icon (WebP/PNG) with disk+RAM caching and
/// automatic seamless fallback to the bundled local asset when offline or unset.
class RemoteThemedIcon extends StatelessWidget {
  const RemoteThemedIcon({
    this.fallbackAsset,
    this.fallback,
    this.remoteUrl,
    this.size = 22,
    super.key,
  }) : assert(fallbackAsset != null || fallback != null);

  final String? fallbackAsset;

  /// Shown instead of [fallbackAsset] when there is no bundled image.
  final Widget? fallback;
  final String? remoteUrl;
  final double size;

  Widget _buildFallback() {
    if (fallback != null) return fallback!;
    return Image.asset(
      fallbackAsset!,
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
      memCacheWidth: 128,
      memCacheHeight: 128,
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
    this.activeBackdropUrl,
    this.size = 26,
    this.isSelected = true,
    super.key,
  });

  final String fallbackSvg;
  final Color color;
  final String? remoteUrl;

  /// Decoration behind the icon while its tab is active.
  final String? activeBackdropUrl;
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
      final rasterSize = widget.size * (32.0 / 26.0);
      final img = CachedNetworkImage(
        imageUrl: url,
        width: rasterSize,
        height: rasterSize,
        memCacheWidth: 128,
        memCacheHeight: 128,
        maxWidthDiskCache: 128,
        maxHeightDiskCache: 128,
        fit: BoxFit.contain,
        filterQuality: FilterQuality.medium,
        fadeInDuration: Duration.zero,
        fadeOutDuration: Duration.zero,
        placeholder: (_, __) => _buildSvg(),
        errorWidget: (_, __, ___) => _buildSvg(),
      );

      final backdropUrl = widget.activeBackdropUrl?.trim() ?? '';
      if (backdropUrl.isNotEmpty) {
        return ThemedActiveTab(
          backdropUrl: backdropUrl,
          isSelected: widget.isSelected,
          size: rasterSize,
          child: img,
        );
      }

      return AnimatedScale(
        scale: widget.isSelected ? 1.12 : 0.94,
        duration: const Duration(milliseconds: 160),
        curve: Curves.easeOutCubic,
        child: img,
      );
    }

    return _buildSvg();
  }
}

/// Bottom bar icon with a themed decoration that pops up behind it while its
/// tab is active, and an optional [frameUrl] drawn over it (profile picture).
class ThemedActiveTab extends StatelessWidget {
  const ThemedActiveTab({
    required this.backdropUrl,
    required this.isSelected,
    required this.child,
    this.frameUrl,
    this.size = 32,
    super.key,
  });

  final String backdropUrl;
  final String? frameUrl;
  final bool isSelected;
  final double size;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final frame = frameUrl?.trim() ?? '';
    final hasFrame = frame.isNotEmpty;
    final duration = shouldReduceMotion(context)
        ? Duration.zero
        : const Duration(milliseconds: 260);

    Widget decoration(String url, double extent) {
      final inset = (size - extent) / 2;
      return Positioned(
        left: inset,
        top: inset,
        width: extent,
        height: extent,
        child: IgnorePointer(
          child: AnimatedOpacity(
            opacity: isSelected ? 1 : 0,
            duration: duration,
            child: AnimatedScale(
              scale: isSelected ? 1 : 0.4,
              duration: duration,
              curve: Curves.easeOutBack,
              child: CachedNetworkImage(
                imageUrl: url,
                memCacheWidth: 128,
                memCacheHeight: 128,
                maxWidthDiskCache: 128,
                maxHeightDiskCache: 128,
                fit: BoxFit.contain,
                filterQuality: FilterQuality.medium,
                fadeInDuration: Duration.zero,
                fadeOutDuration: Duration.zero,
                placeholder: (_, __) => const SizedBox.shrink(),
                errorWidget: (_, __, ___) => const SizedBox.shrink(),
              ),
            ),
          ),
        ),
      );
    }

    final scale = size / 32.0;

    // The gap keeps the decoration off the tab label
    return Padding(
      padding: EdgeInsets.only(bottom: 4.0 * scale),
      child: SizedBox.square(
        dimension: size,
        child: Stack(
          clipBehavior: Clip.none,
          alignment: Alignment.center,
          children: [
            decoration(backdropUrl, size + (hasFrame ? 18.0 : 14.0) * scale),
            AnimatedScale(
              scale: isSelected ? (hasFrame ? 0.88 : 1.0) : (hasFrame ? 1.0 : 0.94),
              duration: duration,
              curve: Curves.easeOutBack,
              child: child,
            ),
            if (hasFrame) decoration(frame, size + 12.0 * scale),
          ],
        ),
      ),
    );
  }
}

/// Ultra-lightweight ambient particle overlay for the Home header (snow / hearts / confetti).
/// Renders nothing when [effect] == 'none'. Automatically pauses when TickerMode is disabled.
class HeaderAmbientEffectOverlay extends StatefulWidget {
  const HeaderAmbientEffectOverlay({
    required this.effect,
    required this.accentColor,
    this.particleCount = 16,
    this.forceLightParticles,
    super.key,
  });

  final String effect;
  final Color accentColor;
  final int particleCount;
  final bool? forceLightParticles;

  @override
  State<HeaderAmbientEffectOverlay> createState() =>
      _HeaderAmbientEffectOverlayState();
}

class _HeaderAmbientEffectOverlayState extends State<HeaderAmbientEffectOverlay>
    with SingleTickerProviderStateMixin {
  AnimationController? _controller;
  bool _tickersEnabled = true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _tickersEnabled = TickerMode.valuesOf(context).enabled;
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
        duration: const Duration(seconds: 24),
      );
      // Stop instead of leaving a muted ticker: muted time still elapses, so
      // the particles would jump when they resume.
      if (!_tickersEnabled) {
        _controller!.stop();
      } else if (!_controller!.isAnimating) {
        _controller!.repeat();
      }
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
                isDark: widget.forceLightParticles ??
                    (Theme.of(context).brightness == Brightness.dark),
                particleCount: widget.particleCount,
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
    this.particleCount = 16,
  });

  final double progress;
  final String effect;
  final Color accentColor;
  final bool isDark;
  final int particleCount;

  static double _smoothstep(double edge0, double edge1, double x) {
    final t = ((x - edge0) / (edge1 - edge0)).clamp(0.0, 1.0);
    return t * t * (3.0 - 2.0 * t);
  }

  /// Deterministic hash in [0, 1) with no visible 1-2-3-4 sequence patterns.
  static double _hash(int i, int salt) {
    final v = math.sin((i + 1) * 127.1 + salt * 311.7) * 43758.5453123;
    return v - v.floorToDouble();
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final paint = Paint()..style = PaintingStyle.fill;

    for (var i = 0; i < particleCount; i++) {
      final hX = _hash(i, 1);
      final hY = _hash(i, 2);
      final hSpeed = _hash(i, 3);
      final hMelt = _hash(i, 4);
      final hSway = _hash(i, 5);
      final hSize = _hash(i, 6);
      final hPhase = _hash(i, 7);

      // 5 distinct falling speeds (integer loop counts per 24s = 100% seamless wrap):
      // 1 = very slow distant drift, 2-3 = gentle mid, 4-5 = brisk foreground flakes
      final yLoops = 1.0 + (hSpeed * 4.99).floor();
      final swayLoops = 1.0 + (hSway * 3.99).floor();
      final swayDir = (i.isEven ? 1.0 : -1.0);

      final yFrac = (progress * yLoops + hY) % 1.0;

      // Varied fade-in and melt-out heights:
      // ~35% of flakes gently dissolve mid-way (0.42..0.68), the rest drift down to 0.72..1.0
      final fadeInEnd = 0.08 + hPhase * 0.12;
      final fadeOutEnd = hMelt < 0.35
          ? (0.44 + (hMelt / 0.35) * 0.24)
          : (0.72 + ((hMelt - 0.35) / 0.65) * 0.28);
      final fadeOutStart = (fadeOutEnd - 0.26).clamp(fadeInEnd + 0.05, fadeOutEnd - 0.08);

      if (yFrac >= fadeOutEnd) continue;
      final fadeIn = _smoothstep(0.0, fadeInEnd, yFrac);
      final fadeOut = 1.0 - _smoothstep(fadeOutStart, fadeOutEnd, yFrac);
      // Subtle individual twinkle so flakes feel alive
      final twinkle = 0.85 + 0.15 * math.sin((progress * (swayLoops + 1) * 2 * math.pi) + hPhase * 6.28);
      final envelope = fadeIn * fadeOut * twinkle;
      if (envelope <= 0.01) continue;

      final swayAmp = 4.0 + hSway * 11.0;
      final sway = math.sin((progress * swayLoops * 2 * math.pi) + (hPhase * 6.283)) * swayAmp * swayDir;
      final x = (hX * size.width + sway).clamp(0.0, size.width);
      final y = yFrac * size.height;
      // Tie size & opacity loosely to speed so faster foreground flakes look slightly closer
      final depthNorm = ((yLoops - 1.0) / 4.0) * 0.65 + hSize * 0.35;
      final radius = 0.95 + depthNorm * 1.55;

      if (effect == 'snow') {
        final baseColor = isDark ? Colors.white : const Color(0xFF93C5FD);
        final peakAlpha = isDark
            ? (0.28 + depthNorm * 0.52)
            : (0.34 + depthNorm * 0.48);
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
        oldDelegate.isDark != isDark ||
        oldDelegate.particleCount != particleCount;
  }
}

/// Static, zero-lag melting snow cap hugging the top arc of circular Story
/// avatars (or the straight top edge of pill Note bubbles) when the active
/// remote theme has `ambientEffect == 'snow'`.
///
/// The cap's lower edge follows the circle's curve, with seeded melt drips
/// hanging down from it. Pass a stable [seed] (e.g. username or note ID) so
/// each bubble gets a distinct silhouette instead of a uniform cartoon cap.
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

    final path = _buildMeltingCapPath(w, h);

    // 1. Soft ambient-occlusion shadow where snow sits on the avatar/bubble
    // (layered offsets, not a blur: Impeller re-runs blurs on every frame)
    final contactShadow = Paint()
      ..color = isDark
          ? Colors.black.withValues(alpha: 0.13)
          : const Color(0xFF334155).withValues(alpha: 0.07);
    for (final dy in const [0.9, 1.8, 2.7]) {
      canvas.drawPath(path.shift(Offset(0, dy)), contactShadow);
    }

    // Subtle soft atmospheric edge on Light Mode so white snow separates cleanly
    // from white backgrounds without an extra blur pass.
    if (!isDark) {
      final softEdge = Paint()
        ..color = const Color(0xFF94A3B8).withValues(alpha: 0.22)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.8;
      canvas.drawPath(path, softEdge);
    }

    // 2. Realistic snow body: bright top crest fading into cool-white underside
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

    // 3. Underside shading + tiny powdery snow flecks inside the cap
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
    canvas.drawPath(path, shadePaint);

    // 4. Tiny natural powdery snow flecks near the cap (no per-fleck blur)
    final fleckCount = 2 + (seedHash % 3); // 2 to 4 micro flecks
    for (var i = 0; i < fleckCount; i++) {
      final fx = w * (0.12 + _rand(i + 11) * 0.76);
      final fy = h * (0.10 + _rand(i + 29) * 0.42);
      final fr = 0.65 + _rand(i + 47) * 0.75;
      // Skip flecks that would poke out of the cap; cheaper than a clip.
      final fits = path.contains(Offset(fx - fr, fy - fr)) &&
          path.contains(Offset(fx + fr, fy - fr)) &&
          path.contains(Offset(fx, fy + fr));
      if (!fits) continue;
      final fleckPaint = Paint()
        ..color = Colors.white.withValues(alpha: 0.55 + _rand(i + 63) * 0.4);
      canvas.drawCircle(Offset(fx, fy), fr, fleckPaint);
    }
  }

  /// Builds a melting snow cap whose lower edge follows the top arc of the
  /// circular avatar (flat for pill Note bubbles), with seeded melt drips
  /// hanging down from the edge. The cap is thickest near the top-center and
  /// pinches out toward the sides, so it reads as snow settled on the curve
  /// rather than a straight band placed on top. Every seed yields a different
  /// crest, overlap, drip count, drip lengths and drip positions.
  Path _buildMeltingCapPath(double w, double h) {
    // Where the circle's top sits at the center of this box, as a fraction of
    // the box height. Story bubbles place the box 3.h above the circle with a
    // 14.h box (3/14); pill bubbles sit 5 above the pill top (5/11).
    final arcTopY = isPill ? h * 0.45 : h * 0.21;

    // Circle radius implied by the box width: the story overlay spans 44.w of
    // the 52.w avatar diameter, so R = (52 / 44) * (w / 2). Pill bubbles have
    // a straight top edge, so the arc sag is zero.
    final a = w / 2;
    final r = w * 0.59;

    // Seeded cap profile: crest bump position/width/height, overlap depth,
    // and a slight asymmetric lean, so no two bubbles share a silhouette.
    final bumpCenter = _rand(11) * 1.0 - 0.5; // -0.5..0.5
    final bumpWidth = 0.30 + _rand(12) * 0.25;
    final bumpAmp = 0.06 + _rand(13) * 0.09;
    final riseBase = 0.09 + _rand(14) * 0.05;
    final overlapBase = 0.30 + _rand(15) * 0.08;
    final overlapBumpAmp = 0.05 + _rand(16) * 0.10;
    final lean = (_rand(17) - 0.5) * 0.16;

    double gauss(double u, double c, double s) {
      final d = (u - c) / s;
      return math.exp(-d * d);
    }

    // Lower edge of the cap: follows the circle's top arc (flat for pills).
    double arcY(double u) {
      if (isPill) return arcTopY;
      final x = u * a;
      return arcTopY + (r - math.sqrt(math.max(r * r - x * x, 0.0)));
    }

    // Cap pinches out toward the sides so it hugs the curve.
    double taper(double u) {
      final t = 1.0 - u * u;
      return t <= 0 ? 0.0 : math.pow(t, 0.55).toDouble();
    }

    double riseAt(double u) =>
        h * (riseBase + bumpAmp * gauss(u, bumpCenter, bumpWidth)) * taper(u);

    double overlapAt(double u) =>
        h *
        (overlapBase + overlapBumpAmp * gauss(u, -bumpCenter, bumpWidth)) *
        taper(u);

    const steps = 26;
    final path = Path();

    // Crest: left -> right, wavy snow line above the arc.
    for (var i = 0; i <= steps; i++) {
      final u = -0.97 + (1.94 * i / steps);
      final y = arcY(u) - riseAt(u) + h * lean * u * taper(u);
      if (i == 0) {
        path.moveTo(a + u * a, y);
      } else {
        path.lineTo(a + u * a, y);
      }
    }
    // Lower edge: right -> left, hugging the arc with seeded overlap.
    for (var i = steps; i >= 0; i--) {
      final u = -0.97 + (1.94 * i / steps);
      path.lineTo(a + u * a, arcY(u) + overlapAt(u));
    }
    path.close();

    // Melting drips hanging from the lower edge, seeded per bubble.
    final dripCount = 2 + (seedHash % 3); // 2 to 4 drips
    for (var i = 0; i < dripCount; i++) {
      final u = -0.68 + _rand(101 + i) * 1.36;
      final x = a + u * a;
      final yTop = arcY(u) + overlapAt(u);
      var len = h * (0.10 + _rand(201 + i) * 0.16);
      if (i == dripCount - 1) len *= 1.4; // one hero drip runs longer
      final dw = w * (0.035 + _rand(301 + i) * 0.03);
      path.addRRect(RRect.fromLTRBR(
        x - dw / 2,
        yTop - 1.5,
        x + dw / 2,
        yTop + len,
        Radius.circular(dw / 2),
      ));
    }

    return path;
  }

  @override
  bool shouldRepaint(covariant _SnowCapPainter oldDelegate) =>
      oldDelegate.isDark != isDark ||
      oldDelegate.seedHash != seedHash ||
      oldDelegate.isPill != isPill;
}
