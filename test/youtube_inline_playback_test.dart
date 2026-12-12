import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:katsklub_flutter/models/post.dart';
import 'package:katsklub_flutter/services/global_audio_player_service.dart';
import 'package:katsklub_flutter/widgets/global_audio_mini_player.dart';
import 'package:katsklub_flutter/widgets/post_link_preview.dart';
import 'package:provider/provider.dart';
import 'package:visibility_detector/visibility_detector.dart';

class _FakeGlobalAudioPlayerService extends GlobalAudioPlayerService {
  List<GlobalAudioQueueItem> _fakeQueue = const [];
  int _fakeIndex = -1;
  bool _fakePlaying = false;
  bool _fakeBuffering = false;
  bool _fakeHidden = false;
  Duration _fakePosition = Duration.zero;
  final Duration _fakeDuration = const Duration(minutes: 3, seconds: 33);

  bool failNextSetPlaylist = false;
  int setPlaylistCalls = 0;
  int toggleCalls = 0;
  int clearCalls = 0;

  @override
  List<GlobalAudioQueueItem> get queue => _fakeQueue;

  @override
  int get currentIndex => _fakeIndex;

  @override
  GlobalAudioQueueItem? get currentTrack =>
      (_fakeIndex >= 0 && _fakeIndex < _fakeQueue.length)
          ? _fakeQueue[_fakeIndex]
          : null;

  @override
  bool get playing => _fakePlaying;

  @override
  bool get isBuffering => _fakeBuffering;

  @override
  bool get hidden => _fakeHidden;

  @override
  Duration get currentTime => _fakePosition;

  @override
  Duration get duration => _fakeDuration;

  @override
  double get progress => _fakeDuration.inMilliseconds > 0
      ? (_fakePosition.inMilliseconds / _fakeDuration.inMilliseconds)
          .clamp(0.0, 1.0)
      : 0.0;

  @override
  Future<void> setPlaylist(
    List<GlobalAudioQueueItem> nextQueue, {
    int startIndex = 0,
    bool autoPlay = true,
  }) async {
    setPlaylistCalls++;
    if (failNextSetPlaylist) {
      failNextSetPlaylist = false;
      throw StateError('Simulated ExoPlayer source error');
    }
    _fakeQueue = List.unmodifiable(nextQueue);
    _fakeIndex = startIndex.clamp(0, nextQueue.length - 1);
    _fakePlaying = autoPlay;
    _fakeBuffering = false;
    _fakeHidden = false;
    _fakePosition = const Duration(seconds: 12);
    notifyListeners();
  }

  @override
  Future<void> setPlaying(bool nextPlaying) async {
    _fakePlaying = nextPlaying;
    notifyListeners();
  }

  @override
  Future<void> togglePlaying() async {
    toggleCalls++;
    _fakePlaying = !_fakePlaying;
    notifyListeners();
  }

  @override
  Future<void> seek(Duration position) async {
    _fakePosition = position;
    notifyListeners();
  }

  @override
  Future<void> clearPlayer() async {
    clearCalls++;
    _fakeQueue = const [];
    _fakeIndex = -1;
    _fakePlaying = false;
    _fakePosition = Duration.zero;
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
        home: Scaffold(
          body: Stack(
            children: [
              child,
              const GlobalAudioMiniPlayer(),
            ],
          ),
        ),
      ),
    ),
  );
}

