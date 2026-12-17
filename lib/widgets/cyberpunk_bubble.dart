import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../utils/motion_prefs.dart';

/// Single shared animation clock for all visible [CyberpunkBubble] widgets.
/// Uses one lightweight [Ticker] throttled to ~30fps so multiple chat bubbles
/// never spawn dozens of independent tickers or rebuild widget subtrees.
class _CyberpunkClock extends ChangeNotifier {
  _CyberpunkClock._();

  static final _CyberpunkClock instance = _CyberpunkClock._();

  static const int _cycleMicros = 3200000; // 3.2 seconds per full cycle
  static const int _minFrameStepMicros = 32000; // ~30fps smooth motion

  Ticker? _ticker;
  int _refCount = 0;
  int _lastNotifiedMicros = -_minFrameStepMicros;
  double _value = 0.0;

  double get value => _value;

  void retain() {
    _refCount++;
    if (_refCount == 1) {
      _lastNotifiedMicros = -_minFrameStepMicros;
      _ticker ??= Ticker(_onTick);
      if (!_ticker!.isActive) {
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
    if (micros - _lastNotifiedMicros < _minFrameStepMicros) {
      return;
    }
    _lastNotifiedMicros = micros;
    _value = (micros % _cycleMicros) / _cycleMicros;
    notifyListeners();
  }
}

class CyberpunkBubble extends StatefulWidget {
  const CyberpunkBubble({
    super.key,
    required this.child,
    required this.sentByMe,
    this.borderRadius,
    this.constraints,
    this.padding,
    this.showHudTag = true,
  });

  final Widget child;
  final bool sentByMe;
  final BorderRadius? borderRadius;
  final BoxConstraints? constraints;
  final EdgeInsetsGeometry? padding;
  final bool showHudTag;

  @override
  State<CyberpunkBubble> createState() => _CyberpunkBubbleState();
}

class _CyberpunkBubbleState extends State<CyberpunkBubble> {
  static const Color _cyan = Color(0xFF00F0FF);
  static const Color _magenta = Color(0xFFFF007F);

  bool _subscribed = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final enabled =
        TickerMode.valuesOf(context).enabled && !shouldReduceMotion(context);
    if (enabled && !_subscribed) {
      _subscribed = true;
      _CyberpunkClock.instance.retain();
    } else if (!enabled && _subscribed) {
      _subscribed = false;
      _CyberpunkClock.instance.release();
    }
  }

  @override
  void dispose() {
    if (_subscribed) {
      _subscribed = false;
      _CyberpunkClock.instance.release();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final defaultRadius = widget.borderRadius ??
        BorderRadius.only(
          topLeft: const Radius.circular(16),
          topRight: Radius.circular(widget.sentByMe ? 4 : 16),
          bottomLeft: Radius.circular(widget.sentByMe ? 16 : 4),
          bottomRight: const Radius.circular(16),
        );

    final clock = _CyberpunkClock.instance;

    return Stack(
      clipBehavior: Clip.none,
      children: [
        // Layer 1: Fully static bubble interior, scanlines, text & cached glow.
        // Rasterized once into its own RepaintBoundary — never repainted per frame.
        RepaintBoundary(
          child: Container(
            constraints: widget.constraints,
            decoration: BoxDecoration(
              borderRadius: defaultRadius,
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Color(0xFF0C111F),
                  Color(0xFF070A14),
                  Color(0xFF080D1A),
                ],
              ),
              boxShadow: const [
                // Static blurRadius so the GPU caches the shadow mask once
                BoxShadow(
                  color: Color(0x3800F0FF),
                  blurRadius: 8,
                  spreadRadius: 0,
                ),
              ],
            ),
            child: CustomPaint(
              painter: _CyberStaticScanlinesPainter(borderRadius: defaultRadius),
              child: Padding(
                padding: widget.padding ??
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
                child: widget.child,
              ),
            ),
          ),
        ),

        // Layer 2: Lightweight animated neon border + laser sweep overlay only.
        // Repaints independently without touching message text or scanlines.
        Positioned.fill(
          child: IgnorePointer(
            child: RepaintBoundary(
              child: CustomPaint(
                painter: _CyberAnimatedOverlayPainter(
                  clock: clock,
                  borderRadius: defaultRadius,
                  cyan: _cyan,
                  magenta: _magenta,
                ),
              ),
            ),
          ),
        ),

        // Top Cyber HUD Bracket & Blinking Neon Tag (only the 6x6 dot repaints)
        if (widget.showHudTag)
          Positioned(
            top: -8,
            right: widget.sentByMe ? 8 : null,
            left: widget.sentByMe ? null : 8,
            child: IgnorePointer(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: const Color(0xFF070A14),
                  borderRadius: BorderRadius.circular(4),
                  border: Border.all(
                    color: const Color(0x9900F0FF),
                    width: 0.8,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    RepaintBoundary(
                      child: SizedBox(
                        width: 6,
                        height: 6,
                        child: CustomPaint(
                          painter: _CyberLedDotPainter(
                            clock: clock,
                            cyan: _cyan,
                            magenta: _magenta,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Text(
                      widget.sentByMe ? 'CYBER // 01' : 'SYS // IN',
                      style: const TextStyle(
                        fontFamily: 'SF Pro Rounded',
                        fontSize: 7.5,
                        fontWeight: FontWeight.w800,
                        color: _cyan,
                        letterSpacing: 0.8,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),

        // Bottom Corner Tech Ornament Accent (fully static)
        if (widget.showHudTag)
          Positioned(
            bottom: -4,
            left: widget.sentByMe ? 12 : null,
            right: widget.sentByMe ? null : 12,
            child: IgnorePointer(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                decoration: BoxDecoration(
                  color: const Color(0xFF070A14),
                  borderRadius: BorderRadius.circular(2),
                  border: Border.all(
                    color: const Color(0x73FF007F),
                    width: 0.6,
                  ),
                ),
                child: const Text(
                  '///',
                  style: TextStyle(
                    fontFamily: 'SF Pro Rounded',
                    fontSize: 6.5,
                    fontWeight: FontWeight.w900,
                    color: _magenta,
                    letterSpacing: 1.0,
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// Draws static CRT micro-scanlines once (never repaints during animation).
class _CyberStaticScanlinesPainter extends CustomPainter {
  const _CyberStaticScanlinesPainter({required this.borderRadius});

  final BorderRadius borderRadius;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final rect = Offset.zero & size;
    final rrect = borderRadius.toRRect(rect);

    final scanlinePaint = Paint()
      ..color = const Color(0x06FFFFFF)
      ..strokeWidth = 1.0;

    canvas.save();
    canvas.clipRRect(rrect, doAntiAlias: false);
    for (double y = 2.0; y < size.height; y += 5.0) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), scanlinePaint);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _CyberStaticScanlinesPainter oldDelegate) {
    return oldDelegate.borderRadius != borderRadius;
  }
}

/// Paints only the animated rotating neon border and angled laser sweep using
/// two direct `drawRRect` calls — zero widget rebuilds, zero ClipRRect layers,
/// and zero per-frame BoxShadow blurs.
class _CyberAnimatedOverlayPainter extends CustomPainter {
  _CyberAnimatedOverlayPainter({
    required this.clock,
    required this.borderRadius,
    required this.cyan,
    required this.magenta,
  }) : super(repaint: clock);

  final _CyberpunkClock clock;
  final BorderRadius borderRadius;
  final Color cyan;
  final Color magenta;

  static const List<Color> _borderColors = <Color>[
    Color(0xFF00F0FF),
    Color(0xFF8B5CF6),
    Color(0xFFFF007F),
    Color(0xFF00F0FF),
  ];
  static const List<double> _borderStops = <double>[0.0, 0.35, 0.7, 1.0];

  static const List<Color> _sweepColors = <Color>[
    Color(0x00000000),
    Color(0x1400F0FF),
    Color(0x1FFF007F),
    Color(0x00000000),
  ];
  static const List<double> _sweepStops = <double>[0.0, 0.45, 0.55, 1.0];

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final t = clock.value;
    final rect = Offset.zero & size;
    final rrect = borderRadius.toRRect(rect);

    // 1. Holographic angled laser sweep drawn directly into the rounded rect
    final sweepX = -1.2 + (t * 2.4);
    final sweepPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment(sweepX - 0.3, -1.0),
        end: Alignment(sweepX + 0.3, 1.0),
        colors: _sweepColors,
        stops: _sweepStops,
      ).createShader(rect);
    canvas.drawRRect(rrect, sweepPaint);

    // 2. Rotating neon gradient border stroke (1.5px inset)
    final angle = t * 2 * math.pi;
    final cosA = math.cos(angle);
    final sinA = math.sin(angle);
    final borderRect = rect.deflate(0.75);
    final borderRRect = borderRadius.toRRect(borderRect);
    final borderPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..shader = LinearGradient(
        begin: Alignment(cosA, sinA),
        end: Alignment(-cosA, -sinA),
        colors: _borderColors,
        stops: _borderStops,
      ).createShader(borderRect);
    canvas.drawRRect(borderRRect, borderPaint);
  }

  @override
  bool shouldRepaint(covariant _CyberAnimatedOverlayPainter oldDelegate) {
    return oldDelegate.borderRadius != borderRadius ||
        oldDelegate.clock != clock;
  }
}

/// Lightweight glowing status LED dot without Gaussian blur overhead.
class _CyberLedDotPainter extends CustomPainter {
  _CyberLedDotPainter({
    required this.clock,
    required this.cyan,
    required this.magenta,
  }) : super(repaint: clock);

  final _CyberpunkClock clock;
  final Color cyan;
  final Color magenta;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final pulse = (math.sin(clock.value * 2 * math.pi) + 1) / 2;
    final color = pulse > 0.5 ? cyan : magenta;

    // Soft outer halo (zero blur shader cost)
    canvas.drawCircle(
      center,
      3.0,
      Paint()..color = color.withValues(alpha: 0.30),
    );
    // Crisp LED core
    canvas.drawCircle(
      center,
      1.8,
      Paint()..color = color,
    );
  }

  @override
  bool shouldRepaint(covariant _CyberLedDotPainter oldDelegate) {
    return oldDelegate.clock != clock;
  }
}
