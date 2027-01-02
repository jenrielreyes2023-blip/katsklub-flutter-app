import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../models/couple_heart.dart';
import '../utils/motion_prefs.dart';

/// Shared ref-counted clock driving every visible couple heart connector in a
/// voice room with a single [Ticker] (~30fps) so multiple couples stay smooth
/// on low/mid Android devices.
class CoupleHeartClock extends ChangeNotifier {
  CoupleHeartClock._();

  static final CoupleHeartClock instance = CoupleHeartClock._();

  static const int _minFrameStepMicros = 33000; // ~30fps

  Ticker? _ticker;
  int _refCount = 0;
  int _lastNotifiedMicros = -_minFrameStepMicros;
  Duration _elapsed = Duration.zero;
  bool _paused = false;

  Duration get elapsed => _elapsed;
  bool get isPaused => _paused;

  @visibleForTesting
  int get refCount => _refCount;

  @visibleForTesting
  bool get isTicking => _ticker?.isActive ?? false;

  void setPaused(bool paused) {
    if (_paused == paused) return;
    _paused = paused;
    if (_paused) {
      _ticker?.stop();
    } else if (_refCount > 0) {
      _lastNotifiedMicros = -_minFrameStepMicros;
      _ticker ??= Ticker(_onTick);
      if (!_ticker!.isActive) {
        _ticker!.start();
      }
    }
  }

  void retain() {
    _refCount++;
    if (_refCount == 1) {
      _lastNotifiedMicros = -_minFrameStepMicros;
      _ticker ??= Ticker(_onTick);
      if (!_paused && !_ticker!.isActive) {
        _ticker!.start();
      }
    }
  }

  void release() {
    if (_refCount <= 0) return;
    _refCount--;
    if (_refCount == 0) {
      _ticker?.stop();
    }
  }

  void _onTick(Duration elapsed) {
    final micros = elapsed.inMicroseconds;
    if (micros - _lastNotifiedMicros < _minFrameStepMicros) return;
    _lastNotifiedMicros = micros;
    _elapsed = elapsed;
    notifyListeners();
  }
}

/// Computed anchor geometry for the floating heart and its two short curved
/// ribbon tails inside a connector slot.
@visibleForTesting
class CoupleHeartLayout {
  const CoupleHeartLayout({
    required this.center,
    required this.baseRadius,
    required this.tailHalfSpan,
    required this.leftTip,
    required this.rightTip,
  });

  final Offset center;
  final double baseRadius;
  final double tailHalfSpan;
  final Offset leftTip;
  final Offset rightTip;
}

@visibleForTesting
CoupleHeartLayout computeCoupleHeartLayout(
  Size size, {
  required int level,
  required bool compact,
  required bool isHostPair,
}) {
  final safeLevel = level.clamp(kMinCoupleHeartLevel, kMaxCoupleHeartLevel);
  final cx = size.width / 2;
  // Float slightly above the midpoint between partner avatars so the heart
  // stays clear of seat names and bottom-right mic icons.
  final floatRatio = compact ? 0.39 : (isHostPair ? 0.36 : 0.37);
  final cy = size.height * floatRatio;
  final center = Offset(cx, cy);

  final baseRadius = compact
      ? (5.5 + (safeLevel - 1) * 0.24)
      : (isHostPair
          ? (7.8 + (safeLevel - 1) * 0.32)
          : (6.7 + (safeLevel - 1) * 0.28));

  // Short curved ribbon tail reach from heart center. Clamped well short of
  // both partner avatars and avatar frames across every seat size.
  final spanMultiplier = switch (safeLevel) {
    1 => 1.50,
    2 => 1.66,
    3 => 1.78,
    4 => 1.90,
    5 => 2.00,
    _ => 2.10,
  };
  final maxHalfSpan = compact
      ? size.width * 0.42
      : (isHostPair ? (size.width * 0.5 + 3.5) : size.width * 0.45);
  final tailHalfSpan = math.min(baseRadius * spanMultiplier, maxHalfSpan);

  // Left tail curves downward (+dy); right tail curves upward (-dy).
  final curveDrop = baseRadius * (0.48 + (safeLevel - 1) * 0.045);
  final leftTip = Offset(cx - tailHalfSpan, cy + curveDrop);
  final rightTip = Offset(cx + tailHalfSpan, cy - curveDrop);

  return CoupleHeartLayout(
    center: center,
    baseRadius: baseRadius,
    tailHalfSpan: tailHalfSpan,
    leftTip: leftTip,
    rightTip: rightTip,
  );
}

