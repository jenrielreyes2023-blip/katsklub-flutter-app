import 'package:flutter/material.dart';
import '../utils/motion_prefs.dart';

// Katsklub Inc

/// Cute 8x8 pixel sprites shown beside the display names of the owner,
/// admins, and authors. Each sprite has two frames (open/closed eyes or a
/// shifted highlight) plus a 1px hop, looped in 4 quantized steps so the
/// animation only repaints a handful of times per second.

class _PixelSprite {
  const _PixelSprite(this.palette, this.frames);

  final Map<String, Color> palette;
  final List<List<String>> frames;
}

const List<_PixelSprite> _kSprites = [
  // cat
  _PixelSprite({
    'o': Color(0xFF4E342E),
    'f': Color(0xFFF6A96B),
    'k': Color(0xFF33261F),
    'h': Color(0xFF33261F),
    'p': Color(0xFFF27E9D),
  }, [
    [
      'o......o',
      'oo....oo',
      'offffffo',
      'ofkffkfo',
      'offffffo',
      'offpfffo',
      'offffffo',
      '.oooooo.',
    ],
    [
      'o......o',
      'oo....oo',
      'offffffo',
      'ofhffhfo',
      'offffffo',
      'offpfffo',
      'offffffo',
      '.oooooo.',
    ],
  ]),
  // dog
  _PixelSprite({
    'o': Color(0xFF4E342E),
    'f': Color(0xFFB07B4F),
    'k': Color(0xFF2A1B12),
    'h': Color(0xFF2A1B12),
    'p': Color(0xFFE86A8A),
  }, [
    [
      'oo....oo',
      'ofo..ofo',
      'offffffo',
      'ofkffkfo',
      'offpfffo',
      'offffffo',
      '.oooooo.',
      '........',
    ],
    [
      'oo....oo',
      'ofo..ofo',
      'offffffo',
      'ofhffhfo',
      'offpfffo',
      'offffffo',
      '.oooooo.',
      '........',
    ],
  ]),
  // heart
  _PixelSprite({
    'p': Color(0xFFF45B7A),
    'w': Color(0xFFFFD9E2),
  }, [
    [
      '.pp..pp.',
      'pppppppp',
      'ppwwpppp',
      'pppppppp',
      '.pppppp.',
      '..pppp..',
      '...pp...',
      '........',
    ],
    [
      '.pp..pp.',
      'pppppppp',
      'pppwwppp',
      'pppppppp',
      '.pppppp.',
      '..pppp..',
      '...pp...',
      '........',
    ],
  ]),
  // star
  _PixelSprite({
    'y': Color(0xFFFFC93C),
    'w': Color(0xFFFFF3C4),
  }, [
    [
      '...yy...',
      '...yy...',
      '.yyyyyy.',
      'yyyyyyyy',
      '.yyyyyy.',
      '..yyyy..',
      '.yy..yy.',
      '........',
    ],
    [
      '...yy...',
      '...yw...',
      '.yyyyyy.',
      'yyyyyyyy',
      '.yyyyyy.',
      '..yyyy..',
      '.yy..yy.',
      '........',
    ],
  ]),
  // bunny
  _PixelSprite({
    'w': Color(0xFFFDFDFD),
    'p': Color(0xFFF9A8C0),
    'k': Color(0xFF3A2E39),
    'h': Color(0xFF3A2E39),
  }, [
    [
      'w......w',
      'wpp..ppw',
      'ww....ww',
      '.wwwwww.',
      '.wkwwkw.',
      '.wwpwww.',
      '.wwwwww.',
      '..wwww..',
    ],
    [
      'w......w',
      'wpp..ppw',
      'ww....ww',
      '.wwwwww.',
      '.whwwhw.',
      '.wwpwww.',
      '.wwwwww.',
      '..wwww..',
    ],
  ]),
  _kOwnerHeart,
];

// Owner-only pink heart, mirror-symmetric, with a small white sparkle that
// twinkles between frames (2x2 highlight shrinking to a 2x1 sliver).
const _PixelSprite _kOwnerHeart = _PixelSprite({
  'p': Color(0xFFFF5D8F),
  'w': Color(0xFFFFFFFF),
}, [
  [
    '.pp..pp.',
    'pppppppp',
    'pppwwppp',
    'pppwwppp',
    '.pppppp.',
    '..pppp..',
    '...pp...',
    '........',
  ],
  [
    '.pp..pp.',
    'pppppppp',
    'pppwwppp',
    'pppppppp',
    '.pppppp.',
    '..pppp..',
    '...pp...',
    '........',
  ],
]);

