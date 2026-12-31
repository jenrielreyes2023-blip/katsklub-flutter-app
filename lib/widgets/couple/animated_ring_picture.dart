import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'ring_picture.dart';

/// Displays a couple ring image. Luxury rings (`art.isAnimated`) render with
/// gracefully fluttering wings, twin slanted specular light sweep, rising glow
/// orbs, and crisp additive 4-point `7-Day Streak`-style sparks when [animate]
/// is true.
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
    duration: const Duration(milliseconds: 2800),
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
    final layers = widget.art.animatedLayers;
    final leftWing = layers != null ? _layerImg(layers.ringWingLeft) : null;
    final rightWing = layers != null ? _layerImg(layers.ringWingRight) : null;
    final bodyImg =
        _layerImg(layers != null ? layers.ringBody : widget.art.ringImage);
    final glintTint = layers?.glintTint ?? const Color(0xFFFFF6C8);
    final glints = layers?.ringGlints ?? const [Offset(0.50, 0.35)];

    final content = AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final u = _controller.value;

        // Graceful wing flutter wave
        final flutter = math.sin(u * 2 * math.pi) * 0.72 +
            math.sin(u * 4 * math.pi - 0.5) * 0.28;
        final wingAngle = flutter * (4.8 * math.pi / 180.0);

        // Twin slanted specular light sweep matching 7-Day Streak timing (u: 0.08..0.50)
        final v = (u - 0.08) / 0.42;
        final hasSweep = v > 0.0 && v < 1.0;
        final bandCenter = -0.35 + v * 1.70;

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
              // 1. Ring with fluttering wings + twin slanted streak-style sheen
              ShaderMask(
                blendMode: BlendMode.srcATop,
                shaderCallback: (bounds) {
                  if (!hasSweep) {
                    return const LinearGradient(
                      colors: [Colors.transparent, Colors.transparent],
                    ).createShader(bounds);
                  }
                  final c = bandCenter;
                  // Main sheen + crisp trailing thin accent line (just like 7-Day Streak)
                  return LinearGradient(
                    begin: const Alignment(-1.0, -0.45),
                    end: const Alignment(1.0, 0.45),
                    colors: [
                      Colors.transparent,
                      Colors.white.withValues(alpha: 0.44),
                      Colors.transparent,
                      Colors.white.withValues(alpha: 0.24),
                      Colors.transparent,
                    ],
                    stops: [
                      (c - 0.14).clamp(0.0, 1.0),
                      c.clamp(0.0, 1.0),
                      (c + 0.14).clamp(0.0, 1.0),
                      (c + 0.20).clamp(0.0, 1.0),
                      (c + 0.24).clamp(0.0, 1.0),
                    ],
                  ).createShader(bounds);
                },
                child: ringStack,
              ),
              // 2. Additive 7-Day Streak-style crisp sparks & gentle rising glow orbs
              Positioned.fill(
                child: IgnorePointer(
                  child: CustomPaint(
                    painter: _StreakStyleRingSparkPainter(
                      u: u,
                      tint: glintTint,
                      anchors: glints,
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

/// Paints crisp additive 4-point `7-Day Streak`-style sparks (`inner = 0.09*r`,
/// `outer = 1.05*r`, soft radial glow halo) plus delicate rising glow orbs.
class _StreakStyleRingSparkPainter extends CustomPainter {
  const _StreakStyleRingSparkPainter({
    required this.u,
    required this.tint,
    required this.anchors,
  });

  final double u;
  final Color tint;
  final List<Offset> anchors;

  static const _phases = [0.10, 0.62, 0.35, 0.80, 0.05];

  @override
  void paint(Canvas canvas, Size size) {
    final base = math.min(size.width, size.height);
    if (base <= 0) return;

    // 1. Gentle rising luminous orbs (like 7-Day Streak embers, tinted to the ring)
    if (base >= 44) {
      for (var i = 0; i < 6; i++) {
        final v = (u + i * 0.17 + 0.09) % 1.0;
        final a = math.min(1.0, math.sin(math.pi * v) * 1.45);
        if (a <= 0.02) continue;
        final x = size.width * (0.18 + (i + 0.3) * 0.11) +
            math.sin(2 * math.pi * (v + i * 0.23)) * base * 0.03;
        final y = size.height * (0.72 - v * 0.62);
        final r = base * (0.014 + (i % 3) * 0.005);
        drawGlowingOrb(canvas, Offset(x, y), r, a * 0.82, tint);
      }
    }

    // 2. Crisp 7-Day Streak sparks anchored strictly on the ring's real jewels
    final smallBoost = base < 64 ? (1.0 + (64 - base) / 64 * 0.45) : 1.0;
    for (var i = 0; i < anchors.length && i < _phases.length; i++) {
      final w = math.max(0.0, math.sin(2 * math.pi * (u + _phases[i])));
      if (w <= 0.02) continue;
      final pt = anchors[i];
      final isHero = i == 0;
      final r = (base * (isHero ? 0.075 : 0.055) +
              base * (isHero ? 0.115 : 0.085) * w) *
          smallBoost;
      drawStreakSpark(
        canvas,
        center: Offset(size.width * pt.dx, size.height * pt.dy),
        radius: math.max(r, isHero ? 5.5 * w : 3.8 * w),
        alpha: w,
        glowColor: tint,
      );
    }
  }

  @override
  bool shouldRepaint(_StreakStyleRingSparkPainter oldDelegate) =>
      oldDelegate.u != u || oldDelegate.tint != tint;
}

/// Exact Flutter port of `spark()` from `7-Day Streak` (`ach.html`):
/// additive radial glow + crisp razor-slender 4-point white star (`0.09*r` waist, `1.05*r` tips).
void drawStreakSpark(
  Canvas canvas, {
  required Offset center,
  required double radius,
  required double alpha,
  Color glowColor = Colors.white,
}) {
  if (alpha <= 0.01 || radius <= 0.5) return;
  canvas.save();
  canvas.translate(center.dx, center.dy);

  // 1. Additive luminous radial glow (0.0 -> 0.25 -> 1.0)
  final glowPaint = Paint()
    ..blendMode = BlendMode.plus
    ..shader = RadialGradient(
      colors: [
        Colors.white.withValues(alpha: alpha),
        glowColor.withValues(alpha: 0.40 * alpha),
        glowColor.withValues(alpha: 0.0),
      ],
      stops: const [0.0, 0.25, 1.0],
    ).createShader(Rect.fromCircle(center: Offset.zero, radius: radius));
  canvas.drawCircle(Offset.zero, radius, glowPaint);

  // 2. Crisp pure-white razor-thin 4-point spark polygon (exact 0.09 / 1.05 proportions)
  final star = Path();
  for (var i = 0; i < 8; i++) {
    final angle = i * math.pi / 4;
    final d = i.isOdd ? radius * 0.09 : radius * 1.05;
    final x = math.cos(angle) * d;
    final y = math.sin(angle) * d;
    if (i == 0) {
      star.moveTo(x, y);
    } else {
      star.lineTo(x, y);
    }
  }
  star.close();
  canvas.drawPath(
    star,
    Paint()
      ..blendMode = BlendMode.plus
      ..color = Colors.white.withValues(alpha: alpha),
  );
  canvas.restore();
}

/// Soft additive glowing orb matching `7-Day Streak`'s rising embers.
void drawGlowingOrb(
  Canvas canvas,
  Offset center,
  double radius,
  double alpha,
  Color tint,
) {
  if (alpha <= 0.01 || radius <= 0.3) return;
  final rr = radius * 2.4;
  canvas.drawCircle(
    center,
    rr,
    Paint()
      ..blendMode = BlendMode.plus
      ..shader = RadialGradient(
        colors: [
          Colors.white.withValues(alpha: alpha),
          tint.withValues(alpha: 0.72 * alpha),
          tint.withValues(alpha: 0.0),
        ],
        stops: const [0.0, 0.40, 1.0],
      ).createShader(Rect.fromCircle(center: center, radius: rr)),
  );
}
