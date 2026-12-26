import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';

import '../models/voice_room.dart';
import '../utils/motion_prefs.dart';

/// Decides which full-screen gift scene plays, one at a time.
///
/// Fast combo taps of the gift already on screen boost it instead of stacking
/// more scenes; other gifts wait for their turn.
class GiftSceneQueue {
  GiftSceneQueue({DateTime Function()? now}) : _now = now ?? DateTime.now;

  /// Gifts waiting longer than this list are dropped: the banner still shows them.
  static const int maxEntries = 4;

  /// A combo tap this late in a scene also plays the scene once more.
  static const Duration replayAfter = Duration(milliseconds: 2000);

  final DateTime Function() _now;
  final List<GiftSceneEntry> _entries = [];
  DateTime? _startedAt;

  GiftSceneEntry? get current => _entries.isEmpty ? null : _entries.first;
  int get length => _entries.length;

  void add(int token, VoiceRoomGift gift) {
    final playing = current;
    if (playing == null) {
      _entries.add(GiftSceneEntry._(gift, token));
      _startedAt = _now();
      return;
    }

    for (final waiting in _entries.skip(1)) {
      if (waiting.gift.id == gift.id) {
        waiting._tokens.add(token);
        if (playing.gift.id == gift.id) playing._boosts++;
        return;
      }
    }

    if (playing.gift.id == gift.id) {
      playing._boosts++;
      if (_now().difference(_startedAt!) < replayAfter) {
        playing._tokens.add(token);
        return;
      }
    }
    if (_entries.length < maxEntries) _entries.add(GiftSceneEntry._(gift, token));
  }

  /// The gift with this token was not sent after all.
  void undo(int? token) {
    if (token == null || _entries.isEmpty) return;
    final playing = current;
    _entries.removeWhere((e) => e._tokens.remove(token) && e._tokens.isEmpty);
    if (!identical(playing, current)) _startedAt = _now();
  }

  void finish(GiftSceneEntry entry) {
    if (_entries.remove(entry)) _startedAt = _now();
  }
}

class GiftSceneEntry {
  GiftSceneEntry._(this.gift, this.id) : _tokens = {id};

  final VoiceRoomGift gift;
  final int id;
  final Set<int> _tokens;
  int _boosts = 0;

  /// Goes up with every combo tap while this scene plays.
  int get boosts => _boosts;
}

/// Keeps the 3D films of the big gifts on the phone, apart from feed photos.
class GiftFilmStore {
  GiftFilmStore._();

  static final CacheManager _cache = CacheManager(
    Config('giftFilms', stalePeriod: const Duration(days: 60), maxNrOfCacheObjects: 12),
  );

  static Future<Uint8List> load(String url) async =>
      (await _cache.getSingleFile(url)).readAsBytes();

  /// Downloads the films ahead of time, so the first big gift plays at once.
  static Future<void> warmUp() async {
    for (final gift in VoiceRoomGift.availableGifts) {
      if (gift.filmUrl.isEmpty) continue;
      try {
        await _cache.getSingleFile(gift.filmUrl);
      } catch (e) {
        debugPrint('[GiftFilmStore] ${gift.id}: $e');
      }
    }
  }
}

/// Shows an animated picture at the exact moment the scene is at.
class _Film {
  _Film(this._codec);

  static const int fps = 20;

  final ui.Codec _codec;
  final ValueNotifier<ui.Image?> frame = ValueNotifier(null);
  int _index = -1;
  bool _busy = false;
  bool _disposed = false;

  Future<void> seek(double seconds) async {
    if (_busy || _disposed) return;
    _busy = true;
    try {
      final target = (seconds * fps).floor().clamp(0, _codec.frameCount - 1);
      while (_index < target) {
        final image = (await _codec.getNextFrame()).image;
        _index++;
        if (_disposed) {
          image.dispose();
          break;
        }
        final old = frame.value;
        frame.value = image;
        old?.dispose();
      }
    } catch (e) {
      debugPrint('[GiftFilm] $e');
      _index = _codec.frameCount; // broken file: keep the last good frame
    } finally {
      _busy = false;
      if (_disposed) _free();
    }
  }

  void dispose() {
    _disposed = true;
    if (!_busy) _free();
  }