/// Reusable floating evolving couple heart placed between paired seats in
/// normal mode, host/partner stage, and compact video mode.
class VoiceRoomCoupleHeartConnector extends StatefulWidget {
  const VoiceRoomCoupleHeartConnector({
    super.key,
    required this.pair,
    required this.entranceTracker,
    this.speakingEnergy = 0.0,
    this.compact = false,
    this.isHostPair = false,
    this.isPaused = false,
  });

  final CoupleHeartPair pair;
  final CoupleHeartEntranceTracker entranceTracker;
  final double speakingEnergy;
  final bool compact;
  final bool isHostPair;
  final bool isPaused;

  @override
  State<VoiceRoomCoupleHeartConnector> createState() =>
      _VoiceRoomCoupleHeartConnectorState();
}

class _VoiceRoomCoupleHeartConnectorState
    extends State<VoiceRoomCoupleHeartConnector> {
  bool _retained = false;
  bool _reduceMotion = false;
  bool _tickerEnabled = true;

  bool get _shouldAnimate =>
      !_reduceMotion && _tickerEnabled && !widget.isPaused;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = shouldReduceMotion(context);
    _tickerEnabled = TickerMode.valuesOf(context).enabled;
    _syncClockRetention();
  }

  @override
  void didUpdateWidget(covariant VoiceRoomCoupleHeartConnector oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isPaused != widget.isPaused) {
      _syncClockRetention();
    }
  }

  void _syncClockRetention() {
    if (_shouldAnimate && !_retained) {
      CoupleHeartClock.instance.retain();
      _retained = true;
    } else if (!_shouldAnimate && _retained) {
      CoupleHeartClock.instance.release();
      _retained = false;
    }
  }

  @override
  void dispose() {
    if (_retained) {
      CoupleHeartClock.instance.release();
      _retained = false;
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduceMotion = _reduceMotion;
    final speaking = widget.speakingEnergy.clamp(0.0, 1.0);

    if (reduceMotion) {
      return RepaintBoundary(
        child: CustomPaint(
          painter: _CoupleHeartPainter(
            level: widget.pair.level,
            compact: widget.compact,
            isHostPair: widget.isHostPair,
            speakingEnergy: speaking,
            reduceMotion: true,
            entranceProgress: 1.0,
            clockSeconds: 0.0,
          ),
        ),
      );
    }

    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: CoupleHeartClock.instance,
        builder: (context, _) {
          final elapsedSeconds =
              CoupleHeartClock.instance.elapsed.inMicroseconds / 1000000.0;
          final entranceProgress =
              widget.entranceTracker.progressFor(widget.pair);
          return CustomPaint(
            painter: _CoupleHeartPainter(
              level: widget.pair.level,
              compact: widget.compact,
              isHostPair: widget.isHostPair,
              speakingEnergy: speaking,
              reduceMotion: false,
              entranceProgress: entranceProgress,
              clockSeconds: elapsedSeconds,
            ),
          );
        },
      ),
    );
  }
}

class _HeartPalette {
  final Color highlight;
  final Color mid;
  final Color deep;
  final Color rim;
  final Color glow;
  final Color ribbonLight;
  final Color ribbonMid;
  final Color accentGold;
  final Color auraOuter;

  const _HeartPalette({
    required this.highlight,
    required this.mid,
    required this.deep,
    required this.rim,
    required this.glow,
    required this.ribbonLight,
    required this.ribbonMid,
    required this.accentGold,
    required this.auraOuter,
  });

