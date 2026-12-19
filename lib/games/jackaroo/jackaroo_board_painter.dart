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

/// Smooth 60–120fps marble motion along track/home waypoints or curved swap arcs.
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

  /// Evaluates silky ground `(x, y)` + vertical hop height + squash/stretch + roll angle
  /// at normalized animation time [rawT] in `0..1`.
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

    // Smooth curved quadratic Bezier arc for Jack Swap (marbles pass cleanly around each other)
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
      final lift = math.sin(eased * math.pi) * 18.0;
      final pop = 1.0 + math.sin(eased * math.pi) * 0.16;
      return (
        ground: ground,
        lift: lift,
        scaleX: pop,
        scaleY: pop,
        rollAngle: eased * math.pi * 2.5,
      );
    }

    // Reserve the final 10% for a gentle elastic settle into the carved wooden hole
    const movePhaseEnd = 0.90;
    if (t >= movePhaseEnd) {
      final settleT = ((t - movePhaseEnd) / (1.0 - movePhaseEnd)).clamp(0.0, 1.0);
      final wave = math.sin(settleT * math.pi * 1.2) * (1.0 - settleT);
      final sx = 1.0 + wave * 0.09;
      final sy = 1.0 - wave * 0.08;
      return (
        ground: waypoints.last,
        lift: 0.0,
        scaleX: sx,
        scaleY: sy,
        rollAngle: (waypoints.length - 1) * 1.55,
      );
    }

    final moveT = (t / movePhaseEnd).clamp(0.0, 1.0);
    final segments = waypoints.length - 1;

    // Gentle global pace curve (almost linear in the middle so every step knock
    // lands evenly and predictably without erratic speeding up / slowing down!)
    final easedGlobal = segments == 1
        ? Curves.easeOutCubic.transform(moveT)
        : (0.18 * Curves.easeInOutSine.transform(moveT) + 0.82 * moveT);

    final scaled = easedGlobal * segments;
    final segIdx = scaled.floor().clamp(0, segments - 1);
    final rawLocalT = (scaled - segIdx).clamp(0.0, 1.0);
    // Subtle per-hop easing gives each hole-to-hole jump a tactile crisp snap
    final localT = segments == 1
        ? rawLocalT
        : Curves.easeInOutSine.transform(rawLocalT);

    // Direct linear segment interpolation between adjacent holes avoids spline corner wobble
    final ground = Offset.lerp(waypoints[segIdx], waypoints[segIdx + 1], localT)!;

    // Crisp parabolic hop height per step (tall arc on deploy/1-step, rhythmic hops on multi-step)
    final hopSin = math.sin(rawLocalT * math.pi);
    final double lift;
    final double stretch;
    if (segments == 1) {
      lift = hopSin * 18.0;
      stretch = 1.0 + hopSin * 0.12;
    } else if (segments <= 5) {
      lift = hopSin * 10.5;
      stretch = 1.0 + hopSin * 0.075;
    } else {
      lift = hopSin * (isKingKill ? 9.5 : 7.5);
      stretch = 1.0 + hopSin * 0.06;
    }

    return (
      ground: ground,
      lift: lift,
      scaleX: stretch,
      scaleY: stretch,
      rollAngle: scaled * 1.55,
    );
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

  /// Pre-rendered high-DPI 3D crystal marble sprites (one per seat 0..3)
  /// so drawing 16 marbles at 120fps allocates ZERO GPU shaders per frame!
  final Map<int, ui.Image> marbleSprites = {};

  void clearAnimations() {
    motions = const [];
    knockbacks = const [];
    motionProgress = 0.0;
    knockbackProgress = 0.0;
  }

  void disposeSprites() {
    for (final img in marbleSprites.values) {
      img.dispose();
    }
    marbleSprites.clear();
  }

  /// Pre-renders crisp 3× high-DPI 3D crystal marble sprites into GPU textures
  /// once at match start. Eliminates 5,000+ shader allocations/sec!
  static Future<Map<int, ui.Image>> buildMarbleSprites(
    List<JackarooSeatProfile> seats,
  ) async {
    const int size = 96; // Crisp at up to 3x DPR for ~32dp max marble diameter
    const double half = size / 2.0;
    const double r = half * 0.86;
    final out = <int, ui.Image>{};

    for (final seat in seats) {
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(
        recorder,
        const Rect.fromLTWH(0, 0, 96, 96),
      );
      canvas.translate(half, half);

      // 1. Deep glossy 3D glass sphere body
      final spherePaint = Paint()
        ..shader = RadialGradient(
          center: const Alignment(-0.34, -0.38),
          radius: 0.96,
          colors: [
            Color.lerp(seat.color, Colors.white, 0.65)!,
            seat.color,
            Color.lerp(seat.color, Colors.black, 0.46)!,
          ],
          stops: const [0.0, 0.48, 1.0],
        ).createShader(Rect.fromCircle(center: Offset.zero, radius: r));
      canvas.drawCircle(Offset.zero, r, spherePaint);

      // 2. Internal glass caustic glow
      final swirlCenter = Offset(r * 0.22, r * 0.28);
      canvas.drawCircle(
        swirlCenter,
        r * 0.44,
        Paint()
          ..shader = RadialGradient(
            colors: [
              Color.lerp(seat.accentColor, Colors.white, 0.45)!
                  .withValues(alpha: 0.62),
              Colors.transparent,
            ],
          ).createShader(Rect.fromCircle(center: swirlCenter, radius: r * 0.44)),
      );

      // 3. Glossy studio specular highlight (top-left)
      canvas.save();
      canvas.rotate(-0.45);
      canvas.drawOval(
        Rect.fromCenter(
          center: Offset(-r * 0.14, -r * 0.38),
          width: r * 0.60,
          height: r * 0.30,
        ),
        Paint()..color = Colors.white.withValues(alpha: 0.82),
      );
      canvas.restore();

      canvas.drawCircle(
        Offset(-r * 0.40, -r * 0.08),
        r * 0.11,
        Paint()..color = Colors.white.withValues(alpha: 0.60),
      );

      canvas.drawCircle(
        Offset.zero,
        r,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.0
          ..color = Colors.white.withValues(alpha: 0.44),
      );

      final picture = recorder.endRecording();
      out[seat.seatIndex] = await picture.toImage(size, size);
      picture.dispose();
    }
    return out;
  }
}

