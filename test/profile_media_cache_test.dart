import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:katsklub_flutter/models/user.dart';
import 'package:katsklub_flutter/providers/theme_provider.dart';
import 'package:katsklub_flutter/screens/profile_screen.dart';
import 'package:katsklub_flutter/services/profile_media_cache.dart';
import 'package:katsklub_flutter/utils/shimmer_clock.dart';
import 'package:katsklub_flutter/widgets/gold_shimmer_text.dart';
import 'package:katsklub_flutter/widgets/profile_cover_media.dart';
import 'package:katsklub_flutter/widgets/user_avatar_with_frame.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';
import 'package:visibility_detector/visibility_detector.dart';

const _cover = 'https://media.katsklub.co.uk/covers/live-cover-1.mp4';
const _frame = 'https://media.katsklub.co.uk/frames/potion.webp';

class _Downloads extends FileService {
  final List<String> urls = <String>[];
  bool offline = false;

  @override
  Future<FileServiceResponse> get(
    String url, {
    Map<String, String>? headers,
  }) async {
    if (offline) throw const SocketException('offline');
    urls.add(url);
    return HttpGetResponse(
      http.StreamedResponse(
        Stream.value(base64Decode(
          'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
        )),
        200,
      ),
    );
  }
}

/// Records what each player opens. [broken] makes saved copies fail to play.
class _Player extends VideoPlayerPlatform {
  final List<DataSource> opened = <DataSource>[];
  bool broken = false;
  bool playing = false;

  @override
  Future<void> init() async {}
  @override
  Future<int?> createWithOptions(VideoCreationOptions options) async {
    opened.add(options.dataSource);
    return opened.length;
  }

  @override
  Stream<VideoEvent> videoEventsFor(int playerId) {
    if (broken && opened[playerId - 1].sourceType == DataSourceType.file) {
      return Stream.error(PlatformException(code: 'video', message: 'bad file'));
    }
    return Stream.value(VideoEvent(
      eventType: VideoEventType.initialized,
      duration: const Duration(seconds: 5),
      size: const Size(720, 406),
    ));
  }

  @override
  Future<void> setMixWithOthers(bool mixWithOthers) async {}
  @override
  Future<void> setVolume(int playerId, double volume) async {}
  @override
  Future<void> setLooping(int playerId, bool looping) async {}
  @override
  Future<void> setPlaybackSpeed(int playerId, double speed) async {}
  @override
  Future<void> play(int playerId) async {
    playing = true;
  }

  @override
  Future<void> pause(int playerId) async {
    playing = false;
  }

