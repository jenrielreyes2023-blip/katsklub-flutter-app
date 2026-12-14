import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:katsklub_flutter/models/post.dart';
import 'package:katsklub_flutter/services/global_audio_player_service.dart';
import 'package:katsklub_flutter/services/youtube_inline_playback_session.dart';
import 'package:katsklub_flutter/widgets/post_link_preview.dart';
import 'package:provider/provider.dart';
import 'package:video_player/video_player.dart';
import 'package:visibility_detector/visibility_detector.dart';

class _FakeVideoPlayerController extends VideoPlayerController {
  _FakeVideoPlayerController(String url)
      : super.networkUrl(Uri.parse(url));

  bool disposed = false;
  int playCalls = 0;
  int pauseCalls = 0;
  double lastVolume = 1.0;

  @override
  Future<void> initialize() async {
    value = const VideoPlayerValue(
      duration: Duration(minutes: 3, seconds: 33),
      size: Size(1280, 720),
      isInitialized: true,
      position: Duration(seconds: 15),
    );
  }

  @override
  Future<void> play() async {
    playCalls++;
    value = value.copyWith(isPlaying: true);
  }

  @override
  Future<void> pause() async {
    pauseCalls++;
    value = value.copyWith(isPlaying: false);
  }

  @override
  Future<void> setLooping(bool looping) async {
    value = value.copyWith(isLooping: looping);
  }

  @override
  Future<void> setVolume(double volume) async {
    lastVolume = volume;
    value = value.copyWith(volume: volume);
  }

  @override
  Future<void> seekTo(Duration position) async {
    value = value.copyWith(position: position);
  }

  @override
  // ignore: must_call_super
  Future<void> dispose() async {
    disposed = true;
  }

  @override
  int get playerId => 1;
}

class _FakeGlobalAudioPlayerService extends GlobalAudioPlayerService {
  bool _fakePlaying = false;
  int setPlayingCalls = 0;

  @override
  bool get playing => _fakePlaying;

  set fakePlaying(bool value) {
    _fakePlaying = value;
  }

  @override
  Future<void> setPlaying(bool nextPlaying) async {
    setPlayingCalls++;
    _fakePlaying = nextPlaying;
    notifyListeners();
  }
}

Widget _wrapWithProviders(
  GlobalAudioPlayerService player,
  Widget child,
) {
  return ChangeNotifierProvider<GlobalAudioPlayerService>.value(
    value: player,
    child: ScreenUtilInit(
      designSize: const Size(390, 844),
      minTextAdapt: true,
      builder: (_, __) => MaterialApp(
        home: Scaffold(body: child),
      ),
    ),
  );
}

