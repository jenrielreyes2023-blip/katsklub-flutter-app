import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:katsklub_flutter/screens/admin_dashboard_screen.dart';
import 'package:katsklub_flutter/services/zego_voice_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final oldSign = 'a1' * 32;
  final newSign = 'b2' * 32;
  late List<({String method, Map args})> audio;
  late List<({String action, Map body})> posts;
  late int loginError; // what Zego answers; 0 means it accepts the key
  late Map<String, dynamic> status;
  String? secretError; // why the server does not take a ServerSecret

  final api = MockClient((request) async {
    final path = request.url.path;
    if (path.endsWith('/zego-config.json')) {
      return http.Response(jsonEncode({'appId': 111, 'appSign': oldSign}), 200);
    }
    if (path.contains('/api/admin/zego/')) {
      if (request.method == 'POST') {
        final action = path.split('/admin/zego/').last;
        final body = jsonDecode(request.body) as Map;
        posts.add((action: action, body: body));
        if (action == 'tokens' && secretError != null) {
          return http.Response(jsonEncode({'ok': false, 'error': secretError}), 400);
        }
        if (action.startsWith('tokens')) {
          status = {
            ...status,
            'tokens': {
              'appId': body['appId'] ?? status['tokens']['appId'],
              'enabled': body['enabled'] ?? false,
            },
          };
          return http.Response(jsonEncode(status), 200);
        }
        status = {
          ...status,
          'appId': status['appId'] == 111 ? 222 : 111,
          'previous': {'appId': status['appId']},
        };
      }
      return http.Response(jsonEncode(status), 200);
    }
    return http.Response('{}', 404);
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    audio = [];
    posts = [];
    loginError = 0;
    secretError = null;
    status = {
      'ok': true, 'configured': true, 'appId': 111, 'appSignConfigured': true, 'previous': null,
      'tokens': null,
    };
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      const MethodChannel('plugins.zego.im/zego_express_engine'),
      (call) async {
        audio.add((method: call.method, args: call.arguments as Map? ?? {}));
        return switch (call.method) {
          'loginRoom' => {'errorCode': loginError, 'extendedData': '{}'},
          'logoutRoom' => {'errorCode': 0, 'extendedData': '{}'},
          _ => null,
        };
      },
    );
    messenger.setMockMethodCallHandler(
      const MethodChannel('plugins.zego.im/zego_express_event_handler'),
      (_) async => null,
    );
  });

  String testedKey() => audio.lastWhere((c) => c.method == 'createEngineWithProfile').args.toString();

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> tap(WidgetTester tester, String label) async {
    await settle(tester); // typing scrolls to the field
    final button = find.text(label);
    await tester.ensureVisible(button);
    await tester.pump();
    await tester.tap(button);
    await settle(tester);
  }

  void onServicesTab(String name, Future<void> Function(WidgetTester) body,
      {bool dark = false, Map<String, dynamic>? project}) {
    testWidgets(name, (tester) => http.runWithClient(() async {
          status['tokens'] = project;
          tester.view.physicalSize = const Size(1200, 2600);
          tester.view.devicePixelRatio = 2;
          addTearDown(tester.view.reset);
          await tester.pumpWidget(MaterialApp(
            theme: dark ? ThemeData.dark() : ThemeData.light(),
            home: const AdminDashboardScreen(sessionCookie: null, authToken: 'test'),
          ));
          await settle(tester);
          final tab = find.widgetWithText(Tab, 'Services');
          await tester.ensureVisible(tab);
          await tester.tap(tab);
          await settle(tester);
          await body(tester);
          await tester.pumpWidget(const SizedBox());
          await tester.pump(const Duration(seconds: 10));
        }, () => api));
  }

  Future<void> enter(WidgetTester tester, String appId, String appSign) async {
    await tap(tester, 'For old app versions');
    await tester.enterText(find.widgetWithText(TextField, 'AppID'), appId);
    await tester.enterText(find.widgetWithText(TextField, 'AppSign'), appSign);
    await tester.pump();
  }

  onServicesTab('a mistyped AppSign goes nowhere', (tester) async {
    await enter(tester, '222', newSign.substring(1));
    await tap(tester, 'Save');
    expect(find.textContaining('64 characters'), findsOneWidget);
    expect(audio, isEmpty);
    expect(posts, isEmpty);
  });

  onServicesTab('a key Zego refuses is not saved', (tester) async {
    loginError = 1001005;
    await enter(tester, '222', newSign);
    await tap(tester, 'Save');
    expect(testedKey(), allOf(contains('222'), contains(newSign)));
    expect(find.textContaining('Zego refused'), findsOneWidget);
    expect(find.text('Replace the Zego key?'), findsNothing);
    expect(posts, isEmpty);
    expect(audio.last.method, 'destroyEngine'); // the next room starts with the real key
  });

  onServicesTab('without a connection nothing is saved either', (tester) async {
    loginError = 1002031;
    await enter(tester, '222', newSign);
    await tap(tester, 'Save');
    expect(find.textContaining('Could not connect to Zego'), findsOneWidget);
    expect(posts, isEmpty);
  });

  onServicesTab('an accepted key is saved only after confirming, and can be undone', (tester) async {
    expect(find.textContaining('Restore previous key'), findsNothing);
    await enter(tester, '222', newSign);
    await tap(tester, 'Save');
    expect(find.text('Replace the Zego key?'), findsOneWidget);
    await tap(tester, 'Cancel');
    expect(posts, isEmpty);

    await tap(tester, 'Save');
    await tap(tester, 'Confirm');
    expect(posts.single.action, 'config');
    expect(posts.single.body, {'appId': 222, 'appSign': newSign});
    expect(find.text(newSign), findsNothing); // cleared from the field

    await tap(tester, 'Restore previous key (AppID 111)');
    expect(posts, hasLength(1));
    await tap(tester, 'Confirm');
    expect(posts.last.action, 'restore');
    expect(find.text('Restore previous key (AppID 222)'), findsOneWidget);
  });

  onServicesTab('Test tries the current key with Zego', (tester) async {
    await tap(tester, 'For old app versions');
    await tap(tester, 'Test');
    expect(testedKey(), allOf(contains('111'), contains(oldSign)));
    expect(find.text('Zego accepts the current key.'), findsOneWidget);
    expect(posts, isEmpty);
  });

  onServicesTab('a new project is saved privately, then turned on and off', (tester) async {
    Future<void> enterProject(String secret) async {
      await tester.enterText(find.widgetWithText(TextField, 'New AppID'), '333');
      await tester.enterText(find.widgetWithText(TextField, 'ServerSecret'), secret);
      await tap(tester, 'Check and save');
    }

    expect(find.byType(SwitchListTile), findsNothing);
    await enterProject(newSign);
    expect(find.textContaining('That is the AppSign'), findsOneWidget);
    expect(posts, isEmpty);

    final secret = 's3' * 16;
    secretError = 'Zego refused this ServerSecret.';
    await enterProject(secret);
    await tester.pump(const Duration(seconds: 5));
    await settle(tester);
    expect(find.text(secretError!), findsOneWidget);
    expect(find.byType(SwitchListTile), findsNothing);

    secretError = null;
    await tap(tester, 'Check and save');
    expect(posts.last.action, 'tokens');
    expect(posts.last.body, {'appId': 333, 'serverSecret': secret});
    expect(find.text(secret), findsNothing); // cleared from the field
    expect(find.text('Saved, not in use'), findsOneWidget);
    expect(find.text('AppID 111'), findsOneWidget); // old app versions are on another project

    await tap(tester, 'Use for voice rooms');
    expect(find.textContaining('will not hear each other'), findsOneWidget);
    await tap(tester, 'Cancel');
    expect(posts, hasLength(2));
    await tap(tester, 'Use for voice rooms');
    await tap(tester, 'Confirm');
    expect(posts.last.action, 'tokens/enabled');
    expect(posts.last.body, {'enabled': true});
    expect(find.text('In use'), findsOneWidget);
    await tap(tester, 'Use for voice rooms');
    await tap(tester, 'Confirm');
    expect(posts.last.body, {'enabled': false});
    expect(posts.any((p) => p.action == 'config'), isFalse); // the public key is left alone
  });

  onServicesTab('with one project everywhere, only its status shows', (tester) async {
    expect(find.text('Same AppID as above. Nothing to do here.'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    await tap(tester, 'Use for voice rooms');
    expect(find.text('Use this Zego project?'), findsOneWidget);
    expect(find.textContaining('will not hear each other'), findsNothing);
    await tap(tester, 'Cancel');
    await tap(tester, 'Change project');
    expect(find.byType(TextField), findsNWidgets(2));
  }, project: {'appId': 111, 'enabled': false});

  onServicesTab('typed text can be read when the app is dark', (tester) async {
    final field = find.widgetWithText(TextField, 'New AppID');
    await tester.enterText(field, '333');
    await settle(tester);
    double darkness(Color? color) => 1 - color!.computeLuminance();
    final typed = tester.widget<EditableText>(find.descendant(of: field, matching: find.byType(EditableText)));
    expect(darkness(typed.style.color), greaterThan(0.8));
    final label = tester.renderObject<RenderParagraph>(find.text('ServerSecret'));
    expect(darkness(label.text.style?.color), greaterThan(0.6));
    await enter(tester, '222', newSign);
    await tap(tester, 'Save');
    final dialog = tester.element(find.text('Replace the Zego key?'));
    expect(Theme.of(dialog).brightness, Brightness.light);
  }, dark: true);

  testWidgets('a key is not tested while in a room, which would cut its audio', (tester) async {
    await http.runWithClient(() async {
      final zego = ZegoVoiceService();
      expect(await zego.joinRoom(voiceRoomId: 7, roomId: 'r', userId: '1', userName: 'me'), isTrue);
      audio.clear();
      expect(await zego.testCredentials(), 'Leave the voice room first.');
      expect(audio, isEmpty);
      await zego.leaveRoom();
      expect(await zego.testCredentials(), isNull);
      // and a room can be joined again afterwards, with a fresh engine
      audio.clear();
      expect(await zego.joinRoom(voiceRoomId: 7, roomId: 'r', userId: '1', userName: 'me'), isTrue);
      expect(testedKey(), contains(oldSign));
      await zego.leaveRoom();
    }, () => api);
  });
}
