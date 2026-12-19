import 'dart:ui';
import 'jackaroo_engine.dart';
import 'jackaroo_models.dart';

/// Computes exact 4-fold rotationally symmetric normalized coordinates `(0..1, 0..1)`
/// for all 76 perimeter track holes, 4×4 Home lanes, and 4×4 Kennel pockets.
///
/// Orientation:
/// - Player 0 (South / Bottom): Red  (Team A) — Human
/// - Player 1 (East / Right):   Blue (Team B) — Opponent
/// - Player 2 (North / Top):    Gold (Team A) — Partner
/// - Player 3 (West / Left):    Green(Team B) — Opponent
///
/// Track moves counter-clockwise: Bottom -> Right -> Top -> Left.
class JackarooBoardLayout {
  JackarooBoardLayout._();

  static const double _lo = 0.068;
  static const double _hi = 0.932;
  static const double _span = _hi - _lo;
  static const double _step = _span / 19.0;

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
    // Corner indices: 7 (BR), 26 (TR), 45 (TL), 64 (BL)
    // Edge 0 (Bottom, going right): indices 64..75, 0..7 (19 steps)
    for (int k = 0; k < 19; k++) {
      final idx = (64 + k) % JackarooEngine.trackLength;
      pts[idx] = Offset(_lo + k * _step, _hi);
    }
    // Edge 1 (Right, going up): indices 7..25
    for (int k = 0; k < 19; k++) {
      final idx = (7 + k) % JackarooEngine.trackLength;
      pts[idx] = Offset(_hi, _hi - k * _step);
    }
    // Edge 2 (Top, going left): indices 26..44
    for (int k = 0; k < 19; k++) {
      final idx = (26 + k) % JackarooEngine.trackLength;
      pts[idx] = Offset(_hi - k * _step, _lo);
    }
    // Edge 3 (Left, going down): indices 45..63
    for (int k = 0; k < 19; k++) {
      final idx = (45 + k) % JackarooEngine.trackLength;
      pts[idx] = Offset(_lo, _lo + k * _step);
    }
    return pts;
  }

  static List<List<Offset>> _buildHomes() {
    // Player 0's home gate is index 74 on the bottom edge; home lane goes straight UP
    final gate0 = _trackNormalized[JackarooEngine.homeGateCell(0)];
    final baseHome = List<Offset>.generate(JackarooEngine.homeLength, (h) {
      return Offset(gate0.dx, gate0.dy - (h + 1.15) * _step * 1.15);
    });

    return List<List<Offset>>.generate(JackarooEngine.playerCount, (p) {
      return baseHome.map((pt) => _rotateStepsCCW(pt, p)).toList();
    });
  }

  static List<List<Offset>> _buildKennels() {
    // Player 0's kennel sits cleanly inside the bottom-right corner near startCell(0)
    final baseKennel = <Offset>[
      const Offset(0.745, 0.775),
      const Offset(0.835, 0.775),
      const Offset(0.745, 0.855),
      const Offset(0.835, 0.855),
    ];

    return List<List<Offset>>.generate(JackarooEngine.playerCount, (p) {
      return baseKennel.map((pt) => _rotateStepsCCW(pt, p)).toList();
    });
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

  /// Hole radius proportional to board size.
  static double holeRadius(double boardSize) => boardSize * 0.0178;

  /// Marble radius slightly larger than hole for tactile 3D glass look.
  static double marbleRadius(double boardSize) => boardSize * 0.0245;

  /// Finds the nearest marble within generous touch radius (`hitRadius`).
  static JackarooMarble? hitTestMarble(
    Offset localPos,
    List<JackarooMarble> marbles,
    double boardSize, {
    Set<int>? allowedIds,
    int perspectiveSeat = 0,
  }) {
    final hitRadius = boardSize * 0.055;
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
    final hitRadius = boardSize * 0.055;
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
