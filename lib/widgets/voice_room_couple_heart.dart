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

/// Reusable evolving couple heart connector placed between paired seats in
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
  final Color lineCore;
  final Color lineGlow;
  final Color accentGold;
  final Color wingTint;
  final Color auraOuter;

  const _HeartPalette({
    required this.highlight,
    required this.mid,
    required this.deep,
    required this.rim,
    required this.glow,
    required this.lineCore,
    required this.lineGlow,
    required this.accentGold,
    required this.wingTint,
    required this.auraOuter,
  });

  static _HeartPalette forLevel(int level) {
    switch (level.clamp(1, 6)) {
      case 1:
        return const _HeartPalette(
          highlight: Color(0xFFFFCBE0),
          mid: Color(0xFFFF7EB3),
          deep: Color(0xFFD93B7A),
          rim: Color(0xFFFFB2D1),
          glow: Color(0xFFFF88B8),
          lineCore: Color(0xFFFFB6D4),
          lineGlow: Color(0xFFFF6CA8),
          accentGold: Color(0xFFFFE5B4),
          wingTint: Color(0xFFFFE6F2),
          auraOuter: Color(0xFFFF8CB9),
        );
      case 2:
        return const _HeartPalette(
          highlight: Color(0xFFFFB3C9),
          mid: Color(0xFFFF3E78),
          deep: Color(0xFFB81147),
          rim: Color(0xFFFF9DBB),
          glow: Color(0xFFFF4D82),
          lineCore: Color(0xFFFF9BB7),
          lineGlow: Color(0xFFFF3B74),
          accentGold: Color(0xFFFFE29A),
          wingTint: Color(0xFFFFD8E6),
          auraOuter: Color(0xFFFF5288),
        );
      case 3:
        return const _HeartPalette(
          highlight: Color(0xFFFFE6F6),
          mid: Color(0xFFFF559F),
          deep: Color(0xFFC2186E),
          rim: Color(0xFFFFC7EA),
          glow: Color(0xFFFF66B5),
          lineCore: Color(0xFFFFBCE3),
          lineGlow: Color(0xFFFF52AA),
          accentGold: Color(0xFFFFE8B8),
          wingTint: Color(0xFFFFEBF8),
          auraOuter: Color(0xFFE97BFF),
        );
      case 4:
        return const _HeartPalette(
          highlight: Color(0xFFFFECFA),
          mid: Color(0xFFFF4DA6),
          deep: Color(0xFFB61676),
          rim: Color(0xFFFFD6F4),
          glow: Color(0xFFF375D6),
          lineCore: Color(0xFFFFCAF0),
          lineGlow: Color(0xFFE866CF),
          accentGold: Color(0xFFFFE5A8),
          wingTint: Color(0xFFFDF2FF),
          auraOuter: Color(0xFFD69BFF),
        );
      case 5:
        return const _HeartPalette(
          highlight: Color(0xFFFFF0D8),
          mid: Color(0xFFFF458F),
          deep: Color(0xFFA81056),
          rim: Color(0xFFFFD57A),
          glow: Color(0xFFFF7AA8),
          lineCore: Color(0xFFFFE0A3),
          lineGlow: Color(0xFFFF6C98),
          accentGold: Color(0xFFFFCF6E),
          wingTint: Color(0xFFFFF4DC),
          auraOuter: Color(0xFFFFC86B),
        );
      default:
        return const _HeartPalette(
          highlight: Color(0xFFFFF6DE),
          mid: Color(0xFFFF3A82),
          deep: Color(0xFF9C0A4B),
          rim: Color(0xFFFFE082),
          glow: Color(0xFFFFB86B),
          lineCore: Color(0xFFFFE9A8),
          lineGlow: Color(0xFFFF759E),
          accentGold: Color(0xFFFFD55E),
          wingTint: Color(0xFFFFF7E2),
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
    final phase = (clockSeconds % 2.0) / 2.0;
    final amplitude = 0.055 + (level - 1) * 0.005;
    if (phase < 0.14) {
      return 1.0 + amplitude * math.sin((phase / 0.14) * math.pi);
    }
    if (phase >= 0.19 && phase < 0.31) {
      return 1.0 + amplitude * 0.52 * math.sin(((phase - 0.19) / 0.12) * math.pi);
    }
    return 1.0;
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
    final cx = size.width / 2;
    final cy = size.height / 2;
    final center = Offset(cx, cy);

    // Connector line spans cleanly toward both avatars using existing padding inside VoiceSeatWidget.
    final lineReach = isHostPair ? 9.0 : (compact ? 2.0 : 3.5);
    final leftEnd = -lineReach;
    final rightEnd = size.width + lineReach;

    final baseRadius = compact
        ? (6.0 + (level - 1) * 0.24)
        : (isHostPair
            ? (8.4 + (level - 1) * 0.34)
            : (7.3 + (level - 1) * 0.30));

    final t = reduceMotion ? 1.0 : entranceProgress.clamp(0.0, 1.0);
    final isEntrance = !reduceMotion && t < 1.0;

    // 1. Thin glowing connector line between both avatars.
    final lineAlpha = isEntrance
        ? Curves.easeOut.transform((t / 0.55).clamp(0.0, 1.0))
        : 1.0;
    _paintConnectorLine(
      canvas,
      leftEnd,
      rightEnd,
      cy,
      palette,
      lineAlpha,
    );

    // 2. One-shot 1.5s entrance light particles traveling from both avatars to center.
    if (isEntrance) {
      _paintEntranceParticles(canvas, leftEnd, rightEnd, center, baseRadius, palette, t);
    }

    // Determine heart scale & opacity during entrance vs steady state.
    double heartScale = _heartbeatScale();
    double heartAlpha = 1.0;
    if (isEntrance) {
      if (t < 0.54) {
        return; // Particles have not met yet.
      } else if (t < 0.78) {
        final p = (t - 0.54) / 0.24;
        heartScale = 0.15 + Curves.easeOutBack.transform(p) * 1.02;
        heartAlpha = Curves.easeOut.transform((p * 1.35).clamp(0.0, 1.0));
      } else {
        final p = (t - 0.78) / 0.22;
        heartScale = 1.17 - Curves.easeInOut.transform(p) * 0.17;
        heartAlpha = 1.0;
      }
    }

    final r = baseRadius * heartScale;

    // 3. Soft glow & level-specific aura behind the heart.
    _paintAuraAndGlow(canvas, center, r, palette, heartAlpha);

    // 4. Level 4+: delicate wings flanking the heart.
    if (level >= 4) {
      _paintWings(canvas, center, r, palette, heartAlpha);
    }

    // 5. Evolving glossy 3D / crystal heart core.
    _paintHeartBody(canvas, center, r, palette, heartAlpha);

    // 6. Level 6: mini royal gold crown resting cleanly on top of the heart.
    if (level >= 6) {
      _paintCrown(canvas, center, r, palette, heartAlpha);
    }

    // 7. Level 2+: crisp 4-point sparkles (disabled under Reduce Motion).
    if (!reduceMotion && level >= 2) {
      _paintSparkles(canvas, center, r, palette, heartAlpha);
    }
  }

  void _paintConnectorLine(
    Canvas canvas,
    double leftEnd,
    double rightEnd,
    double cy,
    _HeartPalette palette,
    double alpha,
  ) {
    if (alpha <= 0.01) return;
    final speakBoost = speakingEnergy;
    final pulse = reduceMotion
        ? 0.0
        : (0.5 + 0.5 * math.sin(clockSeconds * (speakBoost > 0.05 ? 7.5 : 2.8)));

    final outerWidth = (compact ? 2.6 : 3.2) + speakBoost * 1.8;
    final coreWidth = (compact ? 1.05 : 1.25) + speakBoost * 0.45;

    final glowPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = outerWidth
      ..strokeCap = StrokeCap.round
      ..shader = LinearGradient(
        colors: [
          palette.lineGlow.withValues(alpha: 0.0),
          palette.lineGlow.withValues(alpha: (0.28 + speakBoost * 0.28 + pulse * 0.08) * alpha),
          palette.lineGlow.withValues(alpha: (0.42 + speakBoost * 0.30) * alpha),
          palette.lineGlow.withValues(alpha: (0.28 + speakBoost * 0.28 + pulse * 0.08) * alpha),
          palette.lineGlow.withValues(alpha: 0.0),
        ],
        stops: const [0.0, 0.22, 0.5, 0.78, 1.0],
      ).createShader(Rect.fromLTRB(leftEnd, cy - 4, rightEnd, cy + 4));

    final corePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = coreWidth
      ..strokeCap = StrokeCap.round
      ..shader = LinearGradient(
        colors: [
          palette.lineCore.withValues(alpha: 0.0),
          palette.lineCore.withValues(alpha: (0.62 + speakBoost * 0.32) * alpha),
          Colors.white.withValues(alpha: (0.82 + speakBoost * 0.16) * alpha),
          palette.lineCore.withValues(alpha: (0.62 + speakBoost * 0.32) * alpha),
          palette.lineCore.withValues(alpha: 0.0),
        ],
        stops: const [0.0, 0.20, 0.5, 0.80, 1.0],
      ).createShader(Rect.fromLTRB(leftEnd, cy - 2, rightEnd, cy + 2));

    if (speakBoost > 0.05 && !reduceMotion) {
      // Subtle speech-reactive energy ripple along the connector line while heart stays clear.
      final path = Path();
      final span = rightEnd - leftEnd;
      const steps = 16;
      final waveAmp = (compact ? 1.4 : 2.1) * speakBoost;
      for (int i = 0; i <= steps; i++) {
        final u = i / steps;
        final x = leftEnd + span * u;
        final env = math.sin(u * math.pi);
        final y = cy + math.sin(u * math.pi * 4 - clockSeconds * 11.0) * waveAmp * env;
        if (i == 0) {
          path.moveTo(x, y);
        } else {
          path.lineTo(x, y);
        }
      }
      canvas.drawPath(path, glowPaint);
      canvas.drawPath(path, corePaint);
    } else {
      canvas.drawLine(Offset(leftEnd, cy), Offset(rightEnd, cy), glowPaint);
      canvas.drawLine(Offset(leftEnd, cy), Offset(rightEnd, cy), corePaint);
    }
  }

  void _paintEntranceParticles(
    Canvas canvas,
    double leftEnd,
    double rightEnd,
    Offset center,
    double baseRadius,
    _HeartPalette palette,
    double t,
  ) {
    if (t < 0.62) {
      final p = Curves.easeInOutCubic.transform((t / 0.58).clamp(0.0, 1.0));
      final arcLift = math.sin(p * math.pi) * (compact ? 3.2 : 4.6);
      final leftPos = Offset(
        leftEnd + (center.dx - leftEnd) * p,
        center.dy - arcLift,
      );
      final rightPos = Offset(
        rightEnd + (center.dx - rightEnd) * p,
        center.dy + arcLift,
      );

      final tailP = Curves.easeInOutCubic.transform(((t - 0.10) / 0.58).clamp(0.0, 1.0));
      final tailLift = math.sin(tailP * math.pi) * (compact ? 3.2 : 4.6);
      final leftTail = Offset(
        leftEnd + (center.dx - leftEnd) * tailP,
        center.dy - tailLift,
      );
      final rightTail = Offset(
        rightEnd + (center.dx - rightEnd) * tailP,
        center.dy + tailLift,
      );

      final fade = t < 0.54 ? 1.0 : ((0.62 - t) / 0.08).clamp(0.0, 1.0);
      final trailPaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = compact ? 2.0 : 2.5
        ..color = palette.lineCore.withValues(alpha: 0.72 * fade);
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
          ).createShader(Rect.fromCircle(center: pos, radius: compact ? 5.2 : 6.4));
        canvas.drawCircle(pos, compact ? 5.2 : 6.4, halo);
        canvas.drawCircle(
          pos,
          compact ? 1.6 : 2.0,
          Paint()..color = Colors.white.withValues(alpha: fade),
        );
      }
    }

    if (t >= 0.54 && t <= 0.92) {
      final burstP = ((t - 0.54) / 0.38).clamp(0.0, 1.0);
      final ringRadius = baseRadius * (0.45 + Curves.easeOutCubic.transform(burstP) * 1.45);
      final ringAlpha = (1.0 - burstP) * 0.75;
      canvas.drawCircle(
        center,
        ringRadius,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.4
          ..color = palette.highlight.withValues(alpha: ringAlpha),
      );
      _drawFourPointStar(
        canvas,
        center,
        baseRadius * (1.25 * (1.0 - burstP * 0.6)),
        Colors.white.withValues(alpha: ringAlpha * 0.9),
      );
    }
  }

  void _paintAuraAndGlow(
    Canvas canvas,
    Offset center,
    double r,
    _HeartPalette palette,
    double alpha,
  ) {
    final glowRadius = r * (1.55 + (level - 1) * 0.14 + speakingEnergy * 0.18);
    final baseGlowAlpha = (0.30 + (level - 1) * 0.055).clamp(0.0, 0.62) * alpha;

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
      final auraR = r * (1.26 + ringPulse);
      canvas.drawCircle(
        center,
        auraR,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = level >= 5 ? 1.15 : 0.85
          ..color = (level >= 5 ? palette.accentGold : palette.auraOuter)
              .withValues(alpha: (level >= 6 ? 0.52 : 0.34) * alpha),
      );
    }

    // Level 6: subtle radiant light rays behind the ultimate heart.
    if (level >= 6) {
      final rot = reduceMotion ? 0.0 : clockSeconds * 0.45;
      final rayPaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = compact ? 0.85 : 1.05;
      const rayCount = 8;
      for (int i = 0; i < rayCount; i++) {
        final angle = rot + (i * math.pi * 2 / rayCount);
        final inner = r * 1.02;
        final outer = r * (i.isEven ? 1.62 : 1.38);
        rayPaint.color = palette.accentGold.withValues(
          alpha: (i.isEven ? 0.42 : 0.24) * alpha,
        );
        canvas.drawLine(
          Offset(center.dx + math.cos(angle) * inner, center.dy + math.sin(angle) * inner),
          Offset(center.dx + math.cos(angle) * outer, center.dy + math.sin(angle) * outer),
          rayPaint,
        );
      }
    }
  }

  void _paintWings(
    Canvas canvas,
    Offset center,
    double r,
    _HeartPalette palette,
    double alpha,
  ) {
    final flutter = reduceMotion
        ? 0.0
        : math.sin(clockSeconds * (level >= 6 ? 4.4 : 3.2)) * (level >= 6 ? 0.10 : 0.06);
    final wingScale = level >= 6 ? 1.10 : (level >= 5 ? 1.02 : 0.90);

    for (final side in const [-1.0, 1.0]) {
      canvas.save();
      canvas.translate(center.dx + side * r * 0.72, center.dy - r * 0.04);
      canvas.rotate(side * (-0.12 + flutter));
      canvas.scale(side * wingScale, wingScale);

      // Upper primary feather curve.
      final upper = Path()
        ..moveTo(0, r * 0.10)
        ..cubicTo(r * 0.35, -r * 0.45, r * 0.92, -r * 0.52, r * 1.16, -r * 0.22)
        ..cubicTo(r * 0.85, -r * 0.05, r * 0.52, r * 0.06, 0, r * 0.22)
        ..close();

      // Secondary lower feather tucked neatly below.
      final lower = Path()
        ..moveTo(0, r * 0.18)
        ..cubicTo(r * 0.34, r * 0.05, r * 0.74, r * 0.05, r * 0.92, r * 0.26)
        ..cubicTo(r * 0.62, r * 0.36, r * 0.30, r * 0.36, 0, r * 0.28)
        ..close();

      final wingFill = Paint()
        ..shader = LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          colors: [
            palette.wingTint.withValues(alpha: 0.92 * alpha),
            (level >= 5 ? palette.accentGold : palette.highlight)
                .withValues(alpha: 0.58 * alpha),
          ],
        ).createShader(Rect.fromLTWH(0, -r * 0.6, r * 1.2, r * 1.0));

      canvas.drawPath(lower, wingFill);
      canvas.drawPath(upper, wingFill);

      final wingStroke = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = level >= 5 ? 0.85 : 0.6
        ..color = (level >= 5 ? palette.accentGold : Colors.white)
            .withValues(alpha: 0.72 * alpha);
      canvas.drawPath(upper, wingStroke);
      canvas.restore();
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

    // Level 3+: subtle crystal facets + animated diagonal specular shine sweep clipped inside heart.
    if (level >= 3) {
      canvas.save();
      canvas.clipPath(heartPath);

      // Left and right crystal facet planes.
      final facetLeft = Path()
        ..moveTo(center.dx, center.dy - r * 0.42)
        ..lineTo(center.dx - r * 0.52, center.dy - r * 0.84)
        ..lineTo(center.dx - r * 0.96, center.dy + r * 0.02)
        ..lineTo(center.dx, center.dy + r * 0.16)
        ..close();
      canvas.drawPath(
        facetLeft,
        Paint()..color = Colors.white.withValues(alpha: 0.17 * alpha),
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

    // Crisp glossy upper-left highlight pill (3D lacquer sheen across every level).
    final glossCenter = Offset(center.dx - r * 0.38, center.dy - r * 0.36);
    canvas.save();
    canvas.translate(glossCenter.dx, glossCenter.dy);
    canvas.rotate(-0.48);
    canvas.drawOval(
      Rect.fromCenter(center: Offset.zero, width: r * 0.46, height: r * 0.22),
      Paint()..color = Colors.white.withValues(alpha: 0.62 * alpha),
    );
    canvas.restore();

    // Rim stroke (soft pink for L1-L4, royal gold filigree bevel for L5-L6).
    final rimPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = level >= 5 ? (compact ? 1.1 : 1.35) : (compact ? 0.75 : 0.9)
      ..color = (level >= 5 ? palette.accentGold : palette.rim)
          .withValues(alpha: (level >= 5 ? 0.92 : 0.65) * alpha);
    canvas.drawPath(heartPath, rimPaint);

    // Level 5+: delicate gold inner V-accent at the heart cleft.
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
    final baseY = center.dy - r * 0.78;
    final crownW = r * 0.86;
    final crownH = r * 0.46;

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

    // Tiny crown tip jewel.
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
    _HeartPalette palette,
    double alpha,
  ) {
    // Anchor positions around the heart (normalized offsets + phase + size).
    const specs = [
      (dx: -1.05, dy: -0.78, phase: 0.0, scale: 0.28, gold: false),
      (dx: 1.08, dy: 0.58, phase: 1.6, scale: 0.26, gold: false),
      (dx: 0.96, dy: -0.82, phase: 0.8, scale: 0.30, gold: false),
      (dx: -0.98, dy: 0.68, phase: 2.3, scale: 0.24, gold: false),
      (dx: 0.0, dy: -1.25, phase: 1.2, scale: 0.28, gold: true),
      (dx: -1.35, dy: -0.08, phase: 2.8, scale: 0.25, gold: true),
      (dx: 1.36, dy: -0.08, phase: 0.4, scale: 0.30, gold: true),
      (dx: 0.0, dy: 1.20, phase: 2.0, scale: 0.26, gold: true),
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
      final twinkle = 0.25 + 0.75 * math.pow(0.5 + 0.5 * math.sin(clockSeconds * 3.6 + s.phase), 2);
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
      ..strokeWidth = 0.95
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(Offset(c.dx - radius, c.dy), Offset(c.dx + radius, c.dy), p);
    canvas.drawLine(Offset(c.dx, c.dy - radius), Offset(c.dx, c.dy + radius), p);
    final diag = radius * 0.42;
    p.strokeWidth = 0.65;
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
