import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../models/couple.dart';
import '../gifts/gift_parts.dart';
import 'animated_ring_picture.dart';
import 'ring_picture.dart';

class ProfileRingCard extends StatelessWidget {
  const ProfileRingCard({
    super.key,
    required this.state,
    required this.size,
    required this.onTap,
  });

  final CoupleState state;
  final double size;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final card = RepaintBoundary(
      child: CoupleRingButton(state: state, size: size, onTap: onTap),
    );
    final scroll = Scrollable.maybeOf(context)?.position.isScrollingNotifier;
    if (scroll == null) return card;
    return ValueListenableBuilder<bool>(
      valueListenable: scroll,
      child: card,
      builder: (_, scrolling, child) =>
          TickerMode(enabled: !scrolling, child: child!),
    );
  }
}

/// Shows the glowing Blessing couple banner next to the profile avatar when the
/// user has a partner, or the compact crystal-flame ring button when proposing
/// or answering a proposal.
class CoupleRingButton extends StatelessWidget {
  const CoupleRingButton({
    super.key,
    required this.state,
    required this.size,
    required this.onTap,
  });

  final CoupleState state;

  /// Base scale unit (compact ring height; banner scales proportionally).
  final double size;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final surface = Theme.of(context).scaffoldBackgroundColor;
    final couple = state.couple;
    final proposal = state.proposals.firstOrNull;
    final waiting = couple == null && proposal != null;
    final String label;
    if (couple != null) {
      label = 'Couple ring with ${couple.partner.fullName}';
    } else if (proposal != null) {
      label = proposal.incoming
          ? 'Proposal from ${proposal.person.fullName}'
          : 'Proposal waiting for an answer';
    } else {
      label = 'Propose with a ring';
    }

