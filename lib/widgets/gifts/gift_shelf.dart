import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../../models/gift_wall.dart';
import '../../models/voice_room.dart';
import '../../services/profile_media_cache.dart';
import '../tasks/task_page_parts.dart';
import '../user_avatar_with_frame.dart';

/// Tests replace this to show pictures without internet.
@visibleForTesting
ImageProvider Function(String url) giftWallImage = _fromPhoneOrWeb;

ImageProvider _fromPhoneOrWeb(String url) => url.contains('/gift-wall/')
    ? ProfileMediaCache.image(url)
    : CachedNetworkImageProvider(url);

/// Colours that sit on the wood of the gift shelves.
class ShelfColors {
  const ShelfColors._({
    required this.wood,
    required this.wall,
    required this.text,
    required this.muted,
    required this.star,
    required this.starOff,
    required this.shadow,
    required this.brass,
  });

  static const _light = ShelfColors._(
    wood: Color(0xFFC89B69),
    wall: Color(0xFFE3BF98),
    text: Color(0xFF3B2212),
    muted: Color(0xFF6A452A),
    star: Color(0xFFFFC21F),
    starOff: Color(0x4D5B371C),
    shadow: Color(0x803A1E0C),
    brass: Color(0xFFD9A441),
  );

  static const _dark = ShelfColors._(
    wood: Color(0xFF3A2620),
    wall: Color(0xFF4A2C25),
    text: Color(0xFFF8E9D8),
    muted: Color(0xFFCDB09A),
    star: Color(0xFFFFC93C),
    starOff: Color(0x40F8E9D8),
    shadow: Color(0xB3000000),
    brass: Color(0xFFC9953C),
  );

  static ShelfColors of(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark ? _dark : _light;

  final Color wood;
  final Color wall;
  final Color text;
  final Color muted;
  final Color star;
  final Color starOff;
  final Color shadow;
  final Color brass;
}

/// Pictures of the wooden cabinet. A phone without them yet shows plain wood.
enum ShelfPart {
  crown,
  row,
  base,
  card;

  static const _root =
      'https://pub-fd1ebd25ee774b489fc5e915acd642a5.r2.dev/gift-wall';

  String url(Brightness brightness) => '$_root/$name-${brightness.name}-v1.webp';
}

class ShelfPicture extends StatelessWidget {
  const ShelfPicture(this.part, {super.key});

  final ShelfPart part;

  @override
  Widget build(BuildContext context) {
    final colors = ShelfColors.of(context);
    final plain = part == ShelfPart.row || part == ShelfPart.card
        ? colors.wall
        : colors.wood;
    return ColoredBox(
      color: plain,
      child: Image(
        image: giftWallImage(part.url(Theme.of(context).brightness)),
        fit: BoxFit.fill,
        gaplessPlayback: true,
        excludeFromSemantics: true,
        errorBuilder: (_, __, ___) => const SizedBox.expand(),
      ),
    );
  }
}

/// A gift standing on a shelf, with its shadow. Grey when nobody gave it yet.
class StandingGift extends StatelessWidget {
  const StandingGift({
    super.key,
    required this.gift,
    required this.size,
    this.received = true,
  });

  final VoiceRoomGift gift;
  final double size;
  final bool received;

  static const _grey = ColorFilter.matrix([
    0.2126, 0.7152, 0.0722, 0, 0, //
    0.2126, 0.7152, 0.0722, 0, 0, //
    0.2126, 0.7152, 0.0722, 0, 0, //
    0, 0, 0, 0.42, 0,
  ]);

  @override
  Widget build(BuildContext context) {
    final picture = GiftPicture(gift: gift, size: size);
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned(
            left: size * .08,
            right: size * .08,
            bottom: -size * .045,
            height: size * .16,
            child: DecoratedBox(
              decoration: ShapeDecoration(
                shape: const OvalBorder(),
                gradient: _OvalGradient(
                  ShelfColors.of(context)
                      .shadow
                      .withValues(alpha: received ? .55 : .22),
                ),
              ),
            ),
          ),
          if (received)
            picture
          else
            ColorFiltered(colorFilter: _grey, child: picture),
        ],
      ),
    );
  }
}

