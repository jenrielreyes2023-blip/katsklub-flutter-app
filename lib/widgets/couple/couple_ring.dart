import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../models/couple.dart';
import '../gifts/gift_parts.dart';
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
            width: size * ringAspect,
            height: size,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned.fill(
                  child: Image(
                    image: diamondRingImage,
                    filterQuality: FilterQuality.medium,
                    gaplessPlayback: true,
                    excludeFromSemantics: true,
                    opacity: const AlwaysStoppedAnimation(.90),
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

class _BlessingCoupleBanner extends StatelessWidget {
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
  Widget build(BuildContext context) {
    final width = height * 3.35;
    final pillTop = height * 0.13;
    final pillHeight = height * 0.74;
    final ringHeight = height * 0.88;
    final ringWidth = ringHeight * ringAspect;
    final frameHeight = height * 1.06;
    final frameWidth = frameHeight * coupleFrameAspect;
    final avatarRadius = frameWidth * coupleFrameHoleRadius;
    final avatarLeft = frameWidth * (coupleFrameHoleX - coupleFrameHoleRadius);
    final avatarTop = frameHeight * coupleFrameHoleY - avatarRadius;

    return SizedBox(
      width: width,
      height: height,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(
            child: CustomPaint(
              painter: _BlessingPillPainter(
                pillTop: pillTop,
                pillHeight: pillHeight,
                pillLeft: ringWidth * 0.24,
                pillRight: width - frameWidth * 0.10,
                trimStart: ringWidth * 0.94,
                trimEnd: width - frameWidth * 0.88,
              ),
            ),
          ),
          // Left: glowing ice-crystal flame ring
          Positioned(
            left: 0,
            top: (height - ringHeight) / 2,
            width: ringWidth,
            height: ringHeight,
            child: Image(
              image: diamondRingImage,
              filterQuality: FilterQuality.medium,
              gaplessPlayback: true,
              excludeFromSemantics: true,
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
                    child: Image(
                      image: coupleAvatarFrameImage,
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
          if (needsAnswer)
            Positioned(
              right: 0,
              top: 0,
              child: Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(
                  color: const Color(0xFFE11D48),
                  shape: BoxShape.circle,
                  border: Border.all(color: surface, width: 1.4),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _BlessingPillPainter extends CustomPainter {
  const _BlessingPillPainter({
    required this.pillTop,
    required this.pillHeight,
    required this.pillLeft,
    required this.pillRight,
    required this.trimStart,
    required this.trimEnd,
  });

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

    // 1. Deep royal-blue pill fill fading smoothly to transparent on the left
    final fillPaint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.centerLeft,
        end: Alignment.centerRight,
        colors: [
          Color(0x000A1A52),
          Color(0xE011276E),
          Color(0xF51A368E),
          Color(0xF5132B74),
          Color(0xF00D205C),
        ],
        stops: [0.0, 0.22, 0.56, 0.82, 1.0],
      ).createShader(rect);
    canvas.drawRRect(rrect, fillPaint);

    // Soft center sapphire glow inside the pill
    final innerGlow = Paint()
      ..shader = RadialGradient(
        center: const Alignment(0.05, 0.0),
        radius: 0.72,
        colors: [
          const Color(0x553B75F6),
          const Color(0x0012286E),
        ],
      ).createShader(rect);
    canvas.drawRRect(rrect, innerGlow);

    // 2. Glowing cyan border fading on the left and wrapping the right arc
    final borderShader = const LinearGradient(
      begin: Alignment.centerLeft,
      end: Alignment.centerRight,
      colors: [
        Color(0x0022D3EE),
        Color(0xCC22D3EE),
        Color(0xFF38BDF8),
        Color(0xFF7DD3FC),
        Color(0xFF38BDF8),
      ],
      stops: [0.0, 0.22, 0.55, 0.84, 1.0],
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

    // 3. White 4-point diamond star trim & dots along top and bottom borders
    _drawStarTrim(canvas, pillTop);
    _drawStarTrim(canvas, pillTop + pillHeight);
  }

  void _drawStarTrim(Canvas canvas, double y) {
    final span = trimEnd - trimStart;
    if (span <= 10) return;
    final count = span < 44 ? 4 : 6;
    final step = span / (count + 1);
    final s = (pillHeight / 30.0).clamp(0.72, 1.25);
    final haloPaint = Paint()
      ..color = const Color(0xAA67E8F9)
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, 1.4 * s);
    final starPaint = Paint()..color = Colors.white;
    final dotPaint = Paint()..color = const Color(0xDDE0F7FF);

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
      oldDelegate.pillTop != pillTop ||
      oldDelegate.pillHeight != pillHeight ||
      oldDelegate.pillLeft != pillLeft ||
      oldDelegate.pillRight != pillRight ||
      oldDelegate.trimStart != trimStart ||
      oldDelegate.trimEnd != trimEnd;
}