  static _HeartPalette forLevel(int level) {
    switch (level.clamp(1, 6)) {
      case 1:
        return const _HeartPalette(
          highlight: Color(0xFFFFD0E3),
          mid: Color(0xFFFF82B6),
          deep: Color(0xFFD93B7A),
          rim: Color(0xFFFFB8D5),
          glow: Color(0xFFFF88B8),
          ribbonLight: Color(0xFFFFDAE9),
          ribbonMid: Color(0xFFFF79B0),
          accentGold: Color(0xFFFFE5B4),
          auraOuter: Color(0xFFFF8CB9),
        );
      case 2:
        return const _HeartPalette(
          highlight: Color(0xFFFFB8CF),
          mid: Color(0xFFFF407B),
          deep: Color(0xFFB81147),
          rim: Color(0xFFFFA0BE),
          glow: Color(0xFFFF4D82),
          ribbonLight: Color(0xFFFFC5DA),
          ribbonMid: Color(0xFFFF437E),
          accentGold: Color(0xFFFFE29A),
          auraOuter: Color(0xFFFF5288),
        );
      case 3:
        return const _HeartPalette(
          highlight: Color(0xFFFFEAF8),
          mid: Color(0xFFFF55A0),
          deep: Color(0xFFC2186E),
          rim: Color(0xFFFFCCF0),
          glow: Color(0xFFFF66B5),
          ribbonLight: Color(0xFFFFE8F9),
          ribbonMid: Color(0xFFFF69BA),
          accentGold: Color(0xFFFFE8B8),
          auraOuter: Color(0xFFE97BFF),
        );
      case 4:
        return const _HeartPalette(
          highlight: Color(0xFFFFEEFB),
          mid: Color(0xFFFF4DA6),
          deep: Color(0xFFB61676),
          rim: Color(0xFFFFD8F6),
          glow: Color(0xFFF375D6),
          ribbonLight: Color(0xFFFDF2FF),
          ribbonMid: Color(0xFFEC76DC),
          accentGold: Color(0xFFFFE5A8),
          auraOuter: Color(0xFFD69BFF),
        );
      case 5:
        return const _HeartPalette(
          highlight: Color(0xFFFFF2DB),
          mid: Color(0xFFFF458F),
          deep: Color(0xFFA81056),
          rim: Color(0xFFFFD57A),
          glow: Color(0xFFFF7AA8),
          ribbonLight: Color(0xFFFFF3DA),
          ribbonMid: Color(0xFFFF86B0),
          accentGold: Color(0xFFFFCF6E),
          auraOuter: Color(0xFFFFC86B),
        );
      default:
        return const _HeartPalette(
          highlight: Color(0xFFFFF7E0),
          mid: Color(0xFFFF3A82),
          deep: Color(0xFF9C0A4B),
          rim: Color(0xFFFFE082),
          glow: Color(0xFFFFB86B),
          ribbonLight: Color(0xFFFFF8E3),
          ribbonMid: Color(0xFFFF79A6),
          accentGold: Color(0xFFFFD55E),
          auraOuter: Color(0xFFFFD369),
        );
    }
  }
}

class _CoupleHeartPainter extends CustomPainter {
  const _CoupleHeartPainter({
    required this.level,
    required this.compact,
    required this.isHostPair,
    required this.speakingEnergy,
    required this.reduceMotion,
    required this.entranceProgress,
    required this.clockSeconds,
  });

  final int level;
  final bool compact;
  final bool isHostPair;
  final double speakingEnergy;
  final bool reduceMotion;
  final double entranceProgress;
  final double clockSeconds;

  double _heartbeatScale() {
    if (reduceMotion) return 1.0;
    // 2.0s calm double-beat cycle ("lub-dub", then smooth rest).
    // Speaking gently boosts the pulse without bringing back any straight line.
    final phase = (clockSeconds % 2.0) / 2.0;
    final amplitude = 0.055 + (level - 1) * 0.005 + speakingEnergy * 0.035;
    if (phase < 0.14) {
      return 1.0 + amplitude * math.sin((phase / 0.14) * math.pi);
    }
    if (phase >= 0.19 && phase < 0.31) {
      return 1.0 + amplitude * 0.52 * math.sin(((phase - 0.19) / 0.12) * math.pi);
    }
    return 1.0;
  }

  double _floatBobOffset() {
    if (reduceMotion) return 0.0;
    final amp = compact ? 0.75 : 1.15;
    return math.sin(clockSeconds * 2.2) * amp;
  }