/// STATIC layer of the scalloped wooden Jackaroo board (wood grain, gold bevel,
/// emerald inlay, 4 gems, carved grooves, 76 track holes, 16 home holes, 16 kennel holes).
///
/// Painted ONCE and raster-cached inside its own `RepaintBoundary`, so marble
/// animations run at locked 60–120fps without ever re-rasterizing the wooden board!
class JackarooStaticBoardPainter extends CustomPainter {
  const JackarooStaticBoardPainter({
    required this.seats,
    required this.perspectiveSeat,
    this.woodBoardImage,
  });

  final List<JackarooSeatProfile> seats;
  final int perspectiveSeat;
  final ui.Image? woodBoardImage;

  @override
  void paint(Canvas canvas, Size size) {
    final s = math.min(size.width, size.height);
    final holeR = JackarooBoardLayout.holeRadius(s);

    _drawWoodenBoard(canvas, s);
    _drawTrackGrooves(canvas, s);
    _drawKennelHoles(canvas, s, holeR);
    _drawHomeLanes(canvas, s, holeR);
    _drawTrackHoles(canvas, s, holeR);
  }

  void _drawWoodenBoard(Canvas canvas, double s) {
    final outerRect = Rect.fromLTWH(0, 0, s, s);
    final outerPath =
        JackarooBoardLayout.buildScallopedBoardPath(s, inset: s * 0.008);
    final midEmeraldPath =
        JackarooBoardLayout.buildScallopedBoardPath(s, inset: s * 0.020);
    final innerWoodPath =
        JackarooBoardLayout.buildScallopedBoardPath(s, inset: s * 0.030);

    // 1. Soft drop shadow onto the emerald felt table (cached once in RepaintBoundary!)
    canvas.save();
    canvas.translate(0, s * 0.012);
    canvas.drawPath(
      outerPath,
      Paint()
        ..color = Colors.black.withValues(alpha: 0.45)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 10),
    );
    canvas.restore();