  void _free() {
    frame.value?.dispose();
    frame.dispose();
    _codec.dispose();
  }
}

/// Plays a big gift's own scene once, full screen.
class VoiceRoomGiftSceneOverlay extends StatefulWidget {
  const VoiceRoomGiftSceneOverlay({
    super.key,
    required this.gift,
    this.boosts = 0,
    this.onCompleted,
    this.imageProvider,
    this.loadFilm = GiftFilmStore.load,
  });

  /// Gifts from this price (for one) get a full-screen scene.
  static const double minCoins = 600;

  static bool playsFor(VoiceRoomGift gift) => gift.coins >= minCoins && gift.svgaUrl.isEmpty;

  final VoiceRoomGift gift;
  final int boosts;
  final VoidCallback? onCompleted;

  /// Replaces the network picture (tests and previews).
  final ImageProvider? imageProvider;
  final Future<Uint8List> Function(String url) loadFilm;

  static _GiftScene _sceneFor(String giftId) => switch (giftId) {
        'gift_super_car' => _SupercarScene(),
        'gift_galaxy' => _GalaxyScene(),
        _ => _CrownScene(),
      };

  @override
  State<VoiceRoomGiftSceneOverlay> createState() => _VoiceRoomGiftSceneOverlayState();
}

class _VoiceRoomGiftSceneOverlayState extends State<VoiceRoomGiftSceneOverlay>
    with TickerProviderStateMixin {
  /// A slow download must not hold up the room; the still picture stands in for
  /// the film, and the emoji for the picture.
  static const Duration _filmWait = Duration(seconds: 4);
  static const Duration _imageWait = Duration(milliseconds: 1500);

  late final _GiftScene _scene = VoiceRoomGiftSceneOverlay._sceneFor(widget.gift.id);
  late final AnimationController _time = AnimationController(
    vsync: this,
    duration: Duration(milliseconds: (_scene.seconds * 1000).round()),
  );
  late final AnimationController _boost = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 450),
    value: 1,
  );
  late final ImageProvider _image =
      widget.imageProvider ?? CachedNetworkImageProvider(widget.gift.imageUrl);
  _Film? _film;
  bool _started = false;
  bool _calm = false;
  bool _imageFailed = false;

  @override
  void initState() {
    super.initState();
    _time
      ..addStatusListener((status) {
        if (status == AnimationStatus.completed) widget.onCompleted?.call();
      })
      ..addListener(() => _film?.seek(_time.value * _scene.seconds));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _calm = shouldReduceMotion(context);
    if (_started) return;
    _started = true;
    _start();
  }

  Future<void> _start() async {
    if (!_calm && widget.gift.filmUrl.isNotEmpty) {
      try {
        final bytes = await widget.loadFilm(widget.gift.filmUrl).timeout(_filmWait);
        final film = _Film(await ui.instantiateImageCodec(bytes));
        if (!mounted) return film.dispose();
        _film = film;
        await film.seek(0);
      } catch (e) {
        debugPrint('[GiftScene] ${widget.gift.id} film: $e');
      }
      if (!mounted) return;
    }
    if (_film == null) {
      await precacheImage(_image, context, onError: (_, __) => _imageFailed = true)
          .timeout(_imageWait, onTimeout: () {});
      if (!mounted) return;
    }
    setState(() {});
    unawaited(_time.forward());
  }

  @override
  void didUpdateWidget(covariant VoiceRoomGiftSceneOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.boosts != oldWidget.boosts && !_calm) _boost.forward(from: 0);
  }

  @override
  void dispose() {
    _time.dispose();
    _boost.dispose();
    _film?.dispose();
    super.dispose();
  }

  Widget _emoji(double size) => FittedBox(
        child: Text(widget.gift.emoji, style: TextStyle(fontSize: size * 0.7, height: 1)),
      );

  Widget _still(double side) => Padding(
        padding: EdgeInsets.all(side * 0.1),
        child: _imageFailed
            ? _emoji(side)
            : Image(
                image: _image,
                fit: BoxFit.contain,
                gaplessPlayback: true,
                filterQuality: FilterQuality.medium,
                errorBuilder: (_, __, ___) => _emoji(side),
              ),
      );

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final stage = _Stage(constraints.biggest);
          final side = _scene.imageSide * stage.u;
          final film = _film;
          final picture = SizedBox.square(
            dimension: side,
            child: film == null
                ? _still(side)
                : ValueListenableBuilder(
                    valueListenable: film.frame,
                    builder: (_, image, __) =>
                        RawImage(image: image, fit: BoxFit.contain, filterQuality: FilterQuality.medium),
                  ),
          );

          if (_calm) {
            return Center(
              child: FadeTransition(
                opacity: _time.drive(TweenSequence([
                  TweenSequenceItem(tween: Tween(begin: 0.0, end: 1.0), weight: 15),
                  TweenSequenceItem(tween: ConstantTween(1.0), weight: 65),
                  TweenSequenceItem(tween: Tween(begin: 1.0, end: 0.0), weight: 20),
                ])),
                child: picture,
              ),
            );
          }

          return Stack(
            children: [
              Positioned.fill(
                child: CustomPaint(painter: _ScenePainter(_scene, stage, _time, _boost, front: false)),
              ),
              Positioned(
                left: stage.center.dx - side / 2,
                top: stage.center.dy - side / 2,
                child: AnimatedBuilder(
                  animation: Listenable.merge([_time, _boost]),
                  child: picture,
                  builder: (context, child) {
                    if (_time.value == 0) return const SizedBox.shrink();
                    final pose = _scene.pose(_time.value * _scene.seconds, stage);
                    final scale = pose.scale * (1 + 0.14 * math.sin(math.pi * _boost.value));
                    return Transform.translate(
                      offset: pose.offset,
                      child: Transform.rotate(
                        angle: pose.angle,
                        child: Transform.scale(
                          scale: scale,
                          child: Opacity(opacity: pose.opacity.clamp(0.0, 1.0), child: child),
                        ),
                      ),
                    );
                  },
                ),
              ),
              Positioned.fill(
                child: CustomPaint(painter: _ScenePainter(_scene, stage, _time, _boost, front: true)),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _ScenePainter extends CustomPainter {
  _ScenePainter(this.scene, this.stage, this.time, this.boost, {required this.front})
      : super(repaint: Listenable.merge([time, boost]));

  final _GiftScene scene;
  final _Stage stage;
  final Animation<double> time;
  final Animation<double> boost;
  final bool front;

  @override
  void paint(Canvas canvas, Size size) {
    if (time.value == 0) return;
    final s = time.value * scene.seconds;
    if (!front) {
      scene.paintBack(canvas, s, stage);
      return;
    }
    scene.paintFront(canvas, s, stage);
    if (boost.value < 1) {
      final center = stage.center + scene.pose(s, stage).offset;
      _ring(canvas, center, boost.value, 165 * stage.u, scene.accent);
      _burst(canvas, center, boost.value, 175 * stage.u, 14, scene.accent, stage.u);
    }
  }

  @override
  bool shouldRepaint(covariant _ScenePainter oldDelegate) =>
      oldDelegate.scene != scene || oldDelegate.stage.size != stage.size;
}

/// The screen the scene plays on; [u] is one design pixel (360 wide).
class _Stage {
  _Stage(this.size)
      : u = math.min(size.width / 360, size.height / 560),
        center = Offset(size.width / 2, size.height * 0.37);

  final Size size;
  final double u;

  /// Over the seats, so the gift banner right below them stays in view.
  final Offset center;
}

class _Pose {
  const _Pose({this.offset = Offset.zero, this.scale = 1, this.angle = 0, this.opacity = 1});

  final Offset offset;
  final double scale;
  final double angle;
  final double opacity;
}

abstract class _GiftScene {
  /// As long as the gift's film.
  double get seconds;
  double get imageSide;
  Color get accent => const Color(0xFFFFD166);

  _Pose pose(double s, _Stage stage);
  void paintBack(Canvas canvas, double s, _Stage stage) {}
  void paintFront(Canvas canvas, double s, _Stage stage) {}

  /// 0 → 1 at the start and 1 → 0 at the end, for backdrops.
  double presence(double s, {double fadeIn = 0.3, double fadeOut = 0.45}) =>
      math.min(_ease(s, 0, fadeIn), 1 - _ease(s, seconds - fadeOut, seconds));

  void backdrop(Canvas canvas, _Stage stage, double s, Color color, Color glow, {double dark = 0.62}) {
    final a = presence(s);
    final rect = Offset.zero & stage.size;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            color.withValues(alpha: dark * a),
            color.withValues(alpha: dark * 0.85 * a),
            color.withValues(alpha: 0),
          ],
          stops: const [0, 0.62, 1],
        ).createShader(rect),
    );
    _glow(canvas, stage.center, 210 * stage.u, glow, 0.55 * a);
  }
}

