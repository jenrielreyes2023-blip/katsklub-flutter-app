import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'ring_picture.dart';

/// Displays a couple ring image. Luxury rings (`art.isAnimated`) render with
/// gracefully fluttering swan wings and delicate, razor-thin silver glints
/// when [animate] is true.
class CoupleRingPicture extends StatelessWidget {
  const CoupleRingPicture({
    super.key,
    required this.ringKey,
    this.height,
    this.width,
    this.animate = true,
    this.opacity = 1.0,
    this.fit = BoxFit.contain,
  });

  final String? ringKey;
  final double? height;
  final double? width;
  final bool animate;
  final double opacity;
  final BoxFit fit;

  @override
  Widget build(BuildContext context) {
    final art = CoupleRingArt.of(ringKey);
    final resolvedWidth =
        width ?? (height != null ? height! * art.ringAspect : null);

    if (!art.isAnimated || !animate) {
      return Image(
        image: art.ringImage,
        height: height,
        width: resolvedWidth,
        fit: fit,
        filterQuality: FilterQuality.medium,
        gaplessPlayback: true,
        excludeFromSemantics: true,
        opacity: opacity < 1.0 ? AlwaysStoppedAnimation(opacity) : null,
      );
    }

    return _SparklingLuxuryRing(
      art: art,
      height: height,
      width: resolvedWidth,
      opacity: opacity,
      fit: fit,
    );
  }
}

class _SparklingLuxuryRing extends StatefulWidget {
  const _SparklingLuxuryRing({
    required this.art,
    this.height,
    this.width,
    required this.opacity,
    required this.fit,
  });

  final CoupleRingArt art;
  final double? height;
  final double? width;
  final double opacity;
  final BoxFit fit;

  @override
  State<_SparklingLuxuryRing> createState() => _SparklingLuxuryRingState();
}

