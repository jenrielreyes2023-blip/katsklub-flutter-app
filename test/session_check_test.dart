import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:katsklub_flutter/models/user.dart';
import 'package:katsklub_flutter/screens/user_relations_screen.dart';
import 'package:katsklub_flutter/services/auth_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('opening the app with a saved login', () {
    Future<(User?, String?)> open(MockClientHandler answerMe) async {
      SharedPreferences.setMockInitialValues({
        'katsklub_auth_token': 'token',
        'katsklub_user': jsonEncode({'id': '1', 'username': 'me'}),
      });
      final auth = AuthService(
        client: MockClient((request) async => request.url.path == '/api/me'
            ? await answerMe(request)
            : http.Response('{}', 200)),
      );
      final user = await auth.getCurrentUser();
      final prefs = await SharedPreferences.getInstance();
      return (user, prefs.getString('katsklub_auth_token'));
    }

    final cases = <String, MockClientHandler>{
      'no internet': (_) async => throw const SocketException('offline'),
      'server restarting': (_) async => http.Response('Bad gateway', 502),
      'server trouble': (_) async => http.Response('{}', 503),
      'wifi login page': (_) async => http.Response('<html></html>', 200),
    };
    cases.forEach((name, answer) {
      test('$name: stays logged in', () async {
        final (user, token) = await open(answer);
        expect(user?.username, 'me');
        expect(token, 'token');
      });
    });

    test('a connection that never answers does not block the app', () async {
      final (user, token) = await open((_) => Completer<http.Response>().future);
      expect(user?.username, 'me');
      expect(token, 'token');
    }, timeout: const Timeout(Duration(seconds: 15)));

    test('online: uses the fresh profile', () async {
      final (user, _) = await open((_) async => http.Response(
          jsonEncode({
            'user': {'id': '1', 'username': 'me', 'bio': 'fresh'}
          }),
          200));
      expect(user?.bio, 'fresh');
    });

    test('login refused by the server: logged out', () async {
      final (user, token) = await open((_) async => http.Response('{}', 401));
      expect(user, isNull);
      expect(token, isNull);
    });
  });

  testWidgets('followers list of a locked private account says so',
      (tester) async {
    await tester.pumpWidget(ScreenUtilInit(
      designSize: const Size(360, 690),
      child: MaterialApp(
        home: UserRelationsScreen(
          username: 'alice',
          isOwnProfile: false,
          showListFollowers: true,
          showListFollowing: true,
          isLocked: true,
          currentUser: User.fromJson({'id': '1', 'username': 'me'}),
          initialTabIndex: 0,
        ),
      ),
    ));
    await tester.pump(const Duration(milliseconds: 100));
    expect(
      find.text(
          'This account is private. Follow them to see their followers list.'),
      findsOneWidget,
    );
  });
}