// ---------------------------------------------------------------- Drawing kit

double _ease(double s, double from, double to, [Curve curve = Curves.easeInOut]) =>
    curve.transform(((s - from) / (to - from)).clamp(0.0, 1.0));

double _mix(double a, double b, double t) => a + (b - a) * t;

/// Where a particle is in its life, or null when it is not on screen.
double? _life(double s, double start, double length) {
  final p = (s - start) / length;
  return p <= 0 || p >= 1 ? null : p;
}

void _glow(Canvas canvas, Offset c, double r, Color color, double alpha) {
  if (alpha <= 0.004) return;
  final rect = Rect.fromCircle(center: c, radius: r);
  canvas.drawRect(
    rect,
    Paint()
      ..shader = RadialGradient(colors: [
        color.withValues(alpha: alpha.clamp(0.0, 1.0)),
        color.withValues(alpha: (alpha * 0.35).clamp(0.0, 1.0)),
        color.withValues(alpha: 0),
      ], stops: const [0, 0.45, 1]).createShader(rect),
  );
}

void _ring(Canvas canvas, Offset c, double p, double r, Color color) {
  if (p <= 0 || p >= 1) return;
  final e = Curves.easeOutCubic.transform(p);
  canvas.drawCircle(
    c,
    r * e,
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = r * 0.09 * (1 - p) + 0.5
      ..color = color.withValues(alpha: (1 - p) * 0.9),
  );
}

