import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:katsklub_flutter/widgets/profile/profile_achievements.dart';
import 'package:visibility_detector/visibility_detector.dart';

/// 46 frames of 25 ms (1150 ms), like the Striker and Content badges.
/// Frame n is a plain gray of n * 5, so a pixel tells which frame is shown.
final Uint8List _webp =
    File('test/fixtures/pill_46x25ms.webp').readAsBytesSync();

Widget _pill({bool reduceMotion = false}) => ScreenUtilInit(
      designSize: const Size(360, 690),
      child: MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(
            devicePixelRatio: 3,
            disableAnimations: reduceMotion,
          ),
          child: ListView(
            children: const [
              ProfileAchievementPillGroup(achievementKeys: ['striker']),
              SizedBox(height: 3000),
            ],
          ),
        ),
      ),
    );

void main() {
  final original = loadAchievementPill;
  setUp(() {
    VisibilityDetectorController.instance.updateInterval = Duration.zero;
    loadAchievementPill = (_) async => _webp;
  });
  tearDown(() => loadAchievementPill = original);

  Future<void> work(WidgetTester tester) => tester
      .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 4)));

  Future<void> open(WidgetTester tester, {bool reduceMotion = false}) async {
    await tester.pumpWidget(_pill(reduceMotion: reduceMotion));
    for (var i = 0; i < 100; i++) {
      if (tester.widgetList<RawImage>(find.byType(RawImage)).any(
            (w) => w.image != null,
          )) {
        // Let the other frames come in too.
        for (var n = 0; n < 200; n++) {
          await work(tester);
          await tester.pump();
        }
        return;
      }
      await work(tester);
      await tester.pump();
    }
    fail('the badge never appeared');
  }

  Future<int> shownFrame(WidgetTester tester) async {
    final image = tester.widget<RawImage>(find.byType(RawImage)).image!;
    final data = await tester.runAsync(() => image.toByteData());
    return (data!.getUint8(0) / 5).round();
  }

  /// Frames the animation moved on in [ms], for a screen refreshing at [hz].
  Future<int> advance(WidgetTester tester, int hz, int ms) async {
    var last = await shownFrame(tester);
    var total = 0;
    for (var us = 0; us < ms * 1000; us += 1000000 ~/ hz) {
      await tester.pump(Duration(microseconds: 1000000 ~/ hz));
      await work(tester);
      await tester.pump();
      final now = await shownFrame(tester);
      total += (now - last + 46) % 46;
      last = now;
    }
    return total;
  }

  // 20 is a phone that drops most of its frames.
  for (final hz in [20, 60, 90, 120]) {
    testWidgets('one loop takes 1.15 s at $hz Hz', (tester) async {
      await open(tester);
      expect(await advance(tester, hz, 2300), closeTo(92, 4));
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('three earned pills load together and freeze during a drag',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: ListView(
        children: const [
          ProfileAchievementPillGroup(
            achievementKeys: ['ach_streak', 'ach_charm', 'ach_gift'],
          ),
          SizedBox(height: 2000),
        ],
      ),
    ));
    List<Object?> frames() => tester
        .widgetList<RawImage>(find.byType(RawImage))
        .map((image) => image.image)
        .toList();
    for (var i = 0; i < 200 && frames().contains(null); i++) {
      await work(tester);
      await tester.pump();
    }
    final first = frames();
    expect(first, hasLength(3));
    expect(first, everyElement(isNotNull));
    for (var i = 0; i < 80; i++) {
      await work(tester);
      await tester.pump(const Duration(milliseconds: 4));
    }
    final gesture = await tester.startGesture(const Offset(200, 300));
    await gesture.moveBy(const Offset(0, -24));
    await tester.pump();
    final held = frames();
    for (var i = 0; i < 3; i++) {
      expect(held[i], isNot(same(first[i])));
    }
    await tester.pump(const Duration(milliseconds: 350));
    expect(frames(), held);
    await gesture.up();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(frames(), isNot(held));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('frames are kept as the file has them', (tester) async {
    await open(tester);
    final image = tester.widget<RawImage>(find.byType(RawImage)).image!;
    expect((image.width, image.height), (400, 160));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('stops while off screen and with reduced motion', (tester) async {
    await open(tester);
    expect(tester.binding.transientCallbackCount, greaterThan(0));
    await tester.drag(find.byType(ListView), const Offset(0, -1500));
    await tester.pumpAndSettle();
    expect(tester.binding.transientCallbackCount, 0);

    await tester.pumpWidget(const SizedBox());
    await open(tester, reduceMotion: true);
    await tester.pump(const Duration(seconds: 1));
    expect(tester.binding.transientCallbackCount, 0);
    expect(await shownFrame(tester), 0);
    await tester.pumpWidget(const SizedBox());
  });
}
