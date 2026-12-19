import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'jackaroo_board_layout.dart';
import 'jackaroo_engine.dart';
import 'jackaroo_models.dart';

/// Sparkle / burst particle emitted on capture, swap, or Home entry.
class JackarooParticle {
  const JackarooParticle({
    required this.origin,
    required this.angle,
    required this.speed,
    required this.color,
    required this.radius,
    this.isStar = false,
    this.gravity = 0.0,
  });

  final Offset origin;
  final double angle;
  final double speed;
  final Color color;
  final double radius;
  final bool isStar;
  final double gravity;
}

/// Expanding shockwave / landing ripple ring on the wooden board.
class JackarooRipple {
  const JackarooRipple({
    required this.center,
    required this.color,
    required this.maxRadius,
    this.strokeWidth = 2.6,
    this.delay = 0.0,
  });

  final Offset center;
  final Color color;
  final double maxRadius;
  final double strokeWidth;
  final double delay;
}

/// Smooth 120fps marble motion along track/home waypoints or curved swap arcs.
class MarbleMotionAnim {
  const MarbleMotionAnim({
    required this.marbleId,
    required this.owner,
    required this.waypoints,
    this.isProtectedAtEnd = false,
    this.isKingKill = false,
    this.isSwapArc = false,
    this.swapCurveSign = 1.0,
    this.trailColor,
  });

  final int marbleId;
  final int owner;
  final List<Offset> waypoints;
  final bool isProtectedAtEnd;
  final bool isKingKill;
  final bool isSwapArc;
  final double swapCurveSign;
  final Color? trailColor;

  /// Evaluates smooth ground `(x, y)` + vertical lift height + squash-stretch + roll angle
  /// at normalized animation time [t] in `0..1`.
  ({Offset ground, double lift, double scaleX, double scaleY, double rollAngle})
      sample(double rawT) {
    final t = rawT.clamp(0.0, 1.0);
    if (waypoints.isEmpty) {
      return (
        ground: Offset.zero,
        lift: 0,
        scaleX: 1,
        scaleY: 1,
        rollAngle: 0,
      );
    }
    if (waypoints.length == 1) {
      return (
        ground: waypoints.first,
        lift: 0,
        scaleX: 1,
        scaleY: 1,
        rollAngle: 0,
      );
    }

    // Special curved quadratic Bezier arc for Jack Swap (marbles pass cleanly around each other)
    if (isSwapArc && waypoints.length == 2) {
      final p0 = waypoints.first;
      final p1 = waypoints.last;
      final mid = Offset.lerp(p0, p1, 0.5)!;
      final delta = p1 - p0;
      final len = delta.distance;
      final nx = len > 0.001 ? -delta.dy / len : 0.0;
      final ny = len > 0.001 ? delta.dx / len : 0.0;
      final bow = math.min(54.0, len * 0.34) * swapCurveSign;
      final ctrl = Offset(mid.dx + nx * bow, mid.dy + ny * bow);
      final eased = Curves.easeInOutCubic.transform(t);
      final inv = 1.0 - eased;
      final ground = Offset(
        inv * inv * p0.dx + 2 * inv * eased * ctrl.dx + eased * eased * p1.dx,
        inv * inv * p0.dy + 2 * inv * eased * ctrl.dy + eased * eased * p1.dy,
      );
      final lift = math.sin(eased * math.pi) * 16.0;
      final pop = 1.0 + math.sin(eased * math.pi) * 0.16;
      return (
        ground: ground,
        lift: lift,
        scaleX: pop,
        scaleY: pop,
        rollAngle: eased * math.pi * 2.5,
      );
    }

    // Reserve the final 13% of the timeline for a gentle elastic settle into the carved wooden hole
    const movePhaseEnd = 0.87;
    if (t >= movePhaseEnd) {
      final settleT = ((t - movePhaseEnd) / (1.0 - movePhaseEnd)).clamp(0.0, 1.0);
      final wave = math.sin(settleT * math.pi * 1.45) * (1.0 - settleT);
      final sx = 1.0 + wave * 0.11;
      final sy = 1.0 - wave * 0.09;
      return (
        ground: waypoints.last,
        lift: 0.0,
        scaleX: sx,
        scaleY: sy,
        rollAngle: (waypoints.length - 1) * 1.55,
      );
    }

    // Smooth global acceleration & deceleration across the entire journey
    final moveT = (t / movePhaseEnd).clamp(0.0, 1.0);
    final segments = waypoints.length - 1;
    final isShortHop = segments <= 4;
    final easedGlobal = isShortHop
        ? Curves.easeInOutQuad.transform(moveT)
        : Curves.easeInOutCubic.transform(moveT);
    final scaled = easedGlobal * segments;
    final segIdx = scaled.floor().clamp(0, segments - 1);
    final localT = (scaled - segIdx).clamp(0.0, 1.0);

    // Smooth Catmull-Rom spline interpolation so 90° board corners & Home turns curve silkily!
    final ground = _catmullRom(waypoints, segIdx, localT);

    // Short moves (1–4 steps / deploy): graceful tactile hop arcs into each hole
    // Long moves (5–13 steps): silky continuous rolling glide along the wooden groove!
    double lift;
    double stretch;
    if (segments == 1) {
      // Single-step move or Base Deploy: lush smooth parabola
      lift = math.pow(math.sin(localT * math.pi), 0.88).toDouble() * 17.0;
      stretch = 1.0 + math.sin(localT * math.pi) * 0.11;
    } else if (isShortHop) {
      // 2–4 step smooth rhythmic hops
      final hopWave = math.pow(math.sin(localT * math.pi), 0.90).toDouble();
      lift = hopWave * 9.5;
      stretch = 1.0 + hopWave * 0.065;
    } else {
      // 5–13 step buttery continuous marble glide along the carved wood rail
      final glideArch = math.sin(easedGlobal * math.pi);
      final subtleGrooveRipple = math.sin(localT * math.pi) * 2.2;
      lift = glideArch * (isKingKill ? 9.5 : 5.2) + subtleGrooveRipple;
      stretch = 1.0 + glideArch * 0.06;
    }

    return (
      ground: ground,
      lift: lift,
      scaleX: stretch,
      scaleY: stretch,
      rollAngle: scaled * 1.55,
    );
  }

