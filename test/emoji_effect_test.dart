import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:katsklub_flutter/services/emoji_effect_service.dart';
import 'package:katsklub_flutter/widgets/animated_emoji_bubble.dart';
import 'package:katsklub_flutter/widgets/emoji_effect_overlay.dart';
import 'package:lottie/lottie.dart';
import 'package:visibility_detector/visibility_detector.dart';

// Minimal valid 1x1 transparent PNG bytes for Image.file widget rendering in tests.
final List<int> _tinyImageBytes = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=',
);

// Minimal valid Lottie JSON payload for Lottie.file tests.
final List<int> _tinyLottieBytes = utf8.encode(
  '{"v":"5.7.4","fr":30,"ip":0,"op":30,"w":100,"h":100,"nm":"test","ddd":0,"assets":[],"layers":[]}',
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('EmojiEffectService codepoint mapping & detection', () {
    test('extractSingleEmoji accepts single emojis and rejects text/multi', () {
      expect(EmojiEffectService.extractSingleEmoji('🎉'), '🎉');
      expect(EmojiEffectService.extractSingleEmoji('  ❤️  '), '❤️');
      expect(EmojiEffectService.extractSingleEmoji('🔥'), '🔥');
      expect(EmojiEffectService.extractSingleEmoji('1️⃣'), '1️⃣');

      expect(EmojiEffectService.extractSingleEmoji(''), isNull);
      expect(EmojiEffectService.extractSingleEmoji('   '), isNull);
      expect(EmojiEffectService.extractSingleEmoji('a'), isNull);
      expect(EmojiEffectService.extractSingleEmoji('1'), isNull);
      expect(EmojiEffectService.extractSingleEmoji('hello'), isNull);
      expect(EmojiEffectService.extractSingleEmoji('🎉🔥'), isNull);
      expect(EmojiEffectService.extractSingleEmoji('🎉 party'), isNull);
    });

    test('emojiToCode formats uppercase hex and strips U+FE0F', () {
      expect(EmojiEffectService.emojiToCode('🎉'), 'U+1F389');
      expect(EmojiEffectService.emojiToCode('❤️'), 'U+2764');
      expect(EmojiEffectService.emojiToCode('❤'), 'U+2764');
      expect(EmojiEffectService.emojiToCode('🔥'), 'U+1F525');
      expect(EmojiEffectService.emojiToCode('1️⃣'), 'U+31_U+20E3');
      expect(
        EmojiEffectService.effectUrl('U+1F389'),
        'https://pub-fd1ebd25ee774b489fc5e915acd642a5.r2.dev/emoji-effects/U+1F389/0.webp',
      );
    });
  });

  group('EmojiEffectService caching & 404 handling', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('emoji_effect_test_');
      EmojiEffectService.instance.resetForTest();
      EmojiEffectService.instance.cacheDirOverride = tempDir;
    });

    tearDown(() async {
      EmojiEffectService.instance.resetForTest();
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('downloads on demand, caches on disk, and does not re-download', () async {
      var requestCount = 0;
      EmojiEffectService.instance.httpClientOverride = MockClient((req) async {
        requestCount++;
        expect(req.url.toString(), endsWith('/U+1F389/0.webp'));
        return http.Response.bytes(_tinyImageBytes, 200);
      });

      final first = await EmojiEffectService.instance.resolveEffectFile('🎉');
      expect(first, isNotNull);
      expect(await first!.exists(), isTrue);
      expect(requestCount, 1);

      final second = await EmojiEffectService.instance.resolveEffectFile('🎉');
      expect(second?.path, first.path);
      expect(requestCount, 1);
    });

    test('handles 404 silently and caches miss for session', () async {
      var requestCount = 0;
      EmojiEffectService.instance.httpClientOverride = MockClient((req) async {
        requestCount++;
        return http.Response('Not Found', 404);
      });

      final first = await EmojiEffectService.instance.resolveEffectFile('🧱');
      expect(first, isNull);
      expect(requestCount, 1);

      final second = await EmojiEffectService.instance.resolveEffectFile('🧱');
      expect(second, isNull);
      expect(requestCount, 1);
    });
  });

  group('EmojiEffectOverlay playback behavior', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('emoji_overlay_test_');
      EmojiEffectService.instance.resetForTest();
      EmojiEffectService.instance.cacheDirOverride = tempDir;
      EmojiEffectOverlay.playDurationOverride =
          const Duration(milliseconds: 500);
    });

    tearDown(() async {
      EmojiEffectOverlay.dismiss();
      EmojiEffectOverlay.playDurationOverride = null;
      EmojiEffectService.instance.resetForTest();
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    testWidgets('plays centered, dismisses on tap, and auto-dismisses after cycle',
        (tester) async {
      EmojiEffectService.instance.httpClientOverride = MockClient((req) async {
        if (req.url.toString().endsWith('/U+1F389/0.webp') ||
            req.url.toString().endsWith('/U+1F525/0.webp')) {
          return http.Response.bytes(_tinyImageBytes, 200);
        }
        return http.Response('Not Found', 404);
      });

      late BuildContext savedContext;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) {
                savedContext = context;
                return const Center(child: Text('Chat'));
              },
            ),
          ),
        ),
      );

      // 1. 404 emoji does nothing silently
      await tester.runAsync(() => EmojiEffectOverlay.play(savedContext, '🧱'));
      await tester.pump();
      expect(EmojiEffectOverlay.isShowing, isFalse);

      // 2. Valid emoji shows overlay and tap dismisses it immediately
      await tester.runAsync(() => EmojiEffectOverlay.play(savedContext, '🎉'));
      await tester.pump();
      expect(EmojiEffectOverlay.isShowing, isTrue);
      expect(find.byKey(const Key('emoji_effect_overlay_image')), findsOneWidget);

      await tester.tap(find.byKey(const Key('emoji_effect_overlay_tap_target')));
      await tester.pump();
      expect(EmojiEffectOverlay.isShowing, isFalse);

      // 3. New effect replaces previous one (only 1 overlay at a time) and
      // supports bubble-anchored positioning
      await tester.runAsync(() => EmojiEffectOverlay.play(savedContext, '🎉'));
      await tester.pump();
      await tester.runAsync(
        () => EmojiEffectOverlay.play(
          savedContext,
          '🔥',
          anchor: const Offset(180, 240),
        ),
      );
      await tester.pump();
      expect(find.byKey(const Key('emoji_effect_overlay_image')), findsOneWidget);
      final center = tester.getCenter(
        find.byKey(const Key('emoji_effect_overlay_image')),
      );
      expect(center.dx, closeTo(180, 1.0));
      expect(center.dy, closeTo(240, 1.0));

      // 4. Auto-dismisses after playDurationOverride (500ms)
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 600)),
      );
      await tester.pump();
      expect(EmojiEffectOverlay.isShowing, isFalse);
    });
  });

  group('AnimatedEmojiBubble & animated-emoji cache', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('anim_emoji_test_');
      EmojiEffectService.instance.resetForTest();
      EmojiEffectService.instance.cacheDirOverride = tempDir;
      VisibilityDetectorController.instance.updateInterval = Duration.zero;
    });

    tearDown(() async {
      EmojiEffectService.instance.resetForTest();
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('resolves animated-emoji separately from effects and caches 404s',
        () async {
      var requests = 0;
      EmojiEffectService.instance.httpClientOverride = MockClient((req) async {
        requests++;
        if (req.url.toString().endsWith('/animated-emoji/U+2764/0.webp')) {
          return http.Response.bytes(_tinyImageBytes, 200);
        }
        return http.Response('Not Found', 404);
      });

      final heart =
          await EmojiEffectService.instance.resolveAnimatedEmojiFile('❤️');
      expect(heart, isNotNull);
      expect(requests, 1);
      expect(
        EmojiEffectService.instance.getCachedAnimatedEmojiFileSync('❤️')?.path,
        heart!.path,
      );

      // Repeat call uses cache, zero extra HTTP requests
      final heart2 =
          await EmojiEffectService.instance.resolveAnimatedEmojiFile('❤️');
      expect(heart2?.path, heart.path);
      expect(requests, 1);

      // 404 is remembered in missing-keys set
      final miss =
          await EmojiEffectService.instance.resolveAnimatedEmojiFile('🧱');
      expect(miss, isNull);
      expect(
        EmojiEffectService.instance.isAnimatedEmojiKnownMissing('🧱'),
        isTrue,
      );
      expect(requests, 2);

      await EmojiEffectService.instance.resolveAnimatedEmojiFile('🧱');
      expect(requests, 2);
    });

    test('Noto Lottie codepoint mapping, fe0f fallback retry, and 404 cache',
        () async {
      expect(EmojiEffectService.emojiToNotoCode('😀'), '1f600');
      expect(EmojiEffectService.emojiToNotoCode('🔥'), '1f525');
      expect(EmojiEffectService.emojiToNotoCode('❤️'), '2764_fe0f');
      expect(
        EmojiEffectService.emojiToNotoCode('❤️', stripFe0f: true),
        '2764',
      );
      expect(
        EmojiEffectService.emojiToNotoCode('👍🏽'),
        '1f44d_1f3fd',
      );
      expect(
        EmojiEffectService.emojiToNotoCode('👨‍👩‍👧'),
        '1f468_200d_1f469_200d_1f467',
      );

      final requestedUrls = <String>[];
      EmojiEffectService.instance.httpClientOverride = MockClient((req) async {
        requestedUrls.add(req.url.toString());
        // Simulate 404 for 2764_fe0f and 200 on the fe0f-stripped retry 2764
        if (req.url.toString().endsWith('/2764/lottie.json')) {
          return http.Response.bytes(_tinyLottieBytes, 200);
        }
        return http.Response('Not Found', 404);
      });

      final heart =
          await EmojiEffectService.instance.resolveNotoLottieFile('❤️');
      expect(heart, isNotNull);
      expect(requestedUrls, [
        'https://fonts.gstatic.com/s/e/notoemoji/latest/2764_fe0f/lottie.json',
        'https://fonts.gstatic.com/s/e/notoemoji/latest/2764/lottie.json',
      ]);

      // Repeat call uses cache, zero extra requests
      final heart2 =
          await EmojiEffectService.instance.resolveNotoLottieFile('❤️');
      expect(heart2?.path, heart!.path);
      expect(requestedUrls.length, 2);

      // Missing emoji caches 404 and does not re-request
      final miss =
          await EmojiEffectService.instance.resolveNotoLottieFile('🧱');
      expect(miss, isNull);
      expect(EmojiEffectService.instance.isNotoLottieKnownMissing('🧱'), isTrue);
      expect(requestedUrls.length, 3);
      await EmojiEffectService.instance.resolveNotoLottieFile('🧱');
      expect(requestedUrls.length, 3);
    });

    testWidgets(
      'reserves fixed size while loading, mounts Noto Lottie when ready, and keeps static glyph on 404',
      (tester) async {
        EmojiEffectService.instance.httpClientOverride = MockClient((req) async {
          if (req.url.toString().endsWith('/1f525/lottie.json')) {
            return http.Response.bytes(_tinyLottieBytes, 200);
          }
          return http.Response('Not Found', 404);
        });

        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(
              body: Column(
                children: [
                  AnimatedEmojiBubble(
                    emoji: '🔥',
                    visibilityKey: Key('vis_fire'),
                    size: 96,
                  ),
                  AnimatedEmojiBubble(
                    emoji: '🧱',
                    visibilityKey: Key('vis_brick'),
                    size: 96,
                  ),
                ],
              ),
            ),
          ),
        );

        // Reserved size is immediately 96x96 with static glyph before download completes
        expect(
          tester.getSize(find.byType(AnimatedEmojiBubble).first),
          const Size(96, 96),
        );
        expect(
          find.byKey(const Key('animated_emoji_static_glyph')),
          findsNWidgets(2),
        );

        // Resolve fire & brick in real async I/O zone, then rebuild widget
        await tester.runAsync(() async {
          EmojiEffectService.instance.resetForTest();
          EmojiEffectService.instance.cacheDirOverride = tempDir;
          EmojiEffectService.instance.httpClientOverride =
              MockClient((req) async {
            if (req.url.toString().endsWith('/1f525/lottie.json')) {
              return http.Response.bytes(_tinyLottieBytes, 200);
            }
            return http.Response('Not Found', 404);
          });
          await EmojiEffectService.instance.resolveNotoLottieFile('🔥');
          await EmojiEffectService.instance.resolveNotoLottieFile('🧱');
        });

        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(
              body: Column(
                children: [
                  AnimatedEmojiBubble(
                    key: Key('rebuilt_fire'),
                    emoji: '🔥',
                    visibilityKey: Key('vis_fire_2'),
                    size: 96,
                  ),
                  AnimatedEmojiBubble(
                    key: Key('rebuilt_brick'),
                    emoji: '🧱',
                    visibilityKey: Key('vis_brick_2'),
                    size: 96,
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pump();

        // Fire mounts Noto Lottie at identical 96x96 size; brick stays static
        expect(find.byType(Lottie), findsOneWidget);
        expect(tester.getSize(find.byType(Lottie)), const Size(96, 96));
        expect(
          find.byKey(const Key('animated_emoji_static_glyph')),
          findsAtLeastNWidgets(1),
        );
      },
    );

    test(
      'resolves gzipped animated-emoji-lottie, gunzips to disk cache, and remembers 404s',
      () async {
        expect(
          EmojiEffectService.animatedEmojiLottieUrl('U+2764'),
          'https://pub-fd1ebd25ee774b489fc5e915acd642a5.r2.dev/animated-emoji-lottie/U+2764/0.json.gz',
        );

        final gzippedLottie = GZipCodec().encode(_tinyLottieBytes);
        var requests = 0;
        EmojiEffectService.instance.httpClientOverride = MockClient((req) async {
          requests++;
          if (req.url.toString().endsWith('/animated-emoji-lottie/U+2764/0.json.gz')) {
            return http.Response.bytes(gzippedLottie, 200);
          }
          if (req.url.toString().endsWith('/animated-emoji-lottie/U+1F4A5/0.json.gz')) {
            // Corrupt gzip header/payload
            return http.Response.bytes([0x1f, 0x8b, 0x00, 0x01, 0x02], 200);
          }
          return http.Response('Not Found', 404);
        });

        final heart = await EmojiEffectService.instance
            .resolveAnimatedEmojiLottieFile('❤️');
        expect(heart, isNotNull);
        expect(await heart!.exists(), isTrue);
        expect(await heart.readAsBytes(), _tinyLottieBytes);
        expect(requests, 1);
        expect(
          EmojiEffectService.instance
              .getCachedAnimatedEmojiLottieFileSync('❤️')
              ?.path,
          heart.path,
        );

        // Repeat call hits memory/disk cache with zero extra HTTP requests
        final heart2 = await EmojiEffectService.instance
            .resolveAnimatedEmojiLottieFile('❤️');
        expect(heart2?.path, heart.path);
        expect(requests, 1);

        // 404 is cached in missing-keys set
        final miss = await EmojiEffectService.instance
            .resolveAnimatedEmojiLottieFile('🧱');
        expect(miss, isNull);
        expect(
          EmojiEffectService.instance.isAnimatedEmojiLottieKnownMissing('🧱'),
          isTrue,
        );
        expect(requests, 2);

        await EmojiEffectService.instance.resolveAnimatedEmojiLottieFile('🧱');
        expect(requests, 2);

        // Corrupt gzip returns null gracefully without throwing
        final corrupt = await EmojiEffectService.instance
            .resolveAnimatedEmojiLottieFile('💥');
        expect(corrupt, isNull);
        expect(requests, 3);
      },
    );

    testWidgets(
      'AnimatedEmojiLottieGlyph renders static until triggered, mounts raster-cached 30fps Lottie, and stays static on 404',
      (tester) async {
        final gzippedLottie = GZipCodec().encode(_tinyLottieBytes);
        await tester.runAsync(() async {
          EmojiEffectService.instance.httpClientOverride =
              MockClient((req) async {
            if (req.url
                .toString()
                .endsWith('/animated-emoji-lottie/U+1F525/0.json.gz')) {
              return http.Response.bytes(gzippedLottie, 200);
            }
            return http.Response('Not Found', 404);
          });
          await EmojiEffectService.instance
              .resolveAnimatedEmojiLottieFile('🔥');
          await EmojiEffectService.instance
              .resolveAnimatedEmojiLottieFile('🧱');
        });

        // With autoPlayOnMount: false and playTrigger: 0, stays static
        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(
              body: Column(
                children: [
                  AnimatedEmojiLottieGlyph(
                    emoji: '🔥',
                    visibilityKey: Key('pill_vis_fire'),
                    size: 18,
                    autoPlayOnMount: false,
                    playTrigger: 0,
                  ),
                  AnimatedEmojiLottieGlyph(
                    emoji: '🧱',
                    visibilityKey: Key('pill_vis_brick'),
                    size: 18,
                    autoPlayOnMount: false,
                    playTrigger: 0,
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pump();
        expect(find.byType(Lottie), findsNothing);
        expect(
          find.byKey(const Key('animated_emoji_lottie_glyph_static')),
          findsNWidgets(2),
        );

        // Increment playTrigger -> fire mounts Lottie with RenderCache.raster & 30fps; brick stays static
        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(
              body: Column(
                children: [
                  AnimatedEmojiLottieGlyph(
                    emoji: '🔥',
                    visibilityKey: Key('pill_vis_fire'),
                    size: 18,
                    autoPlayOnMount: false,
                    playTrigger: 1,
                  ),
                  AnimatedEmojiLottieGlyph(
                    emoji: '🧱',
                    visibilityKey: Key('pill_vis_brick'),
                    size: 18,
                    autoPlayOnMount: false,
                    playTrigger: 1,
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pump();

        expect(find.byType(Lottie), findsOneWidget);
        final lottieWidget = tester.widget<Lottie>(find.byType(Lottie));
        expect(lottieWidget.renderCache, RenderCache.raster);
        expect(lottieWidget.frameRate, const FrameRate(30));
        expect(lottieWidget.repeat, isFalse);
        expect(tester.getSize(find.byType(Lottie)), const Size(18, 18));
      },
    );
  });
}