  Path _buildHeartPath(Offset center, double r) {
    final cx = center.dx;
    final cy = center.dy;
    final path = Path();
    path.moveTo(cx, cy + r * 0.92);
    path.cubicTo(
      cx - r * 1.18,
      cy + r * 0.24,
      cx - r * 1.16,
      cy - r * 0.78,
      cx - r * 0.46,
      cy - r * 0.84,
    );
    path.cubicTo(
      cx - r * 0.14,
      cy - r * 0.86,
      cx - r * 0.03,
      cy - r * 0.56,
      cx,
      cy - r * 0.42,
    );
    path.cubicTo(
      cx + r * 0.03,
      cy - r * 0.56,
      cx + r * 0.14,
      cy - r * 0.86,
      cx + r * 0.46,
      cy - r * 0.84,
    );
    path.cubicTo(
      cx + r * 1.16,
      cy - r * 0.78,
      cx + r * 1.18,
      cy + r * 0.24,
      cx,
      cy + r * 0.92,
    );
    path.close();
    return path;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final palette = _HeartPalette.forLevel(level);
    final layout = computeCoupleHeartLayout(
      size,
      level: level,
      compact: compact,
      isHostPair: isHostPair,
    );

    final bob = _floatBobOffset();
    final center = Offset(layout.center.dx, layout.center.dy + bob);
    final t = reduceMotion ? 1.0 : entranceProgress.clamp(0.0, 1.0);
    final isEntrance = !reduceMotion && t < 1.0;

    // 1. One-shot 1.5s entrance light particles traveling from both avatars to
    // the floating heart point, then forming the heart + curved ribbon tails.
    if (isEntrance) {
      final avatarReach = isHostPair ? 9.0 : (compact ? 2.5 : 4.0);
      final leftOrigin = Offset(-avatarReach, size.height * 0.50);
      final rightOrigin = Offset(size.width + avatarReach, size.height * 0.50);
      _paintEntranceParticles(
        canvas,
        leftOrigin,
        rightOrigin,
        center,
        layout.baseRadius,
        palette,
        t,
      );
    }

    // Determine heart & ribbon scale/opacity during entrance vs steady state.
    double heartScale = _heartbeatScale();
    double heartAlpha = 1.0;
    double ribbonUnfurl = 1.0;
    if (isEntrance) {
      if (t < 0.54) {
        return; // Particles have not met yet.
      } else if (t < 0.78) {
        final p = (t - 0.54) / 0.24;
        heartScale = 0.15 + Curves.easeOutBack.transform(p) * 1.02;
        heartAlpha = Curves.easeOut.transform((p * 1.35).clamp(0.0, 1.0));
        ribbonUnfurl = Curves.easeOutCubic.transform(p);
      } else {
        final p = (t - 0.78) / 0.22;
        heartScale = 1.17 - Curves.easeInOut.transform(p) * 0.17;
        heartAlpha = 1.0;
        ribbonUnfurl = 1.0;
      }
    }

    final r = layout.baseRadius * heartScale;
    final tailSpan = layout.tailHalfSpan * ribbonUnfurl;

    // 2. Soft glow & level-specific aura behind the floating heart.
    _paintAuraAndGlow(canvas, center, r, palette, heartAlpha);

    // 3. Short curved ribbon tails on both sides (left curving down, right curving up).
    if (ribbonUnfurl > 0.05) {
      _paintCurvedRibbonTails(canvas, center, r, tailSpan, palette, heartAlpha);
    }

    // 4. Evolving glossy 3D / crystal heart core.
    _paintHeartBody(canvas, center, r, palette, heartAlpha);

    // 5. Level 6: mini royal gold crown resting cleanly on top of the heart.
    if (level >= 6) {
      _paintCrown(canvas, center, r, palette, heartAlpha);
    }

    // 6. Level 2+: crisp 4-point sparkles around heart & ribbon tails (off in Reduce Motion).
    if (!reduceMotion && level >= 2) {
      _paintSparkles(canvas, center, r, tailSpan, palette, heartAlpha);
    }
  }

  void _paintEntranceParticles(
    Canvas canvas,
    Offset leftOrigin,
    Offset rightOrigin,
    Offset center,
    double baseRadius,
    _HeartPalette palette,
    double t,
  ) {
    if (t < 0.62) {
      final p = Curves.easeInOutCubic.transform((t / 0.58).clamp(0.0, 1.0));
      final tailP =
          Curves.easeInOutCubic.transform(((t - 0.10) / 0.58).clamp(0.0, 1.0));

      Offset arcPoint(Offset origin, double progress, double arcSign) {
        final arc = math.sin(progress * math.pi) * (compact ? 3.0 : 4.4) * arcSign;
        return Offset(
          origin.dx + (center.dx - origin.dx) * progress,
          origin.dy + (center.dy - origin.dy) * progress + arc,
        );
      }

      final leftPos = arcPoint(leftOrigin, p, 1.0);
      final rightPos = arcPoint(rightOrigin, p, -1.0);
      final leftTail = arcPoint(leftOrigin, tailP, 1.0);
      final rightTail = arcPoint(rightOrigin, tailP, -1.0);

      final fade = t < 0.54 ? 1.0 : ((0.62 - t) / 0.08).clamp(0.0, 1.0);
      final trailPaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = compact ? 1.8 : 2.3
        ..color = palette.ribbonLight.withValues(alpha: 0.72 * fade);
      canvas.drawLine(leftTail, leftPos, trailPaint);
      canvas.drawLine(rightTail, rightPos, trailPaint);

      for (final pos in [leftPos, rightPos]) {
        final halo = Paint()
          ..shader = RadialGradient(
            colors: [
              Colors.white.withValues(alpha: 0.95 * fade),
              palette.glow.withValues(alpha: 0.55 * fade),
              palette.glow.withValues(alpha: 0.0),
            ],
          ).createShader(Rect.fromCircle(center: pos, radius: compact ? 4.8 : 6.0));
        canvas.drawCircle(pos, compact ? 4.8 : 6.0, halo);
        canvas.drawCircle(
          pos,
          compact ? 1.5 : 1.9,
          Paint()..color = Colors.white.withValues(alpha: fade),
        );
      }
    }

    if (t >= 0.54 && t <= 0.92) {
      final burstP = ((t - 0.54) / 0.38).clamp(0.0, 1.0);
      final ringRadius =
          baseRadius * (0.45 + Curves.easeOutCubic.transform(burstP) * 1.40);
      final ringAlpha = (1.0 - burstP) * 0.75;
      canvas.drawCircle(
        center,
        ringRadius,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.35
          ..color = palette.highlight.withValues(alpha: ringAlpha),
      );
      _drawFourPointStar(
        canvas,
        center,
        baseRadius * (1.20 * (1.0 - burstP * 0.6)),
        Colors.white.withValues(alpha: ringAlpha * 0.9),
      );
    }
  }

