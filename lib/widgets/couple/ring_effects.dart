import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'animated_ring_picture.dart' show drawRazorNeedleRay;
import 'ring_design.dart';

/// Only the selected view needs an image stream and a ticker.
class RingEffects extends StatefulWidget {
  const RingEffects({super.key, required this.design, required this.angle});

  final RingDesign design;
  final int angle;

  @override
  State<RingEffects> createState() => _RingEffectsState();
}

class _RingEffectsState extends State<RingEffects>
    with SingleTickerProviderStateMixin {
  late final _clock =
      AnimationController(vsync: this, duration: const Duration(seconds: 60));
  late final _listener = ImageStreamListener(_onImage);
  ImageStream? _stream;
  ImageInfo? _frame;
  bool _enabled = false;
  Duration _elapsed = Duration.zero;
  RingView get _view => widget.design.views[widget.angle];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _enabled = TickerMode.valuesOf(context).enabled;
    if (!_enabled && _clock.isAnimating) {
      _elapsed += _clock.lastElapsedDuration ?? Duration.zero;
      _clock.stop();
    } else if (_enabled && _frame != null && !_clock.isAnimating) {
      _clock.repeat();
    }
    _load();
  }

  @override
  void didUpdateWidget(RingEffects oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.design != widget.design || oldWidget.angle != widget.angle) {
      _load();
    }
  }

  void _load() {
    final stream = _view.image.resolve(createLocalImageConfiguration(context));
    if (_stream?.key == stream.key) return;
    _stream?.removeListener(_listener);
    _frame?.dispose();
    _frame = null;
    _stream = stream..addListener(_listener);
  }

  void _onImage(ImageInfo info, bool sync) {
    _frame?.dispose();
    _frame = info;
    if (_enabled && !_clock.isAnimating) _clock.repeat();
    if (!sync) setState(() {});
  }

  @override
  void dispose() {
    _stream?.removeListener(_listener);
    _frame?.dispose();
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final image = _frame?.image;
    if (image == null) return const SizedBox.expand();
    return RepaintBoundary(
      child: CustomPaint(
        painter: _RingPainter(widget.design, widget.angle, image, _clock, _elapsed),
        child: const SizedBox.expand(),
      ),
    );
  }
}

const _tau = 2 * pi;
const _white = Colors.white;
const _cream = Color(0xfffff3bc);
const _gold = Color(0xffffb538);
double _fade(double u) => (min(u, 1 - u) * 6).clamp(0.0, 1.0);
double _pulse(double x) => pow(.5 + .5 * cos(x), 3).toDouble();

class _RingPainter extends CustomPainter {
  _RingPainter(this.design, this.angle, this.image, this.clock, this.elapsed)
      : super(repaint: clock);

  final RingDesign design;
  final int angle;
  final ui.Image image;
  final AnimationController clock;
  final Duration elapsed;
  RingView get view => design.views[angle];
  bool get side => angle == 1;

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.image != image || old.design != design || old.angle != angle;

