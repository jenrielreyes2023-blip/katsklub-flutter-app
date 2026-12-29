import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:katsklub_flutter/models/task_status.dart';
import 'package:katsklub_flutter/models/user.dart';
import 'package:katsklub_flutter/screens/tasks_screen.dart';
import 'package:katsklub_flutter/services/task_service.dart';
import 'package:katsklub_flutter/widgets/profile/profile_achievements.dart';
import 'package:katsklub_flutter/widgets/tasks/task_page_parts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:visibility_detector/visibility_detector.dart';

// Made by the real server code; the end times are moved to after today
Map<String, dynamic> _badges(Duration left) {
  final data = jsonDecode(File('test/fixtures/badges.json').readAsStringSync())
      as Map<String, dynamic>;
  for (final badge in data['badges'] as List) {
    if ((badge as Map)['expiresAt'] != null) {
      badge['expiresAt'] = DateTime.now().add(left).toUtc().toIso8601String();
    }
  }
  return data;
}

final _user = User.fromJson(const {'id': '7', 'username': 'mika'});

void main() {
  final original = loadAchievementPill;
  final urls = <String>{};

  setUp(() {
    VisibilityDetectorController.instance.updateInterval = Duration.zero;
    SharedPreferences.setMockInitialValues({'katsklub_auth_token': 'token'});
    TaskService.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => '/tmp',
    );
    urls.clear();
    loadAchievementPill = (url) async {
      urls.add(url);
      return File('test/fixtures/pill_46x25ms.webp').readAsBytesSync();
    };
  });
  tearDown(() => loadAchievementPill = original);

  Widget app(Widget home, {double scale = 1}) => ScreenUtilInit(
        designSize: const Size(393, 852),
        child: MaterialApp(
          theme: ThemeData(fontFamily: 'SF Pro Rounded'),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(scale)),
            child: child!,
          ),
          home: home,
        ),
      );

  void phone(WidgetTester tester, Size size) {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 60));
    }
  }

  TaskService service(
    http.Response Function() badges, [
    List<String>? asked,
  ]) =>
      TaskService(
        client: MockClient((request) async {
          asked?.add(request.url.path);
          if (request.url.path == '/api/badges') return badges();
          return http.Response(
            jsonEncode({
              'ok': true,
              'status': jsonDecode(
                File('test/fixtures/task_status.json').readAsStringSync(),
              ),
            }),
            200,
          );
        }),
      );

  testWidgets('the tab shows progress, time left and the pictures',
      (tester) async {
    phone(tester, const Size(393, 3200));
    final asked = <String>[];
    await tester.pumpWidget(
      app(
        TasksScreen(
          user: _user,
          service: service(
            () => http.Response(
              jsonEncode(_badges(const Duration(hours: 5, minutes: 30))),
              200,
            ),
            asked,
          ),
        ),
      ),
    );
    await settle(tester);
    expect(asked, ['/api/tasks']); // not counted before someone looks

    await tester.tap(find.text('Badges'));
    await settle(tester);
    expect(find.byType(EarnedBadge), findsNWidgets(14));
    expect(find.text('Stays 1 week on your profile'), findsOneWidget);
    expect(find.text('Stays 1 day on your profile'), findsOneWidget);
    expect(find.text('12,500 / 50,000 coins'), findsOneWidget);
    expect(find.text('4,300 / 10,000'), findsOneWidget);
    expect(find.text('On your profile, 5h 29m left'), findsNWidgets(2));
    expect(find.widgetWithText(TaskButton, 'Go'), findsNWidgets(12));
    expect(
      urls,
      contains(
        'https://pub-fd1ebd25ee774b489fc5e915acd642a5.r2.dev/badges/ach_owl.webp',
      ),
    );
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a badge that ran out can be earned again', (tester) async {
    phone(tester, const Size(393, 3200));
    await tester.pumpWidget(
      app(
        TasksScreen(
          user: _user,
          initialTab: TasksScreen.badgesTab,
          service: service(
            () => http.Response(
              jsonEncode(_badges(const Duration(minutes: -1))),
              200,
            ),
          ),
        ),
      ),
    );
    await settle(tester);
    expect(find.textContaining('left'), findsNothing);
    expect(find.widgetWithText(TaskButton, 'Go'), findsNWidgets(14));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('an older server or no connection shows a way to try again',
      (tester) async {
    phone(tester, const Size(393, 852));
    var ok = false;
    await tester.pumpWidget(
      app(
        TasksScreen(
          user: _user,
          initialTab: TasksScreen.badgesTab,
          service: service(
            () => ok
                ? http.Response(
                    jsonEncode(_badges(const Duration(days: 6))),
                    200,
                  )
                : http.Response('Cannot GET /api/badges', 404),
          ),
        ),
      ),
    );
    await settle(tester);
    ok = true;
    await tester.tap(find.text('Try again'));
    await settle(tester);
    expect(find.text('Stays 1 week on your profile'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  for (final size in const [Size(320, 568), Size(480, 1000)]) {
    testWidgets('fits a $size phone with big text', (tester) async {
      phone(tester, size);
      await tester.pumpWidget(
        app(
          TasksScreen(
            user: _user,
            initialTab: TasksScreen.badgesTab,
            service: service(
              () => http.Response(
                jsonEncode(_badges(const Duration(days: 6, hours: 23))),
                200,
              ),
            ),
          ),
          scale: 1.5,
        ),
      );
      await settle(tester);
      await tester.drag(find.byType(ListView).last, const Offset(0, -900));
      await settle(tester);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }

  test('the profile knows earned badges, also ones made later', () {
    expect(
      resolveProfileAchievements([
        'striker',
        'ach_owl',
        'ACH_OWL',
        'ach_future_one',
        "{id: daily_streak_7, name: 7-Day Streak Master}",
        'ach_../x',
        'unknown',
      ]),
      ['striker', 'ach_owl', 'ach_future_one'],
    );
  });

  testWidgets('the profile draws given and earned badges together',
      (tester) async {
    phone(tester, const Size(393, 852));
    await tester.pumpWidget(
      app(
        const Scaffold(
          body: ProfileAchievementPillGroup(
            achievementKeys: ['richie_rich', 'ach_owl', 'ach_uno'],
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('Richie Rich'), findsOneWidget);
    expect(find.byType(EarnedBadge), findsNWidgets(2));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  test('time left', () {
    final goal = BadgeGoal.fromJson({
      'key': 'ach_owl',
      'expiresAt': '2026-12-30T08:00:00.000Z',
    });
    expect(
      goal.timeLeft(DateTime.utc(2026, 12, 30, 7)),
      const Duration(hours: 1),
    );
    expect(goal.timeLeft(DateTime.utc(2026, 12, 30, 8)), isNull);
  });
}
