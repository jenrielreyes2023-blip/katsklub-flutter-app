import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:katsklub_flutter/models/voice_room.dart';
import 'package:katsklub_flutter/widgets/voice_room_gift_overlays.dart';
import 'package:katsklub_flutter/widgets/voice_room_gift_scenes.dart';
import 'package:video_player/video_player.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

VoiceRoomGift _gift(String id) => VoiceRoomGift.availableGifts.firstWhere((g) => g.id == id);

class _Player extends VideoPlayerPlatform {
  bool broken = false;
  bool? mixes;
  final List<double> volumes = [];
  int playing = 0;
  double? startedAt;
  int disposed = 0;

  @override
  Future<void> init() async {}
  @override
  Future<int?> createWithOptions(VideoCreationOptions options) async => 1;
  @override
  Stream<VideoEvent> videoEventsFor(int playerId) => broken
      ? Stream.error(PlatformException(code: 'video', message: 'bad file'))
      : Stream.value(VideoEvent(
          eventType: VideoEventType.initialized,
          duration: const Duration(seconds: 5),
          size: const Size(640, 996),
        ));
  @override
  Future<void> setMixWithOthers(bool mixWithOthers) async => mixes = mixWithOthers;
  @override
  Future<void> setVolume(int playerId, double volume) async => volumes.add(volume);
  @override
  Future<void> setLooping(int playerId, bool looping) async {}
  @override
  Future<void> setPlaybackSpeed(int playerId, double speed) async {}
  @override
  Future<void> play(int playerId) async {
    playing++;
    startedAt = volumes.last;
  }

  @override
  Future<void> pause(int playerId) async {}
  @override
  Future<void> dispose(int playerId) async => disposed++;
  @override
  Future<Duration> getPosition(int playerId) async => Duration.zero;
  @override
  Widget buildViewWithOptions(VideoViewOptions options) => const SizedBox();
}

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
      now = now.add(const Duration(milliseconds: 3500));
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
    expect(big.map((g) => g.id), [
      'gift_kings_crown',
      'gift_royal_watch',
      'gift_forever_ring',
      'gift_golden_mic',
      'gift_champion_cup',
      'gift_treasure_chest',
      'gift_crystal_rose',
      'gift_enchanted_castle',
      'gift_grand_fireworks',
      'gift_super_car',
      'gift_galaxy',
      'gift_blue_whale',
      'gift_moonlit_waltz',
      'gift_eternal_vow',
      'gift_moonlight_blade',
    ]);
    expect(big.every((g) => g.filmUrl.endsWith('.mp4') && g.imageUrl.isNotEmpty), isTrue);
  });

  group('VoiceRoomGiftSceneOverlay', () {
    late _Player player;
    late int done;

    setUp(() {
      VideoPlayerPlatform.instance = player = _Player();
      done = 0;
    });

    Future<void> show(
      WidgetTester tester, {
      Future<File> Function(String)? load,
      bool calm = false,
      int boosts = 0,
      bool muted = false,
      String gift = 'gift_super_car',
    }) =>
        tester.pumpWidget(ScreenUtilInit(
          designSize: const Size(360, 690),
          child: MaterialApp(
            home: MediaQuery(
              data: MediaQueryData(disableAnimations: calm),
              child: VoiceRoomGiftSceneOverlay(
                gift: _gift(gift).copyForTest(),
                chatBottom: () => 720,
                loadFilm: load ?? (_) async => File('/tmp/film.mp4'),
                boosts: boosts,
                muted: muted,
                onCompleted: () => done++,
              ),
            ),
          ),
        ));

    Future<void> run(WidgetTester tester, int ms) async {
      for (var i = 0; i < ms ~/ 50; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
    }

    testWidgets('plays the film once, mixed with the room', (tester) async {
      await show(tester);
      await run(tester, 1000);
      expect(find.byType(VideoPlayer), findsOneWidget);
      expect(player.playing, 1);
      expect(player.mixes, isTrue);
      expect(player.volumes.last, inInclusiveRange(0.3, 0.8));
      await show(tester, boosts: 1);
      await run(tester, 3500);
      expect(done, 0);
      await run(tester, 1000);
      expect(done, 1);
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      expect(player.disposed, 1);
    });

    testWidgets('1200 coin gifts leave the newest message clear, more expensive ones start at the top', (tester) async {
      tester.view.physicalSize = const Size(360, 780) * 3;
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      for (final (gift, low) in [('gift_kings_crown', true), ('gift_super_car', false)]) {
        await tester.pumpWidget(const SizedBox());
        await show(tester, gift: gift);
        await run(tester, 1000);
        final film = tester.getRect(find.byType(AspectRatio));
        expect(film.width, 360);
        if (low) {
          expect(film.bottom, moreOrLessEquals(680, epsilon: 0.5));
        } else {
          expect(film.top, 0);
        }
        expect(tester.takeException(), isNull);
      }
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('the top gift covers the whole room on any screen', (tester) async {
      addTearDown(tester.view.reset);
      tester.view.devicePixelRatio = 1;
      for (final screen in const [Size(360, 800), Size(360, 560), Size(800, 1000)]) {
        tester.view.physicalSize = screen;
        await tester.pumpWidget(const SizedBox());
        await show(tester, gift: 'gift_moonlight_blade');
        await run(tester, 1000);
        final film = tester.getRect(find.byType(AspectRatio));
        expect(film.top, 0);
        expect(film.left, lessThanOrEqualTo(0));
        expect(film.center.dx, moreOrLessEquals(screen.width / 2, epsilon: 0.5));
        expect(film.right, greaterThanOrEqualTo(screen.width));
        expect(film.bottom, greaterThanOrEqualTo(screen.height - 0.5));
        expect(film.width / film.height, moreOrLessEquals(640 / 996, epsilon: 0.01));
        expect(tester.takeException(), isNull);
      }
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('is silent while the room speaker is off', (tester) async {
      await show(tester, muted: true);
      await run(tester, 1000);
      expect(player.startedAt, 0);
      expect(player.volumes.last, 0);
      await show(tester);
      await run(tester, 100);
      expect(player.volumes.last, greaterThan(0));
      await show(tester, muted: true);
      await run(tester, 100);
      expect(player.volumes.last, 0);
      expect(player.playing, 1);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('leaving the room in the middle stops the film', (tester) async {
      await show(tester);
      await run(tester, 1000);
      await tester.pumpWidget(const SizedBox());
      await run(tester, 6000);
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      expect(player.disposed, 1);
      expect(done, 0);
    });

    for (final (name, load, broken, calm) in <(String, Future<File> Function(String)?, bool, bool)>[
      ('there is no internet', (_) async => throw const SocketException('offline'), false, false),
      ('the download is stuck', (_) => Completer<File>().future, false, false),
      ('the phone cannot play the film', null, true, false),
      ('the phone asks for less motion', null, false, true),
    ]) {
      testWidgets('floats by like a small gift when $name', (tester) async {
        player.broken = broken;
        await show(tester, load: load, calm: calm);
        await run(tester, 4100);
        if (done == 0) expect(find.byType(VoiceRoomFloatingImageGiftOverlay), findsOneWidget);
        await run(tester, 2000);
        expect(find.byType(VideoPlayer), findsNothing);
        expect(done, 1);
        expect(tester.takeException(), isNull);
      });
    }
  });
}

extension on VoiceRoomGift {
  /// Without a picture address, so nothing is downloaded.
  VoiceRoomGift copyForTest() => VoiceRoomGift(
        id: id, name: name, coins: coins, icon: icon, emoji: emoji, svgaUrl: svgaUrl, filmUrl: filmUrl, desc: desc);
}