  /// Draws two short tapered curved ribbon tails emerging from the sides of the
  /// heart: left ribbon curves downward, right ribbon curves upward. Evolves
  /// from simple soft pink curves (L1) to wing-like sculpted ribbons (L4) and
  /// royal gold-trimmed layered tails (L5–L6). Never stretches to the avatars.
  void _paintCurvedRibbonTails(
    Canvas canvas,
    Offset center,
    double r,
    double tailSpan,
    _HeartPalette palette,
    double alpha,
  ) {
    final flutter = reduceMotion
        ? 0.0
        : math.sin(clockSeconds * (level >= 6 ? 3.8 : 2.8)) *
            (level >= 4 ? 0.075 : 0.035);
    final speakGlowBoost = speakingEnergy * 0.22;
    final curveDrop = r * (0.48 + (level - 1) * 0.045);

    // Draw both sides with opposite vertical curvature:
    // side = -1 (left) -> curveDir = +1 (curves downward)
    // side = +1 (right) -> curveDir = -1 (curves upward)
    for (final side in const [-1.0, 1.0]) {
      final curveDir = -side;
      final attachX = center.dx + side * r * 0.56;
      final attachY = center.dy + curveDir * r * 0.06;
      final tipX = center.dx + side * tailSpan;
      final tipY = center.dy + curveDir * (curveDrop * (1.0 + flutter));

      final dx = tipX - attachX;
      final baseHalfThickness = r * (level >= 4 ? 0.24 : 0.18);

      // Control points for a graceful tapered ribbon curve.
      final c1 = Offset(
        attachX + dx * 0.42,
        attachY - curveDir * r * (level >= 4 ? 0.18 : 0.10),
      );
      final c2 = Offset(
        attachX + dx * 0.78,
        tipY - curveDir * r * 0.10,
      );

      final upperEdge = Offset(attachX, attachY - baseHalfThickness);
      final lowerEdge = Offset(attachX, attachY + baseHalfThickness);

      final primaryRibbon = Path()
        ..moveTo(upperEdge.dx, upperEdge.dy)
        ..cubicTo(
          c1.dx,
          c1.dy - baseHalfThickness * 0.85,
          c2.dx,
          c2.dy - baseHalfThickness * 0.30,
          tipX,
          tipY,
        )
        ..cubicTo(
          c2.dx,
          c2.dy + baseHalfThickness * 0.32,
          c1.dx,
          c1.dy + baseHalfThickness * 0.70,
          lowerEdge.dx,
          lowerEdge.dy,
        )
        ..close();

      // Soft ribbon spine glow (stronger from L2+ and when speaking).
      final spinePath = Path()
        ..moveTo(attachX, attachY)
        ..cubicTo(c1.dx, c1.dy, c2.dx, c2.dy, tipX, tipY);

      if (level >= 2 || speakingEnergy > 0.05) {
        canvas.drawPath(
          spinePath,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeCap = StrokeCap.round
            ..strokeWidth = (compact ? 2.8 : 3.6) + (level - 1) * 0.35 + speakingEnergy * 1.4
            ..color = (level >= 5 ? palette.accentGold : palette.glow)
                .withValues(alpha: ((0.18 + (level - 1) * 0.04 + speakGlowBoost).clamp(0.0, 0.52)) * alpha),
        );
      }

      // Level 4+: wing-like secondary sculpted plume tucked inside the curve.
      if (level >= 4) {
        final plumeTipX = attachX + dx * (level >= 6 ? 0.84 : 0.74);
        final plumeTipY = attachY + curveDir * (curveDrop * (level >= 6 ? 1.24 : 1.08));
        final plumeThick = r * (level >= 6 ? 0.16 : 0.13);
        final plume = Path()
          ..moveTo(attachX, attachY + curveDir * r * 0.08)
          ..cubicTo(
            attachX + dx * 0.34,
            attachY + curveDir * r * 0.28,
            attachX + dx * 0.62,
            plumeTipY - curveDir * plumeThick * 0.6,
            plumeTipX,
            plumeTipY,
          )
          ..cubicTo(
            attachX + dx * 0.52,
            plumeTipY + curveDir * plumeThick * 0.85,
            attachX + dx * 0.26,
            attachY + curveDir * r * 0.36,
            attachX,
            attachY + curveDir * r * 0.22,
          )
          ..close();

        final plumePaint = Paint()
          ..shader = LinearGradient(
            begin: side < 0 ? Alignment.centerRight : Alignment.centerLeft,
            end: side < 0 ? Alignment.centerLeft : Alignment.centerRight,
            colors: [
              palette.ribbonLight.withValues(alpha: 0.82 * alpha),
              (level >= 5 ? palette.accentGold : palette.ribbonMid)
                  .withValues(alpha: 0.45 * alpha),
            ],
          ).createShader(
            Rect.fromPoints(Offset(attachX, attachY), Offset(plumeTipX, plumeTipY))
                .inflate(4),
          );
        canvas.drawPath(plume, plumePaint);
      }

      // Primary curved ribbon fill.
      final ribbonBounds =
          Rect.fromPoints(Offset(attachX, attachY), Offset(tipX, tipY)).inflate(4);
      final ribbonFill = Paint()
        ..shader = LinearGradient(
          begin: side < 0 ? Alignment.centerRight : Alignment.centerLeft,
          end: side < 0 ? Alignment.centerLeft : Alignment.centerRight,
          colors: [
            palette.ribbonLight.withValues(alpha: 0.94 * alpha),
            palette.ribbonMid.withValues(alpha: (level >= 2 ? 0.82 : 0.68) * alpha),
            (level >= 5 ? palette.accentGold : palette.ribbonLight)
                .withValues(alpha: (level >= 5 ? 0.78 : 0.28) * alpha),
          ],
          stops: const [0.0, 0.55, 1.0],
        ).createShader(ribbonBounds);
      canvas.drawPath(primaryRibbon, ribbonFill);

      // Crisp luminous spine highlight / gold filigree trim for L5–L6.
      canvas.drawPath(
        spinePath,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = level >= 5 ? (compact ? 0.85 : 1.05) : (compact ? 0.55 : 0.70)
          ..color = (level >= 5 ? palette.accentGold : Colors.white)
              .withValues(alpha: ((level >= 5 ? 0.86 : 0.58) + speakGlowBoost * 0.5).clamp(0.0, 0.98) * alpha),
      );

      // Level 6: third fine golden filigree wisp accent near the outer wing tip.
      if (level >= 6) {
        final wispPath = Path()
          ..moveTo(attachX + dx * 0.22, attachY - curveDir * r * 0.14)
          ..quadraticBezierTo(
            attachX + dx * 0.66,
            attachY - curveDir * r * 0.30,
            tipX - side * r * 0.08,
            tipY - curveDir * r * 0.18,
          );
        canvas.drawPath(
          wispPath,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeCap = StrokeCap.round
            ..strokeWidth = compact ? 0.70 : 0.90
            ..color = palette.accentGold.withValues(alpha: 0.82 * alpha),
        );
      }
    }
  }

