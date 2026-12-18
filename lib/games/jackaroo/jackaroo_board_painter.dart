import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'jackaroo_board_layout.dart';
import 'jackaroo_engine.dart';
import 'jackaroo_models.dart';

/// Particle burst emitted on marble capture or entering Home.
class JackarooParticle {
  const JackarooParticle({
    required this.origin,
    required this.angle,
    required this.speed,
    required this.color,
    required this.radius,
  });

  final Offset origin;
  final double angle;
  final double speed;
  final Color color;
  final double radius;
}

/// Active marble hop animation state driven by an AnimationController.
class MarbleHopAnimation {
  const MarbleHopAnimation({
    required this.marbleId,
    required this.owner,
    required this.waypoints,
    required this.progress,
    this.isProtectedAtEnd = false,
  });

  final int marbleId;
  final int owner;
  final List<Offset> waypoints;
  final double progress; // 0..1 across all waypoints
  final bool isProtectedAtEnd;

  Offset currentOffset() {
    if (waypoints.isEmpty) return Offset.zero;
    if (waypoints.length == 1) return waypoints.first;
    final segments = waypoints.length - 1;
    final scaled = (progress.clamp(0.0, 1.0)) * segments;
    final segIdx = scaled.floor().clamp(0, segments - 1);
    final localT = (scaled - segIdx).clamp(0.0, 1.0);
    final easedT = Curves.easeInOutCubic.transform(localT);
    final base = Offset.lerp(waypoints[segIdx], waypoints[segIdx + 1], easedT)!;
    // Slight parabolic lift arc per hop step
    final hopLift = math.sin(localT * math.pi) * 9.0;
    return Offset(base.dx, base.dy - hopLift);
  }

  double currentScale() {
    if (waypoints.length <= 1) return 1.0;
    final segments = waypoints.length - 1;
    final scaled = (progress.clamp(0.0, 1.0)) * segments;
    final localT = (scaled - scaled.floor()).clamp(0.0, 1.0);
    return 1.0 + math.sin(localT * math.pi) * 0.22;
  }
}

/// Renders the complete Jackaroo wooden board, 76 track holes, 4 Home lanes,
/// 4 Kennels, 3D glass marbles, selectable rings, destination previews,
/// hop animations, and capture particle bursts.
class JackarooBoardPainter extends CustomPainter {
  JackarooBoardPainter({
    required this.marbles,
    required this.seats,
    required this.currentPlayer,
    required this.pulsePhase,
    this.selectableMarbleIds = const {},
    this.selectedMarbleId,
    this.previewTrackIndices = const {},
    this.previewHomeTargets = const [],
    this.activeHops = const [],
    this.particles = const [],
    this.particleProgress = 0.0,
  });