void main() {
  setUp(() {
    VisibilityDetectorController.instance.updateInterval = Duration.zero;
    YouTubePreviewCard.resetCacheForTesting();
  });

  group('YouTubePreviewCard inline audio playback', () {
    testWidgets(
      'tapping play resolves on-device, shows loading only on tapped card, keeps feed scrollable, and plays via GlobalAudioPlayerService + mini player (no WebView)',
      (tester) async {
        final player = _FakeGlobalAudioPlayerService();
        addTearDown(player.dispose);

        final completer = Completer<String?>();
        int webFallbackCalls = 0;

        final preview1 = const LinkPreview(
          url: 'https://www.youtube.com/watch?v=dQw4w9WgXcQ',
          title: 'Never Gonna Give You Up',
          description: 'Rick Astley',
          imageUrl: '',
          domain: 'youtube.com',
        );
        final preview2 = const LinkPreview(
          url: 'https://www.youtube.com/watch?v=YE7VzlLtp-4',
          title: 'Big Buck Bunny',
          description: 'Blender',
          imageUrl: '',
          domain: 'youtube.com',
        );

        await tester.pumpWidget(
          _wrapWithProviders(
            player,
            ListView(
              children: [
                YouTubePreviewCard(
                  key: const Key('card_1'),
                  preview: preview1,
                  videoId: 'dQw4w9WgXcQ',
                  author: 'Rick Astley',
                  streamResolver: (_) => completer.future,
                  onOpenWebFallback: ({streamUrl}) async {
                    webFallbackCalls++;
                  },
                ),
                const SizedBox(height: 16),
                YouTubePreviewCard(
                  key: const Key('card_2'),
                  preview: preview2,
                  videoId: 'YE7VzlLtp-4',
                  author: 'Blender',
                  streamResolver: (_) async => 'https://example.com/other.m4a',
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

        // Loading indicator appears on card 1 ONLY, never on card 2
        expect(
          find.descendant(
            of: find.byKey(const Key('card_1')),
            matching: find.text('Loading audio...'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('card_2')),
            matching: find.text('Loading audio...'),
          ),
          findsNothing,
        );

        // Scrolling the feed remains responsive while stream is resolving
        await tester.drag(find.byType(ListView), const Offset(0, -120));
        await tester.pump();
        await tester.drag(find.byType(ListView), const Offset(0, 120));
        await tester.pump();

        // Resolve stream
        completer.complete('https://rr1---sn-example.googlevideo.com/audio.m4a');
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        // Audio plays in-app through GlobalAudioPlayerService; WebView never opened
        expect(webFallbackCalls, equals(0));
        expect(player.setPlaylistCalls, equals(1));
        expect(player.playing, isTrue);
        expect(player.currentTrack?.id, equals('yt_dQw4w9WgXcQ'));
        expect(player.currentTrack?.source, equals('youtube'));

        // Card 1 shows Playing Audio state & inline pause icon
        expect(find.text('Playing Audio'), findsOneWidget);

        // Mini player is visible (docked half-off the right edge) and its controls work
        final discFinder = find.byKey(const Key('mini_player_disc_gesture'));
        expect(discFinder, findsOneWidget);
        final visibleHalfOffset =
            tester.getTopLeft(discFinder) + const Offset(10, 26);
        await tester.tapAt(visibleHalfOffset);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        final playPauseBtn = find.byKey(const Key('mini_player_play_pause'));
        expect(playPauseBtn, findsOneWidget);
        await tester.tap(playPauseBtn);
        await tester.pump();
        expect(player.playing, isFalse);
        expect(player.toggleCalls, equals(1));

        final closeBtn = find.byKey(const Key('mini_player_close'));
        expect(closeBtn, findsOneWidget);
        await tester.tap(closeBtn);
        await tester.pump();
        expect(player.clearCalls, equals(1));
        expect(player.currentTrack, isNull);
      },
    );

    testWidgets(
      'extraction failure shows inline error/retry state, respects cooldown, and keeps WebView strictly opt-in',
      (tester) async {
        final player = _FakeGlobalAudioPlayerService();
        addTearDown(player.dispose);

        int resolveAttempts = 0;
        bool shouldSucceed = false;
        int webFallbackCalls = 0;

        final preview = const LinkPreview(
          url: 'https://www.youtube.com/watch?v=4NPeCiHPmm8',
          title: 'Failing Video',
          description: '',
          imageUrl: '',
          domain: 'youtube.com',
        );

        await tester.pumpWidget(
          _wrapWithProviders(
            player,
            ListView(
              children: [
                YouTubePreviewCard(
                  key: const Key('fail_card'),
                  preview: preview,
                  videoId: '4NPeCiHPmm8',
                  streamResolver: (_) async {
                    resolveAttempts++;
                    return shouldSucceed
                        ? 'https://rr1---sn-example.googlevideo.com/recovered.m4a'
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
        expect(find.text('Could not load audio stream.'), findsOneWidget);
        expect(find.text('Retry'), findsOneWidget);
        expect(find.text('Web Player'), findsOneWidget);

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
        expect(player.playing, isTrue);
        expect(player.currentTrack?.id, equals('yt_4NPeCiHPmm8'));
      },
    );
  });
}