void main() {
  setUp(() async {
    VisibilityDetectorController.instance.updateInterval = Duration.zero;
    YouTubePreviewCard.resetCacheForTesting();
    await youtubeInlinePlaybackSession.clear();
    youtubeInlinePlaybackSession.controllerFactoryOverride = null;
  });

  tearDown(() async {
    await youtubeInlinePlaybackSession.clear();
    youtubeInlinePlaybackSession.controllerFactoryOverride = null;
  });

  group('YouTubePreviewCard native inline video playback', () {
    testWidgets(
      'tap-to-play resolves on-device, shows loading only on tapped card, plays native VideoPlayer inline, and controls work',
      (tester) async {
        final audioPlayer = _FakeGlobalAudioPlayerService()..fakePlaying = true;
        addTearDown(audioPlayer.dispose);

        final createdControllers = <_FakeVideoPlayerController>[];
        youtubeInlinePlaybackSession.controllerFactoryOverride = (url) {
          final c = _FakeVideoPlayerController(url);
          createdControllers.add(c);
          return c;
        };

        final completer = Completer<String?>();
        int webFallbackCalls = 0;
        String? fullscreenUrl;
        Duration? fullscreenPos;

        const preview1 = LinkPreview(
          url: 'https://www.youtube.com/watch?v=dQw4w9WgXcQ',
          title: 'Never Gonna Give You Up',
          description: 'Rick Astley',
          imageUrl: '',
          domain: 'youtube.com',
        );
        const preview2 = LinkPreview(
          url: 'https://www.youtube.com/watch?v=YE7VzlLtp-4',
          title: 'Big Buck Bunny',
          description: 'Blender',
          imageUrl: '',
          domain: 'youtube.com',
        );

        await tester.pumpWidget(
          _wrapWithProviders(
            audioPlayer,
            ListView(
              children: [
                YouTubePreviewCard(
                  key: const Key('card_1'),
                  preview: preview1,
                  videoId: 'dQw4w9WgXcQ',
                  author: 'Rick Astley',
                  streamResolver: (_) => completer.future,
                  videoViewBuilder: (_) =>
                      const SizedBox(key: Key('fake_video_surface')),
                  onOpenWebFallback: ({streamUrl}) async {
                    webFallbackCalls++;
                  },
                  onOpenFullscreen: ({
                    required videoId,
                    required title,
                    required author,
                    required thumbnail,
                    streamUrl,
                    initialPosition,
                  }) async {
                    fullscreenUrl = streamUrl;
                    fullscreenPos = initialPosition;
                  },
                ),
                const SizedBox(height: 16),
                YouTubePreviewCard(
                  key: const Key('card_2'),
                  preview: preview2,
                  videoId: 'YE7VzlLtp-4',
                  author: 'Blender',
                  streamResolver: (_) async => 'https://example.com/other.m3u8',
                  onOpenWebFallback: ({streamUrl}) async {
                    webFallbackCalls++;
                  },
                ),
                const SizedBox(height: 600),
              ],
            ),
          ),
        );

        // Tap play on card 1
        await tester.tap(find.byKey(const Key('card_1')));
        await tester.pump();

        // Loading indicator appears on card 1 ONLY
        expect(
          find.descendant(
            of: find.byKey(const Key('card_1')),
            matching: find.text('Loading video...'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('card_2')),
            matching: find.text('Loading video...'),
          ),
          findsNothing,
        );

        // Feed remains scrollable while resolving
        await tester.drag(find.byType(ListView), const Offset(0, -120));
        await tester.pump();
        await tester.drag(find.byType(ListView), const Offset(0, 120));
        await tester.pump();

        // Resolve video stream
        const resolvedUrl =
            'https://manifest.googlevideo.com/api/manifest/hls_variant/video.m3u8';
        completer.complete(resolvedUrl);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        // Native VideoPlayer initialized & playing, competing audio paused, WebView untouched
        expect(webFallbackCalls, equals(0));
        expect(audioPlayer.playing, isFalse);
        expect(createdControllers, hasLength(1));
        expect(createdControllers.first.dataSource, equals(resolvedUrl));
        expect(youtubeInlinePlaybackSession.isPlaying, isTrue);
        expect(
          find.descendant(
            of: find.byKey(const Key('card_1')),
            matching: find.byKey(const Key('fake_video_surface')),
          ),
          findsOneWidget,
        );

        // Mute toggle works
        await tester.tap(find.byKey(const Key('yt_inline_mute_btn')));
        await tester.pump();
        expect(youtubeInlinePlaybackSession.isMuted, isTrue);
        expect(createdControllers.first.lastVolume, equals(0.0));

        // Fullscreen pauses inline player and hands off streamUrl + position
        await tester.tap(find.byKey(const Key('yt_inline_fullscreen_btn')));
        await tester.pump();
        expect(fullscreenUrl, equals(resolvedUrl));
        expect(fullscreenPos, equals(const Duration(seconds: 15)));
        expect(youtubeInlinePlaybackSession.isPlaying, isFalse);

        // Close button releases controller cleanly
        await tester.tap(find.byKey(const Key('yt_inline_close_btn')));
        await tester.pump();
        expect(youtubeInlinePlaybackSession.controller, isNull);
        expect(createdControllers.first.disposed, isTrue);
      },
    );

    testWidgets(
      'extraction failure shows inline error/retry state, respects cooldown, and keeps WebView strictly opt-in',
      (tester) async {
        final audioPlayer = _FakeGlobalAudioPlayerService();
        addTearDown(audioPlayer.dispose);

        youtubeInlinePlaybackSession.controllerFactoryOverride =
            (url) => _FakeVideoPlayerController(url);

        int resolveAttempts = 0;
        bool shouldSucceed = false;
        int webFallbackCalls = 0;

        const preview = LinkPreview(
          url: 'https://www.youtube.com/watch?v=4NPeCiHPmm8',
          title: 'Failing Video',
          description: '',
          imageUrl: '',
          domain: 'youtube.com',
        );

        await tester.pumpWidget(
          _wrapWithProviders(
            audioPlayer,
            ListView(
              children: [
                YouTubePreviewCard(
                  key: const Key('fail_card'),
                  preview: preview,
                  videoId: '4NPeCiHPmm8',
                  videoViewBuilder: (_) =>
                      const SizedBox(key: Key('fake_video_surface')),
                  streamResolver: (_) async {
                    resolveAttempts++;
                    return shouldSucceed
                        ? 'https://manifest.googlevideo.com/recovered.m3u8'
                        : null;
                  },
                  onOpenWebFallback: ({streamUrl}) async {
                    webFallbackCalls++;
                  },
                ),
                const SizedBox(height: 16),
                YouTubePreviewCard(
                  key: const Key('fail_card_duplicate'),
                  preview: preview,
                  videoId: '4NPeCiHPmm8',
                  streamResolver: (_) async {
                    resolveAttempts++;
                    return null;
                  },
                  onOpenWebFallback: ({streamUrl}) async {
                    webFallbackCalls++;
                  },
                ),
              ],
            ),
          ),
        );

        // Initial tap fails extraction
        await tester.tap(find.byKey(const Key('fail_card')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        expect(resolveAttempts, equals(1));
        expect(webFallbackCalls, equals(0)); // NEVER auto-opens WebView
        expect(find.text('Could not load video stream.'), findsOneWidget);
        expect(find.text('Retry'), findsOneWidget);
        expect(find.text('Web Player'), findsOneWidget);
        expect(find.text('YouTube'), findsWidgets);

        // Cooldown prevents re-extracting the same failed videoId automatically
        await tester.ensureVisible(find.byKey(const Key('fail_card_duplicate')));
        await tester.pump();
        await tester.tap(find.byKey(const Key('fail_card_duplicate')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        expect(resolveAttempts, equals(1));

        // Scroll back to card 1 and verify explicit Web Player & Retry actions
        await tester.ensureVisible(find.byKey(const Key('fail_card')));
        await tester.pump();

        // Explicit Web Player tap invokes last-resort callback
        await tester.tap(
          find.descendant(
            of: find.byKey(const Key('fail_card')),
            matching: find.text('Web Player'),
          ),
        );
        await tester.pump();
        expect(webFallbackCalls, equals(1));

        // Explicit Retry bypasses cooldown and succeeds when stream becomes available
        shouldSucceed = true;
        await tester.tap(
          find.descendant(
            of: find.byKey(const Key('fail_card')),
            matching: find.text('Retry'),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        expect(resolveAttempts, equals(2));
        expect(youtubeInlinePlaybackSession.isPlaying, isTrue);
        expect(find.byKey(const Key('fake_video_surface')), findsOneWidget);
      },
    );
  });
}
