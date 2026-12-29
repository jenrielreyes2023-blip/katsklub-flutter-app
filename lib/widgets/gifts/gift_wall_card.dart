import 'dart:async';

import 'package:flutter/material.dart';

import '../../models/gift_wall.dart';
import '../../models/user.dart';
import '../../screens/gift_wall_screen.dart';
import '../../services/gift_service.dart';
import '../tasks/task_page_parts.dart';
import 'gift_parts.dart';
import 'gift_slider.dart';

/// The last gifts and the counts on the profile. Opens the whole wall.
class GiftWallCard extends StatefulWidget {
  const GiftWallCard({
    super.key,
    required this.user,
    required this.isOwnProfile,
    this.service,
  });

  final User user;
  final bool isOwnProfile;
  final GiftService? service;

  /// The velvet curtain behind the gifts, the same in light and dark.
  static final bannerUrl = giftWallUrl('banner');

  @override
  State<GiftWallCard> createState() => GiftWallCardState();
}

class GiftWallCardState extends State<GiftWallCard> {
  late final GiftService _service = widget.service ?? GiftService();
  GiftWall? _wall;
  int _request = 0;

  String get _username => widget.user.username?.trim() ?? '';

  @override
  void initState() {
    super.initState();
    unawaited(reload());
  }

  @override
  void didUpdateWidget(GiftWallCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.user.username != widget.user.username) {
      _wall = null;
      unawaited(reload());
    }
  }

  Future<void> reload() async {
    if (_username.isEmpty) return;
    final request = ++_request;
    try {
      final wall = await _service.loadWall(_username);
      if (mounted && request == _request) setState(() => _wall = wall);
    } on GiftException {
      // Keeps what is on the card
    }
  }

  Future<void> _open() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => GiftWallScreen(
          user: widget.user,
          isOwner: widget.isOwnProfile,
          initialWall: _wall,
          service: widget.service,
        ),
      ),
    );
    if (mounted) unawaited(reload());
  }

  @override
  Widget build(BuildContext context) {
    final wall = _wall;
    // The owner always sees the card. On other profiles it appears once there
    // is something on it
    final show = widget.isOwnProfile ||
        (wall != null && !wall.hidden && wall.gifts.isNotEmpty);
    return AnimatedSize(
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      alignment: Alignment.topCenter,
      child: show
          ? Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
              child: _Card(wall: wall, onTap: _open),
            )
          : const SizedBox(width: double.infinity),
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({required this.wall, required this.onTap});

  final GiftWall? wall;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final wall = this.wall;
    // The card is as wide as the screen without its margins
    final unit = (MediaQuery.sizeOf(context).width - 32) / 361;
    return Semantics(
      button: true,
      label: wall == null
          ? 'Gift Wall'
          : 'Gift Wall, ${wall.kinds} gifts, ${wall.stars} stars',
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Column(
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Gift Wall',
                    style: taskText(
                      15,
                      isDark ? Colors.white : const Color(0xFF1C1E21),
                      FontWeight.w700,
                    ),
                  ),
                ),
                Icon(
                  Icons.chevron_right_rounded,
                  size: 22,
                  color: isDark
                      ? const Color(0xFFB0B3B8)
                      : const Color(0xFF65676B),
                ),
              ],
            ),
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: AspectRatio(
                aspectRatio: 361 / 96,
                // Not a LayoutBuilder: every frame of the sliding gifts inside
                // one would also lay out and repaint everything around it
                child: FittedBox(
                  child: SizedBox(
                    width: 361 * unit,
                    height: 96 * unit,
                    child: _Banner(wall: wall, unit: unit),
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

class _Banner extends StatelessWidget {
  const _Banner({required this.wall, required this.unit});

  final GiftWall? wall;

  /// One logical pixel on a phone of the design width.
  final double unit;

  @override
  Widget build(BuildContext context) {
    final wall = this.wall;
    final gifts = wall?.latest(6) ?? const [];
    return Stack(
      children: [
        Positioned.fill(
          child: ColoredBox(
            // Also what shows without internet
            color: const Color(0xFF121A4E),
            child: Image(
              image: giftWallImage(GiftWallCard.bannerUrl),
              fit: BoxFit.cover,
              gaplessPlayback: true,
              excludeFromSemantics: true,
              errorBuilder: (_, __, ___) => const SizedBox.expand(),
            ),
          ),
        ),
        if (wall != null && wall.pieces == 0)
          Positioned.fill(
            top: 26 * unit,
            child: Center(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  'Gifts you receive will show here',
                  style: taskText(14, Colors.white, FontWeight.w600),
                ),
              ),
            ),
          )
        else if (wall != null) ...[
          if (gifts.isNotEmpty)
            Positioned(
              left: 10 * unit,
              width: 120 * unit,
              top: 0,
              bottom: 0,
              child: GiftSlider(gifts: gifts, unit: unit),
            ),
          _count(wall.kinds, wall.kinds == 1 ? 'Gift' : 'Gifts', 190),
          _count(wall.stars, wall.stars == 1 ? 'Star' : 'Stars', 296),
        ],
      ],
    );
  }

  Widget _count(int value, String label, double center) => Positioned(
        left: (center - 42) * unit,
        width: 84 * unit,
        top: 27 * unit,
        bottom: 9 * unit,
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Column(
            children: [
              Text(
                formatCount(value),
                style: taskText(24, Colors.white, FontWeight.w900)
                    .copyWith(height: 1.1, shadows: _shadow),
              ),
              Text(
                label,
                style: taskText(14, const Color(0xFFE4E8FF), FontWeight.w500)
                    .copyWith(height: 1.25, shadows: _shadow),
              ),
            ],
          ),
        ),
      );

  static const _shadow = [
    Shadow(color: Color(0x99050A2A), blurRadius: 6, offset: Offset(0, 1)),
  ];
}