    if (couple != null) {
      return Semantics(
        button: true,
        label: label,
        excludeSemantics: true,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () {
            HapticFeedback.lightImpact();
            onTap();
          },
          child: _BlessingCoupleBanner(
            couple: couple,
            needsAnswer: state.needsAnswer,
            surface: surface,
            height: size,
          ),
        ),
      );
    }

    final (color, icon) = switch (state) {
      _ when state.needsAnswer => (const Color(0xFFE11D48), null),
      _ when waiting => (const Color(0xFF6B7280), Icons.schedule_rounded),
      _ => (const Color(0xFFE8562F), Icons.add_rounded),
    };
    final art = CoupleRingArt.of(proposal?.ringKey);
    return Semantics(
      button: true,
      label: label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          HapticFeedback.lightImpact();
          onTap();
        },
        child: Center(
          child: SizedBox(
            width: size * art.ringAspect,
            height: size,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned.fill(
                  child: CoupleRingPicture(
                    ringKey: proposal?.ringKey,
                    height: size,
                    width: size * art.ringAspect,
                    opacity: .90,
                  ),
                ),
                Positioned(
                  right: -size * .14,
                  bottom: -size * .06,
                  child: Container(
                    width: size * .42,
                    height: size * .42,
                    decoration: BoxDecoration(
                      color: color,
                      shape: BoxShape.circle,
                      border: Border.all(color: surface, width: 1.2),
                    ),
                    child: icon == null
                        ? null
                        : Icon(icon, size: size * .29, color: Colors.white),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _BlessingCoupleBanner extends StatefulWidget {
  const _BlessingCoupleBanner({
    required this.couple,
    required this.needsAnswer,
    required this.surface,
    required this.height,
  });

  final Couple couple;
  final bool needsAnswer;
  final Color surface;
  final double height;

  @override
  State<_BlessingCoupleBanner> createState() => _BlessingCoupleBannerState();
}

class _BlessingCoupleBannerState extends State<_BlessingCoupleBanner>
    with TickerProviderStateMixin {
  AnimationController? _wingCtrl;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncController();
  }

  @override
  void didUpdateWidget(_BlessingCoupleBanner oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.couple.ringKey != widget.couple.ringKey) {
      _syncController();
    }
  }

  void _syncController() {
    final needsAnim = CoupleRingArt.of(widget.couple.ringKey).isAnimated;
    if (needsAnim && _wingCtrl == null) {
      _wingCtrl = AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 2800),
      );
    } else if (!needsAnim && _wingCtrl != null) {
      _wingCtrl!.dispose();
      _wingCtrl = null;
    }
    final enabled = TickerMode.valuesOf(context).enabled;
    final ctrl = _wingCtrl;
    if (ctrl == null || ctrl.isAnimating == enabled) return;
    if (enabled) {
      ctrl.repeat();
    } else {
      ctrl.stop();
    }
  }

  @override
  void dispose() {
    _wingCtrl?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final couple = widget.couple;
    final height = widget.height;
    final art = CoupleRingArt.of(couple.ringKey);
    final width = height * 3.35;
    final pillTop = height * 0.13;
    final pillHeight = height * 0.74;
    final ringHeight = height * 0.88;
    final ringWidth = ringHeight * art.ringAspect;
    final frameHeight = height * 1.06;
    final frameWidth = frameHeight * art.frameAspect;
    final avatarRadius = frameWidth * art.frameHoleRadius;
    final avatarLeft = frameWidth * (art.frameHoleX - art.frameHoleRadius);
    final avatarTop = frameHeight * art.frameHoleY - avatarRadius;

    return SizedBox(
      width: width,
      height: height,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(
            child: CustomPaint(
              painter: _BlessingPillPainter(
                art: art,
                animation: _wingCtrl,
                pillTop: pillTop,
                pillHeight: pillHeight,
                pillLeft: ringWidth * 0.24,
                pillRight: width - frameWidth * 0.10,
                trimStart: ringWidth * 0.94,
                trimEnd: width - frameWidth * 0.88,
              ),
            ),
          ),
          // Left: equipped couple ring artwork (animated for luxury rings)
          Positioned(
            left: 0,
            top: (height - ringHeight) / 2,
            width: ringWidth,
            height: ringHeight,
            child: CoupleRingPicture(
              ringKey: couple.ringKey,
              height: ringHeight,
              width: ringWidth,
            ),
          ),
          // Center: Blessing + year
          Positioned(
            left: ringWidth * 0.90,
            right: frameWidth * 0.86,
            top: pillTop,
            height: pillHeight,
            child: MediaQuery(
              data: MediaQuery.of(context).copyWith(
                textScaler: TextScaler.noScaling,
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    'Blessing',
                    maxLines: 1,
                    overflow: TextOverflow.clip,
                    style: TextStyle(
                      fontFamily: 'SF Pro Rounded',
                      fontSize: height * 0.25,
                      fontWeight: FontWeight.w600,
                      color: Colors.white.withValues(alpha: 0.96),
                      height: 1.05,
                      shadows: const [
                        Shadow(
                          color: Color(0x99061133),
                          blurRadius: 3,
                          offset: Offset(0, 1),
                        ),
                      ],
                    ),
                  ),
                  SizedBox(height: height * 0.015),
                  Text(
                    '${couple.blessingValue}',
                    maxLines: 1,
                    overflow: TextOverflow.clip,
                    style: TextStyle(
                      fontFamily: 'SF Pro Rounded',
                      fontSize: height * 0.32,
                      fontWeight: FontWeight.w800,
                      color: Colors.white,
                      height: 1.0,
                      letterSpacing: 0.2,
                      shadows: const [
                        Shadow(
                          color: Color(0xAA061133),
                          blurRadius: 4,
                          offset: Offset(0, 1),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          // Right: partner avatar inside the star-wing crystal frame
          Positioned(
            right: -frameWidth * 0.06,
            top: (height - frameHeight) / 2 + height * 0.05,
            width: frameWidth,
            height: frameHeight,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned(
                  left: avatarLeft,
                  top: avatarTop,
                  child: PersonPicture(
                    person: couple.partner,
                    radius: avatarRadius,
                  ),
                ),
                Positioned.fill(
                  child: IgnorePointer(
                    child: art.animatedLayers != null && _wingCtrl != null
                        ? _AnimatedLuxuryAvatarFrame(
                            layers: art.animatedLayers!,
                            animation: _wingCtrl!,
                          )
                        : art.isAnimated && _wingCtrl != null
                            ? _SparklingLuxuryAvatarFrame(
                                frameImage: art.frameImage,
                                gemPos: art.frameGemPos ??
                                    const Offset(0.81, 0.81),
                                dropPos: art.frameDropPos ??
                                    const Offset(0.20, 0.18),
                                tint: art.starHaloColor,
                                animation: _wingCtrl!,
                              )
                            : Image(
                                image: art.frameImage,
                                fit: BoxFit.fill,
                                filterQuality: FilterQuality.medium,
                                gaplessPlayback: true,
                                excludeFromSemantics: true,
                              ),
                  ),
                ),
              ],
            ),
          ),
          if (widget.needsAnswer)
            Positioned(
              right: 0,
              top: 0,
              child: Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(
                  color: const Color(0xFFE11D48),
                  shape: BoxShape.circle,
                  border: Border.all(color: widget.surface, width: 1.4),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _AnimatedLuxuryAvatarFrame extends StatelessWidget {
  const _AnimatedLuxuryAvatarFrame({
    required this.layers,
    required this.animation,
  });

  final AnimatedRingLayers layers;
  final Animation<double> animation;

  static Widget _img(MemoryImage image) => Image(
        image: image,
        fit: BoxFit.fill,
        filterQuality: FilterQuality.medium,
        gaplessPlayback: true,
        excludeFromSemantics: true,
      );

  @override
  Widget build(BuildContext context) {
    final base = _img(layers.frameBase);
    final rightWing = _img(layers.frameWingRight);
    final leftWing = _img(layers.frameWingLeft);
    final heart = _img(layers.frameHeart);

    return AnimatedBuilder(
      animation: animation,
      builder: (_, __) {
        final t = animation.value;
        // Graceful side-wing flutter: opens smoothly outward & lifts inward
        final wave = math.sin(t * 2 * math.pi) * 0.76 +
            math.sin(t * 4 * math.pi - 0.4) * 0.24;
        final rightDeg = 2.3 + wave * 4.1;
        final leftDeg = -(1.8 + wave * 3.5);
        return Stack(
          clipBehavior: Clip.none,
          fit: StackFit.expand,
          children: [
            base,
            Transform.rotate(
              angle: rightDeg * math.pi / 180.0,
              alignment: layers.frameRightPivot,
              child: rightWing,
            ),
            Transform.rotate(
              angle: leftDeg * math.pi / 180.0,
              alignment: layers.frameLeftPivot,
              child: leftWing,
            ),
            heart,
            Positioned.fill(
              child: CustomPaint(
                painter: _FrameNeedleGlintPainter(
                  phase: t,
                  gemPos: layers.frameGemPos,
                  dropPos: layers.frameDropPos,
                  tint: layers.glintTint,
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Wing-free luxury avatar frame animation: cool silver metallic specular
/// sweep across the frame plus crisp razor-thin silver needle glints on its
/// signature gemstones (zero wings, zero round bubbles).
class _SparklingLuxuryAvatarFrame extends StatelessWidget {
  const _SparklingLuxuryAvatarFrame({
    required this.frameImage,
    required this.gemPos,
    required this.dropPos,
    required this.tint,
    required this.animation,
  });

  final MemoryImage frameImage;
  final Offset gemPos;
  final Offset dropPos;
  final Color tint;
  final Animation<double> animation;

  @override
  Widget build(BuildContext context) {
    final img = Image(
      image: frameImage,
      fit: BoxFit.fill,
      filterQuality: FilterQuality.medium,
      gaplessPlayback: true,
      excludeFromSemantics: true,
    );

    return AnimatedBuilder(
      animation: animation,
      builder: (_, __) {
        final t = animation.value;
        final sweepRaw = (t / 0.62).clamp(0.0, 1.0);
        final sweep = Curves.easeInOutCubic.transform(sweepRaw);
        final bandCenter = -0.50 + sweep * 2.00;
        final sweepStrength = t < 0.62
            ? math.sin(sweepRaw * math.pi).clamp(0.0, 1.0)
            : 0.0;

        return Stack(
          clipBehavior: Clip.none,
          fit: StackFit.expand,
          children: [
            ShaderMask(
              blendMode: BlendMode.srcATop,
              shaderCallback: (bounds) {
                if (sweepStrength <= 0.01) {
                  return const LinearGradient(
                    colors: [Colors.transparent, Colors.transparent],
                  ).createShader(bounds);
                }
                const half = 0.14;
                return LinearGradient(
                  begin: const Alignment(-1.0, -0.55),
                  end: const Alignment(1.0, 0.55),
                  colors: [
                    Colors.transparent,
                    const Color(0xFFE2E8F0)
                        .withValues(alpha: 0.14 * sweepStrength),
                    Colors.white.withValues(alpha: 0.36 * sweepStrength),
                    const Color(0xFFE2E8F0)
                        .withValues(alpha: 0.14 * sweepStrength),
                    Colors.transparent,
                  ],
                  stops: [
                    (bandCenter - half).clamp(0.0, 1.0),
                    (bandCenter - half * 0.40).clamp(0.0, 1.0),
                    bandCenter.clamp(0.0, 1.0),
                    (bandCenter + half * 0.40).clamp(0.0, 1.0),
                    (bandCenter + half).clamp(0.0, 1.0),
                  ],
                ).createShader(bounds);
              },
              child: img,
            ),
            Positioned.fill(
              child: CustomPaint(
                painter: _FrameNeedleGlintPainter(
                  phase: t,
                  gemPos: gemPos,
                  dropPos: dropPos,
                  tint: tint,
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Dazzling razor-thin silver needle glints on luxury frames' center gem and
/// hanging teardrop (zero round bubbles).
class _FrameNeedleGlintPainter extends CustomPainter {
  const _FrameNeedleGlintPainter({
    required this.phase,
    required this.gemPos,
    required this.dropPos,
    required this.tint,
  });

  final double phase;
  final Offset gemPos;
  final Offset dropPos;
  final Color tint;

  @override
  void paint(Canvas canvas, Size size) {
    final base = math.min(size.width, size.height);
    if (base <= 0) return;

    final points = [
      (gemPos.dx, gemPos.dy, 1.00, 0.10, 0.05),
      (dropPos.dx, dropPos.dy, 0.72, 0.62, -0.06),
      (0.920, 0.430, 0.76, 0.36, 0.10),
    ];

    for (final (px, py, scale, offset, tilt) in points) {
      final p = ((phase * 2) + offset) % 1.0;
      final wave = math.sin(p * math.pi).clamp(0.0, 1.0);
      final intensity = math.pow(wave, 2.0).toDouble();
      if (intensity < 0.05) continue;

      final len = math.max(base * 0.22 * scale, 7.0 * scale) *
          (0.45 + 0.55 * intensity);
      final halfW = (base * 0.011).clamp(0.48, 0.88);
      drawRazorNeedleRay(
        canvas,
        center: Offset(size.width * px, size.height * py),
        rayLen: len,
        thinHalf: halfW,
        tilt: tilt,
        intensity: intensity,
        hero: scale >= 1.0,
      );
    }
  }

  @override
  bool shouldRepaint(_FrameNeedleGlintPainter oldDelegate) =>
      oldDelegate.phase != phase || oldDelegate.tint != tint;
}

class _BlessingPillPainter extends CustomPainter {
  const _BlessingPillPainter({
    required this.art,
    required this.animation,
    required this.pillTop,
    required this.pillHeight,
    required this.pillLeft,
    required this.pillRight,
    required this.trimStart,
    required this.trimEnd,
  }) : super(repaint: animation);

  final CoupleRingArt art;
  final Animation<double>? animation;
  final double pillTop;
  final double pillHeight;
  final double pillLeft;
  final double pillRight;
  final double trimStart;
  final double trimEnd;

  @override
  void paint(Canvas canvas, Size size) {
    final radius = pillHeight / 2;
    final rect = Rect.fromLTRB(pillLeft, pillTop, pillRight, pillTop + pillHeight);
    final rrect = RRect.fromRectAndCorners(
      rect,
      topLeft: Radius.circular(radius * 0.85),
      bottomLeft: Radius.circular(radius * 0.85),
      topRight: Radius.circular(radius),
      bottomRight: Radius.circular(radius),
    );

    // 1. Deep pill fill fading smoothly to transparent on the left
    final fillPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.centerLeft,
        end: Alignment.centerRight,
        colors: art.pillFillColors,
        stops: const [0.0, 0.22, 0.56, 0.82, 1.0],
      ).createShader(rect);
    canvas.drawRRect(rrect, fillPaint);

    // Soft center glow inside the pill
    final innerGlow = Paint()
      ..shader = RadialGradient(
        center: const Alignment(0.05, 0.0),
        radius: 0.72,
        colors: [
          art.pillGlowColor,
          art.pillGlowColor.withValues(alpha: 0),
        ],
      ).createShader(rect);
    canvas.drawRRect(rrect, innerGlow);

    // 2. Glowing border fading on the left and wrapping the right arc
    final u = animation?.value;
    final borderShader = LinearGradient(
      begin: Alignment.centerLeft,
      end: Alignment.centerRight,
      colors: art.pillBorderColors,
      stops: const [0.0, 0.22, 0.55, 0.84, 1.0],
    ).createShader(rect);

    final glowBorder = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.6
      ..shader = borderShader
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.2);
    canvas.drawRRect(rrect, glowBorder);

    final crispBorder = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.25
      ..shader = borderShader;
    canvas.drawRRect(rrect, crispBorder);

    // 2b. Twin racing tapered white rim-light comets around the pill border (exact 7-Day Streak rim shimmer!)
    if (u != null) {
      _drawRacingRimComets(canvas, rrect, u);
    }

    // 3. Luminous 4-point star trim & dots along top and bottom borders
    _drawStarTrim(canvas, pillTop);
    _drawStarTrim(canvas, pillTop + pillHeight);

    // 4. Crisp razor-thin silver needle glints twinkling on the pill rim
    if (u != null) {
      final span = trimEnd - trimStart;
      if (span > 12) {
        final rimSparks = [
          (trimStart + span * 0.14, pillTop, 0.12),
          (trimStart + span * 0.82, pillTop + pillHeight, 0.62),
          (trimStart + span * 0.54, pillTop, 0.05),
        ];
        for (final (sx, sy, sp) in rimSparks) {
          final p = ((u * 2) + sp) % 1.0;
          final w = math.pow(math.sin(p * math.pi).clamp(0.0, 1.0), 2.0).toDouble();
          if (w <= 0.04) continue;
          drawRazorNeedleRay(
            canvas,
            center: Offset(sx, sy),
            rayLen: pillHeight * (0.16 + 0.18 * w),
            thinHalf: (pillHeight * 0.016).clamp(0.42, 0.72),
            tilt: 0.0,
            intensity: w * 0.92,
            hero: false,
          );
        }
      }
    }
  }

  /// Exact Flutter port of `7-Day Streak`'s racing tapered white rim-light comets.
  void _drawRacingRimComets(Canvas canvas, RRect rrect, double u) {
    final path = Path()..addRRect(rrect.deflate(0.8));
    final metrics = path.computeMetrics().toList();
    if (metrics.isEmpty) return;
    final metric = metrics.first;
    final total = metric.length;
    if (total <= 1) return;

    final scale = (pillHeight / 34.0).clamp(0.7, 1.35);
    const layers = [
      (0.24, 1.15, 0.16),
      (0.18, 1.35, 0.22),
      (0.13, 1.55, 0.30),
      (0.08, 1.75, 0.42),
      (0.045, 2.00, 0.75),
    ];

    for (final side in const [0.0, 0.5]) {
      final head = ((u + side) % 1.0) * total;
      for (final (frac, width, alpha) in layers) {
        final segLen = total * frac;
        final start = head - segLen;
        final paint = Paint()
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = width * scale
          ..blendMode = BlendMode.plus
          ..color = Colors.white.withValues(alpha: alpha);

        if (start >= 0) {
          canvas.drawPath(metric.extractPath(start, head), paint);
        } else {
          canvas.drawPath(metric.extractPath(total + start, total), paint);
          canvas.drawPath(metric.extractPath(0, head), paint);
        }
      }
    }
  }

  void _drawStarTrim(Canvas canvas, double y) {
    final span = trimEnd - trimStart;
    if (span <= 10) return;
    final count = span < 44 ? 4 : 6;
    final step = span / (count + 1);
    final s = (pillHeight / 30.0).clamp(0.72, 1.25);
    final haloPaint = Paint()
      ..color = art.starHaloColor
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, 1.4 * s);
    final starPaint = Paint()..color = art.starFillColor;
    final dotPaint = Paint()..color = art.starDotColor;

    canvas.drawCircle(Offset(trimStart + step * 0.25, y), 0.75 * s, dotPaint);
    canvas.drawCircle(Offset(trimEnd - step * 0.25, y), 0.75 * s, dotPaint);

    for (var i = 1; i <= count; i++) {
      final x = trimStart + step * i;
      final d = _diamondPath(x, y, 2.5 * s, 1.85 * s);
      canvas.drawPath(d, haloPaint);
      canvas.drawPath(d, starPaint);
      if (i < count) {
        canvas.drawCircle(Offset(x + step * 0.5, y), 0.65 * s, dotPaint);
      }
    }
  }

  Path _diamondPath(double cx, double cy, double rx, double ry) {
    final inner = math.min(rx, ry) * 0.34;
    return Path()
      ..moveTo(cx, cy - ry)
      ..quadraticBezierTo(cx + inner * 0.4, cy - inner * 0.4, cx + rx, cy)
      ..quadraticBezierTo(cx + inner * 0.4, cy + inner * 0.4, cx, cy + ry)
      ..quadraticBezierTo(cx - inner * 0.4, cy + inner * 0.4, cx - rx, cy)
      ..quadraticBezierTo(cx - inner * 0.4, cy - inner * 0.4, cx, cy - ry)
      ..close();
  }

  @override
  bool shouldRepaint(_BlessingPillPainter oldDelegate) =>
      oldDelegate.art.key != art.key ||
      oldDelegate.animation != animation ||
      oldDelegate.pillTop != pillTop ||
      oldDelegate.pillHeight != pillHeight ||
      oldDelegate.pillLeft != pillLeft ||
      oldDelegate.pillRight != pillRight ||
      oldDelegate.trimStart != trimStart ||
      oldDelegate.trimEnd != trimEnd;
}