void _burst(Canvas canvas, Offset c, double p, double r, int count, Color color, double u) {
  if (p <= 0 || p >= 1) return;
  final e = Curves.easeOutCubic.transform(p);
  for (var i = 0; i < count; i++) {
    final a = i * 2 * math.pi / count + (i.isEven ? 0.12 : 0);
    final d = r * e * (i.isEven ? 1 : 0.74);
    _star(canvas, c + Offset.fromDirection(a, d), (i.isEven ? 9 : 6) * u * (1 - p * 0.6), color, 1 - p);
  }
}

final Path _starPath = _buildStar();
Path _buildStar() {
  // Four-pointed twinkle with pinched sides.
  final path = Path()..moveTo(0, -1);
  for (final p in const [Offset(1, 0), Offset(0, 1), Offset(-1, 0), Offset(0, -1)]) {
    path.quadraticBezierTo(0, 0, p.dx, p.dy);
  }
  return path..close();
}

void _shape(Canvas canvas, Path path, Offset at, double scale, double angle, Paint paint) {
  canvas
    ..save()
    ..translate(at.dx, at.dy)
    ..rotate(angle)
    ..scale(scale)
    ..drawPath(path, paint)
    ..restore();
}

void _star(Canvas canvas, Offset at, double r, Color color, double alpha, [double angle = 0]) {
  final a = alpha.clamp(0.0, 1.0);
  if (a < 0.01 || r < 0.2) return;
  canvas.drawCircle(at, r * 0.75, Paint()..color = color.withValues(alpha: a * 0.22));
  _shape(canvas, _starPath, at, r, angle, Paint()..color = color.withValues(alpha: a));
  canvas.drawCircle(at, r * 0.16, Paint()..color = Colors.white.withValues(alpha: a));
}

void _rays(Canvas canvas, Offset c, double r, double angle, int count, Color color, double alpha) {
  if (alpha <= 0.004) return;
  final path = Path();
  for (var i = 0; i < count; i++) {
    final a = angle + i * 2 * math.pi / count;
    final half = math.pi / count * (i.isEven ? 0.46 : 0.26);
    path
      ..moveTo(c.dx, c.dy)
      ..lineTo(c.dx + math.cos(a - half) * r, c.dy + math.sin(a - half) * r)
      ..lineTo(c.dx + math.cos(a + half) * r, c.dy + math.sin(a + half) * r)
      ..close();
  }
  canvas.drawPath(
    path,
    Paint()
      ..shader = RadialGradient(colors: [
        color.withValues(alpha: alpha),
        color.withValues(alpha: 0),
      ]).createShader(Rect.fromCircle(center: c, radius: r)),
  );
}

