import 'dart:convert';
import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:katsklub_flutter/services/profile_media_cache.dart';
import 'package:katsklub_flutter/utils/webp_timing.dart';
import 'package:katsklub_flutter/widgets/profile_effect_widget.dart';

/// 20 frames of 200 ms: 4 seconds, longer than the 3 seconds the app assumes.
/// That is what a 3 second intro turns into on a phone that decodes slowly.
final _webp = base64Decode(
    'UklGRgoEAABXRUJQVlA4WAoAAAACAAAABwAABwAAQU5JTQYAAAAAAAAAAQBBTk1GKAAAAAAA'
    'AAAAAAcAAAcAAMgAAAJWUDhMEAAAAC8HwAEAB1CtKHL/AxHR/wBBTk1GKgAAAAAAAAAAAAcA'
    'AAcAAMgAAABWUDhMEQAAAC8HwAEAB1CtMhS5/4GI6H8AAEFOTUYqAAAAAAAAAAAABwAABwAA'
    'yAAAAFZQOEwRAAAALwfAAQAHUK1iFLn/gYjofwAAQU5NRioAAAAAAAAAAAAHAAAHAADIAAAA'
    'VlA4TBEAAAAvB8ABAAdQrZIUuf+BiOh/AABBTk1GKgAAAAAAAAAAAAcAAAcAAMgAAABWUDhM'
    'EQAAAC8HwAEAB1CtwhS5/4GI6H8AAEFOTUYqAAAAAAAAAAAABwAABwAAyAAAAFZQOEwRAAAA'
    'LwfAAQAHUK3yFLn/gYjofwAAQU5NRioAAAAAAAAAAAAHAAAHAADIAAAAVlA4TBEAAAAvB8AB'
    'AAdQrSIVuf+BiOh/AABBTk1GKgAAAAAAAAAAAAcAAAcAAMgAAABWUDhMEQAAAC8HwAEAB1Ct'
    'UhW5/4GI6H8AAEFOTUYqAAAAAAAAAAAABwAABwAAyAAAAFZQOEwRAAAALwfAAQAHUK2CFbn/'
    'gYjofwAAQU5NRioAAAAAAAAAAAAHAAAHAADIAAAAVlA4TBEAAAAvB8ABAAdQrbIVuf+BiOh/'
    'AABBTk1GKgAAAAAAAAAAAAcAAAcAAMgAAABWUDhMEQAAAC8HwAEAB1Ct4hW5/4GI6H8AAEFO'
    'TUYqAAAAAAAAAAAABwAABwAAyAAAAFZQOEwRAAAALwfAAQAHUK0SFrn/gYjofwAAQU5NRioA'
    'AAAAAAAAAAAHAAAHAADIAAAAVlA4TBEAAAAvB8ABAAdQrUIWuf+BiOh/AABBTk1GKgAAAAAA'
    'AAAAAAcAAAcAAMgAAABWUDhMEQAAAC8HwAEAB1Ctcha5/4GI6H8AAEFOTUYqAAAAAAAAAAAA'
    'BwAABwAAyAAAAFZQOEwRAAAALwfAAQAHUK2iFrn/gYjofwAAQU5NRioAAAAAAAAAAAAHAAAH'
    'AADIAAAAVlA4TBEAAAAvB8ABAAdQrdIWuf+BiOh/AABBTk1GKgAAAAAAAAAAAAcAAAcAAMgA'
    'AABWUDhMEQAAAC8HwAEAB1CtAhe5/4GI6H8AAEFOTUYqAAAAAAAAAAAABwAABwAAyAAAAlZQ'
    'OEwRAAAALwfAAQAHUK0yF7n/gYjofwAAQU5NRioAAAAAAAAAAAAHAAAHAADIAAAAVlA4TBEA'
    'AAAvB8ABAAdQrWIXuf+BiOh/AABBTk1GKgAAAAAAAAAAAAcAAAcAAMgAAABWUDhMEQAAAC8H'
    'wAEAB1Ctkhe5/4GI6H8AAA=='
);

const _intro = 'https://example.com/effects/slow/intro.webp';
const _loop = 'https://example.com/effects/slow/loop.webp';

class _Downloads extends FileService {
  @override
  Future<FileServiceResponse> get(String url,
          {Map<String, String>? headers}) async =>
      HttpGetResponse(http.StreamedResponse(Stream.value(_webp), 200));
}

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('kkeffect');
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => dir.path,
    );
    ProfileMediaCache.store = CacheManager(Config(
      'media',
      repo: JsonCacheInfoRepository(path: '${dir.path}/info.json'),
      fileService: _Downloads(),
    ));
  });

  test('reads the frames and length of an animated WebP', () async {
    final file = File('${dir.path}/a.webp')..writeAsBytesSync(_webp);
    final timing = await readWebpTiming(file);
    expect(timing!.frames, 20);
    expect(timing.total, const Duration(seconds: 4));
    file.writeAsBytesSync(List.filled(40, 7));
    expect(await readWebpTiming(file), isNull);
  });

  testWidgets('a slow intro plays to its end before the loop starts',
      (tester) async {
    ProfileEffectConfig.register(const ProfileEffectConfig(
      id: 'slow',
      name: 'Slow',
      introUrl: _intro,
      loopUrl: _loop,
      introDuration: Duration(milliseconds: 3000),
    ));
    bool shows(String url) => tester.widgetList<Image>(find.byType(Image)).any(
        (w) => (w.image as CachedNetworkImageProvider).url == url);

    var started = false;
    await tester.pumpWidget(ScreenUtilInit(
      designSize: const Size(360, 690),
      child: MaterialApp(
        home: ProfileEffectWidget(
          effect: 'slow',
          onIntroStarted: () => started = true,
        ),
      ),
    ));
    Future<void> step() async {
      await tester
          .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5)));
      await tester.pump(const Duration(milliseconds: 50));
    }

    for (var i = 0; i < 100 && !started; i++) {
      await step();
    }
    expect(started, isTrue);

    var elapsed = 0;
    while (!shows(_loop) && elapsed < 12000) {
      await step();
      elapsed += 50;
    }
    // The clock alone would switch at 2650 ms, the stuck-phone limit at 9000.
    expect(elapsed, inInclusiveRange(3300, 6500));

    // Both are on screen while the intro fades out.
    await step();
    await step();
    final fade = tester.widget<FadeTransition>(find.descendant(
      of: find.byKey(const ValueKey('effect-intro')),
      matching: find.byType(FadeTransition),
    ));
    expect(fade.opacity.value, inExclusiveRange(0.0, 1.0));

    for (var i = 0; i < 12; i++) {
      await step();
    }
    expect(shows(_intro), isFalse);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 11));
  });
}