  static Offset _catmullRom(List<Offset> pts, int segIdx, double t) {
    if (pts.length <= 2) {
      return Offset.lerp(pts.first, pts.last, t)!;
    }
    final p0 = pts[(segIdx - 1).clamp(0, pts.length - 1)];
    final p1 = pts[segIdx];
    final p2 = pts[(segIdx + 1).clamp(0, pts.length - 1)];
    final p3 = pts[(segIdx + 2).clamp(0, pts.length - 1)];
    final t2 = t * t;
    final t3 = t2 * t;
    // Centripetal-like soft Catmull-Rom (tension = 0.5) for ultra-clean corner rounding without overshoot
    final x = 0.5 *
        ((2 * p1.dx) +
            (-p0.dx + p2.dx) * t +
            (2 * p0.dx - 5 * p1.dx + 4 * p2.dx - p3.dx) * t2 +
            (-p0.dx + 3 * p1.dx - 3 * p2.dx + p3.dx) * t3);
    final y = 0.5 *
        ((2 * p1.dy) +
            (-p0.dy + p2.dy) * t +
            (2 * p0.dy - 5 * p1.dy + 4 * p2.dy - p3.dy) * t2 +
            (-p0.dy + 3 * p1.dy - 3 * p2.dy + p3.dy) * t3);
    return Offset(x, y);
  }
}

/// Parabolic knock-back flying animation when a marble is captured back to its Kennel.
class KnockbackMarbleAnim {
  const KnockbackMarbleAnim({
    required this.marbleId,
    required this.owner,
    required this.from,
    required this.to,
    this.startDelay = 0.0,
  });

  final int marbleId;
  final int owner;
  final Offset from;
  final Offset to;
  final double startDelay;