class _OvalGradient extends RadialGradient {
  _OvalGradient(Color color)
      : super(
          colors: [color, color.withValues(alpha: 0)],
          radius: .5,
          transform: const _Stretch(),
        );
}

/// Makes a round gradient as wide as its box.
class _Stretch extends GradientTransform {
  const _Stretch();

  @override
  Matrix4 transform(Rect bounds, {TextDirection? textDirection}) {
    final shortest = bounds.shortestSide;
    return Matrix4.identity()
      ..translateByDouble(bounds.center.dx, bounds.center.dy, 0, 1)
      ..scaleByDouble(
        bounds.width / shortest,
        bounds.height / shortest,
        1,
        1,
      )
      ..translateByDouble(-bounds.center.dx, -bounds.center.dy, 0, 1);
  }
}

class GiftPicture extends StatelessWidget {
  const GiftPicture({
    super.key,
    required this.gift,
    required this.size,
    this.alignment = Alignment.bottomCenter,
  });

  final VoiceRoomGift gift;
  final double size;
  final Alignment alignment;

  @override
  Widget build(BuildContext context) {
    final pixels = (size * MediaQuery.devicePixelRatioOf(context)).round();
    return Image(
      image: ResizeImage(
        giftWallImage(gift.imageUrl),
        width: pixels,
        height: pixels,
        policy: ResizeImagePolicy.fit,
      ),
      width: size,
      height: size,
      fit: BoxFit.contain,
      alignment: alignment,
      gaplessPlayback: true,
      excludeFromSemantics: true,
      errorBuilder: (_, __, ___) => SizedBox.square(
        dimension: size,
        child: Align(
          alignment: Alignment.bottomCenter,
          child: Text(gift.emoji, style: TextStyle(fontSize: size * .6)),
        ),
      ),
    );
  }
}

class GiftStars extends StatelessWidget {
  const GiftStars({
    super.key,
    required this.stars,
    required this.max,
    this.size = 12,
    this.off,
  });

  final int stars;
  final int max;
  final double size;
  final Color? off;

  @override
  Widget build(BuildContext context) => Semantics(
        label: '$stars of $max stars',
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < max; i++)
              Padding(
                padding: EdgeInsets.only(left: i == 0 ? 0 : size * .12),
                child: GiftStar(size: size, off: off, lit: i < stars),
              ),
          ],
        ),
      );
}

class GiftStar extends StatelessWidget {
  const GiftStar({super.key, required this.size, this.lit = true, this.off});

  final double size;
  final bool lit;
  final Color? off;

  @override
  Widget build(BuildContext context) => CustomPaint(
        size: Size.square(size),
        painter: _StarPainter(
          lit: lit,
          off: off ?? ShelfColors.of(context).starOff,
        ),
      );
}

/// A soft, slightly domed star.
class _StarPainter extends CustomPainter {
  const _StarPainter({required this.lit, required this.off});

  final bool lit;
  final Color off;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final c = Offset(size.width / 2, size.height * .53);
    final path = Path();
    for (var i = 0; i < 10; i++) {
      final angle = i * math.pi / 5 - math.pi / 2;
      final radius = size.width * (i.isEven ? .46 : .235);
      final p = c + Offset(math.cos(angle), math.sin(angle)) * radius;
      i == 0 ? path.moveTo(p.dx, p.dy) : path.lineTo(p.dx, p.dy);
    }
    path.close();
    Paint edge() => Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = size.width * .09
      ..strokeJoin = StrokeJoin.round;
    if (!lit) {
      canvas.drawPath(path, Paint()..color = off);
      return;
    }
    canvas
      ..drawPath(path, edge()..color = const Color(0xFFB96A05))
      ..drawPath(
        path,
        Paint()
          ..shader = const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFFFFF0A3), Color(0xFFFFCB2E), Color(0xFFF59A0B)],
            stops: [0, .5, 1],
          ).createShader(rect),
      );
  }

  @override
  bool shouldRepaint(_StarPainter oldDelegate) =>
      oldDelegate.lit != lit || oldDelegate.off != off;
}