  void _paintAuraAndGlow(
    Canvas canvas,
    Offset center,
    double r,
    _HeartPalette palette,
    double alpha,
  ) {
    final speakPulse = speakingEnergy * (reduceMotion ? 0.18 : 0.28);
    final glowRadius = r * (1.50 + (level - 1) * 0.14 + speakPulse);
    final baseGlowAlpha =
        (0.28 + (level - 1) * 0.055 + speakingEnergy * 0.16).clamp(0.0, 0.68) * alpha;

    final glowPaint = Paint()
      ..shader = RadialGradient(
        colors: [
          palette.glow.withValues(alpha: baseGlowAlpha),
          palette.auraOuter.withValues(alpha: baseGlowAlpha * 0.42),
          palette.auraOuter.withValues(alpha: 0.0),
        ],
        stops: const [0.0, 0.52, 1.0],
      ).createShader(Rect.fromCircle(center: center, radius: glowRadius));
    canvas.drawCircle(center, glowRadius, glowPaint);

    // Level 4+: luminous aura ring.
    if (level >= 4) {
      final ringPulse = reduceMotion ? 0.0 : math.sin(clockSeconds * 3.0) * 0.06;
      final auraR = r * (1.26 + ringPulse + speakingEnergy * 0.08);
      canvas.drawCircle(
        center,
        auraR,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = level >= 5 ? 1.15 : 0.85
          ..color = (level >= 5 ? palette.accentGold : palette.auraOuter)
              .withValues(alpha: (level >= 6 ? 0.54 : 0.36) * alpha),
      );
    }

    // Level 6: subtle radiant golden light rays behind the royal heart.
    if (level >= 6) {
      final rot = reduceMotion ? 0.0 : clockSeconds * 0.45;
      final rayPaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = compact ? 0.80 : 1.0;
      const rayCount = 8;
      for (int i = 0; i < rayCount; i++) {
        final angle = rot + (i * math.pi * 2 / rayCount);
        final inner = r * 1.02;
        final outer = r * (i.isEven ? 1.56 : 1.34);
        rayPaint.color = palette.accentGold.withValues(
          alpha: (i.isEven ? 0.44 : 0.25) * alpha,
        );
        canvas.drawLine(
          Offset(center.dx + math.cos(angle) * inner, center.dy + math.sin(angle) * inner),
          Offset(center.dx + math.cos(angle) * outer, center.dy + math.sin(angle) * outer),
          rayPaint,
        );
      }
    }
  }