void _twinkles(Canvas canvas, List<_Bit> bits, double s, _Stage stage, double alpha, List<Color> colors) {
  for (final (i, b) in bits.indexed) {
    final blink = math.sin(s * (2.5 + b.c * 3) + b.d * 6.28).abs();
    _star(canvas, Offset(b.a * stage.size.width, b.b * 0.8 * stage.size.height),
        (3 + 6 * b.c) * stage.u, colors[i % colors.length], blink * alpha);
  }
}

/// Four random numbers (0..1) that fix how one particle moves.
class _Bit {
  _Bit(math.Random r)
      : a = r.nextDouble(),
        b = r.nextDouble(),
        c = r.nextDouble(),
        d = r.nextDouble();

  final double a, b, c, d;
}

List<_Bit> _bits(int count, int seed) {
  final random = math.Random(seed);
  return List.generate(count, (_) => _Bit(random));
}

// -------------------------------------------------------------------- Scenes

/// The crown comes down in golden light. Also used for big gifts without a scene of their own.
class _CrownScene extends _GiftScene {
  static const double _land = 0.95;

  @override
  double get seconds => 3.6;
  @override
  double get imageSide => 285;

  final _flakes = _bits(70, 81);
  final _stars = _bits(22, 82);
  static const _gold = [Color(0xFFFFD166), Color(0xFFFFF1C2), Color(0xFFFFB020), Color(0xFFFF8AC4)];

  @override
  _Pose pose(double s, _Stage stage) {
    final down = _ease(s, 0, _land, Curves.easeOutBack);
    final leave = _ease(s, 3.1, seconds, Curves.easeIn);
    return _Pose(
      offset: Offset(0, -300 * (1 - down) + 6 * math.sin(s * 2.6) * down - 40 * leave) * stage.u,
      scale: _mix(0.7, 1, down) + 0.12 * leave,
      opacity: _ease(s, 0, 0.2) * (1 - leave),
    );
  }

  @override
  void paintBack(Canvas canvas, double s, _Stage stage) {
    backdrop(canvas, stage, s, const Color(0xFF2A0E45), const Color(0xFFFFB020));
    final a = presence(s);
    final lit = _ease(s, _land - 0.1, _land + 0.35, Curves.easeOut);
    _rays(canvas, stage.center, 380 * stage.u * _mix(0.4, 1, lit), s * 0.35, 16, const Color(0xFFFFD98A), 0.7 * lit * a);
    // Two spotlights sweep over the stage.
    for (final side in const [-1.0, 1.0]) {
      final top = Offset(stage.center.dx + side * 150 * stage.u, -30 * stage.u);
      final aim = stage.center + Offset(side * 34 * math.sin(s * 2) * stage.u, 90 * stage.u);
      final across = Offset(62 * stage.u, 0);
      canvas.drawPath(
        Path()
          ..moveTo(top.dx, top.dy)
          ..lineTo((aim - across).dx, aim.dy)
          ..lineTo((aim + across).dx, aim.dy)
          ..close(),
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [const Color(0xFFFFF4CF).withValues(alpha: 0.42 * a), const Color(0x00FFF4CF)],
          ).createShader(Rect.fromPoints(Offset(0, top.dy), Offset(stage.size.width, aim.dy))),
      );
    }
    _twinkles(canvas, _stars, s, stage, a, _gold);
  }

  @override
  void paintFront(Canvas canvas, double s, _Stage stage) {
    final flash = _life(s, _land - 0.05, 0.45);
    if (flash != null) _glow(canvas, stage.center, 240 * stage.u, const Color(0xFFFFF4CF), 0.7 * (1 - flash));
    _ring(canvas, stage.center, (s - _land) / 0.7, 230 * stage.u, accent);
    final a = presence(s);
    for (final (i, b) in _flakes.indexed) {
      final p = _life(s, _land - 0.2 + b.d * 1.5, 1.5);
      if (p == null) continue;
      final at = Offset(
        b.a * stage.size.width + 16 * math.sin(p * 6 + b.c * 6) * stage.u,
        stage.size.height * _mix(-0.03, 0.72 + 0.2 * b.b, p),
      );
      canvas
        ..save()
        ..translate(at.dx, at.dy)
        ..rotate(b.c * 6 + p * 5 * (b.a - 0.5))
        ..scale(1, 0.2 + 0.8 * math.cos(p * 13 + b.d * 6).abs())
        ..drawRect(
          Rect.fromCenter(center: Offset.zero, width: (5 + 3 * b.b) * stage.u, height: (8 + 5 * b.c) * stage.u),
          Paint()..color = _gold[i % _gold.length].withValues(alpha: a * (1 - _ease(p, 0.8, 1))),
        )
        ..restore();
    }
    const spots = [Offset(-88, -62), Offset(70, -76), Offset(-20, 40), Offset(96, 20), Offset(0, -96)];
    for (final (i, spot) in spots.indexed) {
      final p = _life(s, 1.15 + i * 0.38, 0.55);
      if (p == null) continue;
      _star(canvas, stage.center + spot * stage.u, 27 * stage.u * math.sin(p * math.pi), Colors.white, 1, p * 0.8);
    }
  }
}