class _SparklingLuxuryRingState extends State<_SparklingLuxuryRing>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 3000),
  )..repeat();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Widget _layerImg(MemoryImage img) => Image(
        image: img,
        height: widget.height,
        width: widget.width,
        fit: widget.fit,
        filterQuality: FilterQuality.medium,
        gaplessPlayback: true,
        excludeFromSemantics: true,
      );

  @override
  Widget build(BuildContext context) {
    final isSwan = widget.art.key == 'swan';
    final leftWing = isSwan ? _layerImg(swanRingWingLeftImage) : null;
    final rightWing = isSwan ? _layerImg(swanRingWingRightImage) : null;
    final bodyImg = _layerImg(isSwan ? swanRingBodyImage : widget.art.ringImage);

    final content = AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final t = _controller.value;

        // Graceful swan wing flutter wave (smooth breathing + gentle lift)
        final flutter = math.sin(t * 2 * math.pi) * 0.72 +
            math.sin(t * 4 * math.pi - 0.5) * 0.28;
        final wingAngle = flutter * (4.8 * math.pi / 180.0);

        // Subtle cool silver-white specular glint across the diamond & metal
        final sweepRaw = (t / 0.62).clamp(0.0, 1.0);
        final sweep = Curves.easeInOutCubic.transform(sweepRaw);
        final bandCenter = -0.50 + sweep * 2.00;
        final sweepStrength = t < 0.62
            ? math.sin(sweepRaw * math.pi).clamp(0.0, 1.0)
            : 0.0;

        final ringStack = isSwan
            ? Stack(
                clipBehavior: Clip.none,
                alignment: Alignment.center,
                children: [
                  Transform.rotate(
                    angle: wingAngle,
                    alignment: const Alignment(-0.32, -0.30),
                    child: leftWing,
                  ),
                  Transform.rotate(
                    angle: -wingAngle,
                    alignment: const Alignment(0.46, -0.30),
                    child: rightWing,
                  ),
                  bodyImg,
                ],
              )
            : bodyImg;

        return SizedBox(
          width: widget.width,
          height: widget.height,
          child: Stack(
            clipBehavior: Clip.none,
            alignment: Alignment.center,
            children: [
              // 1. Ring with fluttering swan wings + delicate cool silver sheen
              ShaderMask(
                blendMode: BlendMode.srcATop,
                shaderCallback: (bounds) {
                  if (sweepStrength <= 0.01) {
                    return const LinearGradient(
                      colors: [Colors.transparent, Colors.transparent],
                    ).createShader(bounds);
                  }
                  final c = bandCenter;
                  const half = 0.14;
                  return LinearGradient(
                    begin: const Alignment(-1.0, -0.45),
                    end: const Alignment(1.0, 0.45),
                    colors: [
                      Colors.transparent,
                      const Color(0xFFE2E8F0)
                          .withValues(alpha: 0.18 * sweepStrength),
                      Colors.white.withValues(alpha: 0.44 * sweepStrength),
                      const Color(0xFFE2E8F0)
                          .withValues(alpha: 0.18 * sweepStrength),
                      Colors.transparent,
                    ],
                    stops: [
                      (c - half).clamp(0.0, 1.0),
                      (c - half * 0.40).clamp(0.0, 1.0),
                      c.clamp(0.0, 1.0),
                      (c + half * 0.40).clamp(0.0, 1.0),
                      (c + half).clamp(0.0, 1.0),
                    ],
                  ).createShader(bounds);
                },
                child: ringStack,
              ),
              // 2. Delicate, thin silver-platinum diamond glints
              Positioned.fill(
                child: IgnorePointer(
                  child: CustomPaint(
                    painter: _SilverGlintPainter(phase: t),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );

    if (widget.opacity < 1.0) {
      return Opacity(opacity: widget.opacity, child: content);
    }
    return content;
  }
}

class _GlintSpec {
  const _GlintSpec(
    this.x,
    this.y,
    this.length,
    this.offset, {
    this.cycles = 2,
    this.tilt = 0.0,
    this.pinpointOnly = false,
    this.hero = false,
  });

  final double x;
  final double y;
  final double length;
  final double offset;
  final int cycles;
  final double tilt;
  final bool pinpointOnly;
  final bool hero;
}

/// Paints razor-thin, dazzlingly bright silver-white diamond needle rays (long
/// signature beams + fine twinkling facet glints, never chunky stars) tuned to
/// stay clearly visible both in large previews and on small profile cards.
class _SilverGlintPainter extends CustomPainter {
  const _SilverGlintPainter({required this.phase});

  final double phase;

  static const _glints = [
    // Signature long razor-thin silver needle rays (clearly visible even on small cards)
    _GlintSpec(0.50, 0.34, 2.35, 0.00, cycles: 2, tilt: 0.05, hero: true), // Center heart diamond
    _GlintSpec(0.15, 0.23, 2.05, 0.28, cycles: 2, tilt: 0.12, hero: true), // Left swan wingtip
    _GlintSpec(0.93, 0.23, 2.05, 0.56, cycles: 2, tilt: -0.12, hero: true), // Right swan wingtip
    _GlintSpec(0.55, 0.17, 1.80, 0.14, cycles: 2, tilt: 0.00, hero: true), // Crown peak
    _GlintSpec(0.57, 0.81, 1.75, 0.42, cycles: 2, tilt: 0.04, hero: true), // Lower gold band
    // Secondary crisp fine silver needle glints
    _GlintSpec(0.45, 0.40, 1.15, 0.34, cycles: 3, tilt: -0.08),
    _GlintSpec(0.56, 0.41, 1.20, 0.67, cycles: 2, tilt: 0.10),
    _GlintSpec(0.50, 0.46, 1.05, 0.19, cycles: 3, tilt: -0.05),
    _GlintSpec(0.24, 0.28, 1.10, 0.74, cycles: 3, tilt: 0.08),
    _GlintSpec(0.32, 0.34, 0.95, 0.46, cycles: 2, tilt: -0.06),
    _GlintSpec(0.19, 0.36, 0.95, 0.88, cycles: 3, tilt: 0.12),
    _GlintSpec(0.84, 0.29, 1.10, 0.08, cycles: 3, tilt: -0.08),
    _GlintSpec(0.76, 0.35, 0.95, 0.79, cycles: 2, tilt: 0.06),
    _GlintSpec(0.89, 0.35, 0.95, 0.31, cycles: 3, tilt: -0.12),
    _GlintSpec(0.27, 0.49, 1.05, 0.62, cycles: 2),
    _GlintSpec(0.81, 0.49, 1.05, 0.16, cycles: 2),
    // Tiny pinpoint diamond-dust flashes inside facets
    _GlintSpec(0.51, 0.22, 0.65, 0.58, cycles: 3, pinpointOnly: true),
    _GlintSpec(0.48, 0.31, 0.55, 0.22, cycles: 3, pinpointOnly: true),
    _GlintSpec(0.54, 0.36, 0.55, 0.83, cycles: 3, pinpointOnly: true),
    _GlintSpec(0.29, 0.31, 0.50, 0.11, cycles: 3, pinpointOnly: true),
    _GlintSpec(0.79, 0.31, 0.50, 0.64, cycles: 3, pinpointOnly: true),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final base = math.min(size.width, size.height);
    if (base <= 0) return;
    // Boost ray length slightly at small card sizes so fine silver needles stay visible
    final smallBoost = base < 70 ? (1.0 + (70 - base) / 70 * 0.55) : 1.0;

    for (final g in _glints) {
      // At very small card sizes, keep hero & secondary glints crisp without visual clutter
      if (base < 56 && g.pinpointOnly) continue;

      final p = ((phase * g.cycles) + g.offset) % 1.0;
      final wave = math.sin(p * math.pi).clamp(0.0, 1.0);
      final intensity = math.pow(wave, 2.0).toDouble();
      if (intensity < 0.04) continue;

      final cx = size.width * g.x;
      final cy = size.height * g.y;
      final rawLen =
          base * 0.092 * g.length * smallBoost * (0.48 + 0.52 * intensity);
      final rayLen = g.hero ? math.max(rawLen, 7.5 * (0.5 + 0.5 * intensity)) : rawLen;
      // Keep rays strictly razor-thin regardless of how long they extend
      final thinHalf = g.hero
          ? (base * 0.0075).clamp(0.55, 1.05)
          : (base * 0.0055).clamp(0.42, 0.80);

      canvas.save();
      canvas.translate(cx, cy);
      canvas.rotate(g.tilt);

      // 1. Tight dazzling silver-white pinpoint bloom (never wide/star-shaped)
      final glowR = math.max(1.8, (g.hero ? base * 0.036 : base * 0.024) * smallBoost);
      canvas.drawCircle(
        Offset.zero,
        glowR,
        Paint()
          ..shader = RadialGradient(
            colors: [
              Colors.white.withValues(alpha: 0.96 * intensity),
              const Color(0xFFE2E8F0).withValues(alpha: 0.52 * intensity),
              const Color(0xFFCBD5E1).withValues(alpha: 0.0),
            ],
            stops: const [0.0, 0.36, 1.0],
          ).createShader(Rect.fromCircle(center: Offset.zero, radius: glowR)),
      );

      if (!g.pinpointOnly) {
        // 2. Long razor-thin tapered silver-white needle rays
        final rayPaint = Paint()
          ..shader = RadialGradient(
            colors: [
              Colors.white.withValues(alpha: 1.0 * intensity),
              const Color(0xFFF1F5F9).withValues(alpha: 0.95 * intensity),
              const Color(0xFFCBD5E1).withValues(alpha: 0.45 * intensity),
              const Color(0xFF94A3B8).withValues(alpha: 0.0),
            ],
            stops: const [0.0, 0.35, 0.72, 1.0],
          ).createShader(Rect.fromCircle(center: Offset.zero, radius: rayLen));

        // Vertical razor-thin silver needle beam
        canvas.drawPath(_needleRay(rayLen, thinHalf, vertical: true), rayPaint);
        // Horizontal razor-thin silver needle beam
        canvas.drawPath(
          _needleRay(rayLen * 0.86, thinHalf * 0.92, vertical: false),
          rayPaint,
        );

        // Crisp shorter diagonal needle cross on peak flash
        if (intensity > 0.38) {
          final diagLen = rayLen * (g.hero ? 0.38 : 0.42);
          final diagHalf = math.max(0.35, thinHalf * 0.68);
          canvas.save();
          canvas.rotate(math.pi / 4);
          final diagPaint = Paint()
            ..shader = RadialGradient(
              colors: [
                Colors.white.withValues(alpha: 0.92 * intensity),
                const Color(0xFFE2E8F0).withValues(alpha: 0.0),
              ],
            ).createShader(Rect.fromCircle(center: Offset.zero, radius: diagLen));
          canvas.drawPath(
            _needleRay(diagLen, diagHalf, vertical: true),
            diagPaint,
          );
          canvas.drawPath(
            _needleRay(diagLen, diagHalf, vertical: false),
            diagPaint,
          );
          canvas.restore();
        }
      }

      // 3. White-hot diamond pinpoint core
      canvas.drawCircle(
        Offset.zero,
        math.max(0.95, thinHalf * (g.hero ? 1.45 : 1.15)),
        Paint()..color = Colors.white.withValues(alpha: intensity),
      );

      canvas.restore();
    }
  }

  /// Razor-thin tapered needle beam (zero curved belly — straight sharp silver light ray).
  Path _needleRay(double len, double halfW, {required bool vertical}) =>
      vertical
          ? (Path()
            ..moveTo(0, -len)
            ..lineTo(halfW, 0)
            ..lineTo(0, len)
            ..lineTo(-halfW, 0)
            ..close())
          : (Path()
            ..moveTo(-len, 0)
            ..lineTo(0, -halfW)
            ..lineTo(len, 0)
            ..lineTo(0, halfW)
            ..close());

  @override
  bool shouldRepaint(_SilverGlintPainter oldDelegate) =>
      oldDelegate.phase != phase;
}
