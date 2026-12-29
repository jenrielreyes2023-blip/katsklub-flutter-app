import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:katsklub_flutter/models/levels.dart';
import 'package:katsklub_flutter/models/task_status.dart';
import 'package:katsklub_flutter/models/user.dart';
import 'package:katsklub_flutter/models/voice_room.dart';
import 'package:katsklub_flutter/screens/levels_screen.dart';
import 'package:katsklub_flutter/screens/tasks_screen.dart';
import 'package:katsklub_flutter/services/task_service.dart';
import 'package:katsklub_flutter/widgets/tasks/embedded_images.dart';
import 'package:katsklub_flutter/widgets/tasks/level_badges.dart';
import 'package:katsklub_flutter/widgets/tasks/task_page_parts.dart';
import 'package:shared_preferences/shared_preferences.dart';

// Made by the real server code
Map<String, dynamic> _status() => jsonDecode(
      File('test/fixtures/task_status.json').readAsStringSync(),
    ) as Map<String, dynamic>;

final _user = User.fromJson(const {
  'id': '7',
  'username': 'mika',
  'fullName': 'Mika Santos',
  'charmPoints': 4645,
  'exp': 860,
});

Widget _app(Widget home, {Brightness brightness = Brightness.light}) =>
    ScreenUtilInit(
      designSize: const Size(393, 852),
      child: MaterialApp(
        theme: ThemeData(brightness: brightness, fontFamily: 'SF Pro Rounded'),
        home: home,
      ),
    );

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({'katsklub_auth_token': 'token'});
    TaskService.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => '/tmp',
    );
  });

  void phone(WidgetTester tester, [Size size = const Size(393, 852)]) {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  http.Response json(Object body, [int code = 200]) =>
      http.Response(jsonEncode(body), code);

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 60));
    }
  }

  group('levels', () {
    test('Charm levels 1 to 20 stay as they were', () {
      const old = {
        0: 1, 99: 1, 100: 2, 299: 2, 300: 3, 999: 4, 1000: 5, 3499: 6, //
        4645: 7, 7999: 8, 10999: 9, 11000: 10, 14999: 10, 15000: 11,
        99999: 19, 100000: 20, 129999: 20,
      };
      old.forEach((charm, level) => expect(charmLevelFor(charm), level));
    });

    test('Charm goes on to level 30', () {
      expect(charmLevelStarts, hasLength(30));
      expect(charmLevelFor(130000), 21);
      expect(charmLevelFor(479333), 26);
      expect(charmLevelFor(1200000), 30);
      expect(charmLevelFor(99999999), 30);
      expect(charmBadgeImages, hasLength(10));
    });

    test('nobody has a fixed level any more', () {
      final user = User.fromJson(
        const {'id': '2', 'username': 'jayriel', 'charmPoints': 479333},
      );
      expect(user.charmLevel, 26);
    });

    test('a room event without points still shows its level', () {
      VoiceRoomUser user(Map<String, dynamic> json) =>
          VoiceRoomUser.fromJson({'id': 9, 'username': 'x', ...json});
      expect(user({'charmLevel': 12}).charmLevel, 12);
      expect(user({'charmLevel': 20, 'charmPoints': 479333}).charmLevel, 26);
      expect(user({}).charmLevel, 1);
    });

    test('Active levels', () {
      expect(activeLevelStarts, hasLength(50));
      expect(activeLevelFor(0), 1);
      expect(activeLevelFor(49), 1);
      expect(activeLevelFor(50), 2);
      expect(activeLevelFor(860), 6);
      expect(activeLevelFor(61250), 50);
      final progress = LevelProgress(activeLevelStarts, 860);
      expect(progress.missing, 190);
      expect(progress.fraction, closeTo(110 / 300, 0.001));
      expect(LevelProgress(activeLevelStarts, 999999).isMax, isTrue);
    });

    test('EXP survives a copy of the user', () {
      expect(_user.copyWith(charmPoints: 1).exp, 860);
    });
  });

  testWidgets('shows what the server says and claims once', (tester) async {
    phone(tester);
    final status = _status();
    final claims = <Map<String, dynamic>>[];
    final service = TaskService(
      client: MockClient((request) async {
        expect(request.headers['Authorization'], 'Bearer token');
        if (request.method == 'POST') {
          claims.add(jsonDecode(request.body) as Map<String, dynamic>);
          await Future<void>.delayed(const Duration(milliseconds: 200));
          final next = _status();
          for (final task in next['daily'] as List) {
            if ((task as Map)['key'] == 'task:voice_room') {
              task['state'] = 'done';
            }
          }
          next['points'] = 65;
          return json({
            'ok': true,
            'reward': {'coins': 5, 'exp': 20, 'points': 20},
            'status': next,
          });
        }
        return json({'ok': true, 'status': status});
      }),
    );
    await tester.pumpWidget(_app(TasksScreen(user: _user, service: service)));
    await settle(tester);

    expect(find.text('45 / 100'), findsOneWidget);
    expect(find.text('Opened'), findsOneWidget);
    expect(find.text('Open'), findsOneWidget);
    // Claimable first
    final claim = find.widgetWithText(TaskButton, 'Claim');
    expect(claim, findsOneWidget);
    expect(
      tester.getTopLeft(claim).dy,
      lessThan(tester.getTopLeft(find.widgetWithText(TaskButton, 'Go').first).dy),
    );

    await tester.tap(claim);
    await tester.pump(const Duration(milliseconds: 20));
    await tester.tap(find.byType(TaskButton).first); // impatient
    await tester.tap(find.text('Open'));
    await settle(tester);
    expect(claims, [
      {'kind': 'daily', 'key': 'task:voice_room'},
    ]);
    expect(find.text('+5 coins   +20 EXP'), findsOneWidget);
    expect(find.text('65 / 100'), findsOneWidget);
    expect(find.widgetWithText(TaskButton, 'Claim'), findsNothing);

    await tester.pump(const Duration(seconds: 3));
    await tester.tap(find.text('Open'));
    await settle(tester);
    expect(claims.last, {'kind': 'daily', 'key': 'chest:40'});
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a refused claim says why and reloads', (tester) async {
    phone(tester);
    var loads = 0;
    final service = TaskService(
      client: MockClient((request) async {
        if (request.method == 'POST') {
          return json({'ok': false, 'error': 'This task is not finished yet'}, 400);
        }
        loads++;
        return json({'ok': true, 'status': _status()});
      }),
    );
    await tester.pumpWidget(_app(TasksScreen(user: _user, service: service)));
    await settle(tester);
    await tester.tap(find.widgetWithText(TaskButton, 'Claim'));
    await settle(tester);
    expect(find.text('This task is not finished yet'), findsOneWidget);
    expect(loads, 2);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('no connection shows a way to try again', (tester) async {
    phone(tester);
    var online = false;
    final service = TaskService(
      client: MockClient((_) async {
        if (!online) throw const SocketException('offline');
        return json({'ok': true, 'status': _status()});
      }),
    );
    await tester.pumpWidget(_app(TasksScreen(user: _user, service: service)));
    await settle(tester);
    expect(find.text('No connection. Please try again'), findsWidgets);
    online = true;
    await tester.tap(find.text('Try again').first);
    await settle(tester);
    expect(find.text('Activeness today'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a task from a newer server has no Go button', (tester) async {
    phone(tester);
    final status = _status();
    status['daily'] = [
      {
        'key': 'task:new',
        'title': 'Something new',
        'description': 'Later',
        'target': 1,
        'progress': 0,
        'coins': 1,
        'go': 'moon',
        'state': 'open',
      },
    ];
    final service = TaskService(
      client: MockClient((_) async => json({'ok': true, 'status': status})),
    );
    await tester.pumpWidget(_app(TasksScreen(user: _user, service: service)));
    await settle(tester);
    expect(find.text('Something new'), findsOneWidget);
    expect(find.byType(TaskButton), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  test('the tasks of the last account do not come back', () async {
    late TaskService service;
    service = TaskService(
      client: MockClient((_) async {
        TaskService.clear(); // another account signs in meanwhile
        return json({'ok': true, 'status': _status()});
      }),
    );
    await service.load();
    expect(TaskService.statusNotifier.value, isNull);
  });

  test('the dot is about rewards only', () {
    final status = _status();
    expect(TaskStatus.fromJson(status).hasClaim, isTrue);
    for (final list in ['daily', 'chests', 'growth']) {
      for (final item in status[list] as List) {
        (item as Map)['state'] = 'open';
      }
    }
    expect(TaskStatus.fromJson(status).hasClaim, isFalse);
  });

  for (final size in const [Size(320, 568), Size(360, 690), Size(480, 1000)]) {
    for (final scale in const [1.0, 1.5]) {
      testWidgets('fits a $size phone with text x$scale', (tester) async {
        phone(tester, size);
        final service = TaskService(
          client: MockClient(
            (_) async => json({'ok': true, 'status': _status()}),
          ),
        );
        Widget scaled(Widget child) => MediaQuery(
              data: MediaQueryData(
                size: size,
                textScaler: TextScaler.linear(scale),
              ),
              child: child,
            );
        await tester.pumpWidget(
          _app(scaled(TasksScreen(user: _user, service: service))),
        );
        await settle(tester);
        await tester.tap(find.text('Growth'));
        await settle(tester);
        await tester.pump(const Duration(milliseconds: 400));
        expect(tester.takeException(), isNull);

        final long = User.fromJson(const {
          'id': '2',
          'username': 'long',
          'fullName': 'A very long display name that does not fit',
          'charmPoints': 1100000,
          'exp': 61250,
        });
        await tester.pumpWidget(
          _app(scaled(LevelsScreen(user: long, loadUser: (_) async => long))),
        );
        await settle(tester);
        await tester.tap(find.text('Active'));
        await settle(tester);
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.text('Highest level reached'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets('Levels shows the newest numbers and no Go for others',
      (tester) async {
    phone(tester);
    final fresh = User.fromJson(const {
      'id': '7',
      'username': 'mika',
      'charmPoints': 5500,
      'exp': 900,
    });
    await tester.pumpWidget(
      _app(LevelsScreen(user: _user, loadUser: (_) async => fresh)),
    );
    await settle(tester);
    expect(find.text('5,500 Charm'), findsOneWidget);
    expect(find.byType(TaskButton), findsNothing);
    expect(find.byType(CharmBadge), findsWidgets);
  });
}
