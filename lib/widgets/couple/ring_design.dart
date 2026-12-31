import 'dart:convert';

import 'package:flutter/material.dart';

import '../../models/couple.dart';

part 'ring_art_data.dart';

enum RingDesign {
  orbit(CoupleRing.orbit, Color(0xffa58af9), Color(0xff6151cc), [
    RingView(_orbit1, Size(586, 430), Offset(35, 27), Offset(73, 22)),
    RingView(_orbit2, Size(422, 536), Offset(35, 23), Offset(64, 43)),
  ]),
  ribbon(CoupleRing.ribbon, Color(0xffe3f7ff), Color(0xff85c8ef), [
    RingView(_ribbon1, Size(551, 496), Offset(44, 65), Offset(18, 20)),
    RingView(_ribbon2, Size(520, 521), Offset(73, 17), Offset(28, 53)),
  ]),
  paws(CoupleRing.paws, Color(0xffc5acff), Color(0xff8660d6), [
    RingView(_paws1, Size(574, 537), Offset(21, 34), Offset(78, 47)),
    RingView(_paws2, Size(577, 497), Offset(23, 32), Offset(68, 81)),
  ]),
  tidal(CoupleRing.tidal, Color(0xffb1dafa), Color(0xff486fcc), [
    RingView(_tidal1, Size(542, 567), Offset(25, 24), Offset(62, 21)),
    RingView(_tidal2, Size(635, 292), Offset(48, 46), Offset(70, 55)),
  ]),
  rose(CoupleRing.rose, Color(0xffffd7d9), Color(0xffe18fa7), [
    RingView(_rose1, Size(606, 469), Offset(32, 42), Offset(78, 45)),
    RingView(_rose2, Size(582, 535), Offset(45, 66), Offset(13, 41)),
    RingView(_rose3, Size(590, 590), Offset(48, 19), Offset(15, 58)),
    RingView(_rose4, Size(560, 622), Offset(89, 27), Offset(73, 52)),
  ]),
  lotus(CoupleRing.lotus, Color(0xffcbb8f6), Color(0xff8970db), [
    RingView(_lotus1, Size(611, 414), Offset(62, 40), Offset(80, 65)),
    RingView(_lotus2, Size(578, 495), Offset(36, 40), Offset(32, 79)),
  ]),
  jade(CoupleRing.jade, Color(0xffbdf6dc), Color(0xff57c4ba), [
    RingView(_jade1, Size(572, 433), Offset(56, 56), Offset(22, 45)),
    RingView(_jade2, Size(610, 238), Offset(43, 48), Offset(72, 49)),
  ]),
  moon(CoupleRing.moon, Color(0xffa6b1fa), Color(0xff604cca), [
    RingView(_moon1, Size(610, 509), Offset(57, 23), Offset(74, 62)),
    RingView(_moon2, Size(564, 578), Offset(78, 24), Offset(20, 64)),
  ]),
  hare(CoupleRing.hare, Color(0xfff7c1e3), Color(0xffba84e4), [
    RingView(_hare1, Size(499, 516), Offset(25, 27), Offset(78, 56)),
    RingView(_hare2, Size(548, 512), Offset(28, 32), Offset(80, 24)),
  ]);

  const RingDesign(this.ring, this.top, this.bottom, this.views);

  final CoupleRing ring;
  String get title => ring.name;
  static RingDesign? of(String? key) =>
      values.where((design) => design.ring.key == key).firstOrNull;
  final Color top;
  final Color bottom;
  final List<RingView> views;

  BoxDecoration decoration(double radius) => BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        gradient: RadialGradient(
          center: const Alignment(0, -.84),
          radius: 1.08,
          colors: [top, bottom],
        ),
      );
}

class RingView {
  const RingView(this._webp, this.sourceSize, this.primary, this.secondary);

  final String _webp;
  final Size sourceSize;
  final Offset primary;
  final Offset secondary;

  // Keep provider identities stable for Flutter's image cache. Only decode views opened by the user.
  static final _images = <RingView, MemoryImage>{};
  MemoryImage get image =>
      _images.putIfAbsent(this, () => MemoryImage(base64Decode(_webp)));
}
