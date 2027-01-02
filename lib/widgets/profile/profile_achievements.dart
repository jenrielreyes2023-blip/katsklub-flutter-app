import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_svga/flutter_svga.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:http/http.dart' as http;
import 'package:visibility_detector/visibility_detector.dart';
import '../../services/profile_media_cache.dart';
import '../../utils/motion_prefs.dart';
import '../../utils/svga_decoder.dart';
import '../../utils/svga_movie_cache.dart';

class _ProfileAchievementDefinition {
  const _ProfileAchievementDefinition({
    required this.key,
    required this.title,
    required this.theme,
  });

  final String key;
  final String title;
  final _ProfileAchievementTheme theme;
}

const Map<String, _ProfileAchievementDefinition>
    _profileAchievementDefinitions = {
  'richie_rich': _ProfileAchievementDefinition(
    key: 'richie_rich',
    title: 'Richie Rich',
    theme: _ProfileAchievementTheme.richieRich,
  ),
  'stars_catcher': _ProfileAchievementDefinition(
    key: 'stars_catcher',
    title: 'Stars catcher',
    theme: _ProfileAchievementTheme.starsCatcher,
  ),
  'soulmate': _ProfileAchievementDefinition(
    key: 'soulmate',
    title: 'Soulmate',
    theme: _ProfileAchievementTheme.soulmate,
  ),
  'spring_herald_pink': _ProfileAchievementDefinition(
    key: 'spring_herald_pink',
    title: 'Spring Herald',
    theme: _ProfileAchievementTheme.springHeraldPink,
  ),
  'spring_herald_purple': _ProfileAchievementDefinition(
    key: 'spring_herald_purple',
    title: 'Spring Herald',
    theme: _ProfileAchievementTheme.springHeraldPurple,
  ),
  'spring_herald_blue': _ProfileAchievementDefinition(
    key: 'spring_herald_blue',
    title: 'Spring Herald',
    theme: _ProfileAchievementTheme.springHeraldBlue,
  ),
  'supreme_warlord': _ProfileAchievementDefinition(
    key: 'supreme_warlord',
    title: 'Supreme Warlord',
    theme: _ProfileAchievementTheme.supremeWarlord,
  ),
  'tech_support': _ProfileAchievementDefinition(
    key: 'tech_support',
    title: 'Tech & Support',
    theme: _ProfileAchievementTheme.techSupport,
  ),
  'google_workspace': _ProfileAchievementDefinition(
    key: 'google_workspace',
    title: 'Google Workspace',
    theme: _ProfileAchievementTheme.googleWorkspace,
  ),
  'pop_superstar': _ProfileAchievementDefinition(
    key: 'pop_superstar',
    title: 'Pop Superstar',
    theme: _ProfileAchievementTheme.popSuperstar,
  ),
  'fresh_paw': _ProfileAchievementDefinition(
    key: 'fresh_paw',
    title: 'Fresh Paw',
    theme: _ProfileAchievementTheme.freshPaw,
  ),
  'rising_paw': _ProfileAchievementDefinition(
    key: 'rising_paw',
    title: 'Rising Paw',
    theme: _ProfileAchievementTheme.risingPaw,
  ),
  'top_50': _ProfileAchievementDefinition(
    key: 'top_50',
    title: 'Top 50 Club',
    theme: _ProfileAchievementTheme.top50,
  ),
  'asset_preview': _ProfileAchievementDefinition(
    key: 'asset_preview',
    title: 'Preview',
    theme: _ProfileAchievementTheme.assetPreview,
  ),
  'badge_snow': _ProfileAchievementDefinition(
    key: 'badge_snow',
    title: 'Snow Whispers',
    theme: _ProfileAchievementTheme.snowBadge,
  ),
  'snow_badge': _ProfileAchievementDefinition(
    key: 'snow_badge',
    title: 'Snow Whispers',
    theme: _ProfileAchievementTheme.snowBadge,
  ),
  'badge_nemesis': _ProfileAchievementDefinition(
    key: 'badge_nemesis',
    title: 'Nemesis Aura',
    theme: _ProfileAchievementTheme.nemesisBadge,
  ),
  'nemesis_badge': _ProfileAchievementDefinition(
    key: 'nemesis_badge',
    title: 'Nemesis Aura',
    theme: _ProfileAchievementTheme.nemesisBadge,
  ),
  'soulful': _ProfileAchievementDefinition(
    key: 'soulful',
    title: 'Soulful',
    theme: _ProfileAchievementTheme.soulfulBadge,
  ),
  'badge_soulful': _ProfileAchievementDefinition(
    key: 'badge_soulful',
    title: 'Soulful',
    theme: _ProfileAchievementTheme.soulfulBadge,
  ),
  'samurai': _ProfileAchievementDefinition(
    key: 'samurai',
    title: 'Samurai Master',
    theme: _ProfileAchievementTheme.samuraiBadge,
  ),
  'badge_samurai': _ProfileAchievementDefinition(
    key: 'badge_samurai',
    title: 'Samurai Master',
    theme: _ProfileAchievementTheme.samuraiBadge,
  ),
  'striker': _ProfileAchievementDefinition(
    key: 'striker',
    title: 'Striker',
    theme: _ProfileAchievementTheme.strikerBadge,
  ),
  'badge_striker': _ProfileAchievementDefinition(
    key: 'badge_striker',
    title: 'Striker',
    theme: _ProfileAchievementTheme.strikerBadge,
  ),
  'content': _ProfileAchievementDefinition(
    key: 'content',
    title: 'Content',
    theme: _ProfileAchievementTheme.contentBadge,
  ),
  'badge_content': _ProfileAchievementDefinition(
    key: 'badge_content',
    title: 'Content',
    theme: _ProfileAchievementTheme.contentBadge,
  ),
};

/// Badges people earn for a day or a week. The server decides which exist, so a
/// new one only needs its picture at badges/<key>.webp.
final RegExp _earnedBadgeKey = RegExp(r'^ach_[a-z0-9_]+$');

/// One earned badge, moving.
class EarnedBadge extends StatelessWidget {
  const EarnedBadge({super.key, required this.badgeKey, this.height = 27});

  final String badgeKey;
  final double height;

  @override
  Widget build(BuildContext context) => _TimedWebpPill(
        url: 'https://pub-fd1ebd25ee774b489fc5e915acd642a5.r2.dev/badges/'
            '$badgeKey.webp',
        height: height,
        width: height * 246 / 60,
      );
}

List<String> resolveProfileAchievements(List<String> keys) {
  final seen = <String>{};
  final resolved = <String>[];
  for (final rawKey in keys) {
    final key = rawKey.trim().toLowerCase();
    if (_earnedBadgeKey.hasMatch(key)) {
      if (seen.add(key)) resolved.add(key);
      continue;
    }
    final definition = _profileAchievementDefinitions[key];
    if (definition == null || !seen.add(key)) {
      continue;
    }
    resolved.add(definition.key);
  }
  return resolved;
}

/// Tells badge animations when to hold still: while the enclosing scrollable is
/// moving, or when the OS asks for reduced motion.
mixin _BadgeMotionGate<T extends StatefulWidget> on State<T> {
  ValueNotifier<bool>? _scrollingNotifier;
  bool _reduceMotion = false;

  bool get motionAllowed =>
      !_reduceMotion && !(_scrollingNotifier?.value ?? false);

  void syncMotion();

  void _onScrollingChanged() {
    if (mounted) syncMotion();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = shouldReduceMotion(context);
    final notifier = Scrollable.maybeOf(context)?.position.isScrollingNotifier;
    if (!identical(notifier, _scrollingNotifier)) {
      _scrollingNotifier?.removeListener(_onScrollingChanged);
      _scrollingNotifier = notifier;
      _scrollingNotifier?.addListener(_onScrollingChanged);
    }
    syncMotion();
  }

  @override
  void dispose() {
    _scrollingNotifier?.removeListener(_onScrollingChanged);
    _scrollingNotifier = null;
    super.dispose();
  }
}

class ProfileAchievementPillGroup extends StatefulWidget {
  const ProfileAchievementPillGroup({super.key, required this.achievementKeys});

  final List<String> achievementKeys;

  @override
  State<ProfileAchievementPillGroup> createState() =>
      _ProfileAchievementPillGroupState();
}

class _ProfileAchievementPillGroupState
    extends State<ProfileAchievementPillGroup>
    with SingleTickerProviderStateMixin, _BadgeMotionGate {
  late final AnimationController _controller;
  late final Animation<double> _sparkAnimation;
  bool _isVisible = true;

  // Interleave the pills one frame at a time. A long animation must not
  // block the first frame of another badge or queue several decodes at once.
  Future<void>? _decodeTail;

  Future<ui.FrameInfo?> _nextFrame(ui.Codec codec) async {
    final previous = _decodeTail;
    final done = Completer<void>();
    _decodeTail = done.future;
    try {
      if (previous != null) await previous;
      if (!mounted) return null;
      return await codec.getNextFrame();
    } finally {
      done.complete();
      if (_decodeTail == done.future) _decodeTail = null;
    }
  }

  static bool _themeUsesAnimation(_ProfileAchievementTheme theme) {
    final style = theme.style;
    if (style.svgaPillPath != null) return true;
    if (style.assetPillPath != null) return false;
    return theme != _ProfileAchievementTheme.googleWorkspace;
  }

  bool get _shouldAnimate {
    for (final key in resolveProfileAchievements(widget.achievementKeys)) {
      final definition = _profileAchievementDefinitions[key];
      if (definition != null && _themeUsesAnimation(definition.theme)) {
        return true;
      }
    }
    return false;
  }

  @override
  void syncMotion() {
    if (!mounted) return;
    final shouldRun = _isVisible && motionAllowed && _shouldAnimate;
    if (shouldRun && !_controller.isAnimating) {
      _controller.repeat();
    } else if (!shouldRun && _controller.isAnimating) {
      _controller.stop();
    }
    if (_reduceMotion && _controller.value != 0) {
      _controller.value = 0;
    }
  }

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1500),
    );
    _sparkAnimation = CurvedAnimation(
      parent: _controller,
      curve: const Interval(0.67, 1.0),
    );
  }

  @override
  void didUpdateWidget(covariant ProfileAchievementPillGroup oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.achievementKeys != widget.achievementKeys) {
      syncMotion();
    }
  }

  final Key _visibilityKey = UniqueKey();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final achievementKeys = resolveProfileAchievements(widget.achievementKeys);
    return VisibilityDetector(
      key: _visibilityKey,
      onVisibilityChanged: (info) {
        if (!mounted) return;
        _isVisible = info.visibleFraction > 0;
        syncMotion();
      },
      child: Wrap(
        spacing: 4,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          for (final key in achievementKeys)
            RepaintBoundary(
              key: ValueKey(key),
              child: switch (_profileAchievementDefinitions[key]) {
                final achievement? => _ProfileAchievementPill(
                    title: achievement.title,
                    theme: achievement.theme,
                    sparkAnimation: _sparkAnimation,
                    motionAnimation: _controller,
                  ),
                null => EarnedBadge(badgeKey: key),
              },
            ),
        ],
      ),
    );
  }
}

class _ProfileAchievementPill extends StatelessWidget {
  const _ProfileAchievementPill({
    required this.title,
    required this.theme,
    required this.sparkAnimation,
    required this.motionAnimation,
  });

  final String title;
  final _ProfileAchievementTheme theme;
  final Animation<double> sparkAnimation;
  final Animation<double> motionAnimation;