  void _paintHeartBody(
    Canvas canvas,
    Offset center,
    double r,
    _HeartPalette palette,
    double alpha,
  ) {
    final heartPath = _buildHeartPath(center, r);
    final bounds = Rect.fromCircle(center: center, radius: r * 1.2);

    // 3D spherical radial gradient fill.
    final bodyPaint = Paint()
      ..shader = RadialGradient(
        center: const Alignment(-0.36, -0.44),
        radius: 1.05,
        colors: [
          palette.highlight.withValues(alpha: alpha),
          palette.mid.withValues(alpha: alpha),
          palette.deep.withValues(alpha: alpha),
        ],
        stops: const [0.0, 0.48, 1.0],
      ).createShader(bounds);
    canvas.drawPath(heartPath, bodyPaint);

    // Level 3+: crystal facets + animated diagonal specular shine sweep clipped inside heart.
    if (level >= 3) {
      canvas.save();
      canvas.clipPath(heartPath);

      final facetLeft = Path()
        ..moveTo(center.dx, center.dy - r * 0.42)
        ..lineTo(center.dx - r * 0.52, center.dy - r * 0.84)
        ..lineTo(center.dx - r * 0.96, center.dy + r * 0.02)
        ..lineTo(center.dx, center.dy + r * 0.16)
        ..close();
      canvas.drawPath(
        facetLeft,
        Paint()..color = Colors.white.withValues(alpha: 0.18 * alpha),
      );

      final facetBottom = Path()
        ..moveTo(center.dx, center.dy + r * 0.16)
        ..lineTo(center.dx + r * 0.88, center.dy - r * 0.05)
        ..lineTo(center.dx, center.dy + r * 0.92)
        ..close();
      canvas.drawPath(
        facetBottom,
        Paint()..color = palette.deep.withValues(alpha: 0.24 * alpha),
      );

      if (!reduceMotion) {
        final sweepCycle = (clockSeconds * 0.45) % 1.0;
        final sweepX = center.dx + (sweepCycle * 3.4 - 1.7) * r;
        final shinePaint = Paint()
          ..shader = LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              Colors.white.withValues(alpha: 0.0),
              Colors.white.withValues(alpha: 0.46 * alpha),
              Colors.white.withValues(alpha: 0.0),
            ],
            stops: const [0.0, 0.5, 1.0],
          ).createShader(
            Rect.fromCenter(
              center: Offset(sweepX, center.dy),
              width: r * 0.72,
              height: r * 2.2,
            ),
          );
        canvas.drawRect(bounds, shinePaint);
      }
      canvas.restore();
    }

    // Crisp glossy upper-left highlight pill across every level.
    final glossCenter = Offset(center.dx - r * 0.38, center.dy - r * 0.36);
    canvas.save();
    canvas.translate(glossCenter.dx, glossCenter.dy);
    canvas.rotate(-0.48);
    canvas.drawOval(
      Rect.fromCenter(center: Offset.zero, width: r * 0.46, height: r * 0.22),
      Paint()..color = Colors.white.withValues(alpha: 0.62 * alpha),
    );
    canvas.restore();

    // Rim stroke (soft pink for L1-L4, royal gold bevel for L5-L6).
    final rimPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = level >= 5 ? (compact ? 1.05 : 1.3) : (compact ? 0.70 : 0.85)
      ..color = (level >= 5 ? palette.accentGold : palette.rim)
          .withValues(alpha: (level >= 5 ? 0.92 : 0.68) * alpha);
    canvas.drawPath(heartPath, rimPaint);

    // Level 5+: delicate gold center jewel accent.
    if (level >= 5) {
      final jewel = Offset(center.dx, center.dy - r * 0.12);
      canvas.drawCircle(
        jewel,
        r * 0.14,
        Paint()..color = palette.accentGold.withValues(alpha: 0.85 * alpha),
      );
      canvas.drawCircle(
        jewel,
        r * 0.07,
        Paint()..color = Colors.white.withValues(alpha: 0.92 * alpha),
      );
    }
  }

  void _paintCrown(
    Canvas canvas,
    Offset center,
    double r,
    _HeartPalette palette,
    double alpha,
  ) {
    final baseY = center.dy - r * 0.76;
    final crownW = r * 0.84;
    final crownH = r * 0.44;

    final crownPath = Path()
      ..moveTo(center.dx - crownW * 0.44, baseY)
      ..lineTo(center.dx - crownW * 0.54, baseY - crownH * 0.72)
      ..lineTo(center.dx - crownW * 0.20, baseY - crownH * 0.36)
      ..lineTo(center.dx, baseY - crownH)
      ..lineTo(center.dx + crownW * 0.20, baseY - crownH * 0.36)
      ..lineTo(center.dx + crownW * 0.54, baseY - crownH * 0.72)
      ..lineTo(center.dx + crownW * 0.44, baseY)
      ..close();

    final crownFill = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          const Color(0xFFFFF5C0).withValues(alpha: alpha),
          palette.accentGold.withValues(alpha: alpha),
          const Color(0xFFD99326).withValues(alpha: alpha),
        ],
      ).createShader(
        Rect.fromLTRB(
          center.dx - crownW * 0.6,
          baseY - crownH,
          center.dx + crownW * 0.6,
          baseY + 1,
        ),
      );
    canvas.drawPath(crownPath, crownFill);

    canvas.drawPath(
      crownPath,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.6
        ..color = Colors.white.withValues(alpha: 0.78 * alpha),
    );

    canvas.drawCircle(
      Offset(center.dx, baseY - crownH),
      r * 0.08,
      Paint()..color = Colors.white.withValues(alpha: 0.95 * alpha),
    );
  }

  void _paintSparkles(
    Canvas canvas,
    Offset center,
    double r,
    double tailSpan,
    _HeartPalette palette,
    double alpha,
  ) {
    final tailRatio = tailSpan / math.max(r, 1.0);
    // Sparkles placed around both curved ribbon tails (left-down, right-up) and heart.
    final specs = [
      (dx: -tailRatio * 0.85, dy: 0.42, phase: 0.0, scale: 0.27, gold: false),
      (dx: tailRatio * 0.85, dy: -0.46, phase: 1.5, scale: 0.27, gold: false),
      (dx: -tailRatio * 0.65, dy: -0.58, phase: 0.8, scale: 0.28, gold: false),
      (dx: tailRatio * 0.68, dy: 0.52, phase: 2.2, scale: 0.25, gold: false),
      (dx: 0.0, dy: -1.18, phase: 1.2, scale: 0.28, gold: true),
      (dx: -tailRatio * 1.02, dy: 0.14, phase: 2.7, scale: 0.24, gold: true),
      (dx: tailRatio * 1.02, dy: -0.18, phase: 0.4, scale: 0.29, gold: true),
      (dx: 0.0, dy: 1.12, phase: 2.0, scale: 0.25, gold: true),
    ];

    final count = switch (level) {
      2 => 2,
      3 => 4,
      4 => 5,
      5 => 6,
      _ => 8,
    };

    for (int i = 0; i < count; i++) {
      final s = specs[i];
      final twinkle = 0.25 +
          0.75 * math.pow(0.5 + 0.5 * math.sin(clockSeconds * 3.6 + s.phase), 2);
      final pos = Offset(center.dx + s.dx * r, center.dy + s.dy * r);
      final color = (s.gold && level >= 5 ? palette.accentGold : Colors.white)
          .withValues(alpha: twinkle * 0.92 * alpha);
      _drawFourPointStar(canvas, pos, r * s.scale * (0.7 + twinkle * 0.45), color);
    }
  }

  void _drawFourPointStar(Canvas canvas, Offset c, double radius, Color color) {
    if (radius <= 0.4) return;
    final p = Paint()
      ..color = color
      ..strokeWidth = 0.92
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(Offset(c.dx - radius, c.dy), Offset(c.dx + radius, c.dy), p);
    canvas.drawLine(Offset(c.dx, c.dy - radius), Offset(c.dx, c.dy + radius), p);
    final diag = radius * 0.42;
    p.strokeWidth = 0.62;
    canvas.drawLine(Offset(c.dx - diag, c.dy - diag), Offset(c.dx + diag, c.dy + diag), p);
    canvas.drawLine(Offset(c.dx + diag, c.dy - diag), Offset(c.dx - diag, c.dy + diag), p);
  }

  @override
  bool shouldRepaint(covariant _CoupleHeartPainter old) {
    return old.level != level ||
        old.compact != compact ||
        old.isHostPair != isHostPair ||
        old.reduceMotion != reduceMotion ||
        (old.speakingEnergy - speakingEnergy).abs() > 0.02 ||
        (old.entranceProgress - entranceProgress).abs() > 0.005 ||
        old.clockSeconds != clockSeconds;
  }
}
