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
/// ribbon arcs inside a connector slot.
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
  // Float in the upper area between the two partner avatars, clear of names
  // and bottom-right mic icons.
  final floatRatio = compact ? 0.27 : (isHostPair ? 0.21 : 0.23);
  final cy = size.height * floatRatio;
  final center = Offset(cx, cy);

  final baseRadius = compact
      ? (5.4 + (safeLevel - 1) * 0.20)
      : (isHostPair
          ? (7.8 + (safeLevel - 1) * 0.26)
          : (6.7 + (safeLevel - 1) * 0.24));

  // Graceful wide-arch ribbon reach from heart center, always stopping with
  // clear open air before either avatar circle (circle-to-circle half-gap is
  // 24w for host pair, 21.5w for normal pair, 18.5w for compact video pair).
  final spanMultiplier = switch (safeLevel) {
    1 => 2.15,
    2 => 2.30,
    3 => 2.40,
    4 => 2.48,
    5 => 2.54,
    _ => 2.60,
  };
  final maxHalfSpan = compact
      ? size.width * 0.44 // <= 14.08w inside 18.5w half-gap
      : (isHostPair
          ? (size.width * 0.5 + 6.8) // <= 19.8w inside 24w half-gap
          : size.width * 0.48); // <= 16.8w inside 21.5w half-gap
  final tailHalfSpan = math.min(baseRadius * spanMultiplier, maxHalfSpan);

  // Left ribbon arches up then curves downward (+dy);
  // Right ribbon scoops under then curves upward (-dy).
  final leftTip = Offset(cx - tailHalfSpan, cy + baseRadius * 0.14);
  final rightTip = Offset(cx + tailHalfSpan, cy - baseRadius * 0.12);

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
  final Color ribbonCore;
  final Color ribbonGlow;
  final Color accentGold;
  final Color wingFill;
  final Color wingShade;
  final Color auraOuter;

  const _HeartPalette({
    required this.highlight,
    required this.mid,
    required this.deep,
    required this.rim,
    required this.glow,
    required this.ribbonCore,
    required this.ribbonGlow,
    required this.accentGold,
    required this.wingFill,
    required this.wingShade,
    required this.auraOuter,
  });

  static _HeartPalette forLevel(int level) {
    switch (level.clamp(1, 6)) {
      case 1:
        return const _HeartPalette(
          highlight: Color(0xFFFFC4E1),
          mid: Color(0xFFFF79B4),
          deep: Color(0xFFE8428A),
          rim: Color(0xFFFFB4D7),
          glow: Color(0xFFFF6EB0),
          ribbonCore: Color(0xFFFF9EC6),
          ribbonGlow: Color(0xFFFF4D8E),
          accentGold: Color(0xFFFFE5B4),
          wingFill: Color(0xFFFFFFFF),
          wingShade: Color(0xFFFFD8E9),
          auraOuter: Color(0xFFFF79B6),
        );
      case 2:
        return const _HeartPalette(
          highlight: Color(0xFFFFB9DA),
          mid: Color(0xFFFF5C9F),
          deep: Color(0xFFD92372),
          rim: Color(0xFFFFA6CE),
          glow: Color(0xFFFF4C95),
          ribbonCore: Color(0xFFFF8BB9),
          ribbonGlow: Color(0xFFFF3A7E),
          accentGold: Color(0xFFFFE29A),
          wingFill: Color(0xFFFFFFFF),
          wingShade: Color(0xFFFFD4E6),
          auraOuter: Color(0xFFFF5296),
        );
      case 3:
        return const _HeartPalette(
          highlight: Color(0xFFFFD2EB),
          mid: Color(0xFFFF5CA6),
          deep: Color(0xFFD01E76),
          rim: Color(0xFFFFC2E5),
          glow: Color(0xFFFF5CB0),
          ribbonCore: Color(0xFFFFA5CF),
          ribbonGlow: Color(0xFFFF4290),
          accentGold: Color(0xFFFFE8B8),
          wingFill: Color(0xFFFFFFFF),
          wingShade: Color(0xFFF6D9EE),
          auraOuter: Color(0xFFEA7BFF),
        );
      case 4:
        return const _HeartPalette(
          highlight: Color(0xFFFFCBE6),
          mid: Color(0xFFFF5EA4),
          deep: Color(0xFFD92678),
          rim: Color(0xFFFFBFE0),
          glow: Color(0xFFFF5EA8),
          ribbonCore: Color(0xFFFF9DC3),
          ribbonGlow: Color(0xFFFF4284),
          accentGold: Color(0xFFFFE5A8),
          wingFill: Color(0xFFFFFFFF),
          wingShade: Color(0xFFF5D8EA),
          auraOuter: Color(0xFFE58CFF),
        );
      case 5:
        return const _HeartPalette(
          highlight: Color(0xFFFFDFC4),
          mid: Color(0xFFFF549B),
          deep: Color(0xFFC7186A),
          rim: Color(0xFFFFD67A),
          glow: Color(0xFFFF74A6),
          ribbonCore: Color(0xFFFFD2A6),
          ribbonGlow: Color(0xFFFF528E),
          accentGold: Color(0xFFFFCF6E),
          wingFill: Color(0xFFFFFCF5),
          wingShade: Color(0xFFFFE5BA),
          auraOuter: Color(0xFFFFC86B),
        );
      default:
        return const _HeartPalette(
          highlight: Color(0xFFFFE9C8),
          mid: Color(0xFFFF4B92),
          deep: Color(0xFFB8115D),
          rim: Color(0xFFFFE082),
          glow: Color(0xFFFFAE6B),
          ribbonCore: Color(0xFFFFDFA6),
          ribbonGlow: Color(0xFFFF5E94),
          accentGold: Color(0xFFFFD55E),
          wingFill: Color(0xFFFFFDF7),
          wingShade: Color(0xFFFFE5AD),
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
    final amp = compact ? 0.65 : 1.0;
    return math.sin(clockSeconds * 2.1) * amp;
  }

  /// Plump, soft rounded heart silhouette with cute wide upper lobes.
  Path _buildHeartPath(Offset center, double r) {
    final cx = center.dx;
    final cy = center.dy;
    final path = Path();
    path.moveTo(cx, cy + r * 0.90);
    path.cubicTo(
      cx - r * 1.24,
      cy + r * 0.24,
      cx - r * 1.20,
      cy - r * 0.84,
      cx - r * 0.48,
      cy - r * 0.86,
    );
    path.cubicTo(
      cx - r * 0.14,
      cy - r * 0.87,
      cx - r * 0.03,
      cy - r * 0.56,
      cx,
      cy - r * 0.42,
    );
    path.cubicTo(
      cx + r * 0.03,
      cy - r * 0.56,
      cx + r * 0.14,
      cy - r * 0.87,
      cx + r * 0.48,
      cy - r * 0.86,
    );
    path.cubicTo(
      cx + r * 1.20,
      cy - r * 0.84,
      cx + r * 1.24,
      cy + r * 0.24,
      cx,
      cy + r * 0.90,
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

    if (isEntrance) {
      final avatarReach = isHostPair ? 9.0 : (compact ? 2.5 : 4.0);
      final leftOrigin = Offset(-avatarReach, size.height * 0.46);
      final rightOrigin = Offset(size.width + avatarReach, size.height * 0.46);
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

    double heartScale = _heartbeatScale();
    double heartAlpha = 1.0;
    double ribbonUnfurl = 1.0;
    if (isEntrance) {
      if (t < 0.54) {
        return;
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

    // 1. Soft atmospheric glow & aura behind the floating heart.
    _paintAuraAndGlow(canvas, center, r, palette, heartAlpha);

    // 2. Two graceful detached glowing ribbon arcs flanking the heart:
    // left arches up and curves down; right scoops under and curves up.
    if (ribbonUnfurl > 0.05) {
      _paintFloatingRibbonArcs(canvas, center, r, tailSpan, palette, heartAlpha);
    }

    // 3. Level 4+: cute white chibi angel wings tucked behind heart flanks.
    if (level >= 4) {
      _paintMiniAngelWings(canvas, center, r, palette, heartAlpha);
    }

    // 4. Glossy candy-pink / crystal evolving heart core.
    _paintHeartBody(canvas, center, r, palette, heartAlpha);

    // 5. Level 6: mini royal gold crown resting cleanly on top of the heart.
    if (level >= 6) {
      _paintCrown(canvas, center, r, palette, heartAlpha);
    }

    // 6. Tapered diamond 4-point sparkles tucked into the ribbon arches.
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
        final arc = math.sin(progress * math.pi) * (compact ? 2.8 : 4.2) * arcSign;
        return Offset(
          origin.dx + (center.dx - origin.dx) * progress,
          origin.dy + (center.dy - origin.dy) * progress + arc,
        );
      }

      final leftPos = arcPoint(leftOrigin, p, -1.0);
      final rightPos = arcPoint(rightOrigin, p, 1.0);
      final leftTail = arcPoint(leftOrigin, tailP, -1.0);
      final rightTail = arcPoint(rightOrigin, tailP, 1.0);

      final fade = t < 0.54 ? 1.0 : ((0.62 - t) / 0.08).clamp(0.0, 1.0);
      final trailPaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = compact ? 1.8 : 2.2
        ..color = palette.ribbonCore.withValues(alpha: 0.74 * fade);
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
          ..strokeWidth = 1.3
          ..color = palette.highlight.withValues(alpha: ringAlpha),
      );
      _drawDiamondStar(
        canvas,
        center,
        baseRadius * (1.15 * (1.0 - burstP * 0.55)),
        Colors.white.withValues(alpha: ringAlpha * 0.9),
      );
    }
  }

  /// Draws two wide, graceful detached glowing ribbon arcs flanking the
  /// floating heart:
  /// - Left arc sweeps out from upper-left, arches gently UP, then curves DOWN.
  /// - Right arc sweeps out from lower-right, scoops gently DOWN, then curves UP.
  void _paintFloatingRibbonArcs(
    Canvas canvas,
    Offset center,
    double r,
    double tailSpan,
    _HeartPalette palette,
    double alpha,
  ) {
    final sway = reduceMotion
        ? 0.0
        : math.sin(clockSeconds * (level >= 6 ? 3.0 : 2.2)) * (compact ? 0.35 : 0.55);
    final speakBoost = speakingEnergy * 0.22;

    // Left graceful arch: upper-left -> smooth arch over left wing -> downward tip.
    final leftStartX = center.dx - r * 0.92;
    final leftStart = Offset(leftStartX, center.dy - r * 0.34);
    final leftTip = Offset(center.dx - tailSpan, center.dy + r * 0.14 + sway);
    final leftMidX = leftStartX + (leftTip.dx - leftStartX) * 0.54;
    final leftCtrl = Offset(leftMidX, center.dy - r * 0.98 - sway * 0.4);

    // Right graceful scoop: lower-right -> smooth scoop under right side -> upward tip.
    final rightStartX = center.dx + r * 0.62;
    final rightStart = Offset(rightStartX, center.dy + r * 0.58);
    final rightTip = Offset(center.dx + tailSpan, center.dy - r * 0.12 - sway);
    final rightMidX = rightStartX + (rightTip.dx - rightStartX) * 0.56;
    final rightCtrl = Offset(rightMidX, center.dy + r * 1.12 + sway * 0.4);

    final halfWidth = (compact ? 0.72 : 0.95) + (level - 1) * 0.06;
    _drawTaperedGlowingArc(
      canvas,
      start: leftStart,
      ctrl: leftCtrl,
      tip: leftTip,
      halfWidth: halfWidth,
      palette: palette,
      alpha: alpha,
      speakBoost: speakBoost,
    );
    _drawTaperedGlowingArc(
      canvas,
      start: rightStart,
      ctrl: rightCtrl,
      tip: rightTip,
      halfWidth: halfWidth,
      palette: palette,
      alpha: alpha,
      speakBoost: speakBoost,
    );

    // Level 5-6: delicate golden companion thread gliding beside the ribbons.
    if (level >= 5) {
      final wispAlpha = (level >= 6 ? 0.72 : 0.48) * alpha;
      final wispPaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = compact ? 0.55 : 0.72
        ..color = palette.accentGold.withValues(alpha: wispAlpha);

      final leftWisp = Path()
        ..moveTo(leftStart.dx - r * 0.08, leftStart.dy - r * 0.14)
        ..quadraticBezierTo(
          leftCtrl.dx,
          leftCtrl.dy - r * 0.16,
          leftTip.dx + r * 0.16,
          leftTip.dy - r * 0.12,
        );
      final rightWisp = Path()
        ..moveTo(rightStart.dx + r * 0.08, rightStart.dy + r * 0.14)
        ..quadraticBezierTo(
          rightCtrl.dx,
          rightCtrl.dy + r * 0.16,
          rightTip.dx - r * 0.16,
          rightTip.dy + r * 0.12,
        );
      canvas.drawPath(leftWisp, wispPaint);
      canvas.drawPath(rightWisp, wispPaint);
    }
  }

  void _drawTaperedGlowingArc(
    Canvas canvas, {
    required Offset start,
    required Offset ctrl,
    required Offset tip,
    required double halfWidth,
    required _HeartPalette palette,
    required double alpha,
    required double speakBoost,
  }) {
    final bounds = Rect.fromPoints(start, tip)
        .expandToInclude(Rect.fromCircle(center: ctrl, radius: 3))
        .inflate(5);

    final spine = Path()
      ..moveTo(start.dx, start.dy)
      ..quadraticBezierTo(ctrl.dx, ctrl.dy, tip.dx, tip.dy);

    // Wide soft pink-rose neon aura stroke (2 feathered passes, no blur shader).
    final outerAlpha =
        ((0.20 + (level - 1) * 0.035 + speakBoost).clamp(0.0, 0.48)) * alpha;
    canvas.drawPath(
      spine,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = halfWidth * 5.2 + speakingEnergy * 1.4
        ..shader = LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          colors: [
            palette.ribbonGlow.withValues(alpha: 0.0),
            palette.ribbonGlow.withValues(alpha: outerAlpha),
            palette.ribbonGlow.withValues(alpha: outerAlpha),
            palette.ribbonGlow.withValues(alpha: 0.0),
          ],
          stops: const [0.0, 0.28, 0.72, 1.0],
        ).createShader(bounds),
    );

    canvas.drawPath(
      spine,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = halfWidth * 2.7 + speakingEnergy * 0.7
        ..shader = LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          colors: [
            palette.ribbonGlow.withValues(alpha: 0.0),
            palette.ribbonGlow.withValues(alpha: (outerAlpha * 1.55).clamp(0.0, 0.78)),
            palette.ribbonGlow.withValues(alpha: (outerAlpha * 1.55).clamp(0.0, 0.78)),
            palette.ribbonGlow.withValues(alpha: 0.0),
          ],
          stops: const [0.04, 0.30, 0.70, 0.96],
        ).createShader(bounds),
    );

    // Tapered silk ribbon core pinched smoothly to pointed tips at both ends.
    final tangent = tip - start;
    final len = tangent.distance;
    final nx = len > 0.001 ? -tangent.dy / len : 0.0;
    final ny = len > 0.001 ? tangent.dx / len : 1.0;

    final ctrlOuter = Offset(ctrl.dx + nx * halfWidth, ctrl.dy + ny * halfWidth);
    final ctrlInner = Offset(ctrl.dx - nx * halfWidth, ctrl.dy - ny * halfWidth);

    final ribbonBody = Path()
      ..moveTo(start.dx, start.dy)
      ..quadraticBezierTo(ctrlOuter.dx, ctrlOuter.dy, tip.dx, tip.dy)
      ..quadraticBezierTo(ctrlInner.dx, ctrlInner.dy, start.dx, start.dy)
      ..close();

    canvas.drawPath(
      ribbonBody,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          colors: [
            palette.ribbonGlow.withValues(alpha: 0.08 * alpha),
            palette.ribbonCore.withValues(alpha: 0.96 * alpha),
            (level >= 5 ? palette.accentGold : palette.ribbonCore)
                .withValues(alpha: 0.92 * alpha),
            palette.ribbonGlow.withValues(alpha: 0.06 * alpha),
          ],
          stops: const [0.0, 0.32, 0.68, 1.0],
        ).createShader(bounds),
    );

    // Crisp bright pale-pink/white sheen along the ribbon crest.
    canvas.drawPath(
      spine,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = compact ? 0.50 : 0.65
        ..shader = LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          colors: [
            Colors.white.withValues(alpha: 0.0),
            Colors.white.withValues(alpha: (0.76 + speakBoost * 0.35).clamp(0.0, 0.95) * alpha),
            Colors.white.withValues(alpha: 0.0),
          ],
          stops: const [0.10, 0.50, 0.90],
        ).createShader(bounds),
    );
  }

  /// Cute chibi white scalloped 3-feather angel wings tucked behind the left
  /// and right flanks of the floating heart (Levels 4 to 6).
  void _paintMiniAngelWings(
    Canvas canvas,
    Offset center,
    double r,
    _HeartPalette palette,
    double alpha,
  ) {
    final flutter = reduceMotion
        ? 0.0
        : math.sin(clockSeconds * (level >= 6 ? 4.2 : 3.2)) * (level >= 6 ? 0.10 : 0.06);
    final wingScale = level >= 6 ? 1.04 : (level >= 5 ? 0.98 : 0.92);

    for (final side in const [-1.0, 1.0]) {
      canvas.save();
      canvas.translate(center.dx + side * r * 0.72, center.dy - r * 0.08);
      canvas.rotate(side * (-0.16 + flutter));
      canvas.scale(side * wingScale, wingScale);

      final wingPath = Path()
        ..moveTo(-r * 0.10, -r * 0.14)
        ..cubicTo(r * 0.24, -r * 0.42, r * 0.66, -r * 0.34, r * 0.72, -r * 0.14)
        ..cubicTo(r * 0.74, -r * 0.02, r * 0.54, r * 0.02, r * 0.42, r * 0.02)
        ..cubicTo(r * 0.60, r * 0.06, r * 0.60, r * 0.22, r * 0.42, r * 0.24)
        ..cubicTo(r * 0.34, r * 0.24, r * 0.28, r * 0.22, r * 0.24, r * 0.20)
        ..cubicTo(r * 0.36, r * 0.26, r * 0.32, r * 0.38, r * 0.16, r * 0.36)
        ..cubicTo(r * 0.04, r * 0.34, -r * 0.06, r * 0.22, -r * 0.10, r * 0.10)
        ..close();

      final wingPaint = Paint()
        ..shader = LinearGradient(
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
          colors: [
            palette.wingFill.withValues(alpha: 0.97 * alpha),
            palette.wingShade.withValues(alpha: 0.92 * alpha),
          ],
        ).createShader(Rect.fromLTWH(-r * 0.1, -r * 0.45, r * 0.88, r * 0.88));
      canvas.drawPath(wingPath, wingPaint);

      final outlinePaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = level >= 5 ? 0.68 : 0.40
        ..color = (level >= 5 ? palette.accentGold : Colors.white)
            .withValues(alpha: (level >= 5 ? 0.75 : 0.48) * alpha);
      canvas.drawPath(wingPath, outlinePaint);
      canvas.restore();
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
    final glowRadius = r * (1.70 + (level - 1) * 0.13 + speakPulse);
    final baseGlowAlpha =
        (0.30 + (level - 1) * 0.045 + speakingEnergy * 0.16).clamp(0.0, 0.64) * alpha;

    final glowPaint = Paint()
      ..shader = RadialGradient(
        colors: [
          palette.glow.withValues(alpha: baseGlowAlpha),
          palette.auraOuter.withValues(alpha: baseGlowAlpha * 0.36),
          palette.auraOuter.withValues(alpha: 0.0),
        ],
        stops: const [0.0, 0.50, 1.0],
      ).createShader(Rect.fromCircle(center: center, radius: glowRadius));
    canvas.drawCircle(center, glowRadius, glowPaint);

    // Level 4+: dreamy soft halo (much subtler than a hard wireframe ring).
    if (level >= 4) {
      final ringPulse = reduceMotion ? 0.0 : math.sin(clockSeconds * 2.8) * 0.05;
      final auraR = r * (1.36 + ringPulse + speakingEnergy * 0.08);
      final haloPaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = level >= 5 ? 0.90 : 0.65
        ..shader = SweepGradient(
          colors: [
            (level >= 5 ? palette.accentGold : palette.auraOuter).withValues(alpha: 0.0),
            (level >= 5 ? palette.accentGold : palette.auraOuter)
                .withValues(alpha: (level >= 6 ? 0.44 : 0.28) * alpha),
            (level >= 5 ? palette.accentGold : palette.auraOuter).withValues(alpha: 0.0),
            (level >= 5 ? palette.accentGold : palette.auraOuter)
                .withValues(alpha: (level >= 6 ? 0.44 : 0.28) * alpha),
            (level >= 5 ? palette.accentGold : palette.auraOuter).withValues(alpha: 0.0),
          ],
        ).createShader(Rect.fromCircle(center: center, radius: auraR));
      canvas.drawCircle(center, auraR, haloPaint);
    }

    // Level 6: delicate golden radiant rays behind the royal heart.
    if (level >= 6) {
      final rot = reduceMotion ? 0.0 : clockSeconds * 0.40;
      final rayPaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = compact ? 0.65 : 0.80;
      const rayCount = 8;
      for (int i = 0; i < rayCount; i++) {
        final angle = rot + (i * math.pi * 2 / rayCount);
        final inner = r * 1.06;
        final outer = r * (i.isEven ? 1.50 : 1.30);
        rayPaint.color = palette.accentGold.withValues(
          alpha: (i.isEven ? 0.36 : 0.20) * alpha,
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
    final bounds = Rect.fromCircle(center: center, radius: r * 1.25);

    // Rich candy-pink 3D spherical radial gradient fill.
    final bodyPaint = Paint()
      ..shader = RadialGradient(
        center: const Alignment(-0.34, -0.44),
        radius: 1.08,
        colors: [
          palette.highlight.withValues(alpha: alpha),
          palette.mid.withValues(alpha: alpha),
          palette.deep.withValues(alpha: alpha),
        ],
        stops: const [0.0, 0.44, 1.0],
      ).createShader(bounds);
    canvas.drawPath(heartPath, bodyPaint);

    // Level 3+: subtle crystal facets + animated diagonal sheen sweep.
    if (level >= 3) {
      canvas.save();
      canvas.clipPath(heartPath);

      final facetLeft = Path()
        ..moveTo(center.dx, center.dy - r * 0.42)
        ..lineTo(center.dx - r * 0.54, center.dy - r * 0.86)
        ..lineTo(center.dx - r * 1.0, center.dy + r * 0.04)
        ..lineTo(center.dx, center.dy + r * 0.16)
        ..close();
      canvas.drawPath(
        facetLeft,
        Paint()..color = Colors.white.withValues(alpha: 0.14 * alpha),
      );

      final facetBottom = Path()
        ..moveTo(center.dx, center.dy + r * 0.16)
        ..lineTo(center.dx + r * 0.90, center.dy - r * 0.04)
        ..lineTo(center.dx, center.dy + r * 0.90)
        ..close();
      canvas.drawPath(
        facetBottom,
        Paint()..color = palette.deep.withValues(alpha: 0.18 * alpha),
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
              Colors.white.withValues(alpha: 0.38 * alpha),
              Colors.white.withValues(alpha: 0.0),
            ],
            stops: const [0.0, 0.5, 1.0],
          ).createShader(
            Rect.fromCenter(
              center: Offset(sweepX, center.dy),
              width: r * 0.68,
              height: r * 2.2,
            ),
          );
        canvas.drawRect(bounds, shinePaint);
      }
      canvas.restore();
    }

    // Soft translucent candy-gloss highlight on upper-left lobe.
    final glossCenter = Offset(center.dx - r * 0.38, center.dy - r * 0.34);
    canvas.save();
    canvas.translate(glossCenter.dx, glossCenter.dy);
    canvas.rotate(-0.56);
    canvas.drawOval(
      Rect.fromCenter(center: Offset.zero, width: r * 0.54, height: r * 0.22),
      Paint()..color = Colors.white.withValues(alpha: 0.54 * alpha),
    );
    canvas.restore();

    // Soft right-lobe specular glint.
    canvas.drawCircle(
      Offset(center.dx + r * 0.38, center.dy - r * 0.42),
      r * 0.09,
      Paint()..color = Colors.white.withValues(alpha: 0.34 * alpha),
    );

    // Subtle rim stroke (pastel pink for L1-L4, warm gold filigree bevel for L5-L6).
    final rimPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = level >= 5 ? (compact ? 0.95 : 1.15) : (compact ? 0.55 : 0.70)
      ..color = (level >= 5 ? palette.accentGold : palette.rim)
          .withValues(alpha: (level >= 5 ? 0.88 : 0.55) * alpha);
    canvas.drawPath(heartPath, rimPaint);

    // Level 5+: delicate gold jewel dot at heart cleft.
    if (level >= 5) {
      final jewel = Offset(center.dx, center.dy - r * 0.14);
      canvas.drawCircle(
        jewel,
        r * 0.12,
        Paint()..color = palette.accentGold.withValues(alpha: 0.85 * alpha),
      );
      canvas.drawCircle(
        jewel,
        r * 0.06,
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
    final baseY = center.dy - r * 0.78;
    final crownW = r * 0.80;
    final crownH = r * 0.40;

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
        ..strokeWidth = 0.55
        ..color = Colors.white.withValues(alpha: 0.78 * alpha),
    );

    canvas.drawCircle(
      Offset(center.dx, baseY - crownH),
      r * 0.075,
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
    // Hero diamond star tucked right inside the hollow under the left arch
    // (like the reference) + balanced sparkles along both curved ribbons.
    final specs = [
      (dx: -tailRatio * 0.70, dy: 0.02, phase: 0.0, scale: 0.38, gold: false),
      (dx: tailRatio * 0.72, dy: -0.34, phase: 1.5, scale: 0.30, gold: false),
      (dx: -tailRatio * 0.48, dy: 0.84, phase: 0.8, scale: 0.24, gold: false),
      (dx: tailRatio * 0.54, dy: 0.78, phase: 2.2, scale: 0.24, gold: false),
      (dx: -tailRatio * 0.96, dy: -0.52, phase: 2.7, scale: 0.24, gold: true),
      (dx: tailRatio * 0.96, dy: 0.24, phase: 0.4, scale: 0.28, gold: true),
      (dx: 0.0, dy: -1.16, phase: 1.2, scale: 0.26, gold: true),
      (dx: 0.0, dy: 1.16, phase: 2.0, scale: 0.24, gold: true),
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
      final twinkle = 0.30 +
          0.70 * math.pow(0.5 + 0.5 * math.sin(clockSeconds * 3.4 + s.phase), 2);
      final pos = Offset(center.dx + s.dx * r, center.dy + s.dy * r);
      final color = (s.gold && level >= 5 ? palette.accentGold : Colors.white)
          .withValues(alpha: twinkle * 0.96 * alpha);
      _drawDiamondStar(canvas, pos, r * s.scale * (0.72 + twinkle * 0.40), color);
    }
  }

  /// Crisp concave 4-point diamond star (✦) with razor-tapered tips and a soft
  /// pinpoint glow, avoiding blocky thick '+' crosses.
  void _drawDiamondStar(Canvas canvas, Offset c, double radius, Color color) {
    if (radius <= 0.5) return;
    final waist = radius * 0.20;
    final star = Path()
      ..moveTo(c.dx, c.dy - radius)
      ..quadraticBezierTo(c.dx + waist * 0.4, c.dy - waist * 0.4, c.dx + radius, c.dy)
      ..quadraticBezierTo(c.dx + waist * 0.4, c.dy + waist * 0.4, c.dx, c.dy + radius)
      ..quadraticBezierTo(c.dx - waist * 0.4, c.dy + waist * 0.4, c.dx - radius, c.dy)
      ..quadraticBezierTo(c.dx - waist * 0.4, c.dy - waist * 0.4, c.dx, c.dy - radius)
      ..close();

    // Soft pinpoint radial glow behind the star.
    canvas.drawCircle(
      c,
      radius * 0.85,
      Paint()
        ..shader = RadialGradient(
          colors: [
            color.withValues(alpha: color.a * 0.55),
            color.withValues(alpha: 0.0),
          ],
        ).createShader(Rect.fromCircle(center: c, radius: radius * 0.85)),
    );
    canvas.drawPath(star, Paint()..color = color);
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
