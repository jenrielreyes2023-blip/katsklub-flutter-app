import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:katsklub_flutter/models/user.dart';
import 'package:katsklub_flutter/providers/theme_provider.dart';
import 'package:katsklub_flutter/screens/home_screen.dart';
import 'package:katsklub_flutter/screens/user_relations_screen.dart';
import 'package:katsklub_flutter/services/auth_service.dart';
import 'package:katsklub_flutter/services/feed_service.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:visibility_detector/visibility_detector.dart';

const _me = {'id': '1', 'username': 'alice', 'fullName': 'Alice'};

Map<String, dynamic> _user(
  String name, {
  bool following = false,
  bool requested = false,
}) =>
    {
      'id': name,
      'username': name,
      'fullName': name.toUpperCase(),
      'isFollowing': following,
      'isRequested': requested,
    };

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

  testWidgets('followed people leave the suggestions on Home', (tester) async {
    tester.view.physicalSize = const Size(900, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final client = MockClient((request) async {
      final path = request.url.path;
      http.Response ok(Object body) => http.Response(jsonEncode(body), 200);
      if (path.endsWith('/users/suggestions')) {
        return ok({
          'users': [
            for (final n in ['ben', 'cat', 'dan', 'eve', 'fay']) _user(n)
          ],
        });
      }
      if (path.endsWith('/users/ben/follow') ||
          path.endsWith('/users/cat/follow')) {
        final name = path.split('/').reversed.elementAt(1);
        return ok({'ok': true, 'user': _user(name, following: true)});
      }
      if (path.endsWith('/users/dan/follow')) {
        return ok({'ok': true, 'user': _user('dan', requested: true)});
      }
      if (path.endsWith('/follow')) return http.Response('{}', 500);
      if (path.contains('/posts') || path.contains('/feed')) {
        return ok({'ok': true, 'posts': [], 'hasMore': false});
      }
      return http.Response('{}', 404);
    });

    Future<void> settle() async {
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    Widget home() => ChangeNotifierProvider<ThemeProvider>(
          create: (_) => ThemeProvider(),
          child: ScreenUtilInit(
            designSize: const Size(900, 1600),
            child: MaterialApp(
              home: Scaffold(
                body: HomeScreen(
                  user: User.fromJson(_me),
                  refreshToken: 0,
                  onLogout: () async {},
                ),
              ),
            ),
          ),
        );

    await http.runWithClient(() async {
      await tester.pumpWidget(home());
      await settle();
      expect(find.text('Suggested for you'), findsOneWidget);

      Finder followButton(String name) => find.descendant(
            of: find.byKey(ValueKey<String>(name)),
            matching: find.text('Follow'),
          );

      // From the rail.
      await tester.tap(followButton('ben'));
      await settle();
      expect(find.text('BEN'), findsNothing);
      expect(find.text('CAT'), findsOneWidget);

      // From somewhere else, like the profile.
      await FeedService().followUser('cat');
      await settle();
      expect(find.text('CAT'), findsNothing);

      // A private account: only requested.
      await tester.tap(followButton('dan'));
      await settle();
      expect(find.text('DAN'), findsNothing);
      expect(find.text('Follow request sent.'), findsOneWidget);

      // A failed follow keeps the card.
      await tester.tap(followButton('eve'));
      await settle();
      expect(find.text('EVE'), findsOneWidget);
      expect(followButton('eve'), findsOneWidget);

      // Removed with the X, and still gone after a restart.
      await tester.tap(
        find.descendant(
          of: find.byKey(const ValueKey<String>('eve')),
          matching: find.byIcon(Icons.close_rounded),
        ),
      );
      await settle();
      expect(find.text('EVE'), findsNothing);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(home());
      await settle();
      expect(find.text('FAY'), findsOneWidget);
      expect(find.text('EVE'), findsNothing);

      await tester.tap(find.text('See all'));
      await settle();
      expect(find.byType(UserRelationsScreen), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 12));
    }, () => client);
  });
}