  final List<JackarooMarble> marbles;
  final List<JackarooSeatProfile> seats;
  final int currentPlayer;
  final double pulsePhase; // 0..1 looping pulse for selectable markers
  final Set<int> selectableMarbleIds;
  final int? selectedMarbleId;
  final Set<int> previewTrackIndices;
  final List<({int owner, int homeIndex})> previewHomeTargets;
  final List<MarbleHopAnimation> activeHops;
  final List<JackarooParticle> particles;
  final double particleProgress;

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
    _drawMarbles(canvas, s, marbleR);
    _drawParticles(canvas);
  }

  void _drawWoodenBoard(Canvas canvas, double s) {
    final outerRect = Rect.fromLTWH(0, 0, s, s);
    final outerRRect = RRect.fromRectAndRadius(outerRect, Radius.circular(s * 0.065));

    // Outer walnut rim
    final rimPaint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          Color(0xFF5D3A1A),
          Color(0xFF3E230E),
          Color(0xFF2B1708),
        ],
      ).createShader(outerRect);
    canvas.drawRRect(outerRRect, rimPaint);

    // Subtle brass bevel border
    canvas.drawRRect(
      outerRRect.deflate(s * 0.008),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..color = const Color(0xFFD4A75E).withValues(alpha: 0.45),
    );

    // Warm carved oak inner table surface
    final innerRect = outerRect.deflate(s * 0.024);
    final innerRRect = RRect.fromRectAndRadius(innerRect, Radius.circular(s * 0.048));
    final woodPaint = Paint()
      ..shader = const RadialGradient(
        center: Alignment(0.0, -0.15),
        radius: 0.92,
        colors: [
          Color(0xFFC89B65),
          Color(0xFFA77541),
          Color(0xFF835529),
        ],
      ).createShader(innerRect);
    canvas.drawRRect(innerRRect, woodPaint);

    // Subtle wood-grain horizontal lines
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

    // Inner recessed felt center arena (where discard card sits)
    final centerRect = Rect.fromCenter(
      center: Offset(s * 0.5, s * 0.5),
      width: s * 0.30,
      height: s * 0.30,
    );
    final centerRRect =
        RRect.fromRectAndRadius(centerRect, Radius.circular(s * 0.045));
    canvas.drawRRect(
      centerRRect,
      Paint()
        ..shader = const RadialGradient(
          colors: [Color(0xFF1F543D), Color(0xFF143B2A)],
        ).createShader(centerRect),
    );
    canvas.drawRRect(
      centerRRect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0
        ..color = const Color(0xFFE5BA73).withValues(alpha: 0.55),
    );
  }

  void _drawTrackGrooves(Canvas canvas, double s) {
    // Connecting etched perimeter rail
    final path = Path();
    for (int i = 0; i < JackarooEngine.trackLength; i++) {
      final pt = JackarooBoardLayout.trackPoint(i, s);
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
        ..strokeWidth = s * 0.022
        ..color = const Color(0xFF4E2D12).withValues(alpha: 0.25),
    );

    // Subtle counter-clockwise directional chevron near each player's start cell
    for (int p = 0; p < JackarooEngine.playerCount; p++) {
      final start = JackarooEngine.startCell(p);
      final p0 = JackarooBoardLayout.trackPoint(start, s);
      final p1 = JackarooBoardLayout.trackPoint((start + 1) % JackarooEngine.trackLength, s);
      final mid = Offset.lerp(p0, p1, 0.52)!;
      final dir = (p1 - p0);
      final len = dir.distance;
      if (len > 0.001) {
        final ux = dir.dx / len;
        final uy = dir.dy / len;
        final px = -uy;
        final py = ux;
        final sz = s * 0.011;
        final arrow = Path()
          ..moveTo(mid.dx + ux * sz, mid.dy + uy * sz)
          ..lineTo(mid.dx - ux * sz * 0.6 + px * sz * 0.7,
              mid.dy - uy * sz * 0.6 + py * sz * 0.7)
          ..lineTo(mid.dx - ux * sz * 0.6 - px * sz * 0.7,
              mid.dy - uy * sz * 0.6 - py * sz * 0.7)
          ..close();
        canvas.drawPath(
          arrow,
          Paint()..color = seats[p].color.withValues(alpha: 0.85),
        );
      }
    }
  }

  void _drawKennelPockets(Canvas canvas, double s, double holeR) {
    for (int p = 0; p < JackarooEngine.playerCount; p++) {
      final pts = List.generate(
        JackarooEngine.marblesPerPlayer,
        (slot) => JackarooBoardLayout.kennelPoint(p, slot, s),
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

      // Colored recessed kennel tray
      canvas.drawRRect(
        pocketRRect,
        Paint()..color = const Color(0xFF3E220D).withValues(alpha: 0.48),
      );
      canvas.drawRRect(
        pocketRRect,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = isActive ? 2.4 : 1.4
          ..color = seats[p]
              .color
              .withValues(alpha: isActive ? 0.95 : 0.45),
      );

      for (final pt in pts) {
        _drawHole(canvas, pt, holeR * 1.15, accentRing: seats[p].color);
      }
    }
  }

  void _drawHomeLanes(Canvas canvas, double s, double holeR) {
    for (int p = 0; p < JackarooEngine.playerCount; p++) {
      final gate = JackarooBoardLayout.trackPoint(JackarooEngine.homeGateCell(p), s);
      final lastHome = JackarooBoardLayout.homePoint(p, JackarooEngine.homeLength - 1, s);

      // Connecting etched lane groove
      canvas.drawLine(
        gate,
        lastHome,
        Paint()
          ..strokeWidth = holeR * 1.35
          ..strokeCap = StrokeCap.round
          ..color = seats[p].color.withValues(alpha: 0.28),
      );

      for (int h = 0; h < JackarooEngine.homeLength; h++) {
        final pt = JackarooBoardLayout.homePoint(p, h, s);
        _drawHole(canvas, pt, holeR * 1.08, accentRing: seats[p].color, isHome: true);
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
      final pt = JackarooBoardLayout.trackPoint(i, s);
      if (startCells.containsKey(i)) {
        final owner = startCells[i]!;
        _drawHole(
          canvas,
          pt,
          holeR * 1.22,
          accentRing: seats[owner].color,
          isBaseStart: true,
        );
      } else if (gateCells.containsKey(i)) {
        final owner = gateCells[i]!;
        _drawHole(
          canvas,
          pt,
          holeR * 1.08,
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
    // Inner dark recessed hole
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..shader = const RadialGradient(
          center: Alignment(-0.25, -0.25),
          colors: [Color(0xFF3E220D), Color(0xFF231105)],
        ).createShader(Rect.fromCircle(center: center, radius: radius)),
    );

    if (accentRing != null) {
      canvas.drawCircle(
        center,
        radius + 1.2,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = isBaseStart ? 2.4 : (isHome ? 1.8 : 1.4)
          ..color = accentRing.withValues(alpha: isBaseStart ? 0.95 : 0.78),
      );
      if (isBaseStart) {
        canvas.drawCircle(
          center,
          radius * 0.42,
          Paint()..color = accentRing.withValues(alpha: 0.45),
        );
      }
    } else {
      // Subtle highlight rim on bottom-right for carved depth
      canvas.drawCircle(
        center,
        radius,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.8
          ..color = const Color(0xFFE7C592).withValues(alpha: 0.32),
      );
    }
  }

  void _drawDestinationPreviews(Canvas canvas, double s, double holeR) {
    if (previewTrackIndices.isEmpty && previewHomeTargets.isEmpty) return;
    final pulse = 0.5 + 0.5 * math.sin(pulsePhase * 2 * math.pi);

    void drawTarget(Offset pt) {
      canvas.drawCircle(
        pt,
        holeR * (1.45 + 0.35 * pulse),
        Paint()
          ..color = const Color(0xFF38BDF8).withValues(alpha: 0.25 + 0.2 * pulse),
      );
      canvas.drawCircle(
        pt,
        holeR * 1.15,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.4
          ..color = const Color(0xFF7DD3FC),
      );
      canvas.drawCircle(
        pt,
        holeR * 0.48,
        Paint()..color = Colors.white.withValues(alpha: 0.92),
      );
    }

    for (final t in previewTrackIndices) {
      drawTarget(JackarooBoardLayout.trackPoint(t, s));
    }
    for (final h in previewHomeTargets) {
      drawTarget(JackarooBoardLayout.homePoint(h.owner, h.homeIndex, s));
    }
  }

  void _drawMarbles(Canvas canvas, double s, double marbleR) {
    final animatingIds = {for (final h in activeHops) h.marbleId};
    final pulse = 0.5 + 0.5 * math.sin(pulsePhase * 2 * math.pi);

    for (final m in marbles) {
      if (animatingIds.contains(m.id)) continue;
      final pos = JackarooBoardLayout.marblePosition(m, s);
      final isSelected = selectedMarbleId == m.id;
      final isSelectable = selectableMarbleIds.contains(m.id);

      if (isSelected) {
        canvas.drawCircle(
          pos,
          marbleR * 1.55,
          Paint()..color = Colors.white.withValues(alpha: 0.35),
        );
        canvas.drawCircle(
          pos,
          marbleR * 1.45,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.6
            ..color = Colors.white,
        );
      } else if (isSelectable) {
        canvas.drawCircle(
          pos,
          marbleR * (1.30 + 0.28 * pulse),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.2
            ..color = const Color(0xFFFDE047).withValues(alpha: 0.65 + 0.35 * pulse),
        );
      }

      _drawSingleMarble(
        canvas,
        pos,
        marbleR * (isSelected ? 1.14 : 1.0),
        seats[m.owner],
        isProtected: m.isBaseProtected,
      );
    }

    // Draw actively hopping marbles on top
    for (final hop in activeHops) {
      final pos = hop.currentOffset();
      _drawSingleMarble(
        canvas,
        pos,
        marbleR * hop.currentScale(),
        seats[hop.owner],
        isProtected: hop.isProtectedAtEnd && hop.progress > 0.85,
      );
    }
  }

  void _drawSingleMarble(
    Canvas canvas,
    Offset center,
    double r,
    JackarooSeatProfile seat, {
    bool isProtected = false,
  }) {
    // Contact shadow
    canvas.drawCircle(
      Offset(center.dx + 1.2, center.dy + 2.2),
      r * 1.02,
      Paint()..color = Colors.black.withValues(alpha: 0.42),
    );

    // 3D glossy glass sphere shader
    final spherePaint = Paint()
      ..shader = RadialGradient(
        center: const Alignment(-0.35, -0.38),
        radius: 0.92,
        colors: [
          Color.lerp(seat.color, Colors.white, 0.55)!,
          seat.color,
          Color.lerp(seat.color, Colors.black, 0.42)!,
        ],
        stops: const [0.0, 0.52, 1.0],
      ).createShader(Rect.fromCircle(center: center, radius: r));
    canvas.drawCircle(center, r, spherePaint);

    // Specular glint
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(center.dx - r * 0.28, center.dy - r * 0.30),
        width: r * 0.55,
        height: r * 0.34,
      ),
      Paint()..color = Colors.white.withValues(alpha: 0.65),
    );

    // Subtle rim
    canvas.drawCircle(
      center,
      r,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.1
        ..color = Colors.white.withValues(alpha: 0.42),
    );

    // Base protection gold shield ring (visual cue that marble cannot be killed/swapped)
    if (isProtected) {
      canvas.drawCircle(
        center,
        r * 1.18,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.0
          ..color = const Color(0xFFFACC15),
      );
    }
  }

  void _drawParticles(Canvas canvas) {
    if (particles.isEmpty || particleProgress <= 0 || particleProgress >= 1) {
      return;
    }
    final alpha = (1.0 - particleProgress).clamp(0.0, 1.0);
    for (final p in particles) {
      final dist = p.speed * Curves.easeOutCubic.transform(particleProgress);
      final pos = Offset(
        p.origin.dx + math.cos(p.angle) * dist,
        p.origin.dy + math.sin(p.angle) * dist,
      );
      canvas.drawCircle(
        pos,
        p.radius * (1.0 - 0.5 * particleProgress),
        Paint()..color = p.color.withValues(alpha: alpha),
      );
    }
  }

  @override
  bool shouldRepaint(covariant JackarooBoardPainter oldDelegate) => true;
}
