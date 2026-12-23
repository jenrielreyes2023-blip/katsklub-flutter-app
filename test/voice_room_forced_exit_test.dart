import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:katsklub_flutter/models/user.dart';
import 'package:katsklub_flutter/models/voice_room.dart';
import 'package:katsklub_flutter/providers/theme_provider.dart';
import 'package:katsklub_flutter/screens/voice_room/voice_room_screen.dart';
import 'package:katsklub_flutter/services/feed_service.dart';
import 'package:katsklub_flutter/services/voice_room_controller.dart';
import 'package:katsklub_flutter/utils/update_checker.dart';
import 'package:katsklub_flutter/widgets/voice_room_mini_overlay.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:socket_io_client/socket_io_client.dart' as io;

/// Stands in for the server connection: records what the app sends and lets a
/// test deliver server events.
class _FakeSocket implements io.Socket {
  final Map<String, List<Function>> _handlers = {};
  final List<({String event, Map data})> sent = [];

  @override
  bool connected = true;

  @override
  Function() on(String event, dynamic handler) {
    _handlers.putIfAbsent(event, () => []).add(handler as Function);
    return () {};
  }

  @override
  void off(String event, [dynamic handler]) {
    if (handler == null) {
      _handlers.remove(event);
    } else {
      _handlers[event]?.remove(handler);
    }
  }

  @override
  void emit(String event, [dynamic data]) =>
      sent.add((event: event, data: data as Map));

  void receive(String event, dynamic data) {
    for (final handler in List.of(_handlers[event] ?? const [])) {
      handler(data);
    }
  }

  List<Map> sentOf(String event) =>
      [for (final e in sent) if (e.event == event) e.data];

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

/// Calls the app made to the audio engine, in order.
final List<({String method, Map args})> _audio = [];
List<Map> _audioCalls(String method) =>
    [for (final c in _audio) if (c.method == method) c.args];

const _me = {'id': 20, 'username': 'me', 'fullName': 'Me'};

Map<String, dynamic> _room({
  bool locked = false,
  bool restricted = false,
  int hostId = 10,
  bool seated = false,
  bool isMuted = false,
  bool isForceMuted = false,
}) =>
    {
      'id': 7,
      'roomCode': restricted ? '' : 'code-7',
      'title': 'Test room',
      'roomType': 'temporary',
      'isActive': true,
      'isLocked': locked,
      'isHostInRoom': true,
      'host': {'id': hostId, 'username': 'host', 'fullName': 'Host'},
      if (restricted)
        'restricted': true
      else
        'seats': _seats(seated: seated, isMuted: isMuted, isForceMuted: isForceMuted),
    };

List<Map<String, dynamic>> _seats({
  required bool seated,
  bool isMuted = false,
  bool isForceMuted = false,
}) =>
    [
      for (var i = 0; i < 11; i++)
        {
          'seatIndex': i,
          'isMuted': seated && i == 2 && isMuted,
          'isForceMuted': seated && i == 2 && isForceMuted,
          'user': seated && i == 2 ? _me : null,
        },
    ];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final controller = VoiceRoomController();
  final user = User(id: '20', username: 'me', fullName: 'Me', raw: const {});
  late _FakeSocket socket;
  late Map<String, dynamic> serverRoom;

  // Answers for the few API calls a room makes; everything else is an empty 404.
  final api = MockClient((request) async {
    final path = request.url.path;
    if (path.endsWith('/verify-pin')) {
      final ok = jsonDecode(request.body)['pin'] == '4321';
      return http.Response(jsonEncode({'ok': ok, 'verified': ok}), ok ? 200 : 401);
    }
    if (path.endsWith('/close')) {
      // The server tells everyone in the room, this host included, before it answers
      socket.receive('voice_room:closed', {'roomId': 7, 'message': 'dissolved'});
      return http.Response('{"ok":true}', 200);
    }
    if (path.endsWith('/api/voice-rooms/7')) {
      return http.Response(jsonEncode({'ok': true, 'room': serverRoom}), 200);
    }
    return http.Response('{}', 404);
  });

