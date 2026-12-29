import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../models/voice_room.dart';
import '../../utils/motion_prefs.dart';
import 'gift_parts.dart';

/// Gifts on white cards, one in front and one peeking out on each side. Every
/// few seconds the next one slides to the front by itself.
class GiftSlider extends StatefulWidget {
  const GiftSlider({super.key, required this.gifts, required this.unit});

  static const pause = Duration(milliseconds: 2400);

  final List<VoiceRoomGift> gifts;
  final double unit;

  @override
  State<GiftSlider> createState() => _GiftSliderState();
}

class _GiftSliderState extends State<GiftSlider>
    with SingleTickerProviderStateMixin {
  late final AnimationController _slide = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 520),
  );
  late final Animation<double> _curve =
      CurvedAnimation(parent: _slide, curve: Curves.easeInOutCubic);
  Timer? _timer;
  int _front = 0;

  @override
  void initState() {
    super.initState();
    _slide.addStatusListener((status) {
      if (status != AnimationStatus.completed) return;
      setState(() => _front = (_front + 1) % widget.gifts.length);
      _slide.value = 0;
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _restart();
  }

  @override
  void didUpdateWidget(GiftSlider oldWidget) {
    super.didUpdateWidget(oldWidget);
    final before = oldWidget.gifts.map((gift) => gift.id).join();
    if (before == widget.gifts.map((gift) => gift.id).join()) return;
    _slide.value = 0;
    _front = 0;
    _restart();
  }

  // Stands still behind another page or tab, and for people who turned
  // animations off
  void _restart() {
    _timer?.cancel();
    _timer = null;
    if (widget.gifts.length < 2 ||
        !TickerMode.valuesOf(context).enabled ||
        shouldReduceMotion(context)) {
      return;
    }
    _timer = Timer.periodic(GiftSlider.pause + _slide.duration!, (_) {
      if (!_canBeSeen) return;
      if (!_slide.isAnimating) _slide.forward(from: 0);
    });
  }

  /// False while the page scrolls or the card is scrolled off the screen.
  bool get _canBeSeen {
    final position = Scrollable.maybeOf(context)?.position;
    if (position == null) return true;
    final box = context.findRenderObject();
    if (position.isScrollingNotifier.value || box is! RenderBox) return false;
    final top = box.localToGlobal(Offset.zero).dy;
    return top + box.size.height > 0 &&
        top < MediaQuery.sizeOf(context).height;
  }

  @override
  void dispose() {
    _timer?.cancel();
    _slide.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
        child: AnimatedBuilder(
          animation: _curve,
          builder: (context, _) {
            final places = widget.gifts.length < 2 ? [0] : [-1, 0, 1, 2];
            // The one closest to the middle is drawn last, on top
            places.sort(
              (a, b) => (b - _curve.value)
                  .abs()
                  .compareTo((a - _curve.value).abs()),
            );
            return Stack(
              alignment: Alignment.center,
              children: [for (final place in places) _card(place)],
            );
          },
        ),
      );

  Widget _card(int place) {
    final unit = widget.unit;
    final gifts = widget.gifts;
    final away = place - _curve.value;
    final distance = away.abs();
    final opacity = distance <= 1
        ? 1 - .26 * distance
        : math.max(0.0, .74 * (2 - distance));
    return Transform.translate(
      key: ValueKey('${_front + place}'),
      offset: Offset(28 * unit * math.sin(away.clamp(-1, 1) * math.pi / 2), 8 * unit),
      child: Transform.scale(
        scale: 1 - .2 * math.min(distance, 1.6),
        child: Opacity(
          opacity: opacity,
          // Painted once; the slide only moves, scales and fades it
          child: RepaintBoundary(
            child: Container(
              width: 64 * unit,
              height: 64 * unit,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(13 * unit),
                boxShadow: [
                  BoxShadow(
                    color: const Color(0x66030719),
                    blurRadius: 8 * unit,
                    offset: Offset(0, 2 * unit),
                  ),
                ],
              ),
              child: GiftPicture(
                gift: gifts[(_front + place) % gifts.length],
                size: 54 * unit,
                alignment: Alignment.center,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
