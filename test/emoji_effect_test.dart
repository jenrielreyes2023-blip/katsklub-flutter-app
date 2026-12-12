import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:katsklub_flutter/services/emoji_effect_service.dart';
import 'package:katsklub_flutter/widgets/emoji_effect_overlay.dart';

// Minimal valid 1x1 transparent PNG bytes for Image.file widget rendering in tests.
final List<int> _tinyImageBytes = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=',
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
}