  @override
  void paint(Canvas c, Size size) {
    if (size.isEmpty) return;
    final time = elapsed + (clock.lastElapsedDuration ?? Duration.zero);
    final t = time.inMicroseconds / 1000000 + .5;
    // A 100-unit square holds the jewelry. The outer margin accommodates the trails.
    final scale = size.shortestSide / 132;
    c.save();
    c.clipRect(Offset.zero & size);
    c.translate(size.width / 2 - 50 * scale, size.height / 2 - 50 * scale);
    c.scale(scale);
    switch (design) {
      case RingDesign.orbit:
        _orbit(c, t, false);
      case RingDesign.moon:
        _meteors(c, t);
      case RingDesign.jade:
        _vines(c, t);
      case RingDesign.tidal:
        _waves(c, t, false);
      case RingDesign.rose:
        _petals(c, t, false);
      default:
        break;
    }
    final sheen = switch (design) {
      RingDesign.rose ||
      RingDesign.ribbon ||
      RingDesign.lotus =>
        const Color(0x20fff1be),
      RingDesign.tidal ||
      RingDesign.jade ||
      RingDesign.orbit =>
        const Color(0x20acfff4),
      _ => null,
    };
    if (sheen != null) {
      c.saveLayer(const Rect.fromLTWH(0, 0, 100, 100), Paint());
    }
    _jewel(c, t);
    if (sheen != null) {
      final x = (t / 3.4 % 1) * 190 - 45;
      final shine = Paint()
        ..blendMode = BlendMode.srcATop
        ..shader = ui.Gradient.linear(Offset(x - 14, 45), Offset(x + 14, 55), [
          Colors.transparent,
          sheen,
          const Color(0x73ffffff),
          sheen,
          Colors.transparent
        ], const [
          0,
          .25,
          .5,
          .75,
          1
        ]);
      c.drawRect(const Rect.fromLTWH(0, 0, 100, 100), shine);
      c.restore();
    }
    switch (design) {
      case RingDesign.orbit:
        _orbit(c, t, true);
      case RingDesign.moon:
        _moon(c, t);
      case RingDesign.jade:
        _ray(c, side ? const Offset(51, 55) : const Offset(69, 68), 13,
            _pulse(t * 3));
      case RingDesign.tidal:
        _waves(c, t, true);
      case RingDesign.rose:
        _petals(c, t, true);
      case RingDesign.lotus:
        _sunrise(c, t);
      case RingDesign.hare:
        _dreams(c, t);
      case RingDesign.paws:
        _paws(c, t);
      case RingDesign.ribbon:
        _hearts(c, t);
    }
    for (final (i, pos) in [view.primary, view.secondary].indexed) {
      _ray(c, pos, i == 0 ? 14 : 11, _pulse(t * 3.8 + i * pi));
      _ray(
          c, pos + const Offset(1.9, 2.4), 5, .5 + .5 * cos(t * 5.9 + i * 3.8));
    }
    c.restore();
  }

  void _ray(Canvas c, Offset p, double length, double intensity) {
    drawRazorNeedleRay(c,
        center: p,
        rayLen: length,
        thinHalf: length > 6 ? .39 : .23,
        tilt: .05,
        intensity: intensity,
        hero: length > 6);
  }

  void _star(Canvas c, Offset p, double r) {
    final shape = Path();
    for (int i = 0; i < 8; i++) {
      final a = i * pi / 4, d = i.isEven ? r : r * .33;
      final point = p + Offset.fromDirection(a, d);
      if (i == 0) {
        shape.moveTo(point.dx, point.dy);
      } else {
        shape.lineTo(point.dx, point.dy);
      }
    }
    shape.close();
    c.drawPath(
        shape,
        Paint()
          ..shader = ui.Gradient.linear(p - Offset(r, 0), p + Offset(r, 0),
              const [_gold, _white, _gold], const [0, .5, 1]));
    c.drawPath(
        shape,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = .34
          ..color = _cream);
  }

  // Hinge outlines use each view's original pixel coordinates.
  void _jewel(Canvas c, double t) {
    final size = view.sourceSize;
    final src =
        Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble());
    final dest = Offset.zero & size;
    final paint = Paint()..filterQuality = FilterQuality.medium;
    final scale = 100 / size.longestSide;
    c.save();
    c.translate(50 - size.width * scale / 2, 50 - size.height * scale / 2);
    c.scale(scale);
    void part(Path path, Offset pivot, double rotation) {
      c.save();
      c.translate(pivot.dx, pivot.dy);
      c.rotate(rotation);
      c.translate(-pivot.dx, -pivot.dy);
      c.clipPath(path);
      c.drawImageRect(image, src, dest, paint);
      c.restore();
      c.clipPath(Path()
        ..fillType = PathFillType.evenOdd
        ..addRect(dest)
        ..addPath(path, Offset.zero));
    }