  @override
  Widget build(BuildContext context) {
    final style = theme.style;
    final pillHeight = style.pillHeight ?? 23.0;
    if (style.svgaPillPath != null) {
      return _SvgaAchievementPill(
        svgaPath: style.svgaPillPath!,
        motionAnimation: motionAnimation,
        height: pillHeight,
      );
    }
    if (style.assetPillPath != null) {
      return _AssetAchievementPill(
        assetPath: style.assetPillPath!,
        height: pillHeight,
        aspectRatio: style.assetAspectRatio,
      );
    }
    if (theme == _ProfileAchievementTheme.googleWorkspace) {
      return const _RawSvgAchievement(svgString: _googleWorkspaceSvg);
    }
    if (theme == _ProfileAchievementTheme.top50) {
      return _SvgSweepShimmer(
        animation: motionAnimation,
        child: Image.asset(
          'assets/images/top2.png',
          height: pillHeight,
          fit: BoxFit.contain,
        ),
      );
    }
    final borderRadius = BorderRadius.circular(999);
    final isSpringHerald = theme == _ProfileAchievementTheme.springHeraldPink ||
        theme == _ProfileAchievementTheme.springHeraldPurple ||
        theme == _ProfileAchievementTheme.springHeraldBlue;
    final hasSweepShimmer = theme == _ProfileAchievementTheme.starsCatcher ||
        isSpringHerald ||
        theme == _ProfileAchievementTheme.supremeWarlord ||
        theme == _ProfileAchievementTheme.techSupport ||
        theme == _ProfileAchievementTheme.top50;
    return Stack(
      clipBehavior: Clip.none,
      alignment: Alignment.center,
      children: [
        Positioned.fill(
          child: ClipRRect(
            borderRadius: borderRadius,
            child: Container(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.centerLeft,
                  end: Alignment.centerRight,
                  colors: style.pillColors,
                ),
                borderRadius: borderRadius,
                border: style.pillBorderColor != null
                    ? Border.all(
                        color: style.pillBorderColor!,
                        width: 1.0,
                      )
                    : null,
                boxShadow: theme == _ProfileAchievementTheme.top50
                    ? [
                        BoxShadow(
                          color: const Color(0xFFE9B44C).withValues(alpha: 0.45),
                          blurRadius: 10,
                          offset: const Offset(0, 3),
                        ),
                      ]
                    : null,
              ),
              child: Stack(
                children: [
                  if (style.pillPattern == _AchievementPillPattern.soulmate)
                    const Positioned.fill(child: _SoulmatePillPattern()),
                  if (hasSweepShimmer)
                    Positioned.fill(
                      child:
                          _AchievementSweepShimmer(animation: motionAnimation),
                    ),
                  if (style.pillPattern ==
                      _AchievementPillPattern.springHeraldPink)
                    const Positioned.fill(
                      child: _SpringHeraldBackgroundPattern(
                        patternColor: Color(0x3DFFF6D3),
                      ),
                    ),
                  if (style.pillPattern ==
                      _AchievementPillPattern.springHeraldPurple)
                    const Positioned.fill(
                      child: _SpringHeraldBackgroundPattern(
                        patternColor: Color(0x26FFF8D7),
                      ),
                    ),
                  if (style.pillPattern ==
                      _AchievementPillPattern.springHeraldBlue)
                    const Positioned.fill(
                      child: _SpringHeraldBackgroundPattern(
                        patternColor: Color(0x26FFFFFF),
                      ),
                    ),
                  if (isSpringHerald) const _SpringHeraldGlossySheen(),
                  if (style.pillPattern ==
                      _AchievementPillPattern.supremeWarlord)
                    Positioned.fill(
                      child: _WarlordFireBand(animation: motionAnimation),
                    ),
                ],
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _AchievementBadge(
                animation: sparkAnimation,
                motionAnimation: motionAnimation,
                theme: theme,
              ),
              const SizedBox(width: 5),
              _AchievementPillLabel(
                text: title,
                style: style,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _AssetAchievementPill extends StatelessWidget {
  const _AssetAchievementPill({
    required this.assetPath,
    this.height = 23.0,
    this.aspectRatio = 500.0 / 133.0,
  });

  final String assetPath;
  final double height;
  final double aspectRatio;

  @override
  Widget build(BuildContext context) {
    final width = height * aspectRatio;
    if (assetPath.startsWith('http://') || assetPath.startsWith('https://')) {
      return _TimedWebpPill(url: assetPath, height: height, width: width);
    }
    return Image.asset(
      assetPath,
      height: height,
      cacheHeight: 72,
      fit: BoxFit.contain,
      filterQuality: FilterQuality.medium,
      errorBuilder: (context, error, stackTrace) => const SizedBox.shrink(),
    );
  }
}

Future<Uint8List> _downloadPill(String url) async =>
    (await ProfileMediaCache.file(url)).readAsBytes();

@visibleForTesting
Future<Uint8List> Function(String url) loadAchievementPill = _downloadPill;

/// Plays an animated WebP pill at the speed its file asks for.
///
/// Flutter's own image player decodes every frame again on each loop, in one
/// queue with the avatar frame and other animations, and never skips a late
/// one. On a busy profile the shimmer stuttered in slow motion. This one
/// decodes the frames once and follows a clock.
///
/// Memory is width x height x 4 x frames, so keep the files near the size they
/// are shown at: 220x88 with 46 frames takes 3.4 MB.
class _TimedWebpPill extends StatefulWidget {
  const _TimedWebpPill({
    required this.url,
    required this.height,
    required this.width,
  });

  final String url;
  final double height;
  final double width;

  @override
  State<_TimedWebpPill> createState() => _TimedWebpPillState();
}

class _TimedWebpPillState extends State<_TimedWebpPill>
    with SingleTickerProviderStateMixin, _BadgeMotionGate {
  final Key _visibilityKey = UniqueKey();
  late final Ticker _ticker = createTicker(_onTick);

  /// Decoded frames and the time each one ends, filled while already playing.
  final List<ui.Image> _frames = <ui.Image>[];
  final List<int> _endsAt = <int>[];
  final ValueNotifier<int> _shown = ValueNotifier<int>(-1);
  bool _complete = false;
  bool _isVisible = true;
  int _generation = 0;
  int _startedAt = 0;
  int _now = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant _TimedWebpPill oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url) _load();
  }

  Future<void> _load() async {
    final group =
        context.findAncestorStateOfType<_ProfileAchievementPillGroupState>();
    final generation = ++_generation;
    _clear();
    syncMotion();
    ui.Codec? codec;
    try {
      final bytes = await loadAchievementPill(widget.url);
      if (!mounted || generation != _generation) return;
      codec = await ui.instantiateImageCodec(bytes);
      for (var i = 0; i < codec.frameCount; i++) {
        final frame = group == null
            ? await codec.getNextFrame()
            : await group._nextFrame(codec);
        if (frame == null) return;
        if (!mounted || generation != _generation) {
          frame.image.dispose();
          return;
        }
        // Kept as decoded. Redrawing each one smaller here gave broken frames
        // on real phones, so the files themselves are made small instead.
        _frames.add(frame.image);
        final length = math.max(1, frame.duration.inMicroseconds);
        _endsAt.add((_endsAt.isEmpty ? 0 : _endsAt.last) + length);
        if (i == 0) {
          _shown.value = 0;
          syncMotion();
        }
      }
      _complete = true;
    } catch (e) {
      debugPrint('Error loading badge: $e');
    } finally {
      codec?.dispose();
    }
  }

  void _clear() {
    _shown.value = -1;
    for (final frame in _frames) {
      frame.dispose();
    }
    _frames.clear();
    _endsAt.clear();
    _complete = false;
    _startedAt = _now = 0;
    if (_ticker.isActive) _ticker.stop();
  }

  @override
  void syncMotion() {
    final run = _isVisible && motionAllowed && _frames.isNotEmpty;
    if (run && !_ticker.isActive) {
      _startedAt = _now;
      _ticker.start();
    } else if (!run && _ticker.isActive) {
      _ticker.stop();
    }
  }

  void _onTick(Duration elapsed) {
    _now = _startedAt + elapsed.inMicroseconds;
    if (_complete && _frames.length < 2) {
      _ticker.stop();
      return;
    }
    // Until every frame is in, hold the newest one instead of looping early.
    final time =
        _complete ? _now % _endsAt.last : math.min(_now, _endsAt.last - 1);
    var frame = math.max(0, _shown.value);
    if (frame > 0 && time < _endsAt[frame - 1]) frame = 0;
    while (time >= _endsAt[frame]) {
      frame++;
    }
    _shown.value = frame;
  }

  @override
  void dispose() {
    _generation++;
    _clear();
    _ticker.dispose();
    _shown.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return VisibilityDetector(
      key: _visibilityKey,
      onVisibilityChanged: (info) {
        if (!mounted) return;
        _isVisible = info.visibleFraction > 0;
        syncMotion();
      },
      child: SizedBox(
        height: widget.height,
        width: widget.width,
        child: ValueListenableBuilder<int>(
          valueListenable: _shown,
          builder: (_, frame, __) => RawImage(
            image: frame < 0 ? null : _frames[frame],
            fit: BoxFit.contain,
            filterQuality: FilterQuality.medium,
          ),
        ),
      ),
    );
  }
}

class _SvgaAchievementPill extends StatefulWidget {
  const _SvgaAchievementPill({
    required this.svgaPath,
    this.motionAnimation,
    this.height = 23.0,
  });

  final String svgaPath;
  final Animation<double>? motionAnimation;
  final double height;

  @override
  State<_SvgaAchievementPill> createState() => _SvgaAchievementPillState();
}

class _SvgaAchievementPillState extends State<_SvgaAchievementPill>
    with SingleTickerProviderStateMixin, _BadgeMotionGate {
  SVGAAnimationController? _controller;
  final Key _visibilityKey = UniqueKey();
  bool _isVisible = true;
  int _loadGeneration = 0;
  String? _acquiredKey;

  @override
  void syncMotion() {
    final controller = _controller;
    if (controller == null || controller.videoItem == null) return;
    if (_isVisible && motionAllowed) {
      if (!controller.isAnimating) controller.repeat();
    } else if (controller.isAnimating) {
      controller.stop(canceled: false);
    }
    if (_reduceMotion && controller.value != 0) {
      controller.value = 0;
    }
  }

  @override
  void initState() {
    super.initState();
    _controller = SVGAAnimationController(vsync: this);
    _load();
  }

  @override
  void didUpdateWidget(covariant _SvgaAchievementPill oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.svgaPath != widget.svgaPath) {
      _controller?.stop();
      _controller?.videoItem = null;
      _load();
      syncMotion();
    }
  }

  void _releaseMovie() {
    final key = _acquiredKey;
    if (key == null) return;
    _acquiredKey = null;
    SvgaMovieCache.release(key);
  }

  Future<void> _load() async {
    final gen = ++_loadGeneration;
    final fileName = widget.svgaPath.split('/').last;
    final cdnUrl = 'https://media.katsklub.co.uk/badges/$fileName?v=4';

    // Hold a reference before loading so the cache cannot evict (and dispose)
    // the movie between decoding it and attaching it here.
    _releaseMovie();
    SvgaMovieCache.acquire(cdnUrl);
    _acquiredKey = cdnUrl;

    final cached = SvgaMovieCache.get(cdnUrl);
    if (cached != null) {
      _controller?.videoItem = cached;
      return;
    }

    final movie = await (SvgaMovieCache.inFlight[cdnUrl] ??=
        _fetchMovie(cdnUrl, widget.svgaPath).whenComplete(() {
      SvgaMovieCache.inFlight.remove(cdnUrl);
    }));
    if (movie == null || !mounted || gen != _loadGeneration) return;
    setState(() {
      _controller?.videoItem = movie;
      syncMotion();
    });
  }

  static Future<MovieEntity?> _fetchMovie(
    String cdnUrl,
    String assetPath,
  ) async {
    try {
      Uint8List? bytes;
      try {
        final file = await ProfileMediaCache.file(cdnUrl);
        bytes = await file.readAsBytes();
      } catch (_) {
        try {
          final res = await http
              .get(Uri.parse(cdnUrl))
              .timeout(const Duration(seconds: 10));
          if (res.statusCode == 200) bytes = res.bodyBytes;
        } catch (_) {}
      }
      if (bytes == null || bytes.isEmpty) {
        try {
          final byteData = await rootBundle.load(assetPath);
          bytes = byteData.buffer
              .asUint8List(byteData.offsetInBytes, byteData.lengthInBytes);
        } catch (_) {}
      }
      if (bytes == null || bytes.isEmpty) return null;

      final movie = await decodeSvga(bytes);
      SvgaMovieCache.put(cdnUrl, movie);
      return movie;
    } catch (e) {
      debugPrint('Error loading SVGA badge: $e');
      return null;
    }
  }

  @override
  void dispose() {
    _loadGeneration++;
    _controller?.dispose();
    _controller = null;
    _releaseMovie();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final badgeHeight = widget.height;
    final badgeWidth = badgeHeight * (500.0 / 133.0); // ~86.5 at 23.0
    if (_controller?.videoItem == null) {
      return SizedBox(height: badgeHeight, width: badgeWidth);
    }
    return VisibilityDetector(
      key: _visibilityKey,
      onVisibilityChanged: (info) {
        if (!mounted) return;
        final visible = info.visibleFraction > 0;
        if (_isVisible == visible) return;
        _isVisible = visible;
        syncMotion();
      },
      child: SizedBox(
        height: badgeHeight,
        width: badgeWidth,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(badgeHeight / 2),
          child: Stack(
            children: [
              SVGAImage(
                _controller!,
                fit: BoxFit.contain,
              ),
              if (widget.motionAnimation != null)
                Positioned.fill(
                  child: _SvgaPillShimmer(
                    animation: widget.motionAnimation!,
                    width: badgeWidth,
                    height: badgeHeight,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SvgaPillShimmer extends StatelessWidget {
  const _SvgaPillShimmer({
    required this.animation,
    required this.width,
    required this.height,
  });

  final Animation<double> animation;
  final double width;
  final double height;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: AnimatedBuilder(
        animation: animation,
        builder: (context, _) {
          final value = animation.value;
          const activeUntil = 0.70;
          final isActive = value < activeUntil;
          if (!isActive) {
            return const SizedBox.shrink();
          }

            final progress = value / activeUntil;
            final startX = -height * 1.6;
            final totalDistance = width + (height * 3.2);
            final currentX = startX + (progress * totalDistance);
            final pulse = 0.32 + (((math.sin(progress * math.pi) + 1) / 2) * 0.28);

            return Stack(
              children: [
                Positioned(
                  left: currentX,
                  top: -height,
                  bottom: -height,
                  child: Transform.rotate(
                    angle: -0.36,
                    alignment: Alignment.center,
                    child: Container(
                      width: 22,
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.centerLeft,
                          end: Alignment.centerRight,
                          colors: [
                            Colors.white.withValues(alpha: 0),
                            Colors.white.withValues(alpha: pulse * 0.45),
                            Colors.white.withValues(alpha: pulse * 0.85),
                            Colors.white.withValues(alpha: pulse * 0.45),
                            Colors.white.withValues(alpha: 0),
                          ],
                          stops: const [0.0, 0.25, 0.5, 0.75, 1.0],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      );
    }
  }

class _AchievementPillLabel extends StatelessWidget {
  const _AchievementPillLabel({
    required this.text,
    required this.style,
  });

  final String text;
  final _AchievementThemeStyle style;

  @override
  Widget build(BuildContext context) {
    final baseStyle = TextStyle(
      fontSize: style.fontSize ?? 10.8.sp,
      fontWeight: FontWeight.w800,
      fontFamily: style.fontFamily,
      letterSpacing: style.fontFamily != null ? 0.3 : 0.02,
      height: 1,
    );

    return Stack(
      children: [
        if (style.textStrokeColor != null)
          Text(
            text,
            style: baseStyle.copyWith(
              foreground: Paint()
                ..style = PaintingStyle.stroke
                ..strokeWidth = 1.5
                ..color = style.textStrokeColor!,
              shadows: style.textShadows,
            ),
          ),
        Text(
          text,
          style: baseStyle.copyWith(
            color: style.textColor,
            shadows: style.textShadows,
          ),
        ),
      ],
    );
  }
}

enum _ProfileAchievementTheme {
  richieRich(
    _AchievementThemeStyle(
      pillColors: [
        Color(0xFFE6B85A),
        Color(0xFFF0B13A),
        Color(0xFFFFBF2F),
      ],
      badgeGradient: [
        Color(0xFFFFF0A6),
        Color(0xFFFFD84D),
        Color(0xFFFFC21A),
      ],
      badgeBorderColor: Color(0xFFE0AF1D),
      badgeInnerRingColor: Color(0x88EA580C),
      badgeIconColor: Color(0xFFEA580C),
      badgeShape: _AchievementBadgeShape.coin,
      iconSvg:
          '<svg viewBox="0 0 24 24" fill="currentColor"><path d="M2 4l3 12h14l3-12-6 7-4-7-4 7-6-7z"/></svg>',
      iconWidth: 11.2,
      iconHeight: 11.2,
    ),
  ),
  starsCatcher(
    _AchievementThemeStyle(
      pillColors: [
        Color(0xFF34447E),
        Color(0xFF5E4FA7),
        Color(0xFF88579D),
      ],
      badgeGradient: [
        Color(0xFFFFF5C8),
        Color(0xFFFFE288),
        Color(0xFFFFC95C),
      ],
      badgeBorderColor: Color(0xFFFFC769),
      badgeInnerRingColor: Color(0x88FFF8D7),
      badgeIconColor: Color(0xFFFDFCF7),
      badgeShape: _AchievementBadgeShape.star,
      iconSvg:
          '<svg viewBox="0 0 24 24" fill="none"><path d="M5.25 14.8c2.15-2.95 5.1-5.3 8.86-7.05" stroke="currentColor" stroke-width="1.8" stroke-linecap="round"/><path d="M13.75 7.1l1.35-.15-.7 1.15" stroke="currentColor" stroke-width="1.6" stroke-linecap="round" stroke-linejoin="round"/><path d="M7.7 9.4l.75 1.7 1.85.2-1.38 1.18.4 1.8-1.62-.95-1.62.95.4-1.8L5 11.3l1.85-.2.85-1.7z" fill="currentColor"/><path d="M15.9 11.35l.54 1.18 1.3.14-.97.83.28 1.27-1.15-.67-1.15.67.28-1.27-.97-.83 1.3-.14.54-1.18z" fill="currentColor" opacity=".82"/></svg>',
      iconWidth: 11.4,
      iconHeight: 11.4,
    ),
  ),
  soulmate(
    _AchievementThemeStyle(
      pillColors: [
        Color(0xFFF4C7DA),
        Color(0xFFF7D9E8),
        Color(0xFFF2CFE7),
      ],
      badgeGradient: [
        Color(0xFFFFECF5),
        Color(0xFFF8C8E3),
        Color(0xFFE8B3DC),
      ],
      badgeBorderColor: Color(0xFFB995D8),
      badgeInnerRingColor: Color(0x90FFF4FB),
      badgeIconColor: Color(0xFFFDFBFF),
      badgeShape: _AchievementBadgeShape.heart,
      iconSvg:
          '<svg viewBox="0 0 24 24" fill="none"><path d="M8.05 11.65c1.42 0 2.57-1.19 2.57-2.66S9.47 6.33 8.05 6.33 5.48 7.52 5.48 8.99s1.15 2.66 2.57 2.66z" fill="currentColor"/><path d="M15.95 11.65c1.42 0 2.57-1.19 2.57-2.66s-1.15-2.66-2.57-2.66-2.57 1.19-2.57 2.66 1.15 2.66 2.57 2.66z" fill="currentColor" opacity=".96"/><path d="M12 12.55c.82-1.02 1.98-1.62 3.22-1.62 2.12 0 3.83 1.74 3.83 3.88 0 .83-.28 1.56-.81 2.18L12 21.1l-6.24-4.11c-.53-.62-.81-1.35-.81-2.18 0-2.14 1.71-3.88 3.83-3.88 1.24 0 2.4.6 3.22 1.62z" fill="currentColor" opacity=".92"/><path d="M9.15 9.05c.24 0 .44-.2.44-.45s-.2-.45-.44-.45-.44.2-.44.45.2.45.44.45zm5.7 0c.24 0 .44-.2.44-.45s-.2-.45-.44-.45-.44.2-.44.45.2.45.44.45z" fill="#D2A4EC"/></svg>',
      iconWidth: 11.5,
      iconHeight: 11.5,
      textColor: Colors.white,
      textStrokeColor: Color(0xFFB68AD8),
      pillPattern: _AchievementPillPattern.soulmate,
    ),
  ),
  springHeraldPink(
    _AchievementThemeStyle(
      pillColors: [
        Color(0xFFFFCDE8),
        Color(0xFFFFA8D8),
        Color(0xFFFF85C2),
      ],
      pillBorderColor: Color(0x52FFFFFF),
      badgeScale: 1.0,
      pillPattern: _AchievementPillPattern.springHeraldPink,
      textColor: Colors.white,
      textStrokeColor: Color(0xFFF472B6),
      badgeShape: _AchievementBadgeShape.fairy,
      badgeGradient: [Colors.transparent],
      badgeBorderColor: Colors.transparent,
      badgeInnerRingColor: Colors.transparent,
      badgeIconColor: Colors.transparent,
      iconWidth: 0,
      iconHeight: 0,
      iconSvg: '<svg viewBox="0 0 32 32" fill="none">'
          '  <!-- Wings -->'
          '  <!-- Left Wing Top -->'
          '  <path d="M13.5 15 C10.5 10.5, 3.5 10.5, 3.5 15 C3.5 18.5, 8.5 19.5, 13.5 16" fill="#FFB3D9" opacity="0.9"/>'
          '  <!-- Left Wing Bottom -->'
          '  <path d="M13.5 16.5 C10.5 19.5, 6.5 19.5, 6.5 17.5 C6.5 15.5, 10.5 15.5, 13.5 16.5" fill="#FFF0F5" opacity="0.7"/>'
          '  <!-- Right Wing Top -->'
          '  <path d="M18.5 15 C21.5 10.5, 28.5 10.5, 28.5 15 C28.5 18.5, 23.5 19.5, 18.5 16" fill="#FFB3D9" opacity="0.9"/>'
          '  <!-- Right Wing Bottom -->'
          '  <path d="M18.5 16.5 C21.5 19.5, 25.5 19.5, 25.5 17.5 C25.5 15.5, 21.5 15.5, 18.5 16.5" fill="#FFF0F5" opacity="0.7"/>'
          '  <!-- Legs -->'
          '  <rect x="13.8" y="22" width="1.2" height="3.2" rx="0.6" fill="#FFE5D9"/>'
          '  <rect x="17.0" y="22" width="1.2" height="3.2" rx="0.6" fill="#FFE5D9"/>'
          '  <!-- Feet -->'
          '  <path d="M13.8 25.2c-.3 0-.6-.2-.6-.5s.2-.5.5-.5h1c.3 0 .5.2.5.5s-.2.5-.5.5z" fill="#FFE5D9"/>'
          '  <path d="M17.0 25.2c-.3 0-.6-.2-.6-.5s.2-.5.5-.5h1c.3 0 .5.2.5.5s-.2.5-.5.5z" fill="#FFE5D9"/>'
          '  <!-- Dress/Skirt -->'
          '  <path d="M13.2 19 L11.5 23 C11.5 23.5, 12 24, 13 24 L19 24 C20 24, 20.5 23.5, 20.5 23 L18.8 19 Z" fill="#8DE8A4"/>'
          '  <!-- Grass at feet -->'
          '  <path d="M4 27 C10 24.5, 22 24.5, 28 27 C28 29, 4 29, 4 27 Z" fill="#32D74B" opacity="0.95"/>'
          '  <!-- Grass blades -->'
          '  <path d="M7 26.5 L8.5 22 L10 26.5" stroke="#1E8230" stroke-width="1.2" stroke-linecap="round"/>'
          '  <path d="M22 26.5 L23.5 22 L25 26.5" stroke="#1E8230" stroke-width="1.2" stroke-linecap="round"/>'
          '  <circle cx="10.5" cy="24.5" r="1.3" fill="#FFD700"/>'
          '  <circle cx="21.5" cy="24.5" r="1.3" fill="#FF69B4"/>'
          '  <!-- Head & Face -->'
          '  <circle cx="16" cy="14" r="5" fill="#FFE5D9"/>'
          '  <ellipse cx="13" cy="15.2" rx="1.1" ry="0.6" fill="#FFB3B3" opacity="0.75"/>'
          '  <ellipse cx="19" cy="15.2" rx="1.1" ry="0.6" fill="#FFB3B3" opacity="0.75"/>'
          '  <path d="M12.5 13.8 C13 14.5, 14 14.5, 14.5 13.8" stroke="#4A2F13" stroke-width="0.9" stroke-linecap="round" fill="none"/>'
          '  <path d="M17.5 13.8 C18 14.5, 19 14.5, 19.5 13.8" stroke="#4A2F13" stroke-width="0.9" stroke-linecap="round" fill="none"/>'
          '  <path d="M15.2 16.2 C15.6 16.9, 16.4 16.9, 16.8 16.2" stroke="#4A2F13" stroke-width="0.8" stroke-linecap="round" fill="none"/>'
          '  <!-- Hair -->'
          '  <path d="M10.8 14.5 C10.8 8.5, 21.2 8.5, 21.2 14.5" fill="#C084FC"/>'
          '  <path d="M11 13.5 C11 9, 21 9, 21 13.5 C21 13.8, 20.5 14, 20 14 C19 12, 17 11.5, 16 11.5 C15 11.5, 13 12, 12 14 C11.5 14, 11 13.8, 11 13.5 Z" fill="#C084FC"/>'
          '  <path d="M11 13 L9.5 16.5 C9.2 17, 9.8 17.5, 10.5 17 L11.5 15 Z" fill="#C084FC"/>'
          '  <path d="M21 13 L22.5 16.5 C22.8 17, 22.2 17.5, 21.5 17 L20.5 15 Z" fill="#C084FC"/>'
          '  <!-- Crown -->'
          '  <path d="M16 8.5 L17 10 L18.5 10 L17.3 11 L17.8 12.5 L16 11.5 L14.2 12.5 L14.7 11 L13.5 10 L15 10 Z" fill="#FFD700"/>'
          '</svg>',
    ),
  ),
  springHeraldPurple(
    _AchievementThemeStyle(
      pillColors: [
        Color(0xFFBEA6FF),
        Color(0xFF9E77FF),
        Color(0xFF7E4FFF),
      ],
      pillBorderColor: Color(0x52FFFFFF),
      badgeScale: 1.0,
      pillPattern: _AchievementPillPattern.springHeraldPurple,
      textColor: Colors.white,
      textStrokeColor: Color(0xFFA855F7),
      badgeShape: _AchievementBadgeShape.fairy,
      badgeGradient: [Colors.transparent],
      badgeBorderColor: Colors.transparent,
      badgeInnerRingColor: Colors.transparent,
      badgeIconColor: Colors.transparent,
      iconWidth: 0,
      iconHeight: 0,
      iconSvg: '<svg viewBox="0 0 32 32" fill="none">'
          '  <!-- Wings -->'
          '  <!-- Left Wing Top -->'
          '  <path d="M13.5 15 C10.5 10.5, 3.5 10.5, 3.5 15 C3.5 18.5, 8.5 19.5, 13.5 16" fill="#A5F3FC" opacity="0.9"/>'
          '  <!-- Left Wing Bottom -->'
          '  <path d="M13.5 16.5 C10.5 19.5, 6.5 19.5, 6.5 17.5 C6.5 15.5, 10.5 15.5, 13.5 16.5" fill="#ECFEFF" opacity="0.7"/>'
          '  <!-- Right Wing Top -->'
          '  <path d="M18.5 15 C21.5 10.5, 28.5 10.5, 28.5 15 C28.5 18.5, 23.5 19.5, 18.5 16" fill="#A5F3FC" opacity="0.9"/>'
          '  <!-- Right Wing Bottom -->'
          '  <path d="M18.5 16.5 C21.5 19.5, 25.5 19.5, 25.5 17.5 C25.5 15.5, 21.5 15.5, 18.5 16.5" fill="#ECFEFF" opacity="0.7"/>'
          '  <!-- Legs -->'
          '  <rect x="13.8" y="22" width="1.2" height="3.2" rx="0.6" fill="#FFE5D9"/>'
          '  <rect x="17.0" y="22" width="1.2" height="3.2" rx="0.6" fill="#FFE5D9"/>'
          '  <!-- Feet -->'
          '  <path d="M13.8 25.2c-.3 0-.6-.2-.6-.5s.2-.5.5-.5h1c.3 0 .5.2.5.5s-.2.5-.5.5z" fill="#FFE5D9"/>'
          '  <path d="M17.0 25.2c-.3 0-.6-.2-.6-.5s.2-.5.5-.5h1c.3 0 .5.2.5.5s-.2.5-.5.5z" fill="#FFE5D9"/>'
          '  <!-- Dress/Skirt -->'
          '  <path d="M13.2 19 L11.5 23 C11.5 23.5, 12 24, 13 24 L19 24 C20 24, 20.5 23.5, 20.5 23 L18.8 19 Z" fill="#FF8DA1"/>'
          '  <!-- Grass at feet -->'
          '  <path d="M4 27 C10 24.5, 22 24.5, 28 27 C28 29, 4 29, 4 27 Z" fill="#32D74B" opacity="0.95"/>'
          '  <!-- Grass blades -->'
          '  <path d="M7 26.5 L8.5 22 L10 26.5" stroke="#1E8230" stroke-width="1.2" stroke-linecap="round"/>'
          '  <path d="M22 26.5 L23.5 22 L25 26.5" stroke="#1E8230" stroke-width="1.2" stroke-linecap="round"/>'
          '  <circle cx="10.5" cy="24.5" r="1.3" fill="#A855F7"/>'
          '  <circle cx="21.5" cy="24.5" r="1.3" fill="#EB5757"/>'
          '  <!-- Head & Face -->'
          '  <circle cx="16" cy="14" r="5" fill="#FFE5D9"/>'
          '  <ellipse cx="13" cy="15.2" rx="1.1" ry="0.6" fill="#FFB3B3" opacity="0.75"/>'
          '  <ellipse cx="19" cy="15.2" rx="1.1" ry="0.6" fill="#FFB3B3" opacity="0.75"/>'
          '  <path d="M12.5 13.8 C13 14.5, 14 14.5, 14.5 13.8" stroke="#4A2F13" stroke-width="0.9" stroke-linecap="round" fill="none"/>'
          '  <path d="M17.5 13.8 C18 14.5, 19 14.5, 19.5 13.8" stroke="#4A2F13" stroke-width="0.9" stroke-linecap="round" fill="none"/>'
          '  <path d="M15.2 16.2 C15.6 16.9, 16.4 16.9, 16.8 16.2" stroke="#4A2F13" stroke-width="0.8" stroke-linecap="round" fill="none"/>'
          '  <!-- Hair -->'
          '  <path d="M10.8 14.5 C10.8 8.5, 21.2 8.5, 21.2 14.5" fill="#38BDF8"/>'
          '  <path d="M11 13.5 C11 9, 21 9, 21 13.5 C21 13.8, 20.5 14, 20 14 C19 12, 17 11.5, 16 11.5 C15 11.5, 13 12, 12 14 C11.5 14, 11 13.8, 11 13.5 Z" fill="#38BDF8"/>'
          '  <path d="M11 13 L9.5 16.5 C9.2 17, 9.8 17.5, 10.5 17 L11.5 15 Z" fill="#38BDF8"/>'
          '  <path d="M21 13 L22.5 16.5 C22.8 17, 22.2 17.5, 21.5 17 L20.5 15 Z" fill="#38BDF8"/>'
          '  <!-- Crown -->'
          '  <path d="M16 8.5 L17 10 L18.5 10 L17.3 11 L17.8 12.5 L16 11.5 L14.2 12.5 L14.7 11 L13.5 10 L15 10 Z" fill="#FFD700"/>'
          '</svg>',
    ),
  ),
  springHeraldBlue(
    _AchievementThemeStyle(
      pillColors: [
        Color(0xFF70C9FF),
        Color(0xFF3B9EFF),
        Color(0xFF1E80F5),
      ],
      pillBorderColor: Color(0x52FFFFFF),
      badgeScale: 1.0,
      pillPattern: _AchievementPillPattern.springHeraldBlue,
      textColor: Colors.white,
      textStrokeColor: Color(0xFF1B75E0),
      badgeShape: _AchievementBadgeShape.fairy,
      badgeGradient: [Colors.transparent],
      badgeBorderColor: Colors.transparent,
      badgeInnerRingColor: Colors.transparent,
      badgeIconColor: Colors.transparent,
      iconWidth: 0,
      iconHeight: 0,
      iconSvg: '<svg viewBox="0 0 32 32" fill="none">'
          '  <!-- Wings -->'
          '  <!-- Left Wing Top -->'
          '  <path d="M13.5 15 C10.5 10.5, 3.5 10.5, 3.5 15 C3.5 18.5, 8.5 19.5, 13.5 16" fill="#F472B6" opacity="0.9"/>'
          '  <!-- Left Wing Bottom -->'
          '  <path d="M13.5 16.5 C10.5 19.5, 6.5 19.5, 6.5 17.5 C6.5 15.5, 10.5 15.5, 13.5 16.5" fill="#FDF2F8" opacity="0.7"/>'
          '  <!-- Right Wing Top -->'
          '  <path d="M18.5 15 C21.5 10.5, 28.5 10.5, 28.5 15 C28.5 18.5, 23.5 19.5, 18.5 16" fill="#F472B6" opacity="0.9"/>'
          '  <!-- Right Wing Bottom -->'
          '  <path d="M18.5 16.5 C21.5 19.5, 25.5 19.5, 25.5 17.5 C25.5 15.5, 21.5 15.5, 18.5 16.5" fill="#FDF2F8" opacity="0.7"/>'
          '  <!-- Legs -->'
          '  <rect x="13.8" y="22" width="1.2" height="3.2" rx="0.6" fill="#FFE5D9"/>'
          '  <rect x="17.0" y="22" width="1.2" height="3.2" rx="0.6" fill="#FFE5D9"/>'
          '  <!-- Feet -->'
          '  <path d="M13.8 25.2c-.3 0-.6-.2-.6-.5s.2-.5.5-.5h1c.3 0 .5.2.5.5s-.2.5-.5.5z" fill="#FFE5D9"/>'
          '  <path d="M17.0 25.2c-.3 0-.6-.2-.6-.5s.2-.5.5-.5h1c.3 0 .5.2.5.5s-.2.5-.5.5z" fill="#FFE5D9"/>'
          '  <!-- Dress/Skirt -->'
          '  <path d="M13.2 19 L11.5 23 C11.5 23.5, 12 24, 13 24 L19 24 C20 24, 20.5 23.5, 20.5 23 L18.8 19 Z" fill="#FDE047"/>'
          '  <!-- Grass at feet -->'
          '  <path d="M4 27 C10 24.5, 22 24.5, 28 27 C28 29, 4 29, 4 27 Z" fill="#32D74B" opacity="0.95"/>'
          '  <!-- Grass blades -->'
          '  <path d="M7 26.5 L8.5 22 L10 26.5" stroke="#1E8230" stroke-width="1.2" stroke-linecap="round"/>'
          '  <path d="M22 26.5 L23.5 22 L25 26.5" stroke="#1E8230" stroke-width="1.2" stroke-linecap="round"/>'
          '  <circle cx="10.5" cy="24.5" r="1.3" fill="#22C55E"/>'
          '  <circle cx="21.5" cy="24.5" r="1.3" fill="#3B82F6"/>'
          '  <!-- Head & Face -->'
          '  <circle cx="16" cy="14" r="5" fill="#FFE5D9"/>'
          '  <ellipse cx="13" cy="15.2" rx="1.1" ry="0.6" fill="#FFB3B3" opacity="0.75"/>'
          '  <ellipse cx="19" cy="15.2" rx="1.1" ry="0.6" fill="#FFB3B3" opacity="0.75"/>'
          '  <path d="M12.5 13.8 C13 14.5, 14 14.5, 14.5 13.8" stroke="#4A2F13" stroke-width="0.9" stroke-linecap="round" fill="none"/>'
          '  <path d="M17.5 13.8 C18 14.5, 19 14.5, 19.5 13.8" stroke="#4A2F13" stroke-width="0.9" stroke-linecap="round" fill="none"/>'
          '  <path d="M15.2 16.2 C15.6 16.9, 16.4 16.9, 16.8 16.2" stroke="#4A2F13" stroke-width="0.8" stroke-linecap="round" fill="none"/>'
          '  <!-- Hair -->'
          '  <path d="M10.8 14.5 C10.8 8.5, 21.2 8.5, 21.2 14.5" fill="#22D3EE"/>'
          '  <path d="M11 13.5 C11 9, 21 9, 21 13.5 C21 13.8, 20.5 14, 20 14 C19 12, 17 11.5, 16 11.5 C15 11.5, 13 12, 12 14 C11.5 14, 11 13.8, 11 13.5 Z" fill="#22D3EE"/>'
          '  <path d="M11 13 L9.5 16.5 C9.2 17, 9.8 17.5, 10.5 17 L11.5 15 Z" fill="#22D3EE"/>'
          '  <path d="M21 13 L22.5 16.5 C22.8 17, 22.2 17.5, 21.5 17 L20.5 15 Z" fill="#22D3EE"/>'
          '  <!-- Crown -->'
          '  <path d="M16 8.5 L17 10 L18.5 10 L17.3 11 L17.8 12.5 L16 11.5 L14.2 12.5 L14.7 11 L13.5 10 L15 10 Z" fill="#FFD700"/>'
          '</svg>',
    ),
  ),
  supremeWarlord(
    _AchievementThemeStyle(
      pillColors: [
        Color(0xFF3B0606),
        Color(0xFF611111),
        Color(0xFF260303),
      ],
      pillBorderColor: Color(0x66FF7A3C),
      badgeScale: 1.08,
      pillPattern: _AchievementPillPattern.supremeWarlord,
      textColor: Color(0xFFFFF6EA),
      textStrokeColor: Color(0xFF6E0C0C),
      badgeShape: _AchievementBadgeShape.warlord,
      badgeGradient: [Colors.transparent],
      badgeBorderColor: Colors.transparent,
      badgeInnerRingColor: Colors.transparent,
      badgeIconColor: Colors.transparent,
      iconWidth: 0,
      iconHeight: 0,
      iconSvg: '<svg viewBox="0 0 32 32" fill="none">'
          '  <path d="M10.8 5.5L16 3l5.2 2.5 1.8 6.7-3.5 9.8H12.5L9 12.2l1.8-6.7z" fill="#111318"/>'
          '  <path d="M12.6 7.2L16 5.7l3.4 1.5 1.2 4.8-2.4 7.2h-4.4L11.4 12l1.2-4.8z" fill="#202630"/>'
          '  <path d="M9.8 8.2l2.9 2.4 1.5-3.9-4.4 1.5z" fill="#A91D1D"/>'
          '  <path d="M22.2 8.2l-2.9 2.4-1.5-3.9 4.4 1.5z" fill="#A91D1D"/>'
          '  <path d="M12.7 10.7h6.6l-1.1 7.3h-4.4l-1.1-7.3z" fill="#2C0C0C"/>'
          '  <path d="M13.5 14.2l2.5-1 2.5 1-1.1 2.5h-2.8l-1.1-2.5z" fill="#F6B11A"/>'
          '  <path d="M12.4 21.2h7.2v1.8h-7.2z" fill="#3A0D0D"/>'
          '  <path d="M12.2 4.7L16 3l3.8 1.7-1.4 1.3h-5l-1.2-1.3z" fill="#6A707C"/>'
          '  <circle cx="14.3" cy="12.3" r="0.72" fill="#FF6C34"/>'
          '  <circle cx="17.7" cy="12.3" r="0.72" fill="#FF6C34"/>'
          '  <path d="M14.7 14.8h2.6" stroke="#FF9A2F" stroke-width="1.1" stroke-linecap="round"/>'
          '</svg>',
    ),
  ),
  techSupport(
    _AchievementThemeStyle(
      pillColors: [
        Color(0xFF131314),
        Color(0xFF1E1E20),
        Color(0xFF131314),
      ],
      pillBorderColor: Color(0xFF4285F4),
      badgeScale: 1.16,
      textColor: Colors.white,
      textStrokeColor: Color(0x4DEA4335),
      badgeShape: _AchievementBadgeShape.fairy,
      badgeGradient: [Colors.transparent],
      badgeBorderColor: Colors.transparent,
      badgeInnerRingColor: Colors.transparent,
      badgeIconColor: Colors.transparent,
      iconSvg:
          '<svg viewBox="0 0 24 24" fill="none"><circle cx="12" cy="12" r="11.5" fill="white" stroke="#E0E0E0" stroke-width="0.5"/><path d="M21.35 11.1h-9.17v2.73h6.51c-.33 1.56-1.56 2.95-3.24 3.51v2.9h5.18c3.07-2.83 4.83-7 4.83-11.97 0-.75-.08-1.46-.23-2.17z" fill="#4285F4"/><path d="M12.18 20.5c3.08 0 5.67-1.02 7.56-2.77l-5.18-2.9c-1.42.97-3.24 1.54-5.32 1.54-4.1 0-7.57-2.77-8.81-6.5H.61v3a11.99 11.99 0 0011.57 7.63z" fill="#34A853"/><path d="M3.37 12.37a7.16 7.16 0 010-2.24V7.13H.61a11.98 11.98 0 000 10.49l2.76-2.25v-3z" fill="#FBBC05"/><path d="M12.18 6.27c2.08 0 3.95.72 5.42 2.12l4.07-4.07C19.18 1.95 15.93 1 12.18 1A11.99 11.99 0 00.61 7.13l2.76 3c1.24-3.73 4.71-6.5 8.81-6.5z" fill="#EA4335"/></svg>',
      iconWidth: 0,
      iconHeight: 0,
    ),
  ),
  googleWorkspace(
    _AchievementThemeStyle(
      pillColors: [Colors.transparent],
      badgeGradient: [Colors.transparent],
      badgeBorderColor: Colors.transparent,
      badgeInnerRingColor: Colors.transparent,
      badgeIconColor: Colors.transparent,
      badgeShape: _AchievementBadgeShape.fairy,
      iconSvg: '',
      iconWidth: 0,
      iconHeight: 0,
    ),
  ),
  popSuperstar(
    _AchievementThemeStyle(
      pillColors: [
        Color(0xFF2563EB),
        Color(0xFF6D28D9),
        Color(0xFF8B5CF6),
      ],
      badgeGradient: [
        Color(0xFF93C5FD),
        Color(0xFFC084FC),
        Color(0xFFE9D5FF),
      ],
      badgeBorderColor: Color(0xFFA78BFA),
      badgeInnerRingColor: Color(0x553B82F6),
      badgeIconColor: Colors.white,
      badgeShape: _AchievementBadgeShape.coin,
      iconSvg:
          '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.5" stroke-linecap="round" stroke-linejoin="round"><path d="M12 2a3 3 0 0 0-3 3v6a3 3 0 0 0 6 0V5a3 3 0 0 0-3-3Z" fill="currentColor"/><path d="M19 10v1a7 7 0 0 1-14 0v-1"/><line x1="12" x2="12" y1="18" y2="21"/><line x1="9" y1="21" x2="15" y2="21"/></svg>',
      iconWidth: 11.5,
      iconHeight: 11.5,
      textColor: Colors.white,
      textStrokeColor: Color(0xFFC084FC),
      textShadows: [
        Shadow(
          color: Color(0xFFC084FC),
          blurRadius: 5.0,
        ),
        Shadow(
          color: Color(0xFF3B82F6),
          blurRadius: 10.0,
        ),
      ],
    ),
  ),
  freshPaw(
    _AchievementThemeStyle(
      pillColors: [
        Color(0xFF10B981),
        Color(0xFF059669),
        Color(0xFF06B6D4),
      ],
      badgeGradient: [
        Color(0xFFD1FAE5),
        Color(0xFF6EE7B7),
        Color(0xFF34D399),
      ],
      badgeBorderColor: Color(0xFF059669),
      badgeInnerRingColor: Color(0x33047857),
      badgeIconColor: Color(0xFF047857),
      badgeShape: _AchievementBadgeShape.coin,
      iconSvg:
          '<svg viewBox="0 0 24 24" fill="currentColor"><circle cx="7.5" cy="7.5" r="2.0"/><circle cx="10.5" cy="5.0" r="2.0"/><circle cx="14.5" cy="5.0" r="2.0"/><circle cx="17.5" cy="7.5" r="2.0"/><path d="M12 10.5c-3 0-5 2-5 4.5s2 4.5 5 4.5 5-2 5-4.5-2-4.5-5-4.5z"/></svg>',
      iconWidth: 11.5,
      iconHeight: 11.5,
      textColor: Colors.white,
      textStrokeColor: Color(0xFF047857),
    ),
  ),
  risingPaw(
    _AchievementThemeStyle(
      pillColors: [Colors.transparent],
      badgeGradient: [Colors.transparent],
      badgeBorderColor: Colors.transparent,
      badgeInnerRingColor: Colors.transparent,
      badgeIconColor: Colors.transparent,
      badgeShape: _AchievementBadgeShape.coin,
      iconSvg: '',
      iconWidth: 0,
      iconHeight: 0,
      assetPillPath: 'https://media.katsklub.co.uk/badges/risingpaw.webp',
    ),
  ),
  top50(
    _AchievementThemeStyle(
      pillColors: [
        Color(0xFFFF8C00),
        Color(0xFFFF5E3A),
        Color(0xFFFF2A00),
      ],
      badgeGradient: [
        Color(0xFFFF9F43),
        Color(0xFFFF5E3A),
      ],
      badgeBorderColor: Color(0xFFFF5E3A),
      badgeInnerRingColor: Color(0xFFFFE5B4),
      badgeIconColor: Colors.white,
      badgeShape: _AchievementBadgeShape.pixel,
      iconSvg:
          '<svg viewBox="0 0 24 24" fill="currentColor"><path d="M12 17.27L18.18 21l-1.64-7.03L22 9.24l-7.19-.61L12 2 9.19 8.63 2 9.24l5.46 4.73L5.82 21z"/></svg>',
      iconWidth: 12.0,
      iconHeight: 12.0,
      textColor: Colors.white,
      textStrokeColor: const Color(0xFFC2410C),
      fontFamily: 'monospace',
      fontSize: 11.2,
      textShadows: const [
        Shadow(
          color: Color(0xFFFF8C00),
          blurRadius: 4.0,
          offset: Offset(0, 0),
        ),
        Shadow(
          color: Color(0xFFFF2A00),
          blurRadius: 10.0,
          offset: Offset(0, 0),
        ),
      ],
    ),
  ),
  assetPreview(
    _AchievementThemeStyle(
      pillColors: [Colors.transparent],
      badgeGradient: [Colors.transparent],
      badgeBorderColor: Colors.transparent,
      badgeInnerRingColor: Colors.transparent,
      badgeIconColor: Colors.transparent,
      badgeShape: _AchievementBadgeShape.coin,
      iconSvg: '',
      iconWidth: 0,
      iconHeight: 0,
      assetPillPath: 'assets/images/achievement_pill_preview_v1_trimmed.png',
    ),
  ),
  snowBadge(
    _AchievementThemeStyle(
      pillColors: [Colors.transparent],
      badgeGradient: [Colors.transparent],
      badgeBorderColor: Colors.transparent,
      badgeInnerRingColor: Colors.transparent,
      badgeIconColor: Colors.transparent,
      badgeShape: _AchievementBadgeShape.coin,
      iconSvg: '',
      iconWidth: 0,
      iconHeight: 0,
      svgaPillPath: 'assets/badge/badge-snow.svga',
    ),
  ),
  nemesisBadge(
    _AchievementThemeStyle(
      pillColors: [Colors.transparent],
      badgeGradient: [Colors.transparent],
      badgeBorderColor: Colors.transparent,
      badgeInnerRingColor: Colors.transparent,
      badgeIconColor: Colors.transparent,
      badgeShape: _AchievementBadgeShape.coin,
      iconSvg: '',
      iconWidth: 0,
      iconHeight: 0,
      svgaPillPath: 'assets/badge/badge-nemesis.svga',
    ),
  ),
  soulfulBadge(
    _AchievementThemeStyle(
      pillColors: [Colors.transparent],
      badgeGradient: [Colors.transparent],
      badgeBorderColor: Colors.transparent,
      badgeInnerRingColor: Colors.transparent,
      badgeIconColor: Colors.transparent,
      badgeShape: _AchievementBadgeShape.coin,
      iconSvg: '',
      iconWidth: 0,
      iconHeight: 0,
      assetPillPath: 'https://media.katsklub.co.uk/badges/soulful.webp',
    ),
  ),
  samuraiBadge(
    _AchievementThemeStyle(
      pillColors: [Colors.transparent],
      badgeGradient: [Colors.transparent],
      badgeBorderColor: Colors.transparent,
      badgeInnerRingColor: Colors.transparent,
      badgeIconColor: Colors.transparent,
      badgeShape: _AchievementBadgeShape.coin,
      iconSvg: '',
      iconWidth: 0,
      iconHeight: 0,
      assetPillPath: 'https://pub-fd1ebd25ee774b489fc5e915acd642a5.r2.dev/badges/samurai-v2-small.webp',
    ),
  ),
  strikerBadge(
    _AchievementThemeStyle(
      pillColors: [Colors.transparent],
      badgeGradient: [Colors.transparent],
      badgeBorderColor: Colors.transparent,
      badgeInnerRingColor: Colors.transparent,
      badgeIconColor: Colors.transparent,
      badgeShape: _AchievementBadgeShape.coin,
      iconSvg: '',
      iconWidth: 0,
      iconHeight: 0,
      assetPillPath:
          'https://pub-fd1ebd25ee774b489fc5e915acd642a5.r2.dev/badges/striker-v37-small.webp',
      pillHeight: 40,
      assetAspectRatio: 400.0 / 160.0,
    ),
  ),
  contentBadge(
    _AchievementThemeStyle(
      pillColors: [Colors.transparent],
      badgeGradient: [Colors.transparent],
      badgeBorderColor: Colors.transparent,
      badgeInnerRingColor: Colors.transparent,
      badgeIconColor: Colors.transparent,
      badgeShape: _AchievementBadgeShape.coin,
      iconSvg: '',
      iconWidth: 0,
      iconHeight: 0,
      assetPillPath:
          'https://pub-fd1ebd25ee774b489fc5e915acd642a5.r2.dev/badges/content-v13-small.webp',
      pillHeight: 40,
      assetAspectRatio: 400.0 / 160.0,
    ),
  );

  const _ProfileAchievementTheme(this.style);

  final _AchievementThemeStyle style;
}

enum _AchievementBadgeShape { coin, star, heart, fairy, warlord, pixel }

enum _AchievementPillPattern {
  none,
  soulmate,
  springHeraldPink,
  springHeraldPurple,
  springHeraldBlue,
  supremeWarlord,
}

class _AchievementThemeStyle {
  const _AchievementThemeStyle({
    required this.pillColors,
    required this.badgeGradient,
    required this.badgeBorderColor,
    required this.badgeInnerRingColor,
    required this.badgeIconColor,
    required this.badgeShape,
    required this.iconSvg,
    required this.iconWidth,
    required this.iconHeight,
    this.textColor = Colors.white,
    this.textStrokeColor,
    this.pillPattern = _AchievementPillPattern.none,
    this.pillBorderColor,
    this.badgeScale = 1.16,
    this.assetPillPath,
    this.svgaPillPath,
    this.textShadows,
    this.fontFamily,
    this.fontSize,
    this.pillHeight,
    this.assetAspectRatio = 500.0 / 133.0,
  });

  final List<Color> pillColors;
  final List<Color> badgeGradient;
  final Color badgeBorderColor;
  final Color badgeInnerRingColor;
  final Color badgeIconColor;
  final _AchievementBadgeShape badgeShape;
  final String iconSvg;
  final double iconWidth;
  final double iconHeight;
  final Color textColor;
  final Color? textStrokeColor;
  final _AchievementPillPattern pillPattern;
  final Color? pillBorderColor;
  final double badgeScale;
  final String? assetPillPath;
  final String? svgaPillPath;
  final List<Shadow>? textShadows;
  final String? fontFamily;
  final double? fontSize;
  final double? pillHeight;
  final double assetAspectRatio;
}

class _AchievementBadge extends StatelessWidget {
  const _AchievementBadge({
    required this.animation,
    required this.motionAnimation,
    required this.theme,
  });

  final Animation<double> animation;
  final Animation<double> motionAnimation;
  final _ProfileAchievementTheme theme;

  @override
  Widget build(BuildContext context) {
    final style = theme.style;
    final isSpringHerald = theme == _ProfileAchievementTheme.springHeraldPink ||
        theme == _ProfileAchievementTheme.springHeraldPurple ||
        theme == _ProfileAchievementTheme.springHeraldBlue;
    final isSupremeWarlord = theme == _ProfileAchievementTheme.supremeWarlord;
    final isTop50 = theme == _ProfileAchievementTheme.top50;

    return SizedBox(
      width: 19,
      height: 19,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned(
            left: isSpringHerald ? -8.5 : (isTop50 ? -8.0 : (isSupremeWarlord ? -1.0 : 0)),
            right: isSpringHerald ? -4.5 : (isTop50 ? -4.0 : (isSupremeWarlord ? -1.0 : 0)),
            top: isSpringHerald ? -7.0 : (isTop50 ? -9.0 : (isSupremeWarlord ? -1.5 : 0)),
            bottom: isSpringHerald ? -6.0 : (isTop50 ? -5.0 : (isSupremeWarlord ? -0.5 : 0)),
            child: switch (style.badgeShape) {
              _AchievementBadgeShape.coin => Transform.scale(
                  scale: style.badgeScale,
                  child: _CoinAchievementFace(style: style),
                ),
              _AchievementBadgeShape.star => Transform.scale(
                  scale: style.badgeScale,
                  child: _StarAchievementFace(style: style),
                ),
              _AchievementBadgeShape.heart => Transform.scale(
                  scale: style.badgeScale,
                  child: _HeartAchievementFace(style: style),
                ),
              _AchievementBadgeShape.fairy =>
                _FairyAchievementFace(style: style),
              _AchievementBadgeShape.warlord => _WarlordAchievementFace(
                  style: style,
                  animation: motionAnimation,
                ),
              _AchievementBadgeShape.pixel => AnimatedBuilder(
                  animation: motionAnimation,
                  builder: (context, child) {
                    final floatOffset = math.sin(motionAnimation.value * 2 * math.pi) * 2.2;
                    return Transform.translate(
                      offset: Offset(0, floatOffset - 3.5),
                      child: Transform.scale(
                        scale: style.badgeScale * 1.22,
                        child: child,
                      ),
                    );
                  },
                  child: _PixelAchievementFace(style: style),
                ),
            },
          ),
          Positioned(
            left: isSpringHerald ? -0.5 : -2.8,
            top: isSpringHerald ? 0.0 : -2.4,
            child: _BlinkStarSpark(
              animation: animation,
              size: 7.4,
              color: isSpringHerald ? const Color(0xFFFFD700) : Colors.white,
              shadowColor: isSpringHerald
                  ? const Color(0x80FFA000)
                  : const Color(0x80D9D9D9),
            ),
          ),
          Positioned(
            right: isSpringHerald ? 4.5 : -2.8,
            top: isSpringHerald ? 1.0 : null,
            bottom: isSpringHerald ? null : -2.8,
            child: _BlinkStarSpark(
              animation: animation,
              size: 7.6,
              color: isSpringHerald ? const Color(0xFFFFD700) : Colors.white,
              shadowColor: isSpringHerald
                  ? const Color(0x80FFA000)
                  : const Color(0x80D9D9D9),
            ),
          ),
        ],
      ),
    );
  }
}

class _CoinAchievementFace extends StatelessWidget {
  const _CoinAchievementFace({required this.style});

  final _AchievementThemeStyle style;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: style.badgeGradient,
        ),
        border: Border.all(
          color: style.badgeBorderColor,
          width: 0.65,
        ),
      ),
      child: Stack(
        children: [
          Positioned.fill(
            child: Center(
              child: Container(
                width: 13.6,
                height: 13.6,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: style.badgeInnerRingColor,
                    width: 0.85,
                  ),
                ),
              ),
            ),
          ),
          Center(
            child: SvgPicture.string(
              style.iconSvg,
              width: style.iconWidth,
              height: style.iconHeight,
              colorFilter: ColorFilter.mode(
                style.badgeIconColor,
                BlendMode.srcIn,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _StarAchievementFace extends StatelessWidget {
  const _StarAchievementFace({required this.style});

  final _AchievementThemeStyle style;

  static const String _starShellSvg =
      '<svg viewBox="0 0 24 24" fill="none"><path d="M12 1.9l2.1 5.6 5.95.62-4.55 3.95 1.38 5.75L12 15.07 7.12 17.82 8.5 12.07 3.95 8.12l5.95-.62L12 1.9z" fill="url(#g1)" stroke="url(#g2)" stroke-width="1.15"/><defs><linearGradient id="g1" x1="4.5" y1="3.5" x2="18.8" y2="19.2" gradientUnits="userSpaceOnUse"><stop stop-color="#FFF6D3"/><stop offset=".48" stop-color="#FFE38E"/><stop offset="1" stop-color="#FFC45E"/></linearGradient><linearGradient id="g2" x1="6" y1="4" x2="18" y2="18" gradientUnits="userSpaceOnUse"><stop stop-color="#FFF2C2"/><stop offset="1" stop-color="#F2A745"/></linearGradient></defs></svg>';

  @override
  Widget build(BuildContext context) {
    return Stack(
      alignment: Alignment.center,
      children: [
        SvgPicture.string(
          _starShellSvg,
          width: 19,
          height: 19,
        ),
        SizedBox(
          width: 14.2,
          height: 14.2,
          child: SvgPicture.string(
            style.iconSvg,
            colorFilter: ColorFilter.mode(
              style.badgeIconColor,
              BlendMode.srcIn,
            ),
          ),
        ),
      ],
    );
  }
}

class _HeartAchievementFace extends StatelessWidget {
  const _HeartAchievementFace({required this.style});

  final _AchievementThemeStyle style;

  static const String _heartShellSvg =
      '<svg viewBox="0 0 24 24" fill="none"><path d="M12 21.15l-1.25-.74C4.6 16.8 1.2 13.78 1.2 9.95 1.2 6.94 3.57 4.65 6.5 4.65c2.05 0 3.48.98 4.31 2.2.83-1.22 2.26-2.2 4.31-2.2 2.92 0 5.3 2.29 5.3 5.3 0 3.83-3.4 6.85-9.55 10.46L12 21.15z" fill="url(#g1)" stroke="url(#g2)" stroke-width="1.15"/><path d="M12 18.1l-.85-.5C6.52 14.94 3.95 12.6 3.95 9.8c0-1.88 1.45-3.25 3.1-3.25 1.48 0 2.48.7 3.12 1.76.64-1.06 1.64-1.76 3.12-1.76 1.65 0 3.1 1.37 3.1 3.25 0 2.8-2.57 5.14-7.2 7.8L12 18.1z" stroke="#FFF7FC" stroke-opacity=".78" stroke-width=".9"/><defs><linearGradient id="g1" x1="4.5" y1="5" x2="18.9" y2="18.6" gradientUnits="userSpaceOnUse"><stop stop-color="#FFF5FB"/><stop offset=".52" stop-color="#F8CEE5"/><stop offset="1" stop-color="#E7A9D1"/></linearGradient><linearGradient id="g2" x1="5.5" y1="5" x2="18.2" y2="18" gradientUnits="userSpaceOnUse"><stop stop-color="#E2B6F1"/><stop offset="1" stop-color="#A778D6"/></linearGradient></defs></svg>';

  @override
  Widget build(BuildContext context) {
    return Stack(
      alignment: Alignment.center,
      children: [
        SvgPicture.string(
          _heartShellSvg,
          width: 19,
          height: 19,
        ),
        SizedBox(
          width: 14.0,
          height: 14.0,
          child: SvgPicture.string(
            style.iconSvg,
            colorFilter: ColorFilter.mode(
              style.badgeIconColor,
              BlendMode.srcIn,
            ),
          ),
        ),
      ],
    );
  }
}

class _SoulmatePillPattern extends StatelessWidget {
  const _SoulmatePillPattern();

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Stack(
        children: [
          Positioned(
            left: 18,
            top: 1,
            child: Icon(
              Icons.favorite_rounded,
              size: 8,
              color: Color(0x26FFFFFF),
            ),
          ),
          Positioned(
            right: 7,
            top: -1,
            child: Icon(
              Icons.favorite_rounded,
              size: 7,
              color: Color(0x30B68AD8),
            ),
          ),
          Positioned(
            right: 22,
            bottom: 0,
            child: Container(
              width: 10,
              height: 10,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Color(0x18FFFFFF),
              ),
            ),
          ),
          Positioned(
            right: 3,
            bottom: 2,
            child: Icon(
              Icons.circle,
              size: 3.8,
              color: Color(0x30FFFFFF),
            ),
          ),
        ],
      ),
    );
  }
}

class _FairyAchievementFace extends StatelessWidget {
  const _FairyAchievementFace({required this.style});

  final _AchievementThemeStyle style;

  @override
  Widget build(BuildContext context) {
    return SvgPicture.string(
      style.iconSvg,
      fit: BoxFit.contain,
    );
  }
}

class _WarlordAchievementFace extends StatelessWidget {
  const _WarlordAchievementFace({
    required this.style,
    required this.animation,
  });

  final _AchievementThemeStyle style;
  final Animation<double> animation;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: animation,
      builder: (context, child) {
        final phase = animation.value * math.pi * 2;
        final bob = math.sin(phase) * 0.9;
        final tilt = math.sin(phase * 0.6) * 0.055;
        final glow = 0.38 + (((math.sin(phase * 1.4) + 1) / 2) * 0.34);
        return Transform.translate(
          offset: Offset(0, bob),
          child: Transform.rotate(
            angle: tilt,
            child: Stack(
              clipBehavior: Clip.none,
              alignment: Alignment.center,
              children: [
                Positioned(
                  left: 2,
                  right: 2,
                  bottom: 0,
                  top: 5,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      boxShadow: [
                        BoxShadow(
                          color:
                              const Color(0xFFFF6B1A).withValues(alpha: glow),
                          blurRadius: 9,
                          spreadRadius: 1.1,
                        ),
                        BoxShadow(
                          color: const Color(0xFFB01212)
                              .withValues(alpha: glow * 0.75),
                          blurRadius: 13,
                          spreadRadius: 1.6,
                        ),
                      ],
                    ),
                  ),
                ),
                child!,
                Positioned(
                  top: -1.6,
                  child: Icon(
                    Icons.keyboard_double_arrow_up_rounded,
                    size: 7.2,
                    color: const Color(0xFFFFB347)
                        .withValues(alpha: 0.55 + glow * 0.55),
                  ),
                ),
              ],
            ),
          ),
        );
      },
      child: SvgPicture.string(
        style.iconSvg,
        fit: BoxFit.contain,
      ),
    );
  }
}

class _WarlordFireBand extends StatelessWidget {
  const _WarlordFireBand({required this.animation});

  final Animation<double> animation;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: AnimatedBuilder(
        animation: animation,
        builder: (context, _) {
          final phase = animation.value * math.pi * 2;
          final drift = math.sin(phase * 0.9) * 7;
          final sway = math.cos((phase * 1.15) + 0.5) * 5;
          final frontPulse = 0.68 + (((math.sin(phase * 1.8) + 1) / 2) * 0.28);
          final backPulse =
              0.34 + (((math.sin((phase * 1.2) + 1.4) + 1) / 2) * 0.22);

          Widget flameTongue({
            required double left,
            required double width,
            required double height,
            required double bottom,
            required double tilt,
            required List<Color> colors,
            required List<double> stops,
            double opacity = 1,
          }) {
            Widget tongue = Container(
              width: width,
              height: height,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.only(
                  topLeft: Radius.elliptical(width * 0.42, height * 0.88),
                  topRight: Radius.elliptical(width * 0.42, height * 0.88),
                  bottomLeft: Radius.elliptical(width * 0.24, height * 0.28),
                  bottomRight: Radius.elliptical(width * 0.24, height * 0.28),
                ),
                gradient: LinearGradient(
                  begin: Alignment.bottomCenter,
                  end: Alignment.topCenter,
                  colors:
                      colors.map((c) => c.withValues(alpha: opacity)).toList(),
                  stops: stops,
                ),
              ),
            );

            return Positioned(
              left: left,
              bottom: bottom,
              child: Transform.rotate(
                angle: tilt,
                alignment: Alignment.bottomCenter,
                child: tongue,
              ),
            );
          }

          return Stack(
            clipBehavior: Clip.hardEdge,
            children: [
              Positioned(
                left: -22 + drift,
                right: -16 - drift,
                bottom: -7,
                height: 20,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Colors.transparent,
                        const Color(0x80610A05).withValues(alpha: backPulse),
                        const Color(0xFF170202),
                      ],
                      stops: const [0.0, 0.42, 1.0],
                    ),
                  ),
                ),
              ),
              Positioned(
                left: -18 + sway,
                right: -12 - sway,
                bottom: -5,
                height: 16,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Colors.transparent,
                        const Color(0x8BFF7A12)
                            .withValues(alpha: backPulse + 0.08),
                        const Color(0xF3E02E05),
                      ],
                      stops: const [0.0, 0.38, 1.0],
                    ),
                  ),
                ),
              ),
              flameTongue(
                left: 6 + drift,
                width: 12,
                height: 14 + (((math.sin(phase * 1.6) + 1) / 2) * 2.6),
                bottom: -2.2,
                tilt: -0.26,
                colors: const [
                  Color(0xFFFF5E16),
                  Color(0xFFFFA31F),
                  Color(0xFFFFE08A),
                ],
                stops: const [0.0, 0.52, 1.0],
                opacity: frontPulse,
              ),
              flameTongue(
                left: 18 + (sway * 0.85),
                width: 10.5,
                height:
                    12.8 + (((math.sin((phase * 1.4) + 0.7) + 1) / 2) * 2.8),
                bottom: -1.8,
                tilt: 0.1,
                colors: const [
                  Color(0xFFFF4B0B),
                  Color(0xFFFF8B16),
                  Color(0xFFFFDB73),
                ],
                stops: const [0.0, 0.56, 1.0],
                opacity: frontPulse,
              ),
              flameTongue(
                left: 29 + (drift * 0.55),
                width: 13.5,
                height:
                    15.5 + (((math.sin((phase * 1.9) + 1.4) + 1) / 2) * 2.4),
                bottom: -2.4,
                tilt: -0.08,
                colors: const [
                  Color(0xFFFF5C0F),
                  Color(0xFFFFB01B),
                  Color(0xFFFFF0A5),
                ],
                stops: const [0.0, 0.5, 1.0],
                opacity: frontPulse,
              ),
              flameTongue(
                left: 43 + (sway * 0.7),
                width: 11.5,
                height:
                    13.2 + (((math.sin((phase * 1.5) + 2.2) + 1) / 2) * 2.6),
                bottom: -1.5,
                tilt: 0.2,
                colors: const [
                  Color(0xFFFF4613),
                  Color(0xFFFF9121),
                  Color(0xFFFFDC7F),
                ],
                stops: const [0.0, 0.56, 1.0],
                opacity: frontPulse,
              ),
              flameTongue(
                left: 56 + (drift * 0.38),
                width: 13,
                height: 15 + (((math.sin((phase * 1.7) + 2.8) + 1) / 2) * 2.5),
                bottom: -2.1,
                tilt: -0.14,
                colors: const [
                  Color(0xFFFF5A11),
                  Color(0xFFFFAF22),
                  Color(0xFFFFED9A),
                ],
                stops: const [0.0, 0.52, 1.0],
                opacity: frontPulse,
              ),
              flameTongue(
                left: 69 + (sway * 0.28),
                width: 10,
                height:
                    11.8 + (((math.sin((phase * 1.25) + 3.2) + 1) / 2) * 2.2),
                bottom: -1.4,
                tilt: 0.18,
                colors: const [
                  Color(0xFFFF480F),
                  Color(0xFFFF8D1D),
                  Color(0xFFFFD973),
                ],
                stops: const [0.0, 0.58, 1.0],
                opacity: frontPulse,
              ),
              flameTongue(
                left: 11 + drift,
                width: 5.2,
                height: 8.5,
                bottom: 1.2,
                tilt: -0.12,
                colors: const [
                  Color(0xFFFFF1B3),
                  Color(0xFFFFC13B),
                  Color(0x00FFF1B3),
                ],
                stops: const [0.0, 0.46, 1.0],
                opacity: 0.74 + (((math.sin(phase * 2.3) + 1) / 2) * 0.18),
              ),
              flameTongue(
                left: 35 + sway,
                width: 5.8,
                height: 9.2,
                bottom: 1.0,
                tilt: 0.08,
                colors: const [
                  Color(0xFFFFF0B0),
                  Color(0xFFFFC84A),
                  Color(0x00FFF0B0),
                ],
                stops: const [0.0, 0.45, 1.0],
                opacity:
                    0.72 + (((math.sin((phase * 2.1) + 1.1) + 1) / 2) * 0.2),
              ),
              flameTongue(
                left: 60 + (drift * 0.3),
                width: 5.4,
                height: 8.4,
                bottom: 1.4,
                tilt: -0.06,
                colors: const [
                  Color(0xFFFFEBA8),
                  Color(0xFFFFBD38),
                  Color(0x00FFEBA8),
                ],
                stops: const [0.0, 0.42, 1.0],
                opacity:
                    0.7 + (((math.sin((phase * 2.35) + 2.4) + 1) / 2) * 0.18),
              ),
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: Container(
                  height: 2.8,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [
                        const Color(0x00FFB25D),
                        const Color(0xB5FFD46B),
                        const Color(0xFFFF7B1A),
                        const Color(0xB5FFD46B),
                        const Color(0x00FFB25D),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _SvgSweepShimmer extends StatelessWidget {
  const _SvgSweepShimmer({
    required this.animation,
    required this.child,
  });

  final Animation<double> animation;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: animation,
      child: child,
      builder: (context, builtChild) {
        final value = animation.value;
        const activeUntil = 0.67;
        final isActive = value < activeUntil;
        if (!isActive) {
          return builtChild!;
        }

        final progress = value / activeUntil;
        final pulse = 0.24 + (((math.sin(progress * math.pi) + 1) / 2) * 0.16);

        return LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth.isFinite
                ? constraints.maxWidth
                : 120.0;
            final height = constraints.maxHeight.isFinite
                ? constraints.maxHeight
                : 23.0;
            final travel = -width * 0.35 + (progress * width * 1.7);
            return Stack(
              children: [
                builtChild!,
                Positioned.fill(
                  child: IgnorePointer(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: Stack(
                        children: [
                          Positioned(
                            left: travel - 13,
                            top: -height * 0.25,
                            bottom: -height * 0.25,
                            child: Transform.rotate(
                              angle: -0.34,
                              alignment: Alignment.center,
                              child: Container(
                                width: 26,
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                    begin: Alignment.centerLeft,
                                    end: Alignment.centerRight,
                                    colors: [
                                      Colors.white.withValues(alpha: 0.0),
                                      Colors.white.withValues(
                                          alpha: pulse * 0.6),
                                      Colors.white.withValues(
                                          alpha: pulse * 1.5),
                                      Colors.white.withValues(
                                          alpha: pulse * 0.6),
                                      Colors.white.withValues(alpha: 0.0),
                                    ],
                                    stops: const [0.0, 0.25, 0.5, 0.75, 1.0],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }
}

class _AchievementSweepShimmer extends StatelessWidget {
  const _AchievementSweepShimmer({required this.animation});

  final Animation<double> animation;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: AnimatedBuilder(
        animation: animation,
        builder: (context, _) {
          final value = animation.value;
          const activeUntil = 0.67;
          final isActive = value < activeUntil;
          if (!isActive) {
            return const SizedBox.shrink();
          }

          final progress = value / activeUntil;
          final travel = -46 + (progress * 132);
          final pulse =
              0.24 + (((math.sin(progress * math.pi) + 1) / 2) * 0.16);

          return Stack(
            children: [
              Positioned(
                left: travel,
                top: -10,
                bottom: -10,
                child: Transform.rotate(
                  angle: -0.34,
                  alignment: Alignment.center,
                  child: Container(
                    width: 26,
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.centerLeft,
                        end: Alignment.centerRight,
                        colors: [
                          Colors.white.withValues(alpha: 0),
                          Colors.white.withValues(alpha: pulse * 0.7),
                          Colors.white.withValues(alpha: pulse),
                          Colors.white.withValues(alpha: pulse * 0.68),
                          Colors.white.withValues(alpha: 0),
                        ],
                        stops: const [0.0, 0.22, 0.5, 0.78, 1.0],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _SpringHeraldBackgroundPattern extends StatelessWidget {
  const _SpringHeraldBackgroundPattern({required this.patternColor});

  final Color patternColor;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Stack(
        children: [
          Positioned(
            left: 20,
            top: 2,
            child: Icon(
              Icons.star_rounded,
              size: 5,
              color: patternColor,
            ),
          ),
          Positioned(
            right: 15,
            bottom: 3,
            child: Icon(
              Icons.star_rounded,
              size: 6,
              color: patternColor,
            ),
          ),
          Positioned(
            right: 40,
            top: 0,
            child: Icon(
              Icons.circle,
              size: 4,
              color: patternColor.withValues(alpha: 0.5),
            ),
          ),
          Positioned(
            left: 35,
            bottom: -2,
            child: Icon(
              Icons.circle,
              size: 3,
              color: patternColor.withValues(alpha: 0.4),
            ),
          ),
        ],
      ),
    );
  }
}

class _SpringHeraldGlossySheen extends StatelessWidget {
  const _SpringHeraldGlossySheen();

  @override
  Widget build(BuildContext context) {
    return Positioned.fill(
      child: FractionallySizedBox(
        alignment: Alignment.topCenter,
        heightFactor: 0.48,
        child: Container(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Colors.white.withValues(alpha: 0.28),
                Colors.white.withValues(alpha: 0.03),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _BlinkStarSpark extends StatelessWidget {
  const _BlinkStarSpark({
    required this.animation,
    required this.size,
    this.color = Colors.white,
    this.shadowColor = const Color(0x80D9D9D9),
  });

  final Animation<double> animation;
  final double size;
  final Color color;
  final Color shadowColor;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: animation,
      builder: (context, child) {
        final isOn = animation.value > 0.0;
        return Stack(
          alignment: Alignment.center,
          children: [
            Icon(
              Icons.auto_awesome_rounded,
              size: size,
              color: shadowColor,
              weight: 900,
            ),
            Opacity(
              opacity: isOn ? 1 : 0,
              child: Transform.scale(
                scale: isOn ? 1.12 : 1,
                child: child,
              ),
            ),
          ],
        );
      },
      child: Icon(
        Icons.auto_awesome_rounded,
        size: size,
        color: color,
        weight: 900,
      ),
    );
  }
}

class _RawSvgAchievement extends StatelessWidget {
  const _RawSvgAchievement({required this.svgString});

  final String svgString;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 23,
      alignment: Alignment.centerLeft,
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
      child: SvgPicture.string(
        svgString,
        height: 12,
        fit: BoxFit.contain,
      ),
    );
  }
}

const String _googleWorkspaceSvg =
    '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 512 66"><path fill="#5F6368" d="M402.551 18.199q6.024 0 10.253 4.742q4.357 4.742 4.357 11.534q0 6.92-4.357 11.663q-4.23 4.742-10.253 4.742h-.128q-3.332 0-6.152-1.41t-4.229-3.845h-.256l.256 4.23v13.584h-5.767V19.096h5.51v4.357h.257q1.41-2.435 4.23-3.844q2.818-1.41 6.28-1.41m-32.68-.128q4.1 0 7.433 2.05q3.332 2.05 4.613 5.127l-5.126 2.178a6.54 6.54 0 0 0-2.82-3.076a9 9 0 0 0-4.485-1.025a7.43 7.43 0 0 0-4.101 1.025q-1.795 1.155-1.795 2.82q0 2.691 4.999 3.717l4.614 1.281q9.227 2.18 9.227 9.228q0 3.973-3.46 6.792t-8.972 2.692q-4.613 0-8.074-2.435a13.33 13.33 0 0 1-4.998-6.28l5.127-2.179q1.153 2.691 3.204 4.23a7.95 7.95 0 0 0 4.741 1.537q2.82 0 4.614-1.153q1.794-1.155 1.923-2.82q0-2.947-4.486-4.357l-5.383-1.282q-8.97-2.307-8.97-8.715q0-4.23 3.46-6.792q3.46-2.563 8.714-2.563m-81.126.128q6.92 0 11.278 4.614q4.486 4.613 4.486 11.662q0 7.178-4.486 11.79q-4.485 4.615-11.278 4.615q-6.792 0-11.406-4.614q-4.486-4.614-4.486-11.79q0-7.05 4.486-11.663t11.406-4.614m208.26 0q6.92 0 10.894 4.357T512 34.988v.64h-24.222q.128 4.486 2.947 7.306t6.921 2.691q5.511 0 8.715-5.51l5.126 2.562a15.4 15.4 0 0 1-5.767 6.024q-3.588 2.178-8.33 2.179q-6.793 0-11.15-4.614t-4.358-11.79q0-6.922 4.23-11.663q4.23-4.743 10.893-4.614m-30.63 0q4.742 0 8.202 2.307t5.255 6.536l-5.255 2.179q-2.434-5.768-8.587-5.768q-3.972 0-6.92 3.204q-2.82 3.204-2.82 7.818t2.82 7.946q2.948 3.204 6.92 3.204q6.28 0 8.844-5.767l5.254 2.179q-1.794 4.23-5.383 6.536q-3.588 2.307-8.33 2.307q-6.921 0-11.406-4.614q-4.486-4.742-4.486-11.79q0-7.05 4.486-11.663t11.406-4.614m-33.45 0q6.408 0 10.125 3.332t3.716 9.356v18.967h-5.51v-4.229h-.257q-3.588 5.255-9.612 5.255q-4.998 0-8.458-2.948t-3.46-7.562q0-4.74 3.588-7.561t9.74-2.82q5.127 0 8.459 1.795v-1.282q0-3.076-2.435-5.126a8.2 8.2 0 0 0-5.423-2.051h-.088q-4.87 0-7.69 4.101l-5.126-3.204q4.23-6.023 12.431-6.023M223.64 4.999l9.483 35.243h.257l9.74-29.22h5.383l9.74 29.22h.256l8.971-35.244h6.024l-12.047 44.856h-5.896L245.94 20.25h-.256l-9.74 29.605h-5.895L217.616 4.998zm99.836 13.2q2.435 0 4.23.769l-1.795 5.639q-1.025-.385-3.332-.385q-3.332 0-5.767 2.563t-2.435 6.152v16.917h-5.767V19.096h5.51v5.126h.257q.897-2.563 3.717-4.229t5.382-1.794m12.688-13.2V32.68l13.329-13.585h7.305v.256l-11.919 11.92l12.56 18.326v.256h-7.049l-9.484-14.482l-4.742 4.742v9.74h-5.767V4.998zm97.53 29.604q-3.46 0-5.895 1.666q-2.436 1.666-2.307 4.23q0 2.307 1.922 3.716q1.923 1.41 4.486 1.538q3.588 0 6.408-2.691t2.948-6.28q-2.692-2.18-7.562-2.179m-32.168-11.15q-4.23 0-7.049 3.076q-2.691 3.204-2.691 7.946q0 4.999 2.691 8.074q2.82 3.075 7.049 3.076t7.049-3.076q2.82-3.075 2.82-8.074q0-4.742-2.82-7.946t-7.05-3.076m-112.781 0q-4.23 0-7.177 3.076q-2.948 3.076-2.948 7.946q0 4.999 2.948 8.074t7.177 3.076t7.177-3.076q2.947-3.075 2.82-8.074q0-4.87-2.82-7.946q-2.948-3.075-7.177-3.076m208.132 0q-3.204 0-5.51 1.923q-2.308 1.922-3.205 5.382h17.686q-.255-3.204-2.563-5.254q-2.307-2.05-6.408-2.05"/><path fill="#4285F4" d="M25.888 30.246v-7.049h23.326c.267 1.437.396 2.896.384 4.357c0 5.127-1.41 11.663-6.024 16.149C39.09 48.445 33.45 50.88 25.76 50.88C11.79 50.88 0 39.473 0 25.504S11.79 0 25.76 0c7.818 0 13.329 3.076 17.558 7.049l-4.998 4.87A18.199 18.199 0 0 0 7.56 25.504c0 10.253 8.075 18.455 18.2 18.455c6.664 0 10.508-2.691 12.943-5.126c1.923-1.923 3.204-4.742 3.717-8.587z"/><path fill="#EA4335" d="M85.098 34.475c0 9.484-7.433 16.405-16.532 16.405S52.16 43.959 52.16 34.475s7.433-16.404 16.405-16.404c8.97 0 16.532 6.92 16.532 16.404m-7.305 0c0-5.895-4.229-9.868-9.227-9.868s-9.228 3.973-9.228 9.868s4.358 9.997 9.228 9.997s9.227-4.102 9.227-9.997"/><path fill="#FBBC04" d="M120.983 34.475c0 9.484-7.433 16.405-16.532 16.405s-16.405-6.921-16.405-16.405s7.433-16.404 16.405-16.404c8.97 0 16.532 6.92 16.532 16.404m-7.305 0c0-5.895-4.23-9.868-9.227-9.868c-4.999 0-9.228 3.973-9.228 9.868s4.357 9.997 9.228 9.997s9.227-4.102 9.227-9.997"/><path fill="#4285F4" d="M155.33 19.096v29.477c0 12.047-7.177 17.045-15.635 17.045c-7.946 0-12.688-5.383-14.482-9.74l6.28-2.563c1.153 2.691 3.844 5.895 8.202 5.895c5.51 0 8.843-3.46 8.843-9.612v-2.435h-.257a11.15 11.15 0 0 1-8.715 3.717c-8.074 0-15.635-7.177-15.635-16.277c0-9.227 7.561-16.532 15.635-16.532c3.973 0 7.05 1.794 8.715 3.716h.257v-2.691zm-6.28 15.507c0-5.767-3.844-9.996-8.843-9.996c-4.87 0-9.1 4.229-9.1 9.996c0 5.64 4.23 9.869 9.1 9.869c4.999 0 8.843-4.23 8.843-9.869"/><path fill="#34A853" d="M160.328 1.922h7.177v48.06h-7.177z"/><path fill="#EA4335" d="m195.316 39.858l5.64 3.845c-1.795 2.563-6.152 7.177-13.714 7.177c-9.356 0-16.276-7.177-16.276-16.405c0-9.74 7.049-16.404 15.507-16.404c8.459 0 12.688 6.792 13.97 10.509l.769 1.794l-21.916 9.1c1.666 3.332 4.23 4.998 7.946 4.998c3.717 0 6.152-1.795 8.074-4.614m-17.173-5.896l14.61-6.023c-.769-2.05-3.204-3.46-6.024-3.46c-3.716 0-8.843 3.204-8.586 9.483"/></svg>';

class _PixelAchievementFace extends StatelessWidget {
  const _PixelAchievementFace({required this.style});

  final _AchievementThemeStyle style;

  static const String _pixelStarShellSvg =
      '<svg viewBox="0 0 24 24" fill="none">'
      '<path d="M12 2h2v2h-2zm-3 4h8v2H9zm-3 4h14v2H6zm-3 4h20v2H3zm-2 4h24v2H1z" fill="url(#pixelStarG1)" stroke="url(#pixelStarG2)" stroke-width="1.15"/>'
      '<defs>'
      '<linearGradient id="pixelStarG1" x1="4" y1="4" x2="20" y2="20" gradientUnits="userSpaceOnUse">'
      '<stop stop-color="#FF9F43"/>'
      '<stop offset="1" stop-color="#FF5E3A"/>'
      '</linearGradient>'
      '<linearGradient id="pixelStarG2" x1="4" y1="4" x2="20" y2="20" gradientUnits="userSpaceOnUse">'
      '<stop stop-color="#FF5E3A"/>'
      '<stop offset="1" stop-color="#E23E1D"/>'
      '</linearGradient>'
      '</defs>'
      '</svg>';

  @override
  Widget build(BuildContext context) {
    return Stack(
      alignment: Alignment.center,
      children: [
        SvgPicture.string(
          _pixelStarShellSvg,
          width: 19,
          height: 19,
        ),
        SizedBox(
          width: 12.0,
          height: 12.0,
          child: SvgPicture.string(
            style.iconSvg,
            colorFilter: ColorFilter.mode(
              style.badgeIconColor,
              BlendMode.srcIn,
            ),
          ),
        ),
      ],
    );
  }
}