/// Index of the owner heart inside [_kSprites]. Owner-only: never picked by
/// the hash-based random pool below.
final int kOwnerHeartSpriteIndex = _kSprites.length - 1;

/// Sprites eligible for the random hash pick (everything except the
/// owner-only heart at the end of [_kSprites]).
final int _kRandomPoolSize = _kSprites.length - 1;

/// Owner, admins, and authors only. Matches [isAdminUser] in
/// animated_image_utils plus the explicit author flag / role title.
bool isPixelBuddyEligible({
  String? username,
  bool isAdmin = false,
  bool isAuthor = false,
  String? roleTitle,
}) {
  final cleanUsername = username?.trim().toLowerCase() ?? '';
  if (cleanUsername == 'jayriel' || cleanUsername == 'gemini') return true;
  if (isAdmin || isAuthor) return true;
  final role = roleTitle?.trim().toLowerCase() ?? '';
  return role == 'owner' || role == 'admin' || role == 'author';
}

/// The owner gets the pink sparkle heart overlaying the name; admins and
/// authors keep the hash-picked buddy beside it.
bool isPixelBuddyOwner({String? username, String? roleTitle}) {
  final cleanUsername = username?.trim().toLowerCase() ?? '';
  if (cleanUsername == 'jayriel') return true;
  final role = roleTitle?.trim().toLowerCase() ?? '';
  return role == 'owner';
}

int _spriteIndexFor(String username) {
  var hash = 0;
  for (final unit in username.trim().toLowerCase().codeUnits) {
    hash = (hash * 31 + unit) & 0x7fffffff;
  }
  // Exclude the owner-only heart so admins/authors never get it.
  return hash % _kRandomPoolSize;
}

class PixelNameBuddy extends StatefulWidget {
  const PixelNameBuddy({
    super.key,
    required this.username,
    this.size = 14,
    this.spriteIndex,
  });

  final String username;
  final double size;
  final int? spriteIndex;

  @override
  State<PixelNameBuddy> createState() => _PixelNameBuddyState();
}

class _PixelNameBuddyState extends State<PixelNameBuddy>
    with SingleTickerProviderStateMixin {
  static const int _kSteps = 4;
  static const Duration _kLoop = Duration(milliseconds: 900);

  late final AnimationController _controller;
  int _step = 0;
  bool _reduceMotion = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this, duration: _kLoop)
      ..addListener(_tick);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduce = shouldReduceMotion(context);
    if (reduce != _reduceMotion) {
      _reduceMotion = reduce;
      if (reduce) {
        _controller.stop();
        if (_step != 0) {
          _step = 0;
          setState(() {});
        }
      } else {
        _controller.repeat();
      }
    } else if (!reduce && !_controller.isAnimating) {
      _controller.repeat();
    }
  }

  void _tick() {
    final next = (_controller.value * _kSteps).floor() % _kSteps;
    if (next != _step) {
      _step = next;
      setState(() {});
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final sprite =
        _kSprites[widget.spriteIndex ?? _spriteIndexFor(widget.username)];
    final frame = sprite.frames[_step.isEven ? 0 : 1];
    final hop = (_step == 1 || _step == 2) ? -1.0 : 0.0;
    return RepaintBoundary(
      child: SizedBox(
        width: widget.size,
        height: widget.size,
        child: CustomPaint(
          painter: _PixelBuddyPainter(
            sprite: sprite,
            frame: frame,
            cell: widget.size / 8,
            hop: hop,
          ),
        ),
      ),
    );
  }
}

class _PixelBuddyPainter extends CustomPainter {
  _PixelBuddyPainter({
    required this.sprite,
    required this.frame,
    required this.cell,
    required this.hop,
  });

  final _PixelSprite sprite;
  final List<String> frame;
  final double cell;
  final double hop;
  final Map<int, Paint> _paints = {};

  @override
  void paint(Canvas canvas, Size size) {
    for (var y = 0; y < frame.length; y++) {
      final row = frame[y];
      for (var x = 0; x < row.length; x++) {
        final color = sprite.palette[row[x]];
        if (color == null) continue;
        final paint = _paints.putIfAbsent(
          color.toARGB32(),
          () => Paint()..color = color,
        );
        canvas.drawRect(
          Rect.fromLTWH(x * cell, y * cell + hop, cell + 0.5, cell + 0.5),
          paint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _PixelBuddyPainter oldDelegate) =>
      oldDelegate.frame != frame || oldDelegate.hop != hop;
}
