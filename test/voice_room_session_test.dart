import 'dart:async';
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
import 'package:katsklub_flutter/services/zego_voice_service.dart';
import 'package:katsklub_flutter/utils/update_checker.dart';
import 'package:katsklub_flutter/widgets/voice_room_mini_overlay.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:socket_io_client/socket_io_client.dart' as io;
import 'package:zego_express_engine/zego_express_engine.dart';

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

String _passIn(Map login) => (login['config'] as Map)['token'] as String;
Map _engineProfile() => _audioCalls('createEngineWithProfile').last['profile'] as Map;

const _me = {'id': 20, 'username': 'me', 'fullName': 'Me'};

Map<String, dynamic> _room({
  int id = 7,
  bool locked = false,
  bool restricted = false,
  int hostId = 10,
  bool seated = false,
  bool isMuted = false,
  bool isForceMuted = false,
  bool admin = false,
}) =>
    {
      'id': id,
      'roomCode': restricted ? '' : 'code-$id',
      if (admin) 'admins': [_me],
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
  late bool micAllowed;
  late int loginError; // what the audio service answers; 0 is success
  late int balanceChecks;
  Completer<void>? loginRunning; // holds back the audio login until completed
  late Duration logoutTime;
  late int passStatus; // the server's answer to an audio pass; 503 means not set up
  late int passSeconds; // how long a pass lasts
  late int passesGiven;
  late int passError; // what Zego says to a login with a pass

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
    if (path.endsWith('/api/wallet')) {
      balanceChecks++;
      return http.Response('{"balanceCents":10000}', 200);
    }
    if (path.endsWith('/audio-token')) {
      if (passStatus != 200) return http.Response('{"ok":false}', passStatus);
      return http.Response(
        jsonEncode({
          'ok': true, 'appId': 271234787, 'token': 'pass-${++passesGiven}', 'expiresIn': passSeconds,
        }),
        200,
      );
    }
    if (path.endsWith('/api/voice-rooms/7')) {
      return http.Response(jsonEncode({'ok': true, 'room': serverRoom}), 200);
    }
    if (path.endsWith('/api/voice-rooms/8')) {
      return http.Response(jsonEncode({'ok': true, 'room': _room(id: 8)}), 200);
    }
    return http.Response('{}', 404);
  });

  Future<T> withApi<T>(Future<T> Function() body) =>
      http.runWithClient(body, () => api);

  setUp(() {
    SharedPreferences.setMockInitialValues({'katsklub_auth_token': 'test'});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('flutter.baseflow.com/permissions/methods'),
      (_) async => <int, int>{7: micAllowed ? 1 : 0},
    );
    micAllowed = true;
    loginError = 0;
    balanceChecks = 0;
    loginRunning = null;
    logoutTime = Duration.zero;
    passStatus = 503;
    passSeconds = 3600;
    passesGiven = 0;
    passError = 0;
    _audio.clear();
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      const MethodChannel('plugins.zego.im/zego_express_engine'),
      (call) async {
        _audio.add((method: call.method, args: call.arguments as Map? ?? {}));
        if (call.method == 'loginRoom') await loginRunning?.future;
        if (call.method == 'logoutRoom' && logoutTime > Duration.zero) {
          await Future<void>.delayed(logoutTime);
        }
        return switch (call.method) {
          'createMediaPlayer' => 0,
          'mediaPlayerLoadResource' => {'errorCode': 0},
          'mediaPlayerGetTotalDuration' => 180000,
          'mediaPlayerGetCurrentState' => 1,
          'mediaPlayerSeekTo' => {'errorCode': 0},
          'mediaPlayerGetPublishVolume' || 'mediaPlayerGetPlayVolume' => 85,
          'loginRoom' => {
              'errorCode': _passIn(call.arguments as Map).isEmpty ? loginError : passError,
              'extendedData': '{}',
            },
          'logoutRoom' => {'errorCode': 0, 'extendedData': '{}'},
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

  const rose = VoiceRoomGift(
      id: 'gift_test', name: 'Rose', coins: 10, icon: '', svgaUrl: '', desc: '');
  final host = VoiceRoomUser(id: 10, username: 'host', fullName: 'Host', avatarUrl: '');
  final other = VoiceRoomUser(id: 30, username: 'other', fullName: 'Other', avatarUrl: '');
  List<String> giftBubbles() => [
        for (final m in controller.messages)
          if (m.isGiftMessage) m.giftReceiver!.fullName,
      ];
  Future<bool?> send(WidgetTester tester, VoiceRoomUser to) => tester.runAsync(
      () => withApi(() => controller.sendGift(rose, to, knownBalanceCoins: 100)));
  Future<void> answer(WidgetTester tester, String event, Map data) async {
    await tester.runAsync(() => withApi(() async {
          socket.receive(event, data);
          await Future<void>.delayed(const Duration(milliseconds: 50));
        }));
    await tester.pump();
  }

  testWidgets('a refused gift is taken back and explained', (tester) async {
    await openRoom(tester, _room());
    expect(await send(tester, host), isTrue);
    expect(giftBubbles(), ['Host']);
    expect(controller.currentRoom!.guards.single.guardPoints, 2);
    expect(controller.isComboActive, isTrue);

    await answer(tester, 'voice_room:gift_error', {
      'message': 'Insufficient Kats Coins',
      'clientGiftId': socket.sentOf('voice_room:gift').single['clientGiftId'],
    });
    expect(giftBubbles(), isEmpty);
    expect(controller.currentRoom!.guards, isEmpty);
    expect(controller.isComboActive, isFalse);
    expect(controller.activePlayingGift, isNull);
    expect(balanceChecks, 1);
    expect(find.text('Gift not sent. Insufficient Kats Coins'), findsOneWidget);
    await finishToast(tester);
  });

  testWidgets('only the refused one of two gifts is taken back', (tester) async {
    await openRoom(tester, _room());
    await send(tester, host);
    await send(tester, other);
    final sent = socket.sentOf('voice_room:gift');
    expect(sent[0]['clientGiftId'], isNot(sent[1]['clientGiftId']));

    await answer(tester, 'voice_room:gift_error',
        {'message': 'Failed to process gift', 'clientGiftId': sent[0]['clientGiftId']});
    expect(giftBubbles(), ['Other']);
    expect(controller.currentRoom!.guards.single.guardPoints, 2);
    expect(controller.activePlayingGift, isNotNull); // the second one plays on
    expect(balanceChecks, 0); // the server may not have counted the second one yet

    await answer(tester, 'voice_room:gift_broadcast', {
      'roomId': 7,
      'clientGiftId': sent[1]['clientGiftId'],
      'sender': _me,
      'receiver': sent[1]['receiver'],
      'gift': {'id': 'gift_test', 'name': 'Rose', 'coins': 10},
      'quantity': 1,
      'guards': [
        {'userId': 20, 'guardPoints': 2, 'user': _me},
      ],
    });
    expect(giftBubbles(), ['Other']);
    expect(balanceChecks, 1);
    await finishToast(tester);
  });

  testWidgets('a jackpot shows beside the combo count and goes away in time', (tester) async {
    await openRoom(tester, _room());
    Future<void> broadcast(int rebate) => answer(tester, 'voice_room:gift_broadcast', {
          'roomId': 7,
          'clientGiftId': socket.sentOf('voice_room:gift').last['clientGiftId'],
          'sender': _me,
          'receiver': socket.sentOf('voice_room:gift').last['receiver'],
          'gift': {'id': 'gift_test', 'name': 'Rose', 'coins': 10},
          'quantity': 1,
          'rebateCoins': rebate,
        });
    await send(tester, host);
    await broadcast(10); // the price itself is no jackpot
    expect(find.text('JACKPOT'), findsNothing);

    await send(tester, host);
    await broadcast(19);
    expect(controller.activeGiftComboCount, 2);
    expect(find.text('JACKPOT'), findsOneWidget);
    expect(find.text('+19'), findsOneWidget);
    // The answer arrived in runAsync, so its timer runs in real time
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 2850)));
    await tester.pump();
    expect(find.text('JACKPOT'), findsNothing);

    await send(tester, host);
    await broadcast(18);
    await send(tester, other); // another banner does not take the jackpot over
    await tester.pump();
    expect(find.text('JACKPOT'), findsNothing);
    await finishToast(tester);
  });

  testWidgets('a gift refused after the guard list arrived costs no points',
      (tester) async {
    await openRoom(tester, _room());
    await send(tester, host);
    await answer(tester, 'voice_room:guards_updated', {
      'roomId': 7,
      'guards': [
        {'userId': 20, 'guardPoints': 50, 'user': _me},
      ],
    });
    await answer(tester, 'voice_room:gift_error', {
      'message': 'Failed to process gift',
      'clientGiftId': socket.sentOf('voice_room:gift').single['clientGiftId'],
    });
    expect(controller.currentRoom!.guards.single.guardPoints, 50);
    await finishToast(tester);
  });

  testWidgets('offline, a gift is not shown as sent', (tester) async {
    await openRoom(tester, _room());
    socket.connected = false;
    expect(await send(tester, host), isFalse);
    await tester.pump();
    expect(giftBubbles(), isEmpty);
    expect(controller.activePlayingGift, isNull);
    expect(controller.currentRoom!.guards, isEmpty);
    expect(find.textContaining('You are offline'), findsOneWidget);
    socket.connected = true;
    await finishToast(tester);
  });

  testWidgets('a gift without an answer asks to check the coins', (tester) async {
    await openRoom(tester, _room());
    unawaited(withApi(() => controller.sendGift(rose, host, knownBalanceCoins: 100)));
    await tester.pump(const Duration(seconds: 14));
    expect(find.textContaining('could not confirm'), findsNothing);
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(find.textContaining('could not confirm'), findsOneWidget);
    expect(giftBubbles(), ['Host']); // it may well have been sent
    await finishToast(tester);
  });

  testWidgets('without microphone access the seat shows muted', (tester) async {
    micAllowed = false;
    serverRoom = _room(seated: true);
    await openRoom(tester, serverRoom);
    expect(controller.isMuted, isTrue);
    socket.receive('voice_room:sync_state', {'roomId': 7, 'isHostInRoom': true, 'seats': _seats(seated: true)});
    expect(controller.currentRoom!.seats[2].isMuted, isTrue);
    expect(socket.sentOf('voice_room:toggle_mute_seat').last['isMuted'], isTrue);
    expect(find.textContaining('Microphone access is off'), findsOneWidget);
    await finishToast(tester);

    await tester.runAsync(controller.toggleMute);
    await tester.pump();
    expect(controller.isMuted, isTrue);
    expect(find.textContaining('Microphone access is off'), findsOneWidget);
    await finishToast(tester);

    // The host opens the mic of someone whose phone does not allow it
    socket.receive('voice_room:seat_mute_changed', {'roomId': 7, 'seatIndex': 2, 'isMuted': false});
    await tester.pump();
    expect(controller.isMuted, isTrue);
    await finishToast(tester);

    micAllowed = true; // allowed in the phone settings
    _audio.clear();
    await tester.runAsync(controller.toggleMute);
    expect(controller.isMuted, isFalse);
    expect([for (final c in _audioCalls('enableAudioCaptureDevice')) c['enable']], [false, true]);
    expect(_audioCalls('muteMicrophone').last['mute'], isFalse);
    expect(socket.sentOf('voice_room:toggle_mute_seat').last['isMuted'], isFalse);
  });

  testWidgets('room audio that does not connect is said and tried again',
      (tester) async {
    await openRoom(tester, _room()); // sets the app up; then enter again without audio
    await tester.runAsync(controller.leaveRoom);
    await tester.pump(const Duration(seconds: 1));
    _audio.clear();
    loginError = 1002055;
    serverRoom = _room(seated: true);
    unawaited(withApi(() => controller.enterRoom(VoiceRoom.fromJson(serverRoom), user)));
    await tester.pump(const Duration(milliseconds: 100));
    expect(controller.currentRoom?.id, 7); // chat and gifts still work
    expect(_audioCalls('loginRoom'), hasLength(1));
    expect(_audioCalls('logoutRoom'), hasLength(1)); // so the next login starts clean
    expect(find.textContaining('Trying again'), findsOneWidget);

    await tester.pump(const Duration(seconds: 3));
    expect(_audioCalls('loginRoom'), hasLength(2));
    expect(_audioCalls('startPublishingStream'), isEmpty);
    loginError = 0;
    await tester.pump(const Duration(seconds: 8));
    await tester.pump();
    expect(_audioCalls('loginRoom'), hasLength(3));
    expect(_audioCalls('startPublishingStream'), hasLength(1)); // and the mic is back
    expect(find.text('Room audio is connected.'), findsOneWidget);
    await tester.pump(const Duration(minutes: 2));
    expect(_audioCalls('loginRoom'), hasLength(3));
    await tester.runAsync(controller.leaveRoom);
    await finishToast(tester);
  });

  testWidgets('leaving stops the audio retries', (tester) async {
    await openRoom(tester, _room());
    await tester.runAsync(controller.leaveRoom);
    await tester.pump(const Duration(seconds: 1));
    _audio.clear();
    loginError = 1002055;
    unawaited(withApi(() => controller.enterRoom(VoiceRoom.fromJson(serverRoom), user)));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.runAsync(controller.leaveRoom);
    await tester.pump(const Duration(minutes: 2));
    expect(_audioCalls('loginRoom'), hasLength(1));
    await finishToast(tester);
  });

  testWidgets('audio lost for good comes back, unless another device has it',
      (tester) async {
    serverRoom = _room(seated: true);
    await openRoom(tester, serverRoom);
    _audio.clear();
    void audioState(ZegoRoomStateChangedReason reason) =>
        ZegoExpressEngine.onRoomStateChanged!('code-7', reason, 1002053, {});

    audioState(ZegoRoomStateChangedReason.ReconnectFailed);
    await tester.pump();
    await tester.pump();
    expect(find.textContaining('Trying again'), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    await tester.pump();
    expect(_audioCalls('loginRoom'), hasLength(1));
    expect(_audioCalls('startPublishingStream'), hasLength(1));
    await finishToast(tester);

    audioState(ZegoRoomStateChangedReason.KickOut);
    await tester.pump();
    await tester.pump();
    expect(find.textContaining('moved to another device'), findsOneWidget);
    await tester.pump(const Duration(minutes: 2));
    expect(_audioCalls('loginRoom'), hasLength(1));
  });

  Future<void> wait(int ms) => Future<void>.delayed(Duration(milliseconds: ms));
  // Audio logins and logouts, in order, as (in 7, out 7)
  List<String> audioRooms() => [
        for (final c in _audio)
          if (c.method == 'loginRoom') 'in ${c.args['roomID']}' else if (c.method == 'logoutRoom') 'out ${c.args['roomID']}',
      ];
  Finder screens() => find.byType(VoiceRoomScreen, skipOffstage: false);
  Future<void> closeTopPage(WidgetTester tester) async {
    UpdateChecker.navigatorKey.currentState!.pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
  }

  testWidgets('entering a room right after leaving one keeps the new room',
      (tester) async {
    await openRoom(tester, _room());
    logoutTime = const Duration(milliseconds: 100);
    await tester.runAsync(() => withApi(() async {
          final leaving = controller.leaveRoom();
          await wait(10); // the old room is still being cleaned up
          expect(await controller.enterRoom(VoiceRoom.fromJson(_room(id: 8)), user), isTrue);
          await leaving;
          await wait(150);
        }));
    expect(controller.currentRoom?.id, 8);
    expect(controller.currentUser?.id, '20');
    expect(audioRooms(), ['in code-7', 'out code-7', 'in code-8']);
    socket.receive('voice_room:user_blocked', {'roomId': 8, 'userId': 20}); // still listening
    expect(controller.currentRoom, isNull);
    await settle(tester);
    await finishToast(tester);
  });

  testWidgets('a double tap opens one screen and joins once', (tester) async {
    await openRoom(tester, _room());
    await tester.runAsync(controller.leaveRoom);
    await closeTopPage(tester);
    _audio.clear();
    socket.sent.clear();
    final context = tester.element(find.text('HOME'));
    await tester.runAsync(() => withApi(() => Future.wait([
          VoiceRoomScreen.open(context, VoiceRoom.fromJson(_room()), user),
          VoiceRoomScreen.open(context, VoiceRoom.fromJson(_room()), user),
        ])));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(screens(), findsOneWidget);
    expect(audioRooms(), ['in code-7']);
    expect(socket.sentOf('voice_room:join'), hasLength(1));
    await closeTopPage(tester);
    expect(screens(), findsNothing);
  });

  testWidgets('of two rooms tapped quickly only the last one opens',
      (tester) async {
    await openRoom(tester, _room());
    await tester.runAsync(controller.leaveRoom);
    await closeTopPage(tester);
    _audio.clear();
    socket.sent.clear();
    final context = tester.element(find.text('HOME'));
    await tester.runAsync(() => withApi(() async {
          loginRunning = Completer<void>(); // room 7 is still connecting
          final first = VoiceRoomScreen.open(context, VoiceRoom.fromJson(_room()), user);
          await wait(20);
          final second =
              VoiceRoomScreen.open(context, VoiceRoom.fromJson(_room(id: 8)), user);
          await wait(20);
          loginRunning!.complete();
          await Future.wait([first, second]);
        }));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(screens(), findsOneWidget);
    expect(controller.currentRoom?.id, 8);
    expect(audioRooms(), ['in code-7', 'out code-7', 'in code-8']);
    expect(socket.sentOf('voice_room:join').single['roomId'], 8);
  });

  testWidgets('leaving while audio is still connecting hangs it up',
      (tester) async {
    await openRoom(tester, _room());
    await tester.runAsync(controller.leaveRoom);
    await closeTopPage(tester);
    _audio.clear();
    await tester.runAsync(() => withApi(() async {
          loginRunning = Completer<void>();
          final entering = controller.enterRoom(VoiceRoom.fromJson(_room()), user);
          await wait(20);
          final leaving = controller.leaveRoom();
          loginRunning!.complete();
          expect(await entering, isFalse);
          await leaving;
        }));
    expect(controller.currentRoom, isNull);
    expect(audioRooms(), ['in code-7', 'out code-7']);
  });

  testWidgets('another room opened from a page on top reuses the room screen',
      (tester) async {
    await openRoom(tester, _room());
    final navigator = UpdateChecker.navigatorKey.currentState!;
    unawaited(navigator.push(MaterialPageRoute<void>(
        builder: (_) => const Scaffold(body: Text('PROFILE')))));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    final context = tester.element(find.text('PROFILE'));
    await tester.runAsync(() => withApi(
        () => VoiceRoomScreen.open(context, VoiceRoom.fromJson(_room(id: 8)), user)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('PROFILE'), findsNothing);
    expect(screens(), findsOneWidget);
    expect(controller.currentRoom?.id, 8);
    await closeTopPage(tester);
    expect(find.text('HOME'), findsOneWidget);
  });

  testWidgets('a room still opens when the page that opened it has closed',
      (tester) async {
    await openRoom(tester, _room());
    await tester.runAsync(controller.leaveRoom);
    await closeTopPage(tester);
    final navigator = UpdateChecker.navigatorKey.currentState!;
    unawaited(navigator.push(MaterialPageRoute<void>(
        builder: (_) => const Scaffold(body: Text('CREATE')))));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    final context = tester.element(find.text('CREATE'));
    late Future<void> opening;
    await tester.runAsync(() => withApi(() async {
          loginRunning = Completer<void>();
          navigator.pop();
          opening = VoiceRoomScreen.open(context, VoiceRoom.fromJson(_room()), user);
          await wait(20);
        }));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(context.mounted, isFalse);
    await tester.runAsync(() async {
      loginRunning!.complete();
      await opening;
    });
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(screens(), findsOneWidget);
  });

  testWidgets('losing a seat while the mic is starting closes the mic',
      (tester) async {
    await openRoom(tester, _room());
    _audio.clear();
    await tester.runAsync(() async {
      socket.receive('voice_room:seat_updated', {'roomId': 7, 'seatIndex': 2, 'user': _me});
      expect(controller.mySeatIndex, 2);
      // The host closed the seat at that moment
      socket.receive('voice_room:seat_updated',
          {'roomId': 7, 'seatIndex': 2, 'user': null, 'isLocked': true});
      socket.receive('voice_room:kicked_from_seat', {'roomId': 7, 'seatIndex': 2});
      await wait(50);
    });
    expect(controller.mySeatIndex, isNull);
    final publishing = [
      for (final c in _audio)
        if (c.method == 'startPublishingStream' || c.method == 'stopPublishingStream') c.method,
    ];
    expect(publishing.isEmpty || publishing.last == 'stopPublishingStream', isTrue,
        reason: '$publishing');
  });

  Map<String, dynamic> music({
    required int dj,
    required bool isPlaying,
    String? action,
    int positionMs = 42000,
  }) {
    const song = {
      'id': 's1', 'title': 'Song', 'artist': 'A', 'streamUrl': '/music/song.m4a', 'addedByUserId': 10,
    };
    return {
      'roomId': 7, 'action': action, 'isEnabled': true, 'isPlaying': isPlaying,
      'currentTrack': song, 'queue': [song], 'currentQueueIndex': 0,
      'broadcasterId': dj, 'positionMs': positionMs, 'durationMs': 180000,
    };
  }

  testWidgets('paused music stays paused when I become the DJ', (tester) async {
    serverRoom = _room(seated: true, admin: true);
    await openRoom(tester, serverRoom);
    await tester.runAsync(() async {
      socket.receive('voice_room:music_updated', music(dj: 10, isPlaying: true));
      socket.receive('voice_room:music_updated', music(dj: 10, isPlaying: false, action: 'pause'));
      socket.receive('voice_room:music_updated',
          music(dj: 20, isPlaying: false, action: 'broadcaster_changed'));
      await wait(50);
    });
    expect(controller.isMusicBroadcaster, isTrue);
    expect(_audioCalls('mediaPlayerStart'), isEmpty);
    expect(controller.isRoomMusicPlaying, isFalse);

    // Pressing play continues where it was paused, and tells the others
    socket.sent.clear();
    await tester.runAsync(controller.togglePauseRoomMusic);
    expect(_audioCalls('mediaPlayerStart'), hasLength(1));
    expect(_audioCalls('mediaPlayerSeekTo').single['millisecond'], 42000);
    expect(controller.isRoomMusicPlaying, isTrue);
    final resumed = socket.sentOf('voice_room:music_pause').single;
    expect(resumed['isPlaying'], isTrue);
    expect(resumed['positionMs'], 42000);
  });

  testWidgets('playing music goes on when I become the DJ', (tester) async {
    serverRoom = _room(seated: true, admin: true);
    await openRoom(tester, serverRoom);
    await tester.runAsync(() async {
      socket.receive('voice_room:music_updated', music(dj: 10, isPlaying: true));
      socket.receive('voice_room:music_updated',
          music(dj: 20, isPlaying: true, action: 'broadcaster_changed'));
      await wait(600);
    });
    expect(_audioCalls('mediaPlayerStart'), hasLength(1));
    expect(controller.isRoomMusicPlaying, isTrue);
  });

  testWidgets('my song plays here, and the next one on the phone of who added it', (tester) async {
    serverRoom = _room(seated: true); // no host or admin
    await openRoom(tester, serverRoom);
    Map<String, dynamic> songs(int current, {required int dj}) {
      final queue = [
        for (final (id, addedBy) in [('mine', 20), ('theirs', 10), ('mine2', 20)])
          {'id': id, 'title': id, 'artist': 'A', 'streamUrl': '/music/$id.m4a', 'addedByUserId': addedBy},
      ];
      return {
        'roomId': 7, 'action': 'play', 'isEnabled': true, 'isPlaying': true, 'queue': queue,
        'currentTrack': queue[current], 'currentQueueIndex': current, 'broadcasterId': dj,
        'positionMs': 0, 'durationMs': 180000,
      };
    }

    await tester.runAsync(() async {
      socket.receive('voice_room:music_updated', songs(0, dj: 20));
      await wait(100);
    });
    expect(_audioCalls('mediaPlayerStart'), hasLength(1));

    // The song ends: the other phone starts the next one, this one stays quiet
    await tester.runAsync(() async {
      ZegoVoiceService().onMusicCompleted!();
      await wait(100);
    });
    expect(socket.sentOf('voice_room:music_play').single['track']['id'], 'theirs');
    expect(_audioCalls('mediaPlayerStart'), hasLength(1));
    await tester.runAsync(() async {
      socket.receive('voice_room:music_updated', songs(1, dj: 10));
      await wait(100);
    });
    expect(controller.isMusicBroadcaster, isFalse);
    expect(controller.isRoomMusicPlaying, isTrue);
    expect(_audioCalls('mediaPlayerStart'), hasLength(1));

    // and then my own song again
    await tester.runAsync(() async {
      socket.receive('voice_room:music_updated', songs(2, dj: 20));
      await wait(100);
    });
    expect(_audioCalls('mediaPlayerStart'), hasLength(2));

    // If the server says this phone plays someone else's song after all, it does
    await tester.runAsync(() async {
      socket.receive('voice_room:music_updated', songs(1, dj: 20));
      await wait(100);
    });
    expect(_audioCalls('mediaPlayerStart'), hasLength(3));
  });

  group('audio pass', () {
    // Every test starts without an engine left over from another one
    setUp(() async {
      await ZegoVoiceService().teardownOnAppDetached();
      _audio.clear();
    });

    testWidgets('a room is joined with a pass and without the AppSign', (tester) async {
      passStatus = 200;
      await openRoom(tester, _room());
      expect(_passIn(_audioCalls('loginRoom').single), 'pass-1');
      expect(_engineProfile()['appSign'], anyOf(isNull, isEmpty));
      expect(ZegoVoiceService().currentRoomId, 'code-7');
    });

    testWidgets('until the server has passes, the AppSign still works', (tester) async {
      await openRoom(tester, _room());
      expect(_passIn(_audioCalls('loginRoom').single), isEmpty);
      expect(_engineProfile()['appSign'], hasLength(64));
      expect(ZegoVoiceService().currentRoomId, 'code-7');
    });

    testWidgets('someone the server refuses does not get the audio another way', (tester) async {
      passStatus = 403;
      await openRoom(tester, _room());
      expect(_audioCalls('loginRoom'), isEmpty);
      expect(ZegoVoiceService().currentRoomId, isNull);
      await finishToast(tester);
    });

    testWidgets('passes Zego does not accept do not silence the rooms', (tester) async {
      passStatus = 200;
      passError = 1002033;
      await openRoom(tester, _room());
      expect([for (final l in _audioCalls('loginRoom')) _passIn(l)], ['pass-1', '']);
      expect(_engineProfile()['appSign'], hasLength(64));
      expect(ZegoVoiceService().currentRoomId, 'code-7');
    });

    testWidgets('a lost connection is not mistaken for a refused pass', (tester) async {
      passStatus = 200;
      passError = 1002030;
      await openRoom(tester, _room());
      expect(_audioCalls('loginRoom'), hasLength(1));
      await finishToast(tester);
    });

    testWidgets('a pass is renewed before it runs out', (tester) async {
      passStatus = 200;
      await openRoom(tester, _room());
      await tester.runAsync(() => withApi(() async {
            ZegoExpressEngine.onRoomTokenWillExpire!('code-7', 30);
            await Future<void>.delayed(const Duration(milliseconds: 50));
          }));
      expect(_audioCalls('renewToken').single['token'], 'pass-2');
    });

    testWidgets('an old pass is renewed before talking', (tester) async {
      passStatus = 200;
      passSeconds = 30;
      serverRoom = _room(seated: true);
      await openRoom(tester, serverRoom);
      final steps = [for (final c in _audio) c.method];
      expect(steps, contains('renewToken'));
      expect(steps.indexOf('renewToken'), lessThan(steps.indexOf('startPublishingStream')));
    });
  });
}
