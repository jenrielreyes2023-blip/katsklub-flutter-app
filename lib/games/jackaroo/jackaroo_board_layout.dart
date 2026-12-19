import 'dart:math' as math;
import 'dart:ui';
import 'jackaroo_engine.dart';
import 'jackaroo_models.dart';

/// Computes exact 4-fold rotationally symmetric normalized coordinates `(0..1, 0..1)`
/// for the classic Jackaroo Cross-Arm + 45°-Diagonal 76-hole track, 4×4 Home lanes,
/// and 4×4 Diamond-cluster Kennel pockets.
///
/// Orientation (perspectiveSeat = 0):
/// - Player 0 (South / Bottom-Left kennel):  Team A — Human
/// - Player 1 (East / Bottom-Right kennel):  Team B — Right Opponent
/// - Player 2 (North / Top-Right kennel):    Team A — Partner
/// - Player 3 (West / Top-Left kennel):      Team B — Left Opponent
///
/// Track moves counter-clockwise: Bottom -> Right -> Top -> Left.
/// Every consecutive step across straight arms AND 45° diagonals has identical
/// Euclidean spacing `d = 0.03949`.
class JackarooBoardLayout {
  JackarooBoardLayout._();

  static const double _armRadius = 0.416;
  static const int _straightSteps = 5;
  static const int _diagSteps = 5;
  static final double _step =
      _armRadius / (_straightSteps + 2.0 + _diagSteps / math.sqrt2);

  static final List<Offset> _trackNormalized = _buildTrack();
  static final List<List<Offset>> _homeNormalized = _buildHomes();
  static final List<List<Offset>> _kennelNormalized = _buildKennels();

  static Offset _rotate90CCW(Offset p) {
    // Rotate counter-clockwise on screen (y grows downward):
    // (x, y) around (0.5, 0.5) -> (y, 1 - x)
    return Offset(p.dy, 1.0 - p.dx);
  }

  static Offset _rotateStepsCCW(Offset p, int times) {
    Offset out = p;
    for (int i = 0; i < times; i++) {
      out = _rotate90CCW(out);
    }
    return out;
  }

  static List<Offset> _buildTrack() {
    final pts = List<Offset>.filled(JackarooEngine.trackLength, Offset.zero);
    final d = _step;
    final r = _armRadius;

    // Build 19 normalized points for Quadrant 0 starting at homeGateCell(0) = 74
    // going counter-clockwise to cell 16 (just before homeGateCell(1) = 17).
    final baseQuad = <Offset>[];
    // q = 0: Bottom cap center (homeGateCell(0) = 74)
    baseQuad.add(Offset(0.5, 0.5 + r));
    // q = 1: Bottom cap right-mid (75)
    baseQuad.add(Offset(0.5 + d, 0.5 + r));
    // q = 2: Bottom cap right corner (startCell(0) = 0)
    baseQuad.add(Offset(0.5 + 2 * d, 0.5 + r));

    // q = 3..7 (5 steps up the right edge of the bottom arm)
    for (int j = 1; j <= _straightSteps; j++) {
      baseQuad.add(Offset(0.5 + 2 * d, 0.5 + r - j * d));
    }

    // q = 8..11 (4 intermediate steps along 45° diagonal from bottom-arm elbow to right-arm elbow)
    final elbowA = Offset(0.5 + 2 * d, 0.5 + r - _straightSteps * d);
    final elbowB = Offset(0.5 + r - _straightSteps * d, 0.5 + 2 * d);
    for (int j = 1; j < _diagSteps; j++) {
      final t = j / _diagSteps;
      baseQuad.add(Offset.lerp(elbowA, elbowB, t)!);
    }

    // q = 12..16 (5 steps right along bottom edge of right arm, starting at elbowB)
    for (int j = 0; j < _straightSteps; j++) {
      baseQuad.add(Offset(0.5 + r - (_straightSteps - j) * d, 0.5 + 2 * d));
    }

    // q = 17: Right cap bottom corner
    baseQuad.add(Offset(0.5 + r, 0.5 + 2 * d));
    // q = 18: Right cap below-center
    baseQuad.add(Offset(0.5 + r, 0.5 + d));

    assert(baseQuad.length == JackarooEngine.quadrantSize);

    // Stamp all 4 quadrants via exact 90° CCW rotation
    for (int quad = 0; quad < 4; quad++) {
      final startIdx =
          (JackarooEngine.homeGateCell(0) + quad * JackarooEngine.quadrantSize) %
              JackarooEngine.trackLength;
      for (int q = 0; q < JackarooEngine.quadrantSize; q++) {
        final idx = (startIdx + q) % JackarooEngine.trackLength;
        pts[idx] = _rotateStepsCCW(baseQuad[q], quad);
      }
    }
    return pts;
  }

  static List<List<Offset>> _buildHomes() {
    // Player 0's home gate is bottom-center (0.5, 0.5 + R); 4 home holes go straight UP
    final d = _step;
    final baseHome = List<Offset>.generate(JackarooEngine.homeLength, (h) {
      return Offset(0.5, 0.5 + _armRadius - (h + 1.05) * d * 1.04);
    });

    return List<List<Offset>>.generate(JackarooEngine.playerCount, (p) {
      return baseHome.map((pt) => _rotateStepsCCW(pt, p)).toList();
    });
  }

