import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:katsklub_flutter/models/user.dart';
import 'package:katsklub_flutter/providers/theme_provider.dart';
import 'package:katsklub_flutter/screens/profile_screen.dart';
import 'package:katsklub_flutter/services/feed_service.dart';
import 'package:katsklub_flutter/widgets/post_card.dart';
import 'package:katsklub_flutter/widgets/profile/profile_achievements.dart';
import 'package:katsklub_flutter/widgets/profile/profile_sections.dart';
import 'package:katsklub_flutter/widgets/profile/profile_slivers.dart';
import 'package:katsklub_flutter/widgets/profile_effect_widget.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:visibility_detector/visibility_detector.dart';

/// Fake of `/api/users/alice/posts`; every other endpoint answers 404.
class _FakePostsApi {
  bool failing = false;
  int total = 5;
  Set<int> reels = {};
  Set<int> discussions = {};
  int playlistRequests = 0;
  final List<int> requestedOffsets = [];

  late final http.Client client = MockClient((request) async {
    if (request.url.path.contains('playlist')) {
      playlistRequests++;
      return http.Response('[]', 200);
    }
    if (!request.url.path.endsWith('/api/users/alice/posts')) {
      return http.Response('{}', 404);
    }
    final offset = int.parse(request.url.queryParameters['offset']!);
    requestedOffsets.add(offset);
    if (failing) return http.Response('{}', 500);
    final end = (offset + 20).clamp(0, total);
    return http.Response(
      jsonEncode({
        'posts': [
          for (var i = offset; i < end; i++)
            {
              'id': 'p$i',
              'text': 'post number $i',
              'isReel': reels.contains(i),
              'isDiscussion': discussions.contains(i),
              'authorUsername': 'alice',
              'authorFullName': 'Alice',
              'imageUrls': ['https://example.test/$i.jpg'],
            },
        ],
        'offset': offset,
        'limit': 20,
        'hasMore': end < total,
        'totalCount': total,
      }),
      200,
    );
  });
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Future<void> _pumpProfile(
  WidgetTester tester,
  _FakePostsApi api, {
  int refreshToken = 0,
  String? effect,
  Map<String, dynamic> userFields = const {},
  ThemeData? theme,
}) async {
  await http.runWithClient(() async {
    await tester.pumpWidget(
      ChangeNotifierProvider<ThemeProvider>(
        create: (_) => ThemeProvider(),
        child: ScreenUtilInit(
          designSize: const Size(360, 690),
          child: MaterialApp(
            theme: theme,
            home: ProfileScreen(
              user: User.fromJson({
                'id': '1',
                'username': 'alice',
                'fullName': 'Alice',
                'profileEffect': effect,
                ...userFields,
              }),
              refreshToken: refreshToken,
            ),
          ),
        ),
      ),
    );
    await _settle(tester);
  }, () => api.client);
}

ScrollController _scrollController(WidgetTester tester) => tester
    .widget<CustomScrollView>(find.byType(CustomScrollView).first)
    .controller!;

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({'katsklub_auth_token': 'token'});
    VisibilityDetectorController.instance.updateInterval = Duration.zero;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => '/tmp',
    );
  });

  testWidgets('a post update keeps mounted media posts alive', (tester) async {
    await _pumpProfile(tester, _FakePostsApi());
    final before = tester.state(find.byType(PostCard).first);
    final post = tester.widget<PostCard>(find.byType(PostCard).first).post;

    FeedService.notifyPostUpdated(post.copyWith(likeCount: 9, likedByMe: true));
    await _settle(tester);

    expect(
      tester.widget<PostCard>(find.byType(PostCard).first).post.likeCount,
      9,
    );
    expect(tester.state(find.byType(PostCard).first), same(before));
  });

  testWidgets('a failed refresh keeps the posts on screen', (tester) async {
    final api = _FakePostsApi();
    await _pumpProfile(tester, api);
    expect(find.byType(PostCard), findsWidgets);

    api.failing = true;
    await _pumpProfile(tester, api, refreshToken: 1);

    expect(api.requestedOffsets, [0, 0]);
    expect(find.byType(PostCard), findsWidgets);
    expect(find.text('No posts yet'), findsNothing);
  });

  testWidgets('load more backs off after an error, then retries',
      (tester) async {
    final api = _FakePostsApi()..total = 30;
    await _pumpProfile(tester, api);
    final controller = _scrollController(tester);

    Future<void> nudgeToEnd() async {
      controller.jumpTo(controller.position.maxScrollExtent - 5);
      await _settle(tester);
      controller.jumpTo(controller.position.maxScrollExtent);
      await _settle(tester);
    }

    api.failing = true;
    for (var i = 0; i < 6; i++) {
      await nudgeToEnd();
    }
    expect(api.requestedOffsets, [0, 20], reason: 'no request per scroll tick');

    api.failing = false;
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 5100)),
    );
    await nudgeToEnd();
    expect(api.requestedOffsets, [0, 20, 20]);
  });

  testWidgets('effect intro is not replayed after scrolling back up',
      (tester) async {
    await _pumpProfile(tester, _FakePostsApi(), effect: 'zombie_slime');
    ProfileEffectWidget effect() =>
        tester.widget<ProfileEffectWidget>(find.byType(ProfileEffectWidget));
    expect(effect().skipIntro, isFalse);
    effect().onIntroStarted!();

    final controller = _scrollController(tester);
    controller.jumpTo(400);
    await _settle(tester);
    expect(find.byType(ProfileEffectWidget), findsNothing);

    controller.jumpTo(0);
    await _settle(tester);
    expect(effect().skipIntro, isTrue);
    final urls = tester
        .widgetList<Image>(find.descendant(
          of: find.byType(ProfileEffectWidget),
          matching: find.byType(Image),
        ))
        .map((image) => image.image.toString());
    expect(urls, everyElement(contains('loop')));
    expect(urls, isNotEmpty);
  });

  testWidgets('reels tab keeps loading until it finds older reels',
      (tester) async {
    final api = _FakePostsApi()
      ..total = 60
      ..reels = {55};
    await _pumpProfile(tester, api);
    expect(api.requestedOffsets, [0]);

    await tester.tap(find.text('Reels'));
    await _settle(tester);
    await _settle(tester);

    expect(api.requestedOffsets, [0, 20, 40]);
    expect(find.byType(ReelCoverTile), findsOneWidget);
    expect(find.text('No reels yet'), findsNothing);
  });

  testWidgets('reels tab only says "No reels yet" once everything is loaded',
      (tester) async {
    final api = _FakePostsApi()..total = 30;
    await _pumpProfile(tester, api);
    await tester.tap(find.text('Reels'));
    await _settle(tester);
    await _settle(tester);

    expect(api.requestedOffsets, [0, 20]);
    expect(find.text('No reels yet'), findsOneWidget);
  });

  testWidgets('a failed first load is not shown as an empty profile',
      (tester) async {
    final api = _FakePostsApi()..failing = true;
    await _pumpProfile(tester, api);

    expect(api.requestedOffsets, [0]);
    expect(find.text('No posts yet'), findsNothing);
    expect(find.textContaining("Couldn't load posts"), findsOneWidget);
  });

  group('switching tabs', () {
    final tabs = find.descendant(
      of: find.byType(ProfileTabBar),
      matching: find.byType(Tab),
    );
    double barTop(WidgetTester tester) =>
        tester.getTopLeft(find.byType(ProfileTabBar)).dy;

    Future<ScrollController> open(WidgetTester tester, _FakePostsApi api) async {
      tester.view.physicalSize = const Size(1080, 2340);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await _pumpProfile(tester, api);
      return _scrollController(tester);
    }

    // Every frame of the switch, not only where it ends
    Future<void> tapTab(WidgetTester tester, int tab, {double? bar}) async {
      await tester.tap(tabs.at(tab));
      for (var i = 0; i < 40; i++) {
        await tester.pump(i == 0 ? Duration.zero : const Duration(milliseconds: 16));
        if (bar != null) expect(barTop(tester), closeTo(bar, .5), reason: 'frame $i');
      }
    }

    _FakePostsApi api() => _FakePostsApi()
      ..total = 20
      ..reels = {17, 18, 19}
      ..discussions = {14, 15, 16};

    testWidgets('keeps the pinned tab bar and every tab position',
        (tester) async {
      final controller = await open(tester, api());
      controller.jumpTo(1800);
      await _settle(tester);
      final bar = barTop(tester);
      final card = tester.state(find.byType(PostCard).first);
      final cardTop = tester.getTopLeft(find.byType(PostCard).first).dy;

      for (final tab in [1, 2, 3]) {
        await tapTab(tester, tab, bar: bar);
        expect(controller.offset, lessThan(1800));
        await tapTab(tester, 0, bar: bar);
        expect(controller.offset, closeTo(1800, .5));
        expect(tester.state(find.byType(PostCard).first), same(card));
        expect(tester.getTopLeft(find.byType(PostCard).first).dy,
            closeTo(cardTop, .5));
      }
    });

    testWidgets('moves nothing while the header is visible', (tester) async {
      final controller = await open(tester, api());
      controller.jumpTo(100);
      await _settle(tester);
      final bar = barTop(tester);
      for (final tab in [1, 2, 3, 0]) {
        await tapTab(tester, tab, bar: bar);
        expect(controller.offset, 100);
      }
    });

    testWidgets('stops a fling and can still scroll afterwards',
        (tester) async {
      final controller = await open(tester, api());
      controller.jumpTo(1200);
      await _settle(tester);
      final bar = barTop(tester);
      await tester.fling(
          find.byType(CustomScrollView).first, const Offset(0, -300), 3000);
      await tester.pump(const Duration(milliseconds: 32));
      expect(controller.position.isScrollingNotifier.value, isTrue);
      tester.widget<ProfileTabBar>(find.byType(ProfileTabBar))
          .controller
          .animateTo(1);
      final reels = <double>{};
      for (var i = 0; i < 40; i++) {
        await tester.pump(const Duration(milliseconds: 16));
        expect(barTop(tester), closeTo(bar, .5));
        reels.add(controller.offset);
      }
      expect(reels, hasLength(1));
      await tester.drag(
          find.byType(CustomScrollView).first, const Offset(0, 900));
      await _settle(tester);
      expect(controller.offset, 0);
      expect(barTop(tester), greaterThan(bar + 100));
    });

    testWidgets('hidden tabs are not visible or tappable', (tester) async {
      await open(tester, api());
      await tapTab(tester, 1);
      expect(find.byType(PostCard), findsNothing);
      expect(find.byType(PostCard, skipOffstage: false), findsWidgets);
      expect(find.byType(ReelCoverTile), findsNWidgets(3));
      expect(find.byType(PostCard, skipOffstage: false).hitTestable(),
          findsNothing);
    });

    testWidgets('a hidden tab shows changes once it is opened again',
        (tester) async {
      await open(tester, api());
      final post = tester.widget<PostCard>(find.byType(PostCard).first).post;
      await tapTab(tester, 2);
      FeedService.notifyPostUpdated(post.copyWith(likeCount: 9));
      await _settle(tester);
      await tapTab(tester, 0);
      expect(
          tester.widget<PostCard>(find.byType(PostCard).first).post.likeCount, 9);
    });

    testWidgets('music keeps its content while it checks again',
        (tester) async {
      final fake = api();
      await http.runWithClient(() async {
        await open(tester, fake);
        await tapTab(tester, 2);
        await _settle(tester);
        final before = fake.playlistRequests;
        await tapTab(tester, 0);
        await tester.tap(tabs.at(2));
        for (var i = 0; i < 20; i++) {
          await tester.pump(const Duration(milliseconds: 16));
          expect(find.text('Loading playlists...'), findsNothing);
        }
        expect(before, greaterThan(0));
        expect(fake.playlistRequests, greaterThan(before));
      }, () => fake.client);
    });

    testWidgets('a videos detector hears that its tab was hidden',
        (tester) async {
      final seen = <double>[];
      Widget page(bool active) => MaterialApp(
            home: CustomScrollView(slivers: [
              ProfileTabSliver(
                active: active,
                pinnedExtent: 100,
                sliver: SliverToBoxAdapter(
                  child: VisibilityDetector(
                    key: const ValueKey('video'),
                    onVisibilityChanged: (info) =>
                        seen.add(info.visibleFraction),
                    child: const SizedBox(height: 100),
                  ),
                ),
              ),
            ]),
          );
      await tester.pumpWidget(page(true));
      await tester.pump();
      await tester.pumpWidget(page(false));
      await tester.pump();
      await tester.pump();
      expect(seen, [1, 0]);
      await tester.pumpWidget(page(true));
      await tester.pump();
      await tester.pump();
      expect(seen, [1, 0, 1]);
    });

    testWidgets('a box above that grows late does not move the screen',
        (tester) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      Widget page(double height) => MaterialApp(
            home: CustomScrollView(controller: controller, slivers: [
              AnchoredSliverToBoxAdapter(child: SizedBox(height: height)),
              SliverList.builder(
                itemCount: 60,
                itemBuilder: (_, i) => SizedBox(height: 50, child: Text('row $i')),
              ),
            ]),
          );
      await tester.pumpWidget(page(200));
      controller.jumpTo(700);
      await tester.pump();
      final before = tester.getTopLeft(find.text('row 12')).dy;
      await tester.pumpWidget(page(346));
      expect(tester.getTopLeft(find.text('row 12')).dy, before);
      expect(controller.offset, 846);
      controller.jumpTo(0);
      await tester.pump();
      await tester.pumpWidget(page(200));
      expect(controller.offset, 0);
    });
  });

  testWidgets('private account text is readable in dark mode', (tester) async {
    await _pumpProfile(
      tester,
      _FakePostsApi(),
      userFields: {'isPrivate': true},
      theme: ThemeData.dark(),
    );
    final title = tester.widget<Text>(find.text('This account is private'));
    expect(title.style!.color!.computeLuminance(), greaterThan(0.6));
  });

  testWidgets('badge animations hold still while scrolling', (tester) async {
    await _pumpProfile(
      tester,
      _FakePostsApi(),
      userFields: {
        'achievements': ['stars_catcher'],
      },
    );
    bool animating() => tester
        .widgetList<AnimatedBuilder>(find.descendant(
          of: find.byType(ProfileAchievementPillGroup),
          matching: find.byType(AnimatedBuilder),
        ))
        .map((builder) => builder.animation)
        .whereType<AnimationController>()
        .first
        .isAnimating;
    expect(animating(), isTrue);

    final gesture =
        await tester.startGesture(tester.getCenter(find.byType(CustomScrollView).first));
    await gesture.moveBy(const Offset(0, -30));
    await gesture.moveBy(const Offset(0, -10));
    await tester.pump();
    expect(animating(), isFalse);

    await gesture.up();
    await _settle(tester);
    expect(animating(), isTrue);
  });
}