  ({Offset ground, double lift, double scale, double rollAngle, bool active})
      sample(double rawT) {
    if (rawT < startDelay) {
      return (
        ground: from,
        lift: 0,
        scale: 1.0,
        rollAngle: 0,
        active: false,
      );
    }
    final local = ((rawT - startDelay) / (1.0 - startDelay)).clamp(0.0, 1.0);
    final eased = Curves.easeOutCubic.transform(local);
    final ground = Offset.lerp(from, to, eased)!;
    // Dramatic high flying knockback arc!
    final lift = math.sin(local * math.pi) * 44.0;
    final scale = 1.0 + math.sin(local * math.pi) * 0.25;
    return (
      ground: ground,
      lift: lift,
      scale: scale,
      rollAngle: local * math.pi * 4.5,
      active: true,
    );
  }
}

/// Mutable repaint-driven VFX container read directly by [JackarooBoardPainter]
/// at 60–120fps with ZERO Flutter widget rebuilds (`setState`) per frame.
class JackarooVfxState {
  List<MarbleMotionAnim> motions = const [];
  List<KnockbackMarbleAnim> knockbacks = const [];
  List<JackarooParticle> particles = const [];
  List<JackarooRipple> ripples = const [];

  double motionProgress = 0.0;
  double knockbackProgress = 0.0;
  double vfxProgress = 0.0;
  double pulsePhase = 0.0;

  /// Optional loaded R2 wood board texture image.
  ui.Image? woodBoardImage;

  void clearAnimations() {
    motions = const [];
    knockbacks = const [];
    motionProgress = 0.0;
    knockbackProgress = 0.0;
  }
}

/// High-frame-rate (60–120fps) Jackaroo wooden board & crystal marble renderer.
class JackarooBoardPainter extends CustomPainter {
  JackarooBoardPainter({
    required Listenable repaint,
    required this.vfx,
    required this.marbles,
    required this.seats,
    required this.currentPlayer,
    this.perspectiveSeat = 0,
    this.selectableMarbleIds = const {},
    this.selectedMarbleId,
    this.previewTrackIndices = const {},
    this.previewHomeTargets = const [],
  }) : super(repaint: repaint);

  final JackarooVfxState vfx;
  final List<JackarooMarble> marbles;
  final List<JackarooSeatProfile> seats;
  final int currentPlayer;
  final int perspectiveSeat;
  final Set<int> selectableMarbleIds;
  final int? selectedMarbleId;
  final Set<int> previewTrackIndices;
  final List<({int owner, int homeIndex})> previewHomeTargets;

  @override
  void paint(Canvas canvas, Size size) {
    final s = math.min(size.width, size.height);
    final holeR = JackarooBoardLayout.holeRadius(s);
    final marbleR = JackarooBoardLayout.marbleRadius(s);

    _drawWoodenBoard(canvas, s);
    _drawTrackGrooves(canvas, s);
    _drawKennelPockets(canvas, s, holeR);
    _drawHomeLanes(canvas, s, holeR);
    _drawTrackHoles(canvas, s, holeR);
    _drawDestinationPreviews(canvas, s, holeR);
    _drawRipples(canvas);
    _drawMotionTrails(canvas, marbleR);
    _drawMarbles(canvas, s, marbleR);
    _drawParticles(canvas);
  }