/// The car races in, spins a full circle in its own smoke, and shoots off.
class _SupercarScene extends _GiftScene {
  static const double _go = 3.0;

  @override
  double get seconds => 4.0;
  @override
  double get imageSide => 330;
  @override
  Color get accent => const Color(0xFFFF4D6D);

  final _smoke = _bits(34, 91);
  final _streaks = _bits(26, 92);
  final _sparks = _bits(40, 93);

  double _floor(_Stage stage) => stage.center.dy + 62 * stage.u;

  @override
  _Pose pose(double s, _Stage stage) {
    final enter = _ease(s, 0, 0.85, Curves.easeOutCubic);
    final back = 20 * _ease(s, _go - 0.25, _go) * (1 - _ease(s, _go, _go + 0.1));
    final leave = _ease(s, _go, 3.6, Curves.easeInCubic);
    return _Pose(
      offset: Offset(390 * (1 - enter) + back - 470 * leave, 0) * stage.u,
      scale: _mix(0.86, 1, enter),
      opacity: _ease(s, 0, 0.08),
    );
  }

  @override
  void paintBack(Canvas canvas, double s, _Stage stage) {
    backdrop(canvas, stage, s, const Color(0xFF0A0A2A), const Color(0xFFFF2E7E), dark: 0.74);
    final a = presence(s);
    final u = stage.u;
    final w = stage.size.width;

    // Neon floor running towards the viewer; it fades before the chat.
    final top = _floor(stage) - 34 * u;
    final depth = 190 * u;
    final floor = Rect.fromLTWH(0, top, w, depth);
    final line = Paint()
      ..strokeWidth = 1.4 * u
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          const Color(0xFFFF4DB8).withValues(alpha: 0.75 * a),
          const Color(0xFF7C5CFF).withValues(alpha: 0.4 * a),
          const Color(0x007C5CFF),
        ],
        stops: const [0, 0.45, 1],
      ).createShader(floor);
    for (var i = -9; i <= 9; i++) {
      canvas.drawLine(Offset(w / 2 + i * 26 * u, top), Offset(w / 2 + i * 105 * u, top + depth), line);
    }
    for (var i = 0; i < 9; i++) {
      final p = (i + s * 1.6 % 1) / 9;
      canvas.drawLine(Offset(0, top + depth * p * p), Offset(w, top + depth * p * p), line);
    }
    _glow(canvas, Offset(w / 2, top), 170 * u, const Color(0xFFFF4DB8), 0.35 * a);

    // Speed lines while it races in and out.
    final rush = math.max(1 - _ease(s, 0.5, 0.95), _ease(s, _go, _go + 0.2) * (1 - _ease(s, 3.6, 3.95)));
    for (final b in _streaks) {
      final length = (60 + 120 * b.c) * u;
      final x = w + length - ((b.a + s * (1.6 + b.d)) % 1) * (w + 2 * length);
      canvas.drawLine(
        Offset(x, stage.center.dy + (b.b * 2 - 1.15) * 125 * u),
        Offset(x + length, stage.center.dy + (b.b * 2 - 1.15) * 125 * u),
        Paint()
          ..strokeWidth = (1 + 2 * b.d) * u
          ..strokeCap = StrokeCap.round
          ..color = Color.lerp(Colors.white, const Color(0xFFFF9ED8), b.c)!.withValues(alpha: 0.65 * rush * a),
      );
    }

    final car = Offset(w / 2 + pose(s, stage).offset.dx, _floor(stage));
    canvas.drawOval(
      Rect.fromCenter(center: car, width: 250 * u, height: 50 * u),
      Paint()..color = Colors.black.withValues(alpha: 0.42 * a),
    );
    _paintSmoke(canvas, s, stage, a, behind: true);
  }

  void _paintSmoke(Canvas canvas, double s, _Stage stage, double a, {required bool behind}) {
    for (final (i, b) in _smoke.indexed) {
      if (i.isEven != behind) continue;
      final born = i < 26 ? 0.8 + i * 0.078 : _go + (i - 26) * 0.03;
      final p = _life(s, born, 1.0);
      if (p == null) continue;
      // The wheels draw a circle while the car turns.
      final turn = born * 2.9 + (i % 4) * math.pi / 2;
      final from = Offset(math.cos(turn) * 105, math.sin(turn) * 20);
      final out = Curves.easeOut.transform(p);
      final at = Offset(stage.center.dx, _floor(stage)) +
          (from * (1 + 0.45 * out) + Offset((b.a - 0.5) * 30, -34 * out * (0.4 + b.b))) * stage.u;
      _glow(canvas, at, (20 + 50 * out * (0.6 + b.c)) * stage.u,
          Color.lerp(Colors.white, const Color(0xFFFFB3DC), b.d)!, 0.55 * (1 - p) * a);
    }
  }

  @override
  void paintFront(Canvas canvas, double s, _Stage stage) {
    final a = presence(s);
    _paintSmoke(canvas, s, stage, a, behind: false);
    final u = stage.u;
    for (final (i, b) in _sparks.indexed) {
      final born = i < 24 ? 0.85 + i * 0.085 : _go + (i - 24) * 0.02;
      final p = _life(s, born, 0.5);
      if (p == null) continue;
      final side = i.isEven ? 1.0 : -1.0;
      final from = Offset(stage.center.dx + side * 95 * u, _floor(stage) + 6 * u);
      final v = Offset(side * (40 + 90 * b.a), -(30 + 90 * b.b)) * u;
      Offset at(double q) => from + v * q + Offset(0, 120 * q * q * u);
      canvas.drawLine(
        at(math.max(0, p - 0.12)),
        at(p),
        Paint()
          ..strokeWidth = 2.2 * u
          ..strokeCap = StrokeCap.round
          ..color = Color.lerp(const Color(0xFFFFF3B0), const Color(0xFFFF8A3D), p)!.withValues(alpha: (1 - p) * a),
      );
    }
    // Fire where it took off.
    final blast = _life(s, _go, 0.55);
    if (blast != null) {
      final tail = Offset(stage.center.dx + pose(s, stage).offset.dx + 130 * u, stage.center.dy + 28 * u);
      _glow(canvas, tail, 95 * u * (1 - blast * 0.4), const Color(0xFFFF9F43), 0.95 * (1 - blast));
      _ring(canvas, stage.center + Offset(90 * u, 28 * u), blast, 170 * u, accent);
    }
  }
}

