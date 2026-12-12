import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart' show LoopMode;
import 'package:katsklub_flutter/models/playlist.dart';
import 'package:katsklub_flutter/models/track.dart';
import 'package:katsklub_flutter/screens/now_playing_screen.dart';
import 'package:katsklub_flutter/screens/playlist_screen.dart';
import 'package:katsklub_flutter/services/global_audio_player_service.dart';
import 'package:katsklub_flutter/services/music_service.dart';
import 'package:katsklub_flutter/services/youtube_service.dart';
import 'package:provider/provider.dart';

class _FakeMusicService extends MusicService {
  _FakeMusicService(this.playlist);

  Playlist playlist;
  final List<String> addedVideoIds = [];

  @override
  Future<Playlist?> getPlaylist(int playlistId) async => playlist;

  @override
  Future<Track?> addYouTubeTrack({
    required int playlistId,
    required String videoId,
    required String title,
    required String artist,
    String? artworkUrl,
    int? durationSeconds,
  }) async {
    addedVideoIds.add(videoId);
    final track = Track(
      id: playlist.tracks.length + 10,
      playlistId: playlistId,
      sortOrder: playlist.tracks.length,
      trackType: 'youtube',
      title: title,
      artist: artist,
      artworkUrl: artworkUrl ?? '',
      previewUrl: '',
      audioUrl: 'youtube:$videoId',
      audioMime: '',
      source: 'youtube',
    );
    playlist = playlist.copyWith(tracks: [...playlist.tracks, track]);
    return track;
  }
}

