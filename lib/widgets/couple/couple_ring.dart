import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../models/couple.dart';
import '../gifts/gift_parts.dart';
import 'animated_ring_picture.dart';
import 'ring_picture.dart';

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
    with SingleTickerProviderStateMixin {
  AnimationController? _wingCtrl;

  @override
  void initState() {
    super.initState();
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
      )..repeat();
    } else if (!needsAnim && _wingCtrl != null) {
      _wingCtrl!.dispose();
      _wingCtrl = null;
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

    Widget buildPill() {
      final ctrl = _wingCtrl;
      if (ctrl == null) {
        return CustomPaint(
          painter: _BlessingPillPainter(
            art: art,
            pillTop: pillTop,
            pillHeight: pillHeight,
            pillLeft: ringWidth * 0.24,
            pillRight: width - frameWidth * 0.10,
            trimStart: ringWidth * 0.94,
            trimEnd: width - frameWidth * 0.88,
          ),
        );
      }
      return AnimatedBuilder(
        animation: ctrl,
        builder: (_, __) => CustomPaint(
          painter: _BlessingPillPainter(
            art: art,
            animPhase: ctrl.value,
            pillTop: pillTop,
            pillHeight: pillHeight,
            pillLeft: ringWidth * 0.24,
            pillRight: width - frameWidth * 0.10,
            trimStart: ringWidth * 0.94,
            trimEnd: width - frameWidth * 0.88,
          ),
        ),
      );
    }

    return SizedBox(
      width: width,
      height: height,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(child: buildPill()),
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

/// Crisp `7-Day Streak`-style additive sparks on luxury frames' center gem and
/// hanging teardrop.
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
      (gemPos.dx, gemPos.dy, 1.05, 0.35),
      (dropPos.dx, dropPos.dy, 0.72, 0.80),
    ];

    for (final (px, py, scale, offset) in points) {
      final w = math.max(0.0, math.sin(2 * math.pi * (phase + offset)));
      if (w <= 0.02) continue;
      final r = math.max(base * (0.09 + 0.14 * w) * scale, 5.5 * scale * w);
      drawStreakSpark(
        canvas,
        center: Offset(size.width * px, size.height * py),
        radius: r,
        alpha: w,
        glowColor: tint,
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
    this.animPhase,
    required this.pillTop,
    required this.pillHeight,
    required this.pillLeft,
    required this.pillRight,
    required this.trimStart,
    required this.trimEnd,
  });

  final CoupleRingArt art;
  final double? animPhase;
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

    // 1b. For luxury animated banners: 7-Day Streak style glossy top highlight,
    // rising glowing orbs inside the pill, and twin racing rim-light comets!
    final u = animPhase;
    if (u != null) {
      final tint = art.animatedLayers?.glintTint ?? Colors.white;
      canvas.save();
      canvas.clipRRect(rrect);

      // Subtle glossy upper glass reflection (like 7-Day Streak pill)
      final glossRect = Rect.fromLTWH(
        pillLeft + pillHeight * 0.35,
        pillTop + 1.5,
        (pillRight - pillLeft) - pillHeight * 0.70,
        pillHeight * 0.36,
      );
      if (glossRect.width > 4) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(glossRect, Radius.circular(glossRect.height / 2)),
          Paint()
            ..shader = LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Colors.white.withValues(alpha: 0.24),
                Colors.white.withValues(alpha: 0.02),
              ],
            ).createShader(glossRect),
        );
      }

      // Soft rising luminous orbs drifting upward inside the pill
      final span = trimEnd - trimStart;
      if (span > 12) {
        for (var i = 0; i < 8; i++) {
          final v = (u + i * 0.13 + (i % 3) * 0.21) % 1.0;
          final a = math.min(1.0, math.sin(math.pi * v) * 1.45);
          if (a <= 0.02) continue;
          final x = trimStart +
              ((i + 0.35) / 8) * span +
              math.sin(2 * math.pi * (v + i * 0.19)) * pillHeight * 0.07;
          final y = pillTop + pillHeight + 2 - v * (pillHeight + 4);
          final orbR = (pillHeight * (0.032 + (i % 3) * 0.014)).clamp(0.7, 2.2);
          drawGlowingOrb(canvas, Offset(x, y), orbR, a * 0.72, tint);
        }
      }

      // Crisp twin slanted glossy sheen sweeping across pill (exact 7-Day Streak proportions)
      final vSweep = (u - 0.08) / 0.42;
      if (vSweep > 0.0 && vSweep < 1.0) {
        final sweepW = pillRight - pillLeft;
        final x = pillLeft - pillHeight * 0.7 + vSweep * (sweepW + pillHeight * 1.4);
        canvas.save();
        // Slant matrix skewX(-0.45)
        final m = Matrix4.identity()..setEntry(0, 1, -0.45);
        canvas.transform(m.storage);
        final tx = x + pillTop * 0.45;
        final mainW = pillHeight * 0.78;
        final mainRect = Rect.fromLTWH(tx - mainW / 2, pillTop, mainW, pillHeight);
        canvas.drawRect(
          mainRect,
          Paint()
            ..blendMode = BlendMode.plus
            ..shader = LinearGradient(
              colors: [
                Colors.white.withValues(alpha: 0.0),
                Colors.white.withValues(alpha: 0.34),
                Colors.white.withValues(alpha: 0.0),
              ],
            ).createShader(mainRect),
        );
        final trailW = pillHeight * 0.10;
        canvas.drawRect(
          Rect.fromLTWH(tx + mainW * 0.56, pillTop, trailW, pillHeight),
          Paint()
            ..blendMode = BlendMode.plus
            ..color = Colors.white.withValues(alpha: 0.20),
        );
        canvas.restore();
      }

      canvas.restore();
    }

    // 2. Glowing border fading on the left and wrapping the right arc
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

    // 4. Crisp 7-Day Streak-style sparks twinkling on the pill rim
    if (u != null) {
      final tint = art.animatedLayers?.glintTint ?? Colors.white;
      final span = trimEnd - trimStart;
      if (span > 12) {
        final rimSparks = [
          (trimStart + span * 0.14, pillTop, 0.12),
          (trimStart + span * 0.82, pillTop + pillHeight, 0.62),
          (trimStart + span * 0.54, pillTop, 0.05),
        ];
        for (final (sx, sy, sp) in rimSparks) {
          final w = math.max(0.0, math.sin(2 * math.pi * (u + sp)));
          if (w <= 0.02) continue;
          drawStreakSpark(
            canvas,
            center: Offset(sx, sy),
            radius: pillHeight * (0.14 + 0.18 * w),
            alpha: w * 0.92,
            glowColor: tint,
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
      oldDelegate.animPhase != animPhase ||
      oldDelegate.pillTop != pillTop ||
      oldDelegate.pillHeight != pillHeight ||
      oldDelegate.pillLeft != pillLeft ||
      oldDelegate.pillRight != pillRight ||
      oldDelegate.trimStart != trimStart ||
      oldDelegate.trimEnd != trimEnd;
}