/// Flight through the stars until a galaxy with its own planet opens up.
class _GalaxyScene extends _GiftScene {
  static const double _born = 0.6;

  @override
  double get seconds => 4.6;
  @override
  double get imageSide => 372;
  @override
  Color get accent => const Color(0xFFC4A1FF);

  final _warp = _bits(90, 101);
  final _stars = _bits(40, 102);
  final _dust = _bits(46, 103);
  static const _colors = [Colors.white, Color(0xFFFFE8A3), Color(0xFFFF9ED8), Color(0xFF9CC9FF)];

  @override
  _Pose pose(double s, _Stage stage) {
    final leave = _ease(s, 4.0, 4.45, Curves.easeInCubic);
    return _Pose(
      offset: Offset(0, 5 * math.sin(s * 1.8)) * stage.u,
      scale: (0.94 + 0.03 * s) * (1 - leave),
      angle: 1.6 * leave,
      opacity: _ease(s, 0.1, 0.4),
    );
  }

  @override
  void paintBack(Canvas canvas, double s, _Stage stage) {
    backdrop(canvas, stage, s, const Color(0xFF05031A), const Color(0xFF7C3AED), dark: 0.86);
    final a = presence(s, fadeOut: 0.35);
    final u = stage.u;
    // Drifting nebula
    for (final (i, (color, where, r)) in const [
      (Color(0xFF7C3AED), Offset(-110, -120), 190.0),
      (Color(0xFFDB2777), Offset(120, 50), 180.0),
      (Color(0xFF2563EB), Offset(-90, 120), 170.0),
      (Color(0xFFF59E0B), Offset(110, -150), 120.0),
    ].indexed) {
      final drift = Offset(math.sin(s * 0.8 + i * 2), math.cos(s * 0.7 + i)) * 24;
      _glow(canvas, stage.center + (where + drift) * u, r * u, color, 0.42 * a);
    }
    _twinkles(canvas, _stars, s, stage, a * _ease(s, 0.5, 1), _colors);
    // Light speed at first, then a slow drift
    final travel = s * 0.22 + 1.5 * _ease(s, 0, 1.1, Curves.easeOut);
    final speed = 1 - _ease(s, 0.35, 1.1);
    final reach = stage.size.height * 0.62;
    for (final (i, b) in _warp.indexed) {
      final z = (b.b + travel) % 1;
      final dir = Offset.fromDirection(b.a * 2 * math.pi);
      final far = z * z * reach;
      canvas.drawLine(
        stage.center + dir * (18 * u + far),
        stage.center + dir * (18 * u + far * (1 + 0.45 * speed) + 1.5 * u),
        Paint()
          ..strokeWidth = (0.6 + 2 * z) * u
          ..strokeCap = StrokeCap.round
          ..color = _colors[i % _colors.length].withValues(alpha: (z * 1.4).clamp(0.0, 1.0) * (1 - _ease(z, 0.85, 1)) * a),
      );
    }
    // Shooting stars
    for (final (i, start) in const [1.5, 2.3, 2.9, 3.5].indexed) {
      final p = _life(s, start, 0.6);
      if (p == null) continue;
      final from = Offset(stage.size.width * (0.95 - 0.22 * (i % 3)), stage.size.height * (0.04 + 0.05 * i));
      final head = from + const Offset(-1, 0.55) * 230 * p * u;
      final tail = head + const Offset(1, -0.55) * 70 * math.sin(p * math.pi) * u;
      canvas.drawLine(
        head,
        tail,
        Paint()
          ..strokeWidth = 2.6 * u
          ..strokeCap = StrokeCap.round
          ..shader = ui.Gradient.linear(head, tail + const Offset(0.1, 0), [Colors.white.withValues(alpha: a), const Color(0x00FFFFFF)]),
      );
      _star(canvas, head, 9 * u, Colors.white, a * math.sin(p * math.pi));
    }
  }