class _FakeYouTubeService extends YouTubeService {
  @override
  Future<List<YouTubeVideoItem>> searchVideos(String query) async {
    return const [
      YouTubeVideoItem(
        id: 'dQw4w9WgXcQ',
        title: 'Never Gonna Give You Up',
        duration: '3:33',
        thumbnail: '',
        author: 'Rick Astley',
      ),
    ];
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Track YouTube model support', () {
    test('recognizes youtube:<videoId> tracks as playable lazy YouTube tracks', () {
      final track = Track.fromJson({
        'id': 42,
        'playlistId': 1,
        'title': 'Test Song',
        'artist': 'Test Artist',
        'audioUrl': 'youtube:dQw4w9WgXcQ',
        'artworkUrl': '',
      });

      expect(track.isYouTube, isTrue);
      expect(track.youtubeVideoId, 'dQw4w9WgXcQ');
      expect(track.isPlayable, isTrue);
      expect(track.playableUrl, isEmpty);
    });
  });

  group('GlobalAudioPlayerService performance & controls', () {
    late GlobalAudioPlayerService service;

    setUp(() {
      service = GlobalAudioPlayerService();
    });

    tearDown(() {
      GlobalAudioPlayerService.youtubeResolverOverride = null;
      service.dispose();
    });

    test('positionNotifier updates do not trigger ChangeNotifier rebuilds', () {
      var notifyCount = 0;
      service.addListener(() => notifyCount++);

      service.positionNotifier.value = const Duration(seconds: 12);
      service.positionNotifier.value = const Duration(seconds: 13);

      expect(service.currentTime, const Duration(seconds: 13));
      expect(notifyCount, 0);
    });

    test('toggleShuffle and cycleLoopMode cycle cleanly', () async {
      expect(service.shuffleEnabled, isFalse);
      expect(service.loopMode, LoopMode.off);

      await service.toggleShuffle();
      expect(service.shuffleEnabled, isTrue);

      await service.cycleLoopMode();
      expect(service.loopMode, LoopMode.all);

      await service.cycleLoopMode();
      expect(service.loopMode, LoopMode.one);

      await service.cycleLoopMode();
      expect(service.loopMode, LoopMode.off);
    });

    test('beforePlayHook fires when starting playback', () async {
      var hookCalls = 0;
      void hook() => hookCalls++;
      GlobalAudioPlayerService.addBeforePlayHook(hook);
      GlobalAudioPlayerService.youtubeResolverOverride =
          (videoId, {bool forceRefresh = false}) async => null;

      try {
        await service.setPlaylist(
          const [
            GlobalAudioQueueItem(
              id: 'yt-1',
              src: '',
              title: 'Song',
              artist: 'Artist',
              artworkUrl: '',
              source: 'youtube',
              youtubeVideoId: 'dQw4w9WgXcQ',
            ),
          ],
          autoPlay: true,
        );
        expect(hookCalls, 1);
        expect(service.lastError, isNotNull);
      } finally {
        GlobalAudioPlayerService.removeBeforePlayHook(hook);
      }
    });
  });

  group('Album Detail (PlaylistScreen) & NowPlayingScreen', () {
    testWidgets(
      'shows Album Cover, Play All, Shuffle, visible song list, and instant Add Song update',
      (tester) async {
        final playlist = Playlist(
          id: 1,
          userId: 2,
          title: 'All time favorite',
          description: 'My favs',
          coverUrl: '',
          ownerUsername: 'jayriel',
          ownedByMe: true,
          tracks: const [
            Track(
              id: 101,
              playlistId: 1,
              sortOrder: 0,
              trackType: 'youtube',
              title: 'Sample YT Song',
              artist: 'Sample Artist',
              artworkUrl: '',
              previewUrl: '',
              audioUrl: 'youtube:dQw4w9WgXcQ',
              audioMime: '',
              source: 'youtube',
            ),
          ],
        );

        final fakeMusic = _FakeMusicService(playlist);
        final fakeYt = _FakeYouTubeService();
        final audioService = GlobalAudioPlayerService();
        addTearDown(audioService.dispose);

        await tester.pumpWidget(
          ChangeNotifierProvider<GlobalAudioPlayerService>.value(
            value: audioService,
            child: MaterialApp(
              home: PlaylistScreen(
                playlistId: 1,
                musicService: fakeMusic,
                youtubeService: fakeYt,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('All time favorite'), findsOneWidget);
        expect(find.text('Sample YT Song'), findsOneWidget);
        expect(find.text('Songs (1)'), findsOneWidget);
        expect(find.byKey(const Key('album_change_cover_btn')), findsOneWidget);
        expect(find.byKey(const Key('album_play_all_btn')), findsOneWidget);
        expect(find.byKey(const Key('album_shuffle_btn')), findsOneWidget);
        expect(find.byKey(const Key('playlist_add_song_btn')), findsOneWidget);

        // Add Song sheet opens cleanly and updates track count immediately
        // even when dismissed without tapping "Done"
        await tester.tap(find.byKey(const Key('playlist_add_song_btn')));
        await tester.pumpAndSettle();
        expect(find.text('Add Songs'), findsOneWidget);
        expect(find.text('YouTube'), findsOneWidget);

        await tester.enterText(find.byType(TextField), 'rick');
        await tester.pump(const Duration(milliseconds: 400));
        await tester.pumpAndSettle();
        expect(find.text('Never Gonna Give You Up'), findsOneWidget);

        await tester.tap(find.byIcon(Icons.add_circle_outline_rounded));
        await tester.pumpAndSettle();
        expect(fakeMusic.addedVideoIds, ['dQw4w9WgXcQ']);

        // Dismiss sheet via Navigator.pop() (simulating swipe-down / scrim tap)
        Navigator.of(tester.element(find.text('Add Songs'))).pop();
        await tester.pumpAndSettle();

        expect(find.text('Songs (2)'), findsOneWidget);
        expect(find.text('Never Gonna Give You Up'), findsOneWidget);
      },
    );

    testWidgets(
      'NowPlayingScreen renders full-screen player controls cleanly',
      (tester) async {
        final audioService = GlobalAudioPlayerService();
        addTearDown(audioService.dispose);
        GlobalAudioPlayerService.youtubeResolverOverride =
            (videoId, {bool forceRefresh = false}) async => null;
        addTearDown(() => GlobalAudioPlayerService.youtubeResolverOverride = null);

        await audioService.setPlaylist(
          const [
            GlobalAudioQueueItem(
              id: 'yt-1',
              src: '',
              title: 'Now Playing Track',
              artist: 'Artist Name',
              artworkUrl: '',
              source: 'youtube',
              youtubeVideoId: 'dQw4w9WgXcQ',
            ),
            GlobalAudioQueueItem(
              id: 'yt-2',
              src: '',
              title: 'Second Track',
              artist: 'Artist 2',
              artworkUrl: '',
              source: 'youtube',
              youtubeVideoId: 'TdrL3QxjyVw',
            ),
          ],
          autoPlay: false,
        );

        await tester.pumpWidget(
          ChangeNotifierProvider<GlobalAudioPlayerService>.value(
            value: audioService,
            child: const MaterialApp(
              home: NowPlayingScreen(playlistTitle: 'All time favorite'),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Now Playing Track'), findsOneWidget);
        expect(find.text('All time favorite'), findsOneWidget);
        expect(find.byKey(const Key('now_playing_shuffle')), findsOneWidget);
        expect(find.byKey(const Key('now_playing_repeat')), findsOneWidget);

        await tester.ensureVisible(find.byKey(const Key('now_playing_shuffle')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('now_playing_shuffle')));
        await tester.pump();
        expect(audioService.shuffleEnabled, isTrue);

        await tester.tap(find.byKey(const Key('now_playing_repeat')));
        await tester.pump();
        expect(audioService.loopMode, LoopMode.all);
      },
    );
  });
}
