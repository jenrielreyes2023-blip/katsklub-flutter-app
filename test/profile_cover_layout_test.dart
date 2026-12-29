import 'dart:async';
import 'dart:convert';
import 'package:katsklub_flutter/widgets/profile/klubhouse_house.dart';
import 'package:katsklub_flutter/widgets/profile/profile_achievements.dart';
import 'package:katsklub_flutter/widgets/profile/profile_hero_header.dart';
import 'package:katsklub_flutter/widgets/profile/profile_sections.dart';
import 'package:katsklub_flutter/widgets/tasks/embedded_images.dart';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:katsklub_flutter/models/levels.dart';
import 'package:katsklub_flutter/models/user.dart';
import 'package:katsklub_flutter/providers/theme_provider.dart';
import 'package:katsklub_flutter/screens/levels_screen.dart';
import 'package:katsklub_flutter/screens/profile_screen.dart';
import 'package:katsklub_flutter/services/auth_service.dart';
import 'package:katsklub_flutter/widgets/tasks/level_badges.dart';
import 'package:katsklub_flutter/widgets/user_avatar_with_frame.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:visibility_detector/visibility_detector.dart';

const _me = {'id': '1', 'username': 'alice', 'fullName': 'Alice'};
const _other = {'id': '2', 'username': 'bella', 'fullName': 'Bella'};
const _cover = {'coverUrl': 'https://example.test/cover.jpg'};

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({'katsklub_auth_token': 'token'});
    VisibilityDetectorController.instance.updateInterval = Duration.zero;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => '/tmp',
    );
    await AuthService().saveCurrentUser(User.fromJson(_me));
  });

  Future<void> pumpProfile(
    WidgetTester tester,
    Map<String, dynamic> fields,
    int refreshToken, {
    Brightness brightness = Brightness.light,
  }) async {
    await tester.pumpWidget(
      ChangeNotifierProvider<ThemeProvider>(
        create: (_) => ThemeProvider(),
        child: ScreenUtilInit(
          designSize: const Size(360, 690),
          child: MaterialApp(
            theme: ThemeData(brightness: brightness),
            home: RepaintBoundary(
              child: ProfileScreen(
                user: User.fromJson(fields),
                refreshToken: refreshToken,
              ),
            ),
          ),
        ),
      ),
    );
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  for (final (name, user) in [('own', _me), ('another', _other)]) {
    testWidgets('a cover does not move the avatar on $name profile',
        (tester) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1;
      tester.view.padding = const FakeViewPadding(top: 28);
      addTearDown(tester.view.reset);
      final client = MockClient((_) async => http.Response('{}', 404));
      await http.runWithClient(() async {
        Rect avatar() => tester.getRect(find.byType(UserAvatarWithFrame).first);
        double belowHeader() =>
            tester.getTopLeft(find.byType(CustomScrollView).first).dy +
            tester
                .renderObject<RenderSliver>(
                  find.byType(SliverPersistentHeader).first,
                )
                .geometry!
                .scrollExtent;

        await pumpProfile(tester, user, 0);
        final avatarBefore = avatar();
        final belowBefore = belowHeader();

        await pumpProfile(tester, {...user, ..._cover}, 1);
        expect(avatar(), avatarBefore);
        expect(belowHeader(), belowBefore);

        await pumpProfile(tester, user, 2);
        expect(avatar(), avatarBefore);

        // Half on the cover, and clear of the icons in the top bar.
        const coverBottom = 28 + 114 * 780 / 690;
        const photoEdge = coverBottom - 22 * 780 / 690;
        expect(avatar().center.dy, moreOrLessEquals(photoEdge, epsilon: 1));
        expect(avatar().top, greaterThanOrEqualTo(28 + 52 + 6));
        // Let the image cache's cleanup timer run out.
        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(seconds: 11));
      }, () => client);
    });
  }

  testWidgets('an open profile follows a switch to dark mode', (tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final client = MockClient((_) async => http.Response('{}', 404));
    await http.runWithClient(() async {
      // Not 0, so the only zeros are the follower counts
      final me = {..._me, 'charmPoints': 5};
      Color? color(String text) =>
          tester.widget<Text>(find.text(text).first).style?.color;

      await pumpProfile(tester, me, 0);
      final followersBefore = color('0');
      await pumpProfile(tester, me, 0, brightness: Brightness.dark);

      final dark = Theme.of(tester.element(find.byType(ProfileScreen)));
      expect(dark.brightness, Brightness.dark);
      expect(followersBefore, isNot(dark.colorScheme.onSurface));
      expect(color('0'), dark.colorScheme.onSurface);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 11));
    }, () => client);
  });

  testWidgets('tapping the Charm badge opens the levels', (tester) async {
    await pumpProfile(tester, {..._other, 'charmPoints': 479333}, 0);
    final badge = find.byType(CharmBadge).first;
    expect(tester.widget<CharmBadge>(badge).level, 7);
    await tester.tap(badge);
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 60));
    }
    expect(find.byType(LevelsScreen), findsOneWidget);
    expect(find.text('479,333 Charm'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('the Charm icon changes every three levels', (tester) async {
    final icons = <ImageProvider>[];
    for (var level = 1; level <= charmLevelStarts.length; level++) {
      await tester.pumpWidget(
        MaterialApp(
          home: Center(child: CharmBadge(level: level, height: 14)),
        ),
      );
      icons.add(tester.widget<Image>(find.byType(Image)).image);
      expect(find.text('$level'), findsNWidgets(2));
    }
    expect(icons.toSet(), hasLength(7));
    for (var i = 0; i < icons.length; i++) {
      expect(icons[i], same(icons[i ~/ 3 * 3]), reason: 'level ${i + 1}');
    }
  });

  testWidgets('the longest Charm fits next to a long name on a small phone',
      (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await pumpProfile(
      tester,
      {
        ..._other,
        'fullName': 'Maria Cristina Dela Cruz Santos',
        'isVerified': true,
        'charmPoints': 999999999,
      },
      0,
    );
    expect(tester.takeException(), isNull);
    expect(find.text('999999999'), findsOneWidget);
    expect(tester.getRect(find.byType(CharmPill)).right, lessThan(320));
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 11));
  });

  testWidgets('a Klubhouse that loads late moves nothing on the profile',
      (tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final answer = Completer<http.Response>();
    final client = MockClient(
      (request) => request.url.path.contains('/api/voice-rooms/user/')
          ? answer.future
          : Future.value(http.Response('{}', 404)),
    );
    await http.runWithClient(() async {
      await pumpProfile(
        tester,
        {
          ..._other,
          'gender': 'Female',
          'achievements': ['stars_catcher', 'soulmate', 'richie_rich'],
        },
        0,
      );
      List<Rect> places() => [
            tester.getRect(find.byType(ProfileAvatar)),
            tester.getRect(find.byType(ProfileAchievementPillGroup)),
            tester.getRect(find.byType(ProfileTabBar, skipOffstage: false)),
          ];
      final before = places();
      expect(find.byType(KlubhouseHouse), findsNothing);

      answer.complete(
        http.Response(
          jsonEncode({
            'ok': true,
            'hasRoom': true,
            'room': {'id': 3, 'title': 'Tambayan'},
          }),
          200,
        ),
      );
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      final house = tester.getRect(find.byType(KlubhouseHouse));
      expect(places(), before);
      expect(find.byType(KlubhouseHouse).hitTestable(), findsOneWidget);
      expect(house.top, greaterThan(before[0].bottom - 5));
      expect(house.center.dx, closeTo(before[0].center.dx, 1));
      expect(house.bottom, lessThanOrEqualTo(before[1].top + 5));
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 11));
    }, () => client);
  });

  test('the house colour follows the gender, but not a hidden one', () {
    MemoryImage house(String? gender, {bool show = true}) =>
        KlubhouseHouse.imageFor(
          User.fromJson({..._me, 'gender': gender, 'profileShowGender': show}),
        );
    expect(house('Male'), same(klubhouseImages[0]));
    expect(house('Female'), same(klubhouseImages[1]));
    for (final other in ['Non-binary', 'Prefer not to say', '', null]) {
      expect(house(other), same(klubhouseImages[2]));
    }
    expect(house('Male', show: false), same(klubhouseImages[2]));
  });
}