class PersonPicture extends StatelessWidget {
  const PersonPicture({super.key, required this.person, required this.radius});

  final GiftPerson? person;
  final double radius;

  @override
  Widget build(BuildContext context) => UserAvatarWithFrame(
        avatarUrl: person?.avatarUrl ?? '',
        radius: radius,
        initials: (person?.fullName ?? '?').characters.firstOrNull ?? '?',
      );
}

/// One row of the cabinet. All sizes follow the picture, which is 393 wide.
class GiftShelfRow extends StatelessWidget {
  const GiftShelfRow({
    super.key,
    required this.wall,
    required this.gifts,
    required this.onTap,
  });

  static const aspect = 393 / 192;

  final GiftWall wall;
  final List<VoiceRoomGift> gifts;
  final ValueChanged<VoiceRoomGift> onTap;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, box) {
          final unit = box.maxWidth / 393;
          return SizedBox(
            height: 192 * unit,
            child: Stack(
              children: [
                const Positioned.fill(child: ShelfPicture(ShelfPart.row)),
                Positioned.fill(
                  child: Padding(
                    padding: EdgeInsets.symmetric(horizontal: 12 * unit),
                    child: Row(
                      children: [
                        for (var i = 0; i < 3; i++)
                          Expanded(
                            child: _giftAt(i) == null
                                ? const SizedBox.shrink()
                                : _Place(
                                    gift: _giftAt(i)!,
                                    wall: wall,
                                    unit: unit,
                                    onTap: onTap,
                                  ),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      );

  // A single last gift stands in the middle
  VoiceRoomGift? _giftAt(int place) {
    final index = gifts.length == 1 ? place - 1 : place;
    return index >= 0 && index < gifts.length ? gifts[index] : null;
  }
}

class _Place extends StatelessWidget {
  const _Place({
    required this.gift,
    required this.wall,
    required this.unit,
    required this.onTap,
  });

  final VoiceRoomGift gift;
  final GiftWall wall;
  final double unit;
  final ValueChanged<VoiceRoomGift> onTap;

  @override
  Widget build(BuildContext context) {
    final colors = ShelfColors.of(context);
    final count = wall.countOf(gift.id);
    final sender = wall.find(gift.id)?.topSender;
    return Semantics(
      button: true,
      label: '${gift.name}, received $count',
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => onTap(gift),
        child: Column(
          children: [
            const Spacer(),
            SizedBox(
              width: 112 * unit,
              height: 100 * unit,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  Center(
                    child: StandingGift(
                      gift: gift,
                      size: 98 * unit,
                      received: count > 0,
                    ),
                  ),
                  if (sender != null)
                    Positioned(
                      right: 0,
                      bottom: -2 * unit,
                      child: Container(
                        padding: EdgeInsets.all(1.5 * unit),
                        decoration: BoxDecoration(
                          color: colors.brass,
                          shape: BoxShape.circle,
                          boxShadow: const [
                            BoxShadow(
                              color: Color(0x66000000),
                              blurRadius: 4,
                              offset: Offset(0, 1.5),
                            ),
                          ],
                        ),
                        child: PersonPicture(person: sender, radius: 12 * unit),
                      ),
                    ),
                ],
              ),
            ),
            SizedBox(height: 8 * unit),
            // The front of the shelf
            SizedBox(
              height: 50 * unit,
              child: Center(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox(
                        width: 116 * unit,
                        child: Text(
                          gift.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          style: taskText(13, colors.text, FontWeight.w700)
                              .copyWith(height: 1.2),
                        ),
                      ),
                      SizedBox(height: 2 * unit),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          GiftStars(
                            stars: wall.starsFor(count),
                            max: wall.starSteps.length,
                            size: 13 * unit,
                          ),
                          if (count > 0) ...[
                            SizedBox(width: 5 * unit),
                            Text(
                              '×${formatCount(count)}',
                              style: taskText(12, colors.muted, FontWeight.w700)
                                  .copyWith(height: 1.2),
                            ),
                          ],
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
