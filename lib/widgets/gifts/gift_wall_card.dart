import 'dart:async';

import 'package:flutter/material.dart';

import '../../models/gift_wall.dart';
import '../../models/user.dart';
import '../../screens/gift_wall_screen.dart';
import '../../services/gift_service.dart';
import '../tasks/task_page_parts.dart';
import 'gift_shelf.dart';

/// One lit shelf on the profile with the last gifts. Opens the whole wall.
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
      // Keeps what is on the shelf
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
    // The owner always sees the shelf. On other profiles it appears once there
    // is something on it
    final show = widget.isOwnProfile ||
        (wall != null && !wall.hidden && wall.gifts.isNotEmpty);
    return AnimatedSize(
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      alignment: Alignment.topCenter,
      child: show
          ? Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 2),
              child: _Shelf(wall: wall, onTap: _open),
            )
          : const SizedBox(width: double.infinity),
    );
  }
}

class _Shelf extends StatelessWidget {
  const _Shelf({required this.wall, required this.onTap});

  final GiftWall? wall;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = ShelfColors.of(context);
    final wall = this.wall;
    final gifts = wall?.latest(3) ?? const [];
    return Semantics(
      button: true,
      label: wall == null
          ? 'Gift Wall'
          : 'Gift Wall, ${wall.pieces} gifts, ${wall.stars} stars',
      excludeSemantics: true,
      child: GestureDetector(
        onTap: onTap,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(14),
          child: AspectRatio(
            aspectRatio: 361 / 124,
            child: LayoutBuilder(
              builder: (context, box) {
                final unit = box.maxWidth / 361;
                return Stack(
                  children: [
                    const Positioned.fill(child: ShelfPicture(ShelfPart.card)),
                    for (var i = 0; i < gifts.length; i++)
                      Positioned(
                        left: (53.5 + 75 * i - 36) * unit,
                        bottom: 40 * unit,
                        child: StandingGift(gift: gifts[i], size: 72 * unit),
                      ),
                    if (wall != null && wall.pieces == 0)
                      Positioned(
                        left: 16 * unit,
                        right: 16 * unit,
                        top: 0,
                        bottom: 40 * unit,
                        child: Center(
                          child: Text(
                            'Gifts you receive will stand here',
                            textAlign: TextAlign.center,
                            style: taskText(14, colors.text, FontWeight.w600),
                          ),
                        ),
                      )
                    else if (wall != null)
                      Positioned(
                        right: 16 * unit,
                        width: 90 * unit,
                        top: 8 * unit,
                        bottom: 42 * unit,
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerRight,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Text(
                                formatCount(wall.pieces),
                                style:
                                    taskText(22, colors.text, FontWeight.w900)
                                        .copyWith(height: 1.1),
                              ),
                              Text(
                                wall.pieces == 1 ? 'gift' : 'gifts',
                                style:
                                    taskText(12, colors.muted, FontWeight.w600)
                                        .copyWith(height: 1.2),
                              ),
                              SizedBox(height: 4 * unit),
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  GiftStar(size: 17 * unit),
                                  SizedBox(width: 4 * unit),
                                  Text(
                                    '${wall.stars}',
                                    style: taskText(
                                      15,
                                      colors.text,
                                      FontWeight.w700,
                                    ).copyWith(height: 1.2),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                    // The front of the shelf
                    Positioned(
                      left: 14 * unit,
                      right: 8 * unit,
                      bottom: 0,
                      height: 32 * unit,
                      child: Row(
                        children: [
                          Expanded(
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.centerLeft,
                              child: Text(
                                'Gift Wall',
                                style:
                                    taskText(14, colors.text, FontWeight.w700),
                              ),
                            ),
                          ),
                          Icon(
                            Icons.chevron_right_rounded,
                            size: 20 * unit,
                            color: colors.text,
                          ),
                        ],
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}
