import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'ring_design.dart';
import 'ring_effects.dart';
import 'ring_picture.dart';

/// Displays a couple ring image. Luxury rings (`art.isAnimated`) render with
/// gracefully fluttering wings, crisp specular sheen, and dazzling razor-thin
/// silver-white needle rays when [animate] is true.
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

    final design = RingDesign.of(ringKey);
    if (design != null && animate && !MediaQuery.disableAnimationsOf(context)) {
      return SizedBox(
        width: resolvedWidth,
        height: height,
        child: Opacity(
          opacity: opacity,
          child: RingEffects(design: design, angle: 0),
        ),
      );
    }

    if (design != null || !art.isAnimated || !animate) {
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
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final enabled = TickerMode.valuesOf(context).enabled;
    if (_controller.isAnimating == enabled) return;
    if (enabled) {
      _controller.repeat();
    } else {
      _controller.stop();
    }
  }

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
    final layers = widget.art.animatedLayers;
    final leftWing = layers != null ? _layerImg(layers.ringWingLeft) : null;
    final rightWing = layers != null ? _layerImg(layers.ringWingRight) : null;
    final bodyImg =
        _layerImg(layers != null ? layers.ringBody : widget.art.ringImage);
    final anchors = widget.art.ringGlints ??
        layers?.ringGlints ??
        const [
          Offset(0.50, 0.35),
          Offset(0.21, 0.27),
          Offset(0.86, 0.27),
          Offset(0.54, 0.19),
          Offset(0.54, 0.80),
        ];

    final content = AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final t = _controller.value;

        // Graceful wing flutter wave
        final flutter = math.sin(t * 2 * math.pi) * 0.72 +
            math.sin(t * 4 * math.pi - 0.5) * 0.28;
        final wingAngle = flutter * (4.8 * math.pi / 180.0);

        // Crisp cool silver-white specular glint across the diamond & metal
        final sweepRaw = (t / 0.62).clamp(0.0, 1.0);
        final sweep = Curves.easeInOutCubic.transform(sweepRaw);
        final bandCenter = -0.50 + sweep * 2.00;
        final sweepStrength = t < 0.62
            ? math.sin(sweepRaw * math.pi).clamp(0.0, 1.0)
            : 0.0;

        final ringStack = layers != null
            ? Stack(
                clipBehavior: Clip.none,
                alignment: Alignment.center,
                children: [
                  Transform.rotate(
                    angle: wingAngle,
                    alignment: layers.ringLeftPivot,
                    child: leftWing,
                  ),
                  Transform.rotate(
                    angle: -wingAngle,
                    alignment: layers.ringRightPivot,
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
              // 1. Ring with fluttering wings + cool silver sheen
              ShaderMask(
                blendMode: BlendMode.srcATop,
                shaderCallback: (bounds) {
                  if (sweepStrength <= 0.01) {
                    return const LinearGradient(
                      colors: [Colors.transparent, Colors.transparent],
                    ).createShader(bounds);
                  }
                  final c = bandCenter;
                  const half = 0.12;
                  return LinearGradient(
                    begin: const Alignment(-1.0, -0.45),
                    end: const Alignment(1.0, 0.45),
                    colors: [
                      Colors.transparent,
                      const Color(0xFFE2E8F0)
                          .withValues(alpha: 0.16 * sweepStrength),
                      Colors.white.withValues(alpha: 0.42 * sweepStrength),
                      const Color(0xFFE2E8F0)
                          .withValues(alpha: 0.16 * sweepStrength),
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
              // 2. Approved dazzling razor-thin silver needle rays anchored to each ring's jewels
              Positioned.fill(
                child: IgnorePointer(
                  child: CustomPaint(
                    painter: _SilverGlintPainter(
                      phase: t,
                      anchors: anchors,
                    ),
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

/// Paints the approved dazzling razor-thin silver-white needle rays (5 long
/// hero beams + lively twinkling facet glints anchored strictly around each
/// ring's real gemstones, with zero round bubbles).
class _SilverGlintPainter extends CustomPainter {
  const _SilverGlintPainter({
    required this.phase,
    required this.anchors,
  });

  final double phase;
  final List<Offset> anchors;

  // Hero needle configs matching the 5 jewel anchors: (length, offset, cycles, tilt)
  static const _heroSpecs = [
    (2.35, 0.00, 2, 0.05), // 0: center diamond
    (2.05, 0.28, 2, 0.12), // 1: left wing highlight
    (2.05, 0.56, 2, -0.12), // 2: right wing highlight
    (1.80, 0.14, 2, 0.00), // 3: crown / upper gem
    (1.75, 0.42, 2, 0.04), // 4: band highlight
  ];

  // Secondary facet glints relative to each anchor: (anchorIdx, dx, dy, len, offset, cycles, tilt)
  static const _subSpecs = [
    (0, -0.05, 0.05, 1.15, 0.34, 3, -0.08),
    (0, 0.05, 0.06, 1.20, 0.67, 2, 0.10),
    (0, 0.00, 0.09, 1.05, 0.19, 3, -0.05),
    (1, 0.05, 0.03, 1.10, 0.74, 3, 0.08),
    (1, 0.09, 0.06, 0.95, 0.46, 2, -0.06),
    (1, -0.02, 0.07, 0.95, 0.88, 3, 0.12),
    (2, -0.05, 0.03, 1.10, 0.08, 3, -0.08),
    (2, -0.09, 0.06, 0.95, 0.79, 2, 0.06),
    (2, 0.02, 0.07, 0.95, 0.31, 3, -0.12),
    (3, -0.03, 0.04, 0.90, 0.62, 2, 0.04),
    (3, 0.03, 0.04, 0.90, 0.16, 2, -0.04),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final base = math.min(size.width, size.height);
    if (base <= 0 || anchors.isEmpty) return;
    final smallBoost = base < 70 ? (1.0 + (70 - base) / 70 * 0.55) : 1.0;

    // 1. 5 Long signature razor-thin silver needle rays
    for (var i = 0; i < anchors.length && i < _heroSpecs.length; i++) {
      final (lenMul, offset, cycles, tilt) = _heroSpecs[i];
      final p = ((phase * cycles) + offset) % 1.0;
      final wave = math.sin(p * math.pi).clamp(0.0, 1.0);
      final intensity = math.pow(wave, 2.0).toDouble();
      if (intensity < 0.04) continue;

      final pt = anchors[i];
      final rawLen =
          base * 0.092 * lenMul * smallBoost * (0.48 + 0.52 * intensity);
      final rayLen = math.max(rawLen, 7.5 * (0.5 + 0.5 * intensity));
      final thinHalf = (base * 0.0075).clamp(0.55, 1.05);

      drawRazorNeedleRay(
        canvas,
        center: Offset(size.width * pt.dx, size.height * pt.dy),
        rayLen: rayLen,
        thinHalf: thinHalf,
        tilt: tilt,
        intensity: intensity,
        hero: true,
      );
    }

    // 2. Crisp secondary facet needle glints clustered on real gems/wings
    for (final (idx, dx, dy, lenMul, offset, cycles, tilt) in _subSpecs) {
      if (idx >= anchors.length) continue;
      final p = ((phase * cycles) + offset) % 1.0;
      final wave = math.sin(p * math.pi).clamp(0.0, 1.0);
      final intensity = math.pow(wave, 2.0).toDouble();
      if (intensity < 0.04) continue;

      final basePt = anchors[idx];
      final rayLen =
          base * 0.092 * lenMul * smallBoost * (0.48 + 0.52 * intensity);
      final thinHalf = (base * 0.0055).clamp(0.42, 0.80);

      drawRazorNeedleRay(
        canvas,
        center: Offset(
          size.width * (basePt.dx + dx),
          size.height * (basePt.dy + dy),
        ),
        rayLen: rayLen,
        thinHalf: thinHalf,
        tilt: tilt,
        intensity: intensity,
        hero: false,
      );
    }
  }

  @override
  bool shouldRepaint(_SilverGlintPainter oldDelegate) =>
      oldDelegate.phase != phase;
}

/// Draws a dazzling, razor-thin tapered silver-white needle gleam (straight
/// sharp silver light rays + tiny pinpoint diamond core, zero round bubbles).
void drawRazorNeedleRay(
  Canvas canvas, {
  required Offset center,
  required double rayLen,
  required double thinHalf,
  required double tilt,
  required double intensity,
  required bool hero,
}) {
  if (intensity < 0.03 || rayLen <= 0.5) return;
  canvas.save();
  canvas.translate(center.dx, center.dy);
  canvas.rotate(tilt);

  final rayPaint = Paint()
    ..blendMode = BlendMode.plus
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
  canvas.drawPath(_needleBeam(rayLen, thinHalf, vertical: true), rayPaint);
  // Horizontal razor-thin silver needle beam
  canvas.drawPath(
    _needleBeam(rayLen * 0.86, thinHalf * 0.92, vertical: false),
    rayPaint,
  );

  // Crisp shorter diagonal needle cross on peak flash
  if (intensity > 0.38) {
    final diagLen = rayLen * (hero ? 0.38 : 0.42);
    final diagHalf = math.max(0.35, thinHalf * 0.68);
    canvas.save();
    canvas.rotate(math.pi / 4);
    final diagPaint = Paint()
      ..blendMode = BlendMode.plus
      ..shader = RadialGradient(
        colors: [
          Colors.white.withValues(alpha: 0.92 * intensity),
          const Color(0xFFE2E8F0).withValues(alpha: 0.0),
        ],
      ).createShader(Rect.fromCircle(center: Offset.zero, radius: diagLen));
    canvas.drawPath(
      _needleBeam(diagLen, diagHalf, vertical: true),
      diagPaint,
    );
    canvas.drawPath(
      _needleBeam(diagLen, diagHalf, vertical: false),
      diagPaint,
    );
    canvas.restore();
  }

  // Tiny white-hot pinpoint center (strictly pinpoint, never a round bubble)
  canvas.drawCircle(
    Offset.zero,
    math.max(0.85, thinHalf * (hero ? 1.35 : 1.10)),
    Paint()
      ..blendMode = BlendMode.plus
      ..color = Colors.white.withValues(alpha: intensity),
  );

  canvas.restore();
}

Path _needleBeam(double len, double halfW, {required bool vertical}) => vertical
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