    // 2. Metallic brushed-gold outer scalloped bevel
    canvas.drawPath(
      outerPath,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color(0xFFFDE68A),
            Color(0xFFD4A24C),
            Color(0xFF9A6B22),
            Color(0xFFEBC56B),
          ],
          stops: [0.0, 0.35, 0.72, 1.0],
        ).createShader(outerRect),
    );

    // 3. Deep emerald-green scalloped inlay trim
    canvas.drawPath(
      midEmeraldPath,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF145C3E), Color(0xFF0A3825)],
        ).createShader(outerRect),
    );

    // 4. Warm polished honey-oak / walnut wooden tabletop clipped to scalloped inner contour
    final woodImg = woodBoardImage;
    canvas.save();
    canvas.clipPath(innerWoodPath);
    if (woodImg != null) {
      paintImage(
        canvas: canvas,
        rect: outerRect,
        image: woodImg,
        fit: BoxFit.cover,
        filterQuality: FilterQuality.medium,
      );
      canvas.drawRect(
        outerRect,
        Paint()..color = const Color(0xFFE7C28D).withValues(alpha: 0.24),
      );
      canvas.drawRect(
        outerRect,
        Paint()
          ..shader = RadialGradient(
            colors: [
              const Color(0xFFFFE7BE).withValues(alpha: 0.14),
              Colors.transparent,
              Colors.black.withValues(alpha: 0.18),
            ],
            stops: const [0.0, 0.62, 1.0],
          ).createShader(outerRect),
      );
    } else {
      canvas.drawRect(
        outerRect,
        Paint()
          ..shader = const RadialGradient(
            center: Alignment(0.0, -0.1),
            radius: 0.92,
            colors: [Color(0xFFE5C18E), Color(0xFFCFA26B), Color(0xFFB3824A)],
          ).createShader(outerRect),
      );
      final grainPaint = Paint()
        ..color = const Color(0xFF6B3E17).withValues(alpha: 0.08)
        ..strokeWidth = 1.1
        ..style = PaintingStyle.stroke;
      for (int i = 1; i < 28; i++) {
        final y = (s / 28) * i;
        final wave = math.sin(i * 0.7) * 5.0;
        final p = Path()
          ..moveTo(0, y)
          ..quadraticBezierTo(s * 0.5, y + wave, s, y - wave * 0.5);
        canvas.drawPath(p, grainPaint);
      }
    }
    canvas.restore();

    // 5. Crisp inner gold hairline rim around the wooden playfield
    canvas.drawPath(
      innerWoodPath,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0
        ..color = const Color(0xFFF3CF7A).withValues(alpha: 0.88),
    );
    canvas.drawPath(
      outerPath,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..color = const Color(0xFFFFF3C4).withValues(alpha: 0.55),
    );

    // 6. Four ornate emerald-and-gold diamond gems at the 4 cardinal tips
    final gemOffset = s * 0.020;
    final gemPositions = [
      Offset(s * 0.5, gemOffset),
      Offset(s * 0.5, s - gemOffset),
      Offset(gemOffset, s * 0.5),
      Offset(s - gemOffset, s * 0.5),
    ];
    for (int i = 0; i < gemPositions.length; i++) {
      _drawCardinalGem(canvas, gemPositions[i], s * 0.022, isHorizontal: i >= 2);
    }
  }

  void _drawCardinalGem(
    Canvas canvas,
    Offset c,
    double r, {
    bool isHorizontal = false,
  }) {
    final rx = isHorizontal ? r * 1.15 : r * 0.68;
    final ry = isHorizontal ? r * 0.68 : r * 1.15;
    final gem = Path()
      ..moveTo(c.dx, c.dy - ry)
      ..lineTo(c.dx + rx, c.dy)
      ..lineTo(c.dx, c.dy + ry)
      ..lineTo(c.dx - rx, c.dy)
      ..close();

    canvas.drawPath(
      gem,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF34D399), Color(0xFF047857), Color(0xFF064E3B)],
        ).createShader(Rect.fromCenter(center: c, width: rx * 2, height: ry * 2)),
    );
    canvas.drawPath(
      gem,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..color = const Color(0xFFFDE68A),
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
        ..strokeWidth = s * 0.010
        ..strokeJoin = StrokeJoin.round
        ..color = const Color(0xFF5A3312).withValues(alpha: 0.16),
    );
  }

  void _drawKennelHoles(Canvas canvas, double s, double holeR) {
    for (int p = 0; p < JackarooEngine.playerCount; p++) {
      for (int slot = 0; slot < JackarooEngine.marblesPerPlayer; slot++) {
        final pt = JackarooBoardLayout.kennelPoint(p, slot, s,
            perspectiveSeat: perspectiveSeat);
        _drawHole(
          canvas,
          pt,
          holeR * 1.18,
          accentRing: seats[p].color,
          isKennel: true,
        );
      }
    }
  }

  void _drawHomeLanes(Canvas canvas, double s, double holeR) {
    for (int p = 0; p < JackarooEngine.playerCount; p++) {
      final firstHome = JackarooBoardLayout.homePoint(p, 0, s,
          perspectiveSeat: perspectiveSeat);
      final lastHome = JackarooBoardLayout.homePoint(
          p, JackarooEngine.homeLength - 1, s,
          perspectiveSeat: perspectiveSeat);

      canvas.drawLine(
        firstHome,
        lastHome,
        Paint()
          ..strokeWidth = holeR * 1.15
          ..strokeCap = StrokeCap.round
          ..color = seats[p].color.withValues(alpha: 0.22),
      );

      for (int h = 0; h < JackarooEngine.homeLength; h++) {
        final pt = JackarooBoardLayout.homePoint(p, h, s,
            perspectiveSeat: perspectiveSeat);
        _drawHole(
          canvas,
          pt,
          holeR * 1.12,
          accentRing: seats[p].color,
          isHome: true,
        );
      }
    }
  }

  void _drawTrackHoles(Canvas canvas, double s, double holeR) {
    final startCells = <int, int>{
      for (int p = 0; p < JackarooEngine.playerCount; p++)
        JackarooEngine.startCell(p): p,
    };

    for (int i = 0; i < JackarooEngine.trackLength; i++) {
      final pt =
          JackarooBoardLayout.trackPoint(i, s, perspectiveSeat: perspectiveSeat);
      if (startCells.containsKey(i)) {
        final owner = startCells[i]!;
        _drawHole(
          canvas,
          pt,
          holeR * 1.18,
          accentRing: seats[owner].color,
          isBaseStart: true,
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
    bool isKennel = false,
  }) {
    if (isBaseStart && accentRing != null) {
      final sq = RRect.fromRectAndRadius(
        Rect.fromCircle(center: center, radius: radius * 1.24),
        Radius.circular(radius * 0.42),
      );
      canvas.drawRRect(
        sq,
        Paint()..color = accentRing.withValues(alpha: 0.22),
      );
      canvas.drawRRect(
        sq,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.4
          ..color = accentRing.withValues(alpha: 0.96),
      );
    }

    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..shader = const RadialGradient(
          center: Alignment(-0.25, -0.25),
          colors: [Color(0xFF4D2B12), Color(0xFF2B1506)],
        ).createShader(Rect.fromCircle(center: center, radius: radius)),
    );

    if (accentRing != null && !isBaseStart) {
      canvas.drawCircle(
        center,
        radius + 1.1,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = (isHome || isKennel) ? 2.1 : 1.5
          ..color = accentRing.withValues(alpha: 0.88),
      );
    } else if (!isBaseStart) {
      canvas.drawCircle(
        center,
        radius,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.8
          ..color = const Color(0xFFFFE5B8).withValues(alpha: 0.32),
      );
    }
  }

  @override
  bool shouldRepaint(covariant JackarooStaticBoardPainter oldDelegate) {
    // Seat colors are constant per seatIndex; avoid re-rasterizing the entire
    // 108-hole scalloped wooden board on every remote move when `_seats` is rebuilt!
    return oldDelegate.woodBoardImage != woodBoardImage ||
        oldDelegate.perspectiveSeat != perspectiveSeat;
  }
}

