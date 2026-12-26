import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:katsklub_flutter/models/voice_room.dart';
import 'package:katsklub_flutter/widgets/voice_room_gift_scenes.dart';

final _pixel = MemoryImage(base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=',
));

VoiceRoomGift _gift(String id) => VoiceRoomGift.availableGifts.firstWhere((g) => g.id == id);

void main() {
  group('GiftSceneQueue', () {
    late DateTime now;
    late GiftSceneQueue queue;
    final crown = _gift('gift_kings_crown');
    final car = _gift('gift_super_car');

    setUp(() {
      now = DateTime(2026);
      queue = GiftSceneQueue(now: () => now);
    });

    test('combo taps boost the scene instead of stacking it', () {
      for (var token = 1; token <= 5; token++) {
        queue.add(token, crown);
      }
      expect(queue.length, 1);
      expect(queue.current!.boosts, 4);
    });

    test('a late combo tap plays the scene only once more', () {
      queue.add(1, crown);
      now = now.add(const Duration(milliseconds: 2500));
      queue
        ..add(2, crown)
        ..add(3, crown);
      expect(queue.length, 2);
      queue.finish(queue.current!);
      expect(queue.current!.id, 2);
      queue.finish(queue.current!);
      expect(queue.current, isNull);
    });

    test('other gifts wait their turn, up to the limit', () {
      final gifts = VoiceRoomGift.availableGifts;
      for (final (i, gift) in gifts.indexed) {
        queue.add(i, gift);
      }
      expect(gifts.length, greaterThan(GiftSceneQueue.maxEntries));
      expect(queue.length, GiftSceneQueue.maxEntries);
      expect(queue.current!.gift, gifts.first);
    });

    test('an unsent gift stops only when nothing else keeps its scene', () {
      queue
        ..add(1, crown)
        ..add(2, crown)
        ..add(3, car)
        ..undo(1);
      expect(queue.current!.gift, crown);
      queue.undo(2);
      expect(queue.current!.gift, car);
      queue.undo(null);
      expect(queue.length, 1);
    });
  });

  test('only gifts from 600 coins get a full-screen scene', () {
    final big = VoiceRoomGift.availableGifts.where(VoiceRoomGiftSceneOverlay.playsFor);
    expect(big.map((g) => g.id), ['gift_kings_crown', 'gift_super_car', 'gift_galaxy']);
    expect(big.every((g) => g.filmUrl.isNotEmpty && g.imageUrl.isNotEmpty), isTrue);
  });

  for (final gift in VoiceRoomGift.availableGifts.where(VoiceRoomGiftSceneOverlay.playsFor)) {
    for (final (name, calm, load) in <(String, bool, Future<Uint8List> Function())>[
      ('its film', false, () async => _pixel.bytes),
      ('no film', false, () async => throw Exception('offline')),
      ('a stuck download', false, () => Completer<Uint8List>().future),
      ('reduced motion', true, () async => _pixel.bytes),
    ]) {
      testWidgets('${gift.id} plays through and ends once with $name', (tester) async {
        var done = 0;
        Widget overlay(int boosts) => MediaQuery(
              data: MediaQueryData(disableAnimations: calm),
              child: Directionality(
                textDirection: TextDirection.ltr,
                child: VoiceRoomGiftSceneOverlay(
                  gift: gift,
                  imageProvider: _pixel,
                  loadFilm: (_) => load(),
                  boosts: boosts,
                  onCompleted: () => done++,
                ),
              ),
            );
        await tester.pumpWidget(overlay(0));
        for (var i = 0; i < 130; i++) {
          if (i == 20) await tester.pumpWidget(overlay(1));
          if (i < 4) await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 10)));
          await tester.pump(const Duration(milliseconds: 100));
        }
        expect(tester.takeException(), isNull);
        expect(done, 1);
        await tester.pumpWidget(const SizedBox());
      });
    }
  }
}