  Future<T> withApi<T>(Future<T> Function() body) =>
      http.runWithClient(body, () => api);

  setUp(() {
    SharedPreferences.setMockInitialValues({'auth_token': 'test'});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('flutter.baseflow.com/permissions/methods'),
      (_) async => <int, int>{7: 1},
    );
    _audio.clear();
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      const MethodChannel('plugins.zego.im/zego_express_engine'),
      (call) async {
        _audio.add((method: call.method, args: call.arguments as Map? ?? {}));
        return switch (call.method) {
          'loginRoom' || 'logoutRoom' => {'errorCode': 0, 'extendedData': '{}'},
          _ => null,
        };
      },
    );
    messenger.setMockMethodCallHandler(
      const MethodChannel('plugins.zego.im/zego_express_event_handler'),
      (_) async => null,
    );
    socket = _FakeSocket();
    FeedService.debugSocket = socket;
    serverRoom = _room();
  });

  tearDown(() async {
    await controller.leaveRoom();
    FeedService.debugSocket = null;
  });

  Future<void> openRoom(WidgetTester tester, Map<String, dynamic> room) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => ThemeProvider(),
        child: ScreenUtilInit(
          designSize: const Size(360, 780),
          builder: (_, __) => MaterialApp(
            navigatorKey: UpdateChecker.navigatorKey,
            builder: (_, child) =>
                Stack(children: [child!, const VoiceRoomMiniOverlay()]),
            home: const Scaffold(body: Text('HOME')),
          ),
        ),
      ),
    );
    final context = tester.element(find.text('HOME'));
    await tester.runAsync(() => withApi(() async {
          final opening =
              VoiceRoomScreen.open(context, VoiceRoom.fromJson(room), user);
          await opening;
        }));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  Future<void> settle(WidgetTester tester) async {
    await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 100));
  }

  void expectClosed(String reason) {
    expect(find.byType(VoiceRoomScreen), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.text('HOME'), findsOneWidget);
    expect(controller.currentRoom, isNull);
    expect(_audioCalls('logoutRoom'), hasLength(1)); // stops hearing the room
    if (reason.isNotEmpty) expect(find.text(reason), findsOneWidget);
  }

  Future<void> finishToast(WidgetTester tester) async {
    await tester.pump(const Duration(seconds: 4));
    await tester.pump(const Duration(seconds: 1));
  }

  testWidgets('a refused join leaves the room and closes sheets on top',
      (tester) async {
    await openRoom(tester, _room());
    expect(find.byType(VoiceRoomScreen), findsOneWidget);
    showModalBottomSheet<void>(
      context: tester.element(find.byType(VoiceRoomScreen)),
      builder: (_) => const Text('SHEET'),
    );
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('SHEET'), findsOneWidget);

    socket.receive('voice_room:error', {
      'code': 'ROOM_BLOCKED',
      'joinRefused': true,
      'roomId': 7,
      'message': 'You have been blocked from entering this room',
    });
    await settle(tester);
    expect(find.text('SHEET'), findsNothing);
    expectClosed('You have been blocked from entering this room');
    await finishToast(tester);
  });

  testWidgets('an ordinary room error keeps the room open', (tester) async {
    await openRoom(tester, _room());
    socket.receive('voice_room:error', {'message': 'This seat is already occupied'});
    socket.receive('voice_room:error', {
      'joinRefused': true, 'roomId': 8, 'message': 'some other room',
    });
    socket.receive('voice_room:user_blocked', {'roomId': 7, 'userId': 99});
    await settle(tester);
    expect(find.byType(VoiceRoomScreen), findsOneWidget);
    expect(controller.currentRoom?.id, 7);
    await finishToast(tester);
  });

  testWidgets('being blocked closes the room and says so', (tester) async {
    await openRoom(tester, _room());
    socket.receive('voice_room:user_blocked', {'roomId': 7, 'userId': 20});
    await settle(tester);
    expectClosed('You have been removed from this room');
    await finishToast(tester);
  });

  testWidgets('a room closed while minimized still says why', (tester) async {
    await openRoom(tester, _room());
    controller.minimize();
    UpdateChecker.navigatorKey.currentState!.pop();
    await tester.pump(const Duration(milliseconds: 500));
    socket.receive('voice_room:closed', {'roomId': 7, 'message': 'Room dissolved'});
    await settle(tester);
    expectClosed('Room dissolved');
    await finishToast(tester);
  });

  testWidgets('a host closing their own room only closes one screen',
      (tester) async {
    serverRoom = _room(hostId: 20);
    await openRoom(tester, serverRoom);
    final exitsBefore = controller.forcedExitToken;
    await tester.runAsync(() => withApi(() => controller.dissolveRoom(7)));
    // The exit menu closes the screen after dissolveRoom, so nothing else may
    expect(controller.forcedExitToken, exitsBefore);
    UpdateChecker.navigatorKey.currentState!.pop();
    await settle(tester);
    expectClosed('');
  });

  testWidgets('a mute missed while offline reaches the microphone',
      (tester) async {
    serverRoom = _room(seated: true);
    await openRoom(tester, serverRoom);
    expect(controller.isMuted, isFalse);
    expect(_audioCalls('startPublishingStream'), isNotEmpty);
    expect(_audioCalls('muteMicrophone').last['mute'], isFalse);
    socket.sent.clear();
    socket.receive('voice_room:sync_state', {
      'roomId': 7,
      'isHostInRoom': true,
      'seats': _seats(seated: true, isMuted: true, isForceMuted: true),
    });
    expect(controller.isMuted, isTrue);
    expect(socket.sentOf('voice_room:toggle_mute_seat'), isEmpty);
    await settle(tester);
    expect(_audioCalls('muteMicrophone').last['mute'], isTrue);
  });

  testWidgets('own mute made while offline is sent after reconnecting',
      (tester) async {
    serverRoom = _room(seated: true);
    await openRoom(tester, serverRoom);
    await tester.runAsync(controller.toggleMute);
    expect(controller.isMuted, isTrue);
    socket.sent.clear();
    socket.receive('voice_room:sync_state', {
      'roomId': 7,
      'isHostInRoom': true,
      'seats': _seats(seated: true),
    });
    expect(controller.isMuted, isTrue);
    expect(socket.sentOf('voice_room:toggle_mute_seat').single['isMuted'], isTrue);
    await tester.runAsync(controller.toggleMute); // saved preference back to default
    await settle(tester);
  });

  testWidgets('a locked room is joined again with its PIN', (tester) async {
    final lobbyCard = _room(locked: true, restricted: true);
    serverRoom = _room(locked: true, seated: true);
    final ok = await tester
        .runAsync(() => withApi(() => controller.verifyRoomPin(7, '4321')));
    expect(ok, isTrue);
    await openRoom(tester, lobbyCard);
    expect(controller.currentRoom?.roomCode, 'code-7');
    expect(_audioCalls('loginRoom').single['roomID'], 'code-7');
    expect(socket.sentOf('voice_room:join').single['pin'], '4321');

    // Connection drops; until the join is processed the server hides the details
    serverRoom = lobbyCard;
    socket.sent.clear();
    await tester.runAsync(() => withApi(() async {
          socket.receive('connect', null);
          await Future<void>.delayed(const Duration(milliseconds: 50));
        }));
    expect(socket.sentOf('voice_room:join').single['pin'], '4321');
    expect(controller.currentRoom?.roomCode, 'code-7');
    expect(controller.mySeatIndex, 2);
    expect(_audioCalls('loginRoom'), hasLength(1)); // audio was not interrupted
    await settle(tester);
  });
}