  @override
  void paintFront(Canvas canvas, double s, _Stage stage) {
    final u = stage.u;
    final flash = _life(s, _born - 0.1, 0.6);
    if (flash != null) _glow(canvas, stage.center, 300 * u, Colors.white, 0.95 * (1 - flash) * math.min(1, flash * 8));
    _ring(canvas, stage.center, (s - _born) / 0.9, 290 * u, accent);
    _ring(canvas, stage.center, (s - _born - 0.2) / 0.9, 210 * u, const Color(0xFFFF9ED8));
    final a = presence(s);
    for (final (i, b) in _dust.indexed) {
      final p = _life(s, 1.0 + b.d * 2.4, 1.1);
      if (p == null) continue;
      final at = stage.center + Offset.fromDirection(b.a * 2 * math.pi + p * 0.7, (70 + 125 * b.b) * u);
      _star(canvas, at, (4 + 8 * b.c) * u, _colors[i % _colors.length], math.sin(p * math.pi) * a, p);
    }
    // It folds into one point of light, and that bursts.
    _glow(canvas, stage.center, 130 * u, Colors.white, 0.9 * _ease(s, 4.1, 4.35) * (1 - _ease(s, 4.35, seconds)));
    _burst(canvas, stage.center, (s - 4.28) / 0.32, 230 * u, 22, const Color(0xFFFFE8A3), u);
  }
}