    if (design == RingDesign.lotus) {
      final p = side ? const Offset(172, 394) : const Offset(482, 315);
      part(Path()..addRect(Rect.fromLTWH(p.dx - 38, p.dy - 2, 76, 105)), p,
          .21 * sin(3.6 * t) * (.83 + .17 * cos(1.8 * t)));
    } else if (design == RingDesign.hare) {
      double twitch(double s) =>
          .17 * pow(sin(pi * s / 3.8), 8) * sin(7 * s) + .034 * sin(3.1 * s);
      final top = side
          ? (Path()
            ..moveTo(121, 0)
            ..lineTo(235, 0)
            ..lineTo(235, 77)
            ..quadraticBezierTo(211, 74, 191, 87)
            ..lineTo(136, 58)
            ..close())
          : (Path()
            ..moveTo(112, 0)
            ..lineTo(201, 0)
            ..lineTo(201, 68)
            ..quadraticBezierTo(187, 68, 175, 78)
            ..lineTo(125, 56)
            ..close());
      final bottom = side
          ? (Path()
            ..moveTo(77, 67)
            ..quadraticBezierTo(127, 45, 190, 93)
            ..lineTo(173, 112)
            ..quadraticBezierTo(108, 144, 77, 86)
            ..close())
          : (Path()
            ..moveTo(79, 67)
            ..quadraticBezierTo(127, 44, 173, 88)
            ..lineTo(162, 100)
            ..quadraticBezierTo(111, 122, 79, 88)
            ..close());
      part(
          top, side ? const Offset(199, 79) : const Offset(178, 73), twitch(t));
      part(bottom, side ? const Offset(174, 102) : const Offset(160, 91),
          -.55 * twitch(t - .12));
    } else if (design == RingDesign.moon && !side) {
      for (final (x, y, r) in const [
        (168.0, 383.0, 35.0),
        (305.0, 404.0, 48.0),
        (442.0, 383.0, 35.0)
      ]) {
        final charm = Path()
          ..moveTo(x - r, y + 18)
          ..lineTo(x - 9, y - 5)
          ..lineTo(x + 9, y - 5)
          ..lineTo(x + r, y + 18)
          ..relativeLineTo(0, 100)
          ..relativeLineTo(-r * 2, 0)
          ..close();
        part(charm, Offset(x, y), .16 * sin(3.6 * t + x * .013));
      }
    }
    c.drawImageRect(image, src, dest, paint);
    c.restore();
  }

  void _orbit(Canvas c, double t, bool front) {
    final (x, y, rx, ry, tilt) =
        side ? (43.0, 26.0, 46.0, 13.0, -.51) : (50.0, 40.0, 54.0, 14.0, -.33);
    c.save();
    c.translate(x, y);
    c.rotate(tilt);
    c.drawArc(
        Rect.fromCenter(center: Offset.zero, width: rx * 2, height: ry * 2),
        front ? 0 : pi,
        pi,
        false,
        Paint()
          ..color = const Color(0x99fff3bc)
          ..strokeWidth = .34
          ..style = PaintingStyle.stroke);
    for (var i = 0; i < 2; i++) {
      final phase = _tau * t / 3.6 + i * pi;
      for (int j = 25; j >= 0; j--) {
        final b = phase - j * .044;
        if ((sin(b) > 0) != front) continue;
        final p = Offset(rx * cos(b), ry * sin(b));
        if (j == 0) {
          _star(c, p, i == 0 ? 4.4 : 2.7);
          _ray(c, p, 10, .85);
        } else {
          final k = 1 - j / 26;
          c.drawCircle(p, .15 + .54 * k,
              Paint()..color = (i == 0 ? _cream : _white).withValues(alpha: k));
        }
      }
    }
    c.restore();
  }

  void _heart(Canvas c, Offset p, double s, double angle, double alpha) {
    c.save();
    c.translate(p.dx, p.dy);
    c.rotate(angle);
    c.scale(s);
    final heart = Path()
      ..moveTo(0, 4)
      ..cubicTo(-1.5, 2, -6, -1, -4, -3.5)
      ..quadraticBezierTo(-2, -5.7, 0, -3)
      ..quadraticBezierTo(2, -5.7, 4, -3.5)
      ..cubicTo(6, -1, 1.5, 2, 0, 4);
    c.drawPath(
        heart,
        Paint()
          ..shader =
              ui.Gradient.linear(const Offset(-3, -3), const Offset(3, 4), [
            _white.withValues(alpha: alpha),
            const Color(0xfffc418d).withValues(alpha: alpha)
          ]));
    c.drawPath(
        heart,
        Paint()
          ..style = PaintingStyle.stroke
          ..color = _white.withValues(alpha: alpha)
          ..strokeWidth = .48);
    c.restore();
  }

  void _hearts(Canvas c, double t) {
    for (int i = 0; i < 7; i++) {
      final u = (t / 3.3 + i / 7) % 1;
      final x = side
          ? 82 - (54 + i * 6) * u
          : 50 +
              (i.isEven ? -1 : 1) * (30 + (i % 3) * 10) * sin(u * 2.14) +
              3 * sin(u * _tau + i);
      final y = side
          ? 17 - 18 * sin(pi * u) + u * (i % 3) * 11
          : 69 - 80 * u + 6 * sin(6 * u + i);
      _heart(
          c, Offset(x, y), .55 + .16 * (i % 4), .36 * sin(i + t * 2), _fade(u));
    }
    _ray(c, side ? const Offset(80, 16) : const Offset(50, 70), 20,
        _pulse(t * _tau / 1.64));
  }

  void _paws(Canvas c, double t) {
    final marks = side
        ? const [
            Offset(9, 93),
            Offset(0, 78),
            Offset(-6, 58),
            Offset(-4, 36),
            Offset(7, 17),
            Offset(20, 3),
            Offset(38, -5)
          ]
        : const [
            Offset(57, 98),
            Offset(75, 89),
            Offset(86, 75),
            Offset(99, 65),
            Offset(106, 45),
            Offset(104, 27),
            Offset(99, 10)
          ];
    for (final (i, p) in marks.indexed) {
      final u = (t / 3.8 - i * .087) % 1;
      if (u > .45) continue;
      c.save();
      c.translate(p.dx, p.dy);
      c.rotate((side ? -1 : 1) * (.59 - i * .19) + (i.isEven ? -.21 : .21));
      c.scale(1 + .26 * sin(u * 35) * exp(-u * 15));
      final alpha = min(1.0, min(u * 24, (.45 - u) * 3.6));
      final pink = Paint()
        ..color = const Color(0xffffaad7).withValues(alpha: alpha);
      final white = Paint()..color = _white.withValues(alpha: alpha);
      final paw = Path()
        ..moveTo(-3.5, 1)
        ..quadraticBezierTo(0, -4, 3.5, 1)
        ..cubicTo(6, 6, 1, 4, 0, 4)
        ..cubicTo(-2, 4, -6, 6, -3.5, 1);
      c.drawPath(
          paw,
          white
            ..style = PaintingStyle.stroke
            ..strokeWidth = .75);
      c.drawPath(paw, pink);
      for (final pos in const [Offset(-4, -2), Offset(0, -4), Offset(4, -2)]) {
        c.drawCircle(pos, 1.72, white..style = PaintingStyle.fill);
        c.drawCircle(pos, 1.29, pink);
      }
      c.restore();
    }
    for (int i = 0; i < 3; i++) {
      final u = (t / 2.4 + i * .16) % 1;
      _heart(c, Offset((side ? 83 : 92) + u * 15, (side ? 27 : 30) - u * 30),
          .7, .3 * sin(i + t), _pulse(u * _tau + pi));
    }
  }

  void _waves(Canvas c, double t, bool front) {
    final y = side ? 73.0 : 99.0;
    if (!front) {
      for (int i = 0; i < 3; i++) {
        final u = (t / 2.8 + i / 3) % 1;
        c.drawOval(
            Rect.fromCenter(
                center: Offset(50, y), width: 36 + 88 * u, height: 8 + 20 * u),
            Paint()
              ..color = const Color(0xffd6ffff).withValues(alpha: 1 - u)
              ..strokeWidth = .3 + u * .42
              ..style = PaintingStyle.stroke);
      }
      return;
    }
    for (final sign in [-1.0, 1.0]) {
      c.save();
      c.translate(50, y);
      c.scale(sign, 1);
      final crest = 22 + 6 * sin(2.7 * t + sign);
      final wave = Path()
        ..moveTo(-14, 4)
        ..quadraticBezierTo(23, 5, 40, -7)
        ..quadraticBezierTo(57, -17, 48, -crest)
        ..quadraticBezierTo(65, -15, 41, -2)
        ..quadraticBezierTo(23, 8, -14, 4);
      c.drawPath(
          wave,
          Paint()
            ..shader = ui.Gradient.linear(
                Offset(0, -crest),
                const Offset(0, 6),
                const [_white, Color(0xbb6ef9ff), Color(0x00278dea)],
                const [0, .5, 1]));
      for (int i = 0; i < 6; i++) {
        final u = (t / 1.7 + i * .163 + .3 * sign) % 1;
        c.save();
        c.translate(
            36 + u * (20 + i), -9 - u * (1 - u) * (66 + 14 * (i % 3)) + 7 * u);
        c.rotate(atan2(21, 80 * (1 - 2 * u)));
        c.scale(.45 + (i % 3) * .24);
        final drop = Path()
          ..moveTo(0, 3)
          ..quadraticBezierTo(-3.3, -1, 0, -3)
          ..quadraticBezierTo(3.3, -1, 0, 3);
        c.drawPath(
            drop,
            Paint()
              ..color = const Color(0xffb7faff).withValues(alpha: _fade(u)));
        c.restore();
      }
      c.restore();
    }
  }

  void _petals(Canvas c, double t, bool front) {
    for (int i = front ? 1 : 0; i < 13; i += 2) {
      final u = (t / 4.5 + i / 13) % 1, twirl = 2.2 * t + i * 4;
      final k = (.56 + .13 * (i % 5)) * (front ? 1 : .81) * _fade(u);
      c.save();
      c.translate(
          2 + ((i * 37) % 94) + sin(twirl) * 9, -12 + 124 * u + 2 * sin(twirl));
      c.rotate(twirl * .7);
      c.scale(k * (.2 + .8 * cos(twirl * .71).abs()), k);
      final petal = Path()
        ..moveTo(-1, 5)
        ..cubicTo(-8, 0, -4, -6, 0, -4)
        ..cubicTo(5, -6, 7, -1, -1, 5);
      c.drawPath(
          petal,
          Paint()
            ..shader = ui.Gradient.linear(
                const Offset(-2, -4),
                const Offset(2, 4),
                const [Color(0xffff96a5), Color(0xffed1140), Color(0xff94031c)],
                const [0, .5, 1]));
      c.restore();
    }
  }

  void _sunrise(Canvas c, double t) {
    final p = side ? const Offset(37, 46) : const Offset(67, 37);
    for (int i = 0; i < 13; i++) {
      final u = (t / 3.6 + i / 13) % 1;
      c.save();
      c.translate(
          p.dx +
              (i.isEven ? -1 : 1) * (18 + i * 2.8) * sin(u * 1.6) +
              4 * cos(5 * u + i),
          p.dy - (p.dy + 11) * u);
      c.rotate(sin(i + t) * .66 + .3);
      final k = (.35 + .15 * (i % 4)) * _fade(u);
      c.scale(k * (.65 + .35 * cos(i + t)), k);
      final petal = Path()
        ..moveTo(0, -6)
        ..quadraticBezierTo(7, 2, 0, 6)
        ..quadraticBezierTo(-7, 2, 0, -6);
      c.drawPath(
          petal,
          Paint()
            ..shader = ui.Gradient.linear(
                const Offset(0, -6),
                const Offset(0, 6),
                const [_white, Color(0xffffbfa6), _gold],
                const [0, .5, 1]));
      c.restore();
    }
    _ray(c, p, 21, .62 + .38 * sin(_tau * t / 2.6));
  }

  void _vines(Canvas c, double t) {
    final u = (t / 5.4 + .14) % 1;
    final grow = min(1.0, u * 2.2);
    Offset point(double p) => Offset(
        19 + 33 * sin(p * 2.74), 9 * sin(pi * p * 2) - p * (side ? 46 : 77));
    for (final sign in [-1.0, 1.0]) {
      c.save();
      c.translate(50, side ? 58 : 76);
      c.scale(sign, 1);
      final vine = Path()
        ..addPolygon(
            [for (int i = 0; i <= 40; i++) point(grow * i / 40)], false);
      c.drawPath(
          vine,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = .65
            ..color = _cream.withValues(alpha: _fade(u)));
      for (int i = 0; i < 12; i++) {
        final p = .12 + .073 * i;
        if (p >= grow) break;
        final pos = point(p);
        c.save();
        c.translate(pos.dx, pos.dy);
        c.rotate(
            (i.isEven ? -.91 : .91) + 1.3 - 2.65 * p + .14 * sin(3 * t + i));
        c.scale(min(1.0, (grow - p) * 12) * _fade(u));
        final leaf = Path()
          ..moveTo(0, 1)
          ..quadraticBezierTo(-5, -3, 0, -10)
          ..quadraticBezierTo(5, -3, 0, 1);
        c.drawPath(
            leaf,
            Paint()
              ..shader = ui.Gradient.linear(
                  const Offset(-2, 0),
                  const Offset(2, 0),
                  const [_cream, _gold, _cream, _gold],
                  const [0, .33, .67, 1]));
        c.restore();
        _ray(c, pos, 6, _pulse(t * 4 - i * 1.45) * _fade(u));
      }
      _star(c, point(grow), 2.6 * _fade(u));
      _ray(c, point(grow), 8, .85 * _fade(u));
      c.restore();
    }
  }

  void _meteors(Canvas c, double t) {
    for (int i = 0; i < 8; i++) {
      final u = (t / 3.9 + i / 8) % 1;
      c.save();
      c.translate(24 + (i * 39) % 127 - 88 * u, -36 + ((i * 23) % 75) + 86 * u);
      c.rotate(-.75);
      c.scale(.6 + (i % 3) * .25);
      final trail = Path()
        ..moveTo(0, -1.25)
        ..lineTo(46, 0)
        ..lineTo(0, 1.25);
      c.drawPath(
          trail,
          Paint()
            ..shader = ui.Gradient.linear(Offset.zero, const Offset(46, 0),
                [_cream.withValues(alpha: _fade(u)), const Color(0x00f6f7ff)]));
      _star(c, Offset.zero, 3 * _fade(u));
      _ray(c, Offset.zero, 9, .92 * _fade(u));
      c.restore();
    }
  }

  void _moon(Canvas c, double t) {
    _ray(c, side ? const Offset(77, 19) : const Offset(57, 25), 19,
        .65 + .33 * cos(3.5 * t));
    final tips = side
        ? const [Offset(8, 78), Offset(19, 86), Offset(34, 74)]
        : const [Offset(28, 77), Offset(50, 83), Offset(72, 77)];
    for (final (i, p) in tips.indexed) {
      _ray(c, p, 9, _pulse(t * 5 - i * 1.6));
    }
  }

  void _dreams(Canvas c, double t) {
    final p = side ? const Offset(45, 23) : const Offset(42, 18);
    for (int i = 0; i < 3; i++) {
      final u = (t / 3.5 + i / 3) % 1;
      c.save();
      c.translate(
          p.dx + 8 + 26 * u, p.dy - 3 - (p.dy + 4) * u + 1.9 * cos(t * 2 + i));
      c.scale(.49 + .65 * u);
      c.rotate(.18 * sin(t * 1.9 + i));
      final z = Path()
        ..moveTo(-2.6, -3)
        ..lineTo(2.6, -3)
        ..lineTo(-2.6, 3)
        ..lineTo(2.6, 3);
      final stroke = Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round;
      c.drawPath(
          z,
          stroke
            ..color = const Color(0xff9b6fca).withValues(alpha: _fade(u))
            ..strokeWidth = 2.05);
      c.drawPath(
          z,
          stroke
            ..color = _cream.withValues(alpha: _fade(u))
            ..strokeWidth = 1.32);
      c.restore();
    }
    _ray(c, side ? const Offset(81, 27) : const Offset(80, 59), 18,
        .5 + .45 * cos(t * 3));
  }
}