  static List<List<Offset>> _buildKennels() {
    // Classic 4-hole diamond cluster nestled inside each quadrant's outer alcove:
    // p=0 -> Bottom-Left (next to Human avatar), p=1 -> Bottom-Right,
    // p=2 -> Top-Right (next to Partner avatar), p=3 -> Top-Left.
    const cx = 0.255;
    const cy = 0.745;
    const spread = 0.044;
    final baseKennel = <Offset>[
      const Offset(cx, cy - spread), // Top
      const Offset(cx - spread, cy), // Left
      const Offset(cx + spread, cy), // Right
      const Offset(cx, cy + spread), // Bottom
    ];

    return List<List<Offset>>.generate(JackarooEngine.playerCount, (p) {
      return baseKennel.map((pt) => _rotateStepsCCW(pt, p)).toList();
    });
  }

  /// Builds the ornate scalloped quatrefoil silhouette path of the wooden board
  /// matching the classic Yalla-style Jackaroo board with 4 cardinal points and
  /// 4 rounded kennel lobes, leaving clean corner space for the 4 player avatars.
  static Path buildScallopedBoardPath(double s, {double inset = 0.0}) {
    final center = Offset(s * 0.5, s * 0.5);
    final baseR = (s * 0.5) - inset;
    const samples = 160;
    final path = Path();
    for (int i = 0; i <= samples; i++) {
      final theta = (i / samples) * 2 * math.pi;
      // Smooth 4-fold scalloped contour:
      // - Bulges gracefully at the 4 cardinal arm tips (0, pi/2, pi, 3pi/2)
      // - Secondary gentle lobe over the 4 diagonal kennel clusters (pi/4, 3pi/4, ...)
      // - Slight inward waist between arm tips and kennel lobes for classic quatrefoil look
      final rNorm = 0.930 +
          0.048 * math.cos(4 * theta) +
          0.020 * math.cos(8 * theta);
      final rad = baseR * rNorm;
      final x = center.dx + rad * math.cos(theta);
      final y = center.dy + rad * math.sin(theta);
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    path.close();
    return path;
  }

  static Offset _applyPerspective(Offset pt, int perspectiveSeat) {
    final rot = (4 - (perspectiveSeat % 4)) % 4;
    return _rotateStepsCCW(pt, rot);
  }

  static Offset trackPoint(
    int trackIndex,
    double boardSize, {
    int perspectiveSeat = 0,
  }) {
    final p = _applyPerspective(
      _trackNormalized[trackIndex % JackarooEngine.trackLength],
      perspectiveSeat,
    );
    return Offset(p.dx * boardSize, p.dy * boardSize);
  }

  static Offset homePoint(
    int owner,
    int homeIndex,
    double boardSize, {
    int perspectiveSeat = 0,
  }) {
    final p = _applyPerspective(
      _homeNormalized[owner][homeIndex],
      perspectiveSeat,
    );
    return Offset(p.dx * boardSize, p.dy * boardSize);
  }

  static Offset kennelPoint(
    int owner,
    int slotIndex,
    double boardSize, {
    int perspectiveSeat = 0,
  }) {
    final p = _applyPerspective(
      _kennelNormalized[owner][slotIndex],
      perspectiveSeat,
    );
    return Offset(p.dx * boardSize, p.dy * boardSize);
  }

  static Offset marblePosition(
    JackarooMarble m,
    double boardSize, {
    int perspectiveSeat = 0,
  }) {
    switch (m.zone) {
      case MarbleZone.kennel:
        return kennelPoint(m.owner, m.slotIndex, boardSize,
            perspectiveSeat: perspectiveSeat);
      case MarbleZone.track:
        return trackPoint(m.trackIndex, boardSize,
            perspectiveSeat: perspectiveSeat);
      case MarbleZone.home:
        return homePoint(m.owner, m.homeIndex, boardSize,
            perspectiveSeat: perspectiveSeat);
    }
  }

  /// Hole radius proportional to board size (clean carved wood spacing).
  static double holeRadius(double boardSize) => boardSize * 0.0138;

  /// Marble radius slightly larger than hole for juicy 3D glass-sphere look.
  static double marbleRadius(double boardSize) => boardSize * 0.0202;

  /// Finds the nearest marble within generous touch radius (`hitRadius`).
  static JackarooMarble? hitTestMarble(
    Offset localPos,
    List<JackarooMarble> marbles,
    double boardSize, {
    Set<int>? allowedIds,
    int perspectiveSeat = 0,
  }) {
    final hitRadius = boardSize * 0.056;
    JackarooMarble? closest;
    double bestDist = hitRadius;
    for (final m in marbles) {
      if (allowedIds != null && !allowedIds.contains(m.id)) continue;
      final pos = marblePosition(m, boardSize, perspectiveSeat: perspectiveSeat);
      final d = (pos - localPos).distance;
      if (d < bestDist) {
        bestDist = d;
        closest = m;
      }
    }
    return closest;
  }

  /// Finds a highlighted destination cell (track or home) near [localPos].
  static ({int? trackIndex, int? homeOwner, int? homeIndex})? hitTestDestination(
    Offset localPos,
    double boardSize, {
    required Set<int> previewTracks,
    required List<({int owner, int homeIndex})> previewHomes,
    int perspectiveSeat = 0,
  }) {
    final hitRadius = boardSize * 0.056;
    double bestDist = hitRadius;
    ({int? trackIndex, int? homeOwner, int? homeIndex})? best;

    for (final t in previewTracks) {
      final d =
          (trackPoint(t, boardSize, perspectiveSeat: perspectiveSeat) - localPos)
              .distance;
      if (d < bestDist) {
        bestDist = d;
        best = (trackIndex: t, homeOwner: null, homeIndex: null);
      }
    }
    for (final h in previewHomes) {
      final d = (homePoint(h.owner, h.homeIndex, boardSize,
                  perspectiveSeat: perspectiveSeat) -
              localPos)
          .distance;
      if (d < bestDist) {
        bestDist = d;
        best = (trackIndex: null, homeOwner: h.owner, homeIndex: h.homeIndex);
      }
    }
    return best;
  }
}