/// Ultra-lightweight 60–120fps DYNAMIC overlay painter (ONLY marbles, glows,
/// destination previews, trails, ripples, and particles — ZERO `MaskFilter.blur`
/// passes per frame and ZERO static board redraw!).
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

    _drawDestinationPreviews(canvas, s, holeR);
    _drawRipples(canvas);
    _drawMotionTrails(canvas, marbleR);
    _drawMarbles(canvas, s, marbleR);
    _drawParticles(canvas);
  }

  void _drawDestinationPreviews(Canvas canvas, double s, double holeR) {
    if (previewTrackIndices.isEmpty && previewHomeTargets.isEmpty) return;
    final pulse = 0.5 + 0.5 * math.sin(vfx.pulsePhase * 2 * math.pi);

    void drawTarget(Offset pt) {
      canvas.drawCircle(
        pt,
        holeR * (1.55 + 0.42 * pulse),
        Paint()
          ..color =
              const Color(0xFF38BDF8).withValues(alpha: 0.28 + 0.22 * pulse),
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
      drawTarget(JackarooBoardLayout.trackPoint(t, s,
          perspectiveSeat: perspectiveSeat));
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
      final t =
          ((vfx.vfxProgress - r.delay) / (1.0 - r.delay)).clamp(0.0, 1.0);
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
              : (m.isSwapArc
                  ? const Color(0xFFFACC15)
                  : const Color(0xFFFDE047)));
      const trailSamples = 8;
      for (int i = 1; i <= trailSamples; i++) {
        final backT = (t - i * 0.026).clamp(0.0, 1.0);
        final sample = m.sample(backT);
        final fade = (1.0 - i / (trailSamples + 1)) * 0.55;
        final pos = Offset(sample.ground.dx, sample.ground.dy - sample.lift);
        canvas.drawCircle(
          pos,
          marbleR * (0.85 - i * 0.08),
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
          marbleR * 1.68,
          Paint()..color = Colors.white.withValues(alpha: 0.28),
        );
        canvas.drawCircle(
          pos,
          marbleR * 1.44,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.6
            ..color = Colors.white,
        );
      } else if (isSelectable) {
        canvas.drawCircle(
          pos,
          marbleR * (1.28 + 0.28 * pulse),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.4
            ..color =
                const Color(0xFFFDE047).withValues(alpha: 0.65 + 0.35 * pulse),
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

    // 2. Actively moving marbles (silky 60–120fps hop & glide + squash/stretch)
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
            : (anim.isSwapArc ? const Color(0xFFFACC15) : null),
      );
    }

    // 3. Captured marbles flying back to Kennel in parabolic knock-back arcs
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

  static final Paint _spritePaint = Paint()
    ..filterQuality = FilterQuality.medium;

  /// Draws a crisp 3D crystal glass marble using pre-rendered GPU texture sprites
  /// (ZERO `RadialGradient.createShader` allocations and ZERO `MaskFilter.blur` per frame!).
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

    // 1. Lightweight flat-alpha layered contact shadow (ZERO shader/blur allocation!)
    final shadowScale = (1.0 - lift * 0.008).clamp(0.55, 1.05);
    final shadowAlpha = (0.34 - lift * 0.005).clamp(0.10, 0.34);
    final shadowCenter = Offset(
      groundCenter.dx + 1.4 + lift * 0.14,
      groundCenter.dy + 2.3 + lift * 0.16,
    );
    canvas.drawCircle(
      shadowCenter,
      r * 1.08 * shadowScale,
      Paint()..color = Colors.black.withValues(alpha: shadowAlpha * 0.55),
    );
    canvas.drawCircle(
      shadowCenter,
      r * 0.80 * shadowScale,
      Paint()..color = Colors.black.withValues(alpha: shadowAlpha),
    );

    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.scale(scaleX, scaleY);

    // Optional action aura (fast solid translucent rings, zero shader allocation!)
    if (glowColor != null) {
      canvas.drawCircle(
        Offset.zero,
        r * 1.48,
        Paint()..color = glowColor.withValues(alpha: 0.22),
      );
      canvas.drawCircle(
        Offset.zero,
        r * 1.24,
        Paint()..color = glowColor.withValues(alpha: 0.32),
      );
    }

    // 2. Blit pre-rendered 3× HD marble sprite (single GPU draw call, zero shaders!)
    final sprite = vfx.marbleSprites[seat.seatIndex];
    if (sprite != null) {
      final dstHalf = r / 0.86;
      final dst = Rect.fromLTRB(-dstHalf, -dstHalf, dstHalf, dstHalf);
      final src = Rect.fromLTWH(
        0,
        0,
        sprite.width.toDouble(),
        sprite.height.toDouble(),
      );
      canvas.drawImageRect(sprite, src, dst, _spritePaint);
    } else {
      // Lightweight fallback before async sprite build completes (~1st frame only)
      canvas.drawCircle(Offset.zero, r, Paint()..color = seat.color);
      canvas.drawCircle(
        Offset(-r * 0.25, -r * 0.30),
        r * 0.28,
        Paint()..color = Colors.white.withValues(alpha: 0.65),
      );
    }

    // 3. Golden protection shield ring when protected on Base Start Cell
    if (isProtected) {
      canvas.drawCircle(
        Offset.zero,
        r * 1.24,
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
  bool shouldRepaint(covariant JackarooBoardPainter oldDelegate) {
    return oldDelegate.marbles != marbles ||
        oldDelegate.currentPlayer != currentPlayer ||
        oldDelegate.perspectiveSeat != perspectiveSeat ||
        oldDelegate.selectedMarbleId != selectedMarbleId ||
        oldDelegate.selectableMarbleIds != selectableMarbleIds ||
        oldDelegate.previewTrackIndices != previewTrackIndices ||
        oldDelegate.previewHomeTargets != previewHomeTargets;
  }
}