  void _drawWoodenBoard(Canvas canvas, double s) {
    final outerRect = Rect.fromLTWH(0, 0, s, s);
    final outerRRect = RRect.fromRectAndRadius(outerRect, Radius.circular(s * 0.065));

    final woodImg = vfx.woodBoardImage;
    if (woodImg != null) {
      // Draw loaded R2 luxury carved wooden tabletop texture cleanly clipped to rounded board
      canvas.save();
      canvas.clipRRect(outerRRect);
      paintImage(
        canvas: canvas,
        rect: outerRect,
        image: woodImg,
        fit: BoxFit.cover,
        filterQuality: FilterQuality.medium,
      );
      // Warm subtle vignette to enhance marble contrast
      canvas.drawRect(
        outerRect,
        Paint()
          ..shader = RadialGradient(
            colors: [
              Colors.transparent,
              Colors.black.withValues(alpha: 0.22),
            ],
            stops: const [0.68, 1.0],
          ).createShader(outerRect),
      );
      canvas.restore();

      canvas.drawRRect(
        outerRRect.deflate(1.0),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6
          ..color = const Color(0xFFE5BA73).withValues(alpha: 0.55),
      );
    } else {
      // Procedural walnut/oak fallback while R2 texture caches or if offline
      final rimPaint = Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF5D3A1A), Color(0xFF3E230E), Color(0xFF2B1708)],
        ).createShader(outerRect);
      canvas.drawRRect(outerRRect, rimPaint);

      canvas.drawRRect(
        outerRRect.deflate(s * 0.008),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5
          ..color = const Color(0xFFD4A75E).withValues(alpha: 0.45),
      );

      final innerRect = outerRect.deflate(s * 0.024);
      final innerRRect = RRect.fromRectAndRadius(innerRect, Radius.circular(s * 0.048));
      final woodPaint = Paint()
        ..shader = const RadialGradient(
          center: Alignment(0.0, -0.15),
          radius: 0.92,
          colors: [Color(0xFFC89B65), Color(0xFFA77541), Color(0xFF835529)],
        ).createShader(innerRect);
      canvas.drawRRect(innerRRect, woodPaint);

      final grainPaint = Paint()
        ..color = const Color(0xFF4A2B11).withValues(alpha: 0.07)
        ..strokeWidth = 1.0;
      canvas.save();
      canvas.clipRRect(innerRRect);
      for (int i = 1; i < 24; i++) {
        final y = (s / 24) * i;
        canvas.drawLine(Offset(0, y), Offset(s, y + (i.isEven ? 3 : -3)), grainPaint);
      }
      canvas.restore();
    }

    // Inner recessed emerald felt arena (center discard card sits here)
    final centerRect = Rect.fromCenter(
      center: Offset(s * 0.5, s * 0.5),
      width: s * 0.305,
      height: s * 0.305,
    );
    final centerRRect =
        RRect.fromRectAndRadius(centerRect, Radius.circular(s * 0.046));
    canvas.drawRRect(
      centerRRect.shift(const Offset(0, 2)),
      Paint()..color = Colors.black.withValues(alpha: 0.35),
    );
    canvas.drawRRect(
      centerRRect,
      Paint()
        ..shader = const RadialGradient(
          colors: [Color(0xFF215B42), Color(0xFF133827)],
        ).createShader(centerRect),
    );
    canvas.drawRRect(
      centerRRect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0
        ..color = const Color(0xFFE5BA73).withValues(alpha: 0.65),
    );
  }

  void _drawTrackGrooves(Canvas canvas, double s) {
    final path = Path();
    for (int i = 0; i < JackarooEngine.trackLength; i++) {
      final pt =
          JackarooBoardLayout.trackPoint(i, s, perspectiveSeat: perspectiveSeat);
      if (i == 0) {
        path.moveTo(pt.dx, pt.dy);
      } else {
        path.lineTo(pt.dx, pt.dy);
      }
    }
    path.close();

    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = s * 0.024
        ..color = const Color(0xFF3B1F0A).withValues(alpha: 0.32),
    );

    // Directional chevron near each player's Base Start Cell
    for (int p = 0; p < JackarooEngine.playerCount; p++) {
      final start = JackarooEngine.startCell(p);
      final p0 = JackarooBoardLayout.trackPoint(start, s,
          perspectiveSeat: perspectiveSeat);
      final p1 = JackarooBoardLayout.trackPoint(
        (start + 1) % JackarooEngine.trackLength,
        s,
        perspectiveSeat: perspectiveSeat,
      );
      final mid = Offset.lerp(p0, p1, 0.52)!;
      final dir = p1 - p0;
      final len = dir.distance;
      if (len > 0.001) {
        final ux = dir.dx / len;
        final uy = dir.dy / len;
        final px = -uy;
        final py = ux;
        final sz = s * 0.0115;
        final arrow = Path()
          ..moveTo(mid.dx + ux * sz, mid.dy + uy * sz)
          ..lineTo(mid.dx - ux * sz * 0.6 + px * sz * 0.72,
              mid.dy - uy * sz * 0.6 + py * sz * 0.72)
          ..lineTo(mid.dx - ux * sz * 0.6 - px * sz * 0.72,
              mid.dy - uy * sz * 0.6 - py * sz * 0.72)
          ..close();
        canvas.drawPath(
          arrow,
          Paint()..color = seats[p].color.withValues(alpha: 0.92),
        );
      }
    }
  }

  void _drawKennelPockets(Canvas canvas, double s, double holeR) {
    final pulse = 0.5 + 0.5 * math.sin(vfx.pulsePhase * 2 * math.pi);
    for (int p = 0; p < JackarooEngine.playerCount; p++) {
      final pts = List.generate(
        JackarooEngine.marblesPerPlayer,
        (slot) => JackarooBoardLayout.kennelPoint(p, slot, s,
            perspectiveSeat: perspectiveSeat),
      );
      final center = Offset(
        pts.map((e) => e.dx).reduce((a, b) => a + b) / pts.length,
        pts.map((e) => e.dy).reduce((a, b) => a + b) / pts.length,
      );

      final isActive = p == currentPlayer;
      final pocketRect = Rect.fromCenter(
        center: center,
        width: s * 0.165,
        height: s * 0.155,
      );
      final pocketRRect =
          RRect.fromRectAndRadius(pocketRect, Radius.circular(s * 0.032));

      if (isActive) {
        canvas.drawRRect(
          pocketRRect.inflate(2.5),
          Paint()
            ..color = seats[p].color.withValues(alpha: 0.16 + 0.14 * pulse)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6),
        );
      }

      canvas.drawRRect(
        pocketRRect,
        Paint()..color = const Color(0xFF2E1708).withValues(alpha: 0.56),
      );
      canvas.drawRRect(
        pocketRRect,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = isActive ? 2.4 : 1.3
          ..color = seats[p].color.withValues(alpha: isActive ? 0.96 : 0.45),
      );

      for (final pt in pts) {
        _drawHole(canvas, pt, holeR * 1.15, accentRing: seats[p].color);
      }
    }
  }

  void _drawHomeLanes(Canvas canvas, double s, double holeR) {
    for (int p = 0; p < JackarooEngine.playerCount; p++) {
      final gate = JackarooBoardLayout.trackPoint(
          JackarooEngine.homeGateCell(p), s,
          perspectiveSeat: perspectiveSeat);
      final lastHome = JackarooBoardLayout.homePoint(
          p, JackarooEngine.homeLength - 1, s,
          perspectiveSeat: perspectiveSeat);

      canvas.drawLine(
        gate,
        lastHome,
        Paint()
          ..strokeWidth = holeR * 1.45
          ..strokeCap = StrokeCap.round
          ..color = seats[p].color.withValues(alpha: 0.30),
      );

      for (int h = 0; h < JackarooEngine.homeLength; h++) {
        final pt = JackarooBoardLayout.homePoint(p, h, s,
            perspectiveSeat: perspectiveSeat);
        _drawHole(canvas, pt, holeR * 1.10, accentRing: seats[p].color, isHome: true);
      }
    }
  }

  void _drawTrackHoles(Canvas canvas, double s, double holeR) {
    final startCells = <int, int>{
      for (int p = 0; p < JackarooEngine.playerCount; p++)
        JackarooEngine.startCell(p): p,
    };
    final gateCells = <int, int>{
      for (int p = 0; p < JackarooEngine.playerCount; p++)
        JackarooEngine.homeGateCell(p): p,
    };

    for (int i = 0; i < JackarooEngine.trackLength; i++) {
      final pt =
          JackarooBoardLayout.trackPoint(i, s, perspectiveSeat: perspectiveSeat);
      if (startCells.containsKey(i)) {
        final owner = startCells[i]!;
        _drawHole(
          canvas,
          pt,
          holeR * 1.24,
          accentRing: seats[owner].color,
          isBaseStart: true,
        );
      } else if (gateCells.containsKey(i)) {
        final owner = gateCells[i]!;
        _drawHole(
          canvas,
          pt,
          holeR * 1.10,
          accentRing: seats[owner].accentColor,
        );
      } else {
        _drawHole(canvas, pt, holeR);
      }
    }
  }

  void _drawHole(
    Canvas canvas,
    Offset center,
    double radius, {
    Color? accentRing,
    bool isBaseStart = false,
    bool isHome = false,
  }) {
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..shader = const RadialGradient(
          center: Alignment(-0.28, -0.28),
          colors: [Color(0xFF3E220D), Color(0xFF1E0E04)],
        ).createShader(Rect.fromCircle(center: center, radius: radius)),
    );

    if (accentRing != null) {
      canvas.drawCircle(
        center,
        radius + 1.2,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = isBaseStart ? 2.4 : (isHome ? 1.9 : 1.4)
          ..color = accentRing.withValues(alpha: isBaseStart ? 0.96 : 0.80),
      );
      if (isBaseStart) {
        canvas.drawCircle(
          center,
          radius * 0.44,
          Paint()..color = accentRing.withValues(alpha: 0.48),
        );
      }
    } else {
      canvas.drawCircle(
        center,
        radius,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.85
          ..color = const Color(0xFFF3D5A3).withValues(alpha: 0.34),
      );
    }
  }

  void _drawDestinationPreviews(Canvas canvas, double s, double holeR) {
    if (previewTrackIndices.isEmpty && previewHomeTargets.isEmpty) return;
    final pulse = 0.5 + 0.5 * math.sin(vfx.pulsePhase * 2 * math.pi);

    void drawTarget(Offset pt) {
      canvas.drawCircle(
        pt,
        holeR * (1.55 + 0.42 * pulse),
        Paint()
          ..color = const Color(0xFF38BDF8).withValues(alpha: 0.28 + 0.22 * pulse),
      );
      canvas.drawCircle(
        pt,
        holeR * 1.18,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5
          ..color = const Color(0xFF7DD3FC),
      );
      canvas.drawCircle(
        pt,
        holeR * 0.50,
        Paint()..color = Colors.white.withValues(alpha: 0.95),
      );
    }

    for (final t in previewTrackIndices) {
      drawTarget(
          JackarooBoardLayout.trackPoint(t, s, perspectiveSeat: perspectiveSeat));
    }
    for (final h in previewHomeTargets) {
      drawTarget(JackarooBoardLayout.homePoint(h.owner, h.homeIndex, s,
          perspectiveSeat: perspectiveSeat));
    }
  }

  void _drawRipples(Canvas canvas) {
    if (vfx.ripples.isEmpty || vfx.vfxProgress <= 0 || vfx.vfxProgress >= 1) {
      return;
    }
    for (final r in vfx.ripples) {
      if (vfx.vfxProgress < r.delay) continue;
      final t = ((vfx.vfxProgress - r.delay) / (1.0 - r.delay)).clamp(0.0, 1.0);
      final eased = Curves.easeOutCubic.transform(t);
      final radius = r.maxRadius * (0.25 + 0.75 * eased);
      final alpha = (1.0 - t).clamp(0.0, 1.0);
      canvas.drawCircle(
        r.center,
        radius,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = r.strokeWidth * (1.0 - 0.55 * t)
          ..color = r.color.withValues(alpha: alpha * 0.9),
      );
    }
  }

  void _drawMotionTrails(Canvas canvas, double marbleR) {
    if (vfx.motions.isEmpty) return;
    final t = vfx.motionProgress;
    if (t <= 0.02 || t >= 0.94) return;

    for (final m in vfx.motions) {
      final trailColor = m.trailColor ??
          (m.isKingKill
              ? const Color(0xFFFF6B2C)
              : (m.isSwapArc ? const Color(0xFFC084FC) : seats[m.owner].accentColor));
      const trailSamples = 7;
      for (int i = 1; i <= trailSamples; i++) {
        final backT = (t - i * 0.032).clamp(0.0, 1.0);
        final sample = m.sample(backT);
        final fade = (1.0 - i / (trailSamples + 1)) * 0.48;
        final pos = Offset(sample.ground.dx, sample.ground.dy - sample.lift);
        canvas.drawCircle(
          pos,
          marbleR * (0.78 - i * 0.08),
          Paint()..color = trailColor.withValues(alpha: fade),
        );
      }
    }
  }

  void _drawMarbles(Canvas canvas, double s, double marbleR) {
    final animatingIds = <int>{
      for (final m in vfx.motions) m.marbleId,
      for (final k in vfx.knockbacks) k.marbleId,
    };
    final pulse = 0.5 + 0.5 * math.sin(vfx.pulsePhase * 2 * math.pi);

    // 1. Static marbles resting in holes
    for (final m in marbles) {
      if (animatingIds.contains(m.id)) continue;
      final pos = JackarooBoardLayout.marblePosition(m, s,
          perspectiveSeat: perspectiveSeat);
      final isSelected = selectedMarbleId == m.id;
      final isSelectable = selectableMarbleIds.contains(m.id);

      if (isSelected) {
        canvas.drawCircle(
          pos,
          marbleR * 1.62,
          Paint()
            ..color = Colors.white.withValues(alpha: 0.34)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
        );
        canvas.drawCircle(
          pos,
          marbleR * 1.46,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.6
            ..color = Colors.white,
        );
      } else if (isSelectable) {
        canvas.drawCircle(
          pos,
          marbleR * (1.30 + 0.30 * pulse),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.3
            ..color = const Color(0xFFFDE047).withValues(alpha: 0.65 + 0.35 * pulse),
        );
      }

      _drawCrystalMarble(
        canvas,
        groundCenter: pos,
        lift: isSelected ? 4.0 : 0.0,
        r: marbleR,
        scaleX: isSelected ? 1.12 : 1.0,
        scaleY: isSelected ? 1.12 : 1.0,
        rollAngle: 0.0,
        seat: seats[m.owner],
        isProtected: m.isBaseProtected,
      );
    }

    // 2. Actively moving marbles (120fps smooth rolling glide + squash/stretch)
    for (final anim in vfx.motions) {
      final st = anim.sample(vfx.motionProgress);
      _drawCrystalMarble(
        canvas,
        groundCenter: st.ground,
        lift: st.lift,
        r: marbleR,
        scaleX: st.scaleX,
        scaleY: st.scaleY,
        rollAngle: st.rollAngle,
        seat: seats[anim.owner],
        isProtected: anim.isProtectedAtEnd && vfx.motionProgress > 0.84,
        glowColor: anim.isKingKill
            ? const Color(0xFFFF6B2C)
            : (anim.isSwapArc ? const Color(0xFFC084FC) : null),
      );
    }

    // 3. Captured marbles flying back to Kennel in parabolic knock-back arcs!
    for (final kb in vfx.knockbacks) {
      final st = kb.sample(vfx.knockbackProgress);
      _drawCrystalMarble(
        canvas,
        groundCenter: st.ground,
        lift: st.lift,
        r: marbleR,
        scaleX: st.scale,
        scaleY: st.scale,
        rollAngle: st.rollAngle,
        seat: seats[kb.owner],
        isProtected: false,
        glowColor: st.active ? const Color(0xFFEF4444) : null,
      );
    }
  }

  /// Draws a realistic 3D crystal glass marble with dynamic ground shadow,
  /// subsurface caustic glow, rolling specular highlight, and base-shield ring.
  void _drawCrystalMarble(
    Canvas canvas, {
    required Offset groundCenter,
    required double lift,
    required double r,
    required double scaleX,
    required double scaleY,
    required double rollAngle,
    required JackarooSeatProfile seat,
    bool isProtected = false,
    Color? glowColor,
  }) {
    final center = Offset(groundCenter.dx, groundCenter.dy - lift);

    // 1. Dynamic contact shadow on the wooden board (softens & shrinks as marble lifts!)
    final shadowScale = (1.0 - lift * 0.009).clamp(0.55, 1.05);
    final shadowAlpha = (0.48 - lift * 0.0065).clamp(0.14, 0.48);
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(
          groundCenter.dx + 1.4 + lift * 0.14,
          groundCenter.dy + 2.4 + lift * 0.18,
        ),
        width: r * 2.05 * shadowScale,
        height: r * 1.72 * shadowScale,
      ),
      Paint()
        ..color = Colors.black.withValues(alpha: shadowAlpha)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, 1.8 + lift * 0.12),
    );

    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.scale(scaleX, scaleY);

    // Optional action aura (King kill fire / Jack swap violet)
    if (glowColor != null) {
      canvas.drawCircle(
        Offset.zero,
        r * 1.38,
        Paint()
          ..color = glowColor.withValues(alpha: 0.40)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6),
      );
    }

    // 2. Deep translucent crystal sphere body
    final spherePaint = Paint()
      ..shader = RadialGradient(
        center: const Alignment(-0.34, -0.38),
        radius: 0.96,
        colors: [
          Color.lerp(seat.color, Colors.white, 0.62)!,
          seat.color,
          Color.lerp(seat.color, Colors.black, 0.48)!,
        ],
        stops: const [0.0, 0.48, 1.0],
      ).createShader(Rect.fromCircle(center: Offset.zero, radius: r));
    canvas.drawCircle(Offset.zero, r, spherePaint);

    // 3. Internal glass swirl / caustic glow (rotates slightly as marble rolls!)
    final swirlX = math.cos(rollAngle) * r * 0.22;
    final swirlY = math.sin(rollAngle) * r * 0.22;
    canvas.drawCircle(
      Offset(r * 0.20 + swirlX * 0.35, r * 0.26 + swirlY * 0.35),
      r * 0.44,
      Paint()
        ..shader = RadialGradient(
          colors: [
            Color.lerp(seat.accentColor, Colors.white, 0.45)!
                .withValues(alpha: 0.62),
            Colors.transparent,
          ],
        ).createShader(
          Rect.fromCircle(
            center: Offset(r * 0.20 + swirlX * 0.35, r * 0.26 + swirlY * 0.35),
            radius: r * 0.44,
          ),
        ),
    );

    // 4. Primary glossy studio specular reflection (top-left)
    canvas.save();
    canvas.rotate(-0.45);
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(-r * 0.14, -r * 0.38),
        width: r * 0.60,
        height: r * 0.30,
      ),
      Paint()..color = Colors.white.withValues(alpha: 0.78),
    );
    canvas.restore();

    // Secondary crisp pinpoint glint
    canvas.drawCircle(
      Offset(-r * 0.40, -r * 0.08),
      r * 0.11,
      Paint()..color = Colors.white.withValues(alpha: 0.55),
    );

    // Subtle glass rim edge
    canvas.drawCircle(
      Offset.zero,
      r,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.15
        ..color = Colors.white.withValues(alpha: 0.44),
    );

    // 5. Golden protection shield ring when protected on Base Start Cell
    if (isProtected) {
      canvas.drawCircle(
        Offset.zero,
        r * 1.22,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.2
          ..color = const Color(0xFFFACC15),
      );
    }

    canvas.restore();
  }

  void _drawParticles(Canvas canvas) {
    final t = vfx.vfxProgress;
    if (vfx.particles.isEmpty || t <= 0 || t >= 1) return;
    final alpha = (1.0 - t).clamp(0.0, 1.0);
    final eased = Curves.easeOutCubic.transform(t);

    for (final p in vfx.particles) {
      final dist = p.speed * eased;
      final pos = Offset(
        p.origin.dx + math.cos(p.angle) * dist,
        p.origin.dy + math.sin(p.angle) * dist + p.gravity * t * t,
      );
      final rad = p.radius * (1.0 - 0.55 * t);
      final paint = Paint()..color = p.color.withValues(alpha: alpha);

      if (p.isStar) {
        // 4-point crisp sparkle diamond
        final path = Path()
          ..moveTo(pos.dx, pos.dy - rad * 1.7)
          ..lineTo(pos.dx + rad * 0.55, pos.dy - rad * 0.55)
          ..lineTo(pos.dx + rad * 1.7, pos.dy)
          ..lineTo(pos.dx + rad * 0.55, pos.dy + rad * 0.55)
          ..lineTo(pos.dx, pos.dy + rad * 1.7)
          ..lineTo(pos.dx - rad * 0.55, pos.dy + rad * 0.55)
          ..lineTo(pos.dx - rad * 1.7, pos.dy)
          ..lineTo(pos.dx - rad * 0.55, pos.dy - rad * 0.55)
          ..close();
        canvas.drawPath(path, paint);
      } else {
        canvas.drawCircle(pos, rad, paint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant JackarooBoardPainter oldDelegate) =>
      oldDelegate.marbles != marbles ||
      oldDelegate.currentPlayer != currentPlayer ||
      oldDelegate.perspectiveSeat != perspectiveSeat ||
      oldDelegate.selectedMarbleId != selectedMarbleId ||
      oldDelegate.selectableMarbleIds != selectableMarbleIds ||
      oldDelegate.previewTrackIndices != previewTrackIndices ||
      oldDelegate.previewHomeTargets != previewHomeTargets;
}