  @override
  Future<void> dispose(int playerId) async {}
  @override
  Future<Duration> getPosition(int playerId) async => Duration.zero;
  @override
  Widget buildViewWithOptions(VideoViewOptions options) => const SizedBox();
}

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  late _Downloads downloads;
  late _Player player;

  /// The app is opened again: memory is gone, the files stay.
  void openApp() {
    binding.imageCache.clear();
    binding.imageCache.clearLiveImages();
    ProfileMediaCache.store = CacheManager(Config(
      'media',
      repo: JsonCacheInfoRepository(path: '${dir.path}/info.json'),
      fileService: downloads,
    ));
  }

  setUp(() {
    VisibilityDetectorController.instance.updateInterval = Duration.zero;
    dir = Directory.systemTemp.createTempSync('kkmedia');
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => dir.path,
    );
    downloads = _Downloads();
    VideoPlayerPlatform.instance = player = _Player();
    openApp();
  });

  Future<void> show(WidgetTester tester, Widget child, {int ms = 800}) async {
    await tester.pumpWidget(ScreenUtilInit(
      designSize: const Size(360, 690),
      child: MaterialApp(home: Scaffold(body: Center(child: child))),
    ));
    for (var i = 0; i < ms ~/ 10; i++) {
      await tester
          .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 11));
  }

  const cover = ProfileCoverMedia(coverUrl: _cover, height: 200);

  testWidgets('profile scroll holds the cover and the painted name in place',
      (tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final client = MockClient((_) async => http.Response('{}', 404));
    await http.runWithClient(() async {
      await show(
        tester,
        ChangeNotifierProvider(
          create: (_) => ThemeProvider(),
          child: ProfileScreen(
            refreshToken: 0,
            user: User.fromJson(const {
              'id': '101',
              'username': 'kat',
              'fullName': 'Kat',
              'isAdmin': true,
              'coverUrl': _cover,
            }),
          ),
        ),
        ms: 350,
      );
      expect(player.playing, isTrue);
      expect(find.descendant(
        of: find.byType(ProfileCoverMedia),
        matching: find.byType(CircularProgressIndicator),
      ), findsNothing);
      final name = find.descendant(
        of: find.byType(GoldShimmerText),
        matching: find.byType(Text),
      ).first;
      final scroll = Scrollable.of(tester.element(name)).position;
      final clock = SharedShimmerClock.gold;
      final gesture = await tester.startGesture(const Offset(200, 400));
      await gesture.moveBy(const Offset(0, -24));
      await tester.pump();
      final paint = tester.widget<Text>(name).style!.foreground;
      final phase = clock.value;
      expect(phase, greaterThan(0));
      for (var i = 0; i < 5; i++) {
        await gesture.moveBy(const Offset(0, -4));
        await tester.pump(const Duration(milliseconds: 40));
        expect(player.playing, isFalse);
        expect(tester.widget<Text>(name).style!.foreground, same(paint));
      }
      await tester.pump(const Duration(milliseconds: 200));
      await gesture.up();
      await tester.pump();
      expect(player.playing, isTrue);
      await tester.pump(const Duration(milliseconds: 121));
      expect(clock.value, phase);
      await tester.pump(const Duration(milliseconds: 50));
      expect(clock.value, closeTo((phase + 0.02) % 1, 0.001));

      scroll.jumpTo(scroll.maxScrollExtent);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(player.playing, isFalse);
      scroll.jumpTo(0);
      await tester.pump();
      expect(player.playing, isTrue);
      expect(player.opened, hasLength(1));
      await close(tester);
    }, () => client);
  });

  testWidgets('a live cover streams once and plays from the phone after that',
      (tester) async {
    await show(tester, cover);
    expect(player.opened.single.sourceType, DataSourceType.network);
    expect(downloads.urls, [_cover]);
    await close(tester);

    openApp();
    downloads.offline = true;
    await show(tester, cover);
    expect(player.opened, hasLength(2));
    expect(player.opened.last.sourceType, DataSourceType.file);
    await close(tester);
  });

  testWidgets('a saved file older than a week shows without internet',
      (tester) async {
    await tester.runAsync(() async {
      final first = await ProfileMediaCache.file(_frame);
      await ProfileMediaCache.store.putFile(
        _frame,
        await first.readAsBytes(),
        maxAge: const Duration(days: -1),
      );
      downloads.offline = true;
      expect(await (await ProfileMediaCache.file(_frame)).exists(), isTrue);
    });
    await tester.pump(const Duration(seconds: 11));
  });

  testWidgets('a saved cover that does not play is streamed again',
      (tester) async {
    await show(tester, cover);
    await close(tester);

    player
      ..opened.clear()
      ..broken = true;
    await show(tester, cover);
    expect(
      player.opened.map((s) => s.sourceType),
      [DataSourceType.file, DataSourceType.network],
    );
    await close(tester);
  });

  testWidgets('an avatar frame shows without internet on the next visit',
      (tester) async {
    const avatar = UserAvatarWithFrame(
      avatarUrl: '',
      initials: 'J',
      radius: 40,
      framePath: _frame,
    );
    bool frameShown() => tester
        .widgetList<RawImage>(find.byType(RawImage))
        .any((w) => w.image != null);

    await show(tester, avatar);
    expect(frameShown(), isTrue);
    expect(downloads.urls, [_frame]);
    await close(tester);

    openApp();
    downloads.offline = true;
    await show(tester, avatar);
    expect(frameShown(), isTrue);
    await close(tester);
  });
}
