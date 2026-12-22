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
import 'package:katsklub_flutter/widgets/profile_effect_widget.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:visibility_detector/visibility_detector.dart';

/// Fake of `/api/users/alice/posts`; every other endpoint answers 404.
class _FakePostsApi {
  bool failing = false;
  int total = 5;
  Set<int> reels = {};
  final List<int> requestedOffsets = [];

  late final http.Client client = MockClient((request) async {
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
