import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'uno_models.dart';

enum UnoSpecialFxType {
  skip,
  reverse,
  drawStack,
  wildColor,
  unoShout,
  caught,
}

class UnoSpecialFxEvent {
  const UnoSpecialFxEvent({
    required this.id,
    required this.type,
    required this.color,
    required this.label,
    this.sublabel,
    this.clockwise = true,
    this.stackCount = 0,
  });

  final int id;
  final UnoSpecialFxType type;
  final UnoColor color;
  final String label;
  final String? sublabel;
  final bool clockwise;
  final int stackCount;
}

/// Dramatic full-arena visual effect overlay for every UNO special card
/// (Skip slash ring, Reverse swirling arrows, +2/+4/+6/+8 shockwave,
/// Wild color wave, UNO! starburst, and Caught +2 flash).
class UnoSpecialFxOverlay extends StatelessWidget {
  const UnoSpecialFxOverlay({
    required this.event,
    required this.animation,
    super.key,
  });

  final UnoSpecialFxEvent event;
  final Animation<double> animation;

  @override
  Widget build(BuildContext context) {
    final primary = event.color == UnoColor.wild
        ? const Color(0xFFF5B237)
        : unoPrimaryColor(event.color);
    final light = event.color == UnoColor.wild
        ? const Color(0xFFFDE68A)
        : unoLightColor(event.color);

    return IgnorePointer(
      child: AnimatedBuilder(
        animation: animation,
        builder: (_, __) {
          final t = animation.value.clamp(0.0, 1.0);
          if (t >= 1.0) return const SizedBox.shrink();

          // Quick spring pop-in (0..0.18), steady hold (0.18..0.72), clean fade-out (0.72..1.0)
          final pop = t < 0.18
              ? Curves.easeOutBack.transform(t / 0.18)
              : (t > 0.75 ? 1.0 + (t - 0.75) * 0.25 : 1.0);
          final opacity = t < 0.10
              ? (t / 0.10)
              : (t > 0.72 ? (1.0 - (t - 0.72) / 0.28).clamp(0.0, 1.0) : 1.0);

          return Stack(
            fit: StackFit.expand,
            alignment: Alignment.center,
            children: [
              CustomPaint(
                painter: _SpecialFxPainter(
                  type: event.type,
                  t: t,
                  primary: primary,
                  light: light,
                  clockwise: event.clockwise,
                ),
              ),
              Center(
                child: Opacity(
                  opacity: opacity,
                  child: Transform.scale(
                    scale: pop.clamp(0.4, 1.35),
                    child: _buildCenterBadge(primary, light),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildCenterBadge(Color primary, Color light) {
    final isUno = event.type == UnoSpecialFxType.unoShout;
    final isCaught = event.type == UnoSpecialFxType.caught;
    final badgeGrad = isUno
        ? const [Color(0xFFFF5E3A), Color(0xFFF59E0B)]
        : isCaught
            ? const [Color(0xFFFF4B4B), Color(0xFF991B1B)]
            : [light, primary];

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          padding: EdgeInsets.symmetric(
            horizontal: isUno ? 28 : 22,
            vertical: isUno ? 12 : 9,
          ),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: badgeGrad,
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(28),
            border: Border.all(
              color: Colors.white.withValues(alpha: 0.95),
              width: 2.6,
            ),
            boxShadow: [
              BoxShadow(
                color: badgeGrad.first.withValues(alpha: 0.72),
                blurRadius: 24,
                spreadRadius: 2,
              ),
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.50),
                blurRadius: 12,
                offset: const Offset(0, 5),
              ),
            ],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(_iconForType(), color: Colors.white, size: isUno ? 30 : 25),
              const SizedBox(width: 8),
              Stack(
                children: [
                  Text(
                    event.label,
                    style: TextStyle(
                      fontSize: isUno ? 30 : 23,
                      fontWeight: FontWeight.w900,
                      fontStyle: FontStyle.italic,
                      letterSpacing: 1.0,
                      foreground: Paint()
                        ..style = PaintingStyle.stroke
                        ..strokeWidth = 4.0
                        ..strokeJoin = StrokeJoin.round
                        ..color = Colors.black.withValues(alpha: 0.65),
                    ),
                  ),
                  Text(
                    event.label,
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: isUno ? 30 : 23,
                      fontWeight: FontWeight.w900,
                      fontStyle: FontStyle.italic,
                      letterSpacing: 1.0,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        if (event.sublabel != null && event.sublabel!.isNotEmpty) ...[
          const SizedBox(height: 6),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 3.5),
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.76),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: light.withValues(alpha: 0.8),
                width: 1.2,
              ),
            ),
            child: Text(
              event.sublabel!,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 12,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.4,
              ),
            ),
          ),
        ],
      ],
    );
  }

  IconData _iconForType() {
    switch (event.type) {
      case UnoSpecialFxType.skip:
        return Icons.block_rounded;
      case UnoSpecialFxType.reverse:
        return event.clockwise
            ? Icons.rotate_right_rounded
            : Icons.rotate_left_rounded;
      case UnoSpecialFxType.drawStack:
        return Icons.bolt_rounded;
      case UnoSpecialFxType.wildColor:
        return Icons.auto_awesome_rounded;
      case UnoSpecialFxType.unoShout:
        return Icons.campaign_rounded;
      case UnoSpecialFxType.caught:
        return Icons.gavel_rounded;
    }
  }
}

class _SpecialFxPainter extends CustomPainter {
  const _SpecialFxPainter({
    required this.type,
    required this.t,
    required this.primary,
    required this.light,
    required this.clockwise,
  });

  final UnoSpecialFxType type;
  final double t;
  final Color primary;
  final Color light;
  final bool clockwise;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final maxR = math.min(size.width, size.height) * 0.52;
    final fade = (1.0 - t).clamp(0.0, 1.0);

    // 1. Expanding radial shockwave ring (strongest on Wild Color & Draw Stack)
    final r1 = maxR * (0.22 + 0.95 * Curves.easeOutCubic.transform(t));
    canvas.drawCircle(
      center,
      r1,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = (type == UnoSpecialFxType.wildColor ? 9.0 : 5.5) * fade
        ..color = light.withValues(alpha: 0.72 * fade),
    );

    if (t > 0.12) {
      final t2 = ((t - 0.12) / 0.88).clamp(0.0, 1.0);
      final r2 = maxR * (0.18 + 0.85 * Curves.easeOut.transform(t2));
      canvas.drawCircle(
        center,
        r2,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3.2 * (1.0 - t2)
          ..color = Colors.white.withValues(alpha: 0.55 * (1.0 - t2)),
      );
    }

    // 2. Type-specific graphic flourish
    if (type == UnoSpecialFxType.reverse) {
      final dir = clockwise ? 1.0 : -1.0;
      final spin = dir * t * math.pi * 1.85;
      final arcR = maxR * 0.56;
      final rect = Rect.fromCircle(center: center, radius: arcR);
      final arcPaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 6.0 * (0.3 + 0.7 * fade)
        ..strokeCap = StrokeCap.round
        ..color = light.withValues(alpha: 0.85 * fade);

      for (final base in [0.0, math.pi]) {
        final start = base + spin;
        canvas.drawArc(rect, start, dir * math.pi * 0.62, false, arcPaint);
        final tipAngle = start + dir * math.pi * 0.62;
        final tip = Offset(
          center.dx + arcR * math.cos(tipAngle),
          center.dy + arcR * math.sin(tipAngle),
        );
        canvas.drawCircle(
          tip,
          5.5 * fade,
          Paint()..color = Colors.white.withValues(alpha: 0.92 * fade),
        );
      }
    } else if (type == UnoSpecialFxType.skip) {
      final r = maxR * (0.40 + 0.18 * t);
      final p = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 6.0 * fade
        ..strokeCap = StrokeCap.round
        ..color = light.withValues(alpha: 0.78 * fade);
      canvas.drawCircle(center, r, p);
      final d = r * 0.70;
      canvas.drawLine(
        Offset(center.dx - d, center.dy - d),
        Offset(center.dx + d, center.dy + d),
        p,
      );
    } else if (type == UnoSpecialFxType.unoShout ||
        type == UnoSpecialFxType.wildColor ||
        type == UnoSpecialFxType.drawStack) {
      // Sparkling celebratory burst particles radiating outward
      const count = 16;
      final ease = Curves.easeOutQuart.transform(t);
      for (int i = 0; i < count; i++) {
        final ang = (2 * math.pi * i / count) + (i.isEven ? 0.12 : -0.08);
        final dist = maxR * (0.20 + (0.65 + (i % 3) * 0.14) * ease);
        final pos = Offset(
          center.dx + dist * math.cos(ang),
          center.dy + dist * math.sin(ang),
        );
        final col = i % 3 == 0
            ? Colors.white
            : (i.isEven ? light : const Color(0xFFFDE047));
        final pr = (3.0 + (i % 3) * 1.4) * fade;
        if (i % 2 == 0) {
          final star = Path()
            ..moveTo(pos.dx, pos.dy - pr * 1.6)
            ..quadraticBezierTo(pos.dx, pos.dy, pos.dx + pr * 1.6, pos.dy)
            ..quadraticBezierTo(pos.dx, pos.dy, pos.dx, pos.dy + pr * 1.6)
            ..quadraticBezierTo(pos.dx, pos.dy, pos.dx - pr * 1.6, pos.dy)
            ..close();
          canvas.drawPath(
              star, Paint()..color = col.withValues(alpha: 0.92 * fade));
        } else {
          canvas.drawCircle(
              pos, pr, Paint()..color = col.withValues(alpha: 0.85 * fade));
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant _SpecialFxPainter oldDelegate) =>
      oldDelegate.t != t || oldDelegate.type != type;
}
