import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../../models/gift_wall.dart';
import '../../models/voice_room.dart';
import '../../services/profile_media_cache.dart';
import '../tasks/task_page_parts.dart';
import '../user_avatar_with_frame.dart';

/// Where the gift pictures come from. Tests replace this to work without
/// internet.
ImageProvider Function(String url) giftWallImage = _fromPhoneOrWeb;

ImageProvider _fromPhoneOrWeb(String url) => url.contains('/gift-wall/')
    ? ProfileMediaCache.image(url)
    : CachedNetworkImageProvider(url);

/// Pictures of the gift page, made in 3D.
String giftWallUrl(String name) =>
    'https://pub-fd1ebd25ee774b489fc5e915acd642a5.r2.dev/gift-wall/$name-v1.webp';

/// The card colour of a gift follows its price. Cheap gifts that give no gold
/// are grey, and so is everything that was not received yet.
enum GiftTier {
  gold(Color(0xFF7A431A)),
  violet(Color(0xFF3D2372)),
  green(Color(0xFF1C4A3A)),
  grey(Color(0xFF3B3E47));

  const GiftTier(this.plain);

  /// Shows until the picture is on the phone.
  final Color plain;

  static GiftTier of(VoiceRoomGift gift) => switch (gift.coins) {
        >= 10000 => gold,
        >= 1000 => violet,
        >= 100 => green,
        _ => grey,
      };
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
    this.gap,
    this.off,
  });

  final int stars;
  final int max;
  final double size;
  final double? gap;
  final Color? off;

  @override
  Widget build(BuildContext context) => Semantics(
        label: '$stars of $max stars',
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < max; i++)
              Padding(
                padding: EdgeInsets.only(left: i == 0 ? 0 : gap ?? size * .12),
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
          off: off ?? const Color(0x33FFFFFF),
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

/// One gift of the wall on a card in the colour of its price.
class GiftTile extends StatelessWidget {
  const GiftTile({
    super.key,
    required this.wall,
    required this.gift,
    required this.onTap,
  });

  static const aspect = 84 / 128;

  static const _grey = ColorFilter.matrix([
    0.2126, 0.7152, 0.0722, 0, 0, //
    0.2126, 0.7152, 0.0722, 0, 0, //
    0.2126, 0.7152, 0.0722, 0, 0, //
    0, 0, 0, 0.45, 0,
  ]);

  final GiftWall wall;
  final VoiceRoomGift gift;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final count = wall.countOf(gift.id);
    final received = count > 0;
    final sender = wall.find(gift.id)?.topSender;
    final tier = received ? GiftTier.of(gift) : GiftTier.grey;
    final text = Colors.white.withValues(alpha: received ? 1 : .6);
    return Semantics(
      button: true,
      label: '${gift.name}, received $count',
      excludeSemantics: true,
      child: GestureDetector(
        onTap: onTap,
        child: AspectRatio(
          aspectRatio: aspect,
          child: LayoutBuilder(
            builder: (context, box) {
              final unit = box.maxWidth / 84;
              return Stack(
                clipBehavior: Clip.none,
                children: [
                  Positioned.fill(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: tier.plain,
                        borderRadius: BorderRadius.circular(10 * unit),
                      ),
                      child: Image(
                        image: giftWallImage(giftWallUrl('tile-${tier.name}')),
                        fit: BoxFit.fill,
                        gaplessPlayback: true,
                        excludeFromSemantics: true,
                        errorBuilder: (_, __, ___) => const SizedBox.expand(),
                      ),
                    ),
                  ),
                  Positioned(
                    left: 14 * unit,
                    top: 11 * unit,
                    child: received
                        ? GiftPicture(
                            gift: gift,
                            size: 56 * unit,
                            alignment: Alignment.center,
                          )
                        : ColorFiltered(
                            colorFilter: _grey,
                            child: GiftPicture(
                              gift: gift,
                              size: 56 * unit,
                              alignment: Alignment.center,
                            ),
                          ),
                  ),
                  Positioned(
                    left: 6 * unit,
                    right: 6 * unit,
                    top: 70 * unit,
                    height: 15 * unit,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        gift.name,
                        maxLines: 1,
                        style: taskText(10.5, text, FontWeight.w700),
                      ),
                    ),
                  ),
                  if (received)
                    Positioned(
                      left: 6 * unit,
                      right: 6 * unit,
                      top: 85 * unit,
                      height: 13 * unit,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          '×${formatCount(count)}',
                          style: taskText(
                            10,
                            const Color(0xB3FFFFFF),
                            FontWeight.w500,
                          ),
                        ),
                      ),
                    ),
                  Positioned(
                    left: 0,
                    right: 0,
                    top: 107 * unit,
                    child: Center(
                      child: GiftStars(
                        stars: wall.starsFor(count),
                        max: wall.starSteps.length,
                        size: 12 * unit,
                        gap: 5 * unit,
                      ),
                    ),
                  ),
                  if (sender != null)
                    Positioned(
                      right: -3 * unit,
                      top: -4 * unit,
                      child: Container(
                        padding: EdgeInsets.all(1.2 * unit),
                        decoration: const BoxDecoration(
                          color: Colors.white,
                          shape: BoxShape.circle,
                        ),
                        child: PersonPicture(person: sender, radius: 9.5 * unit),
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
