import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:katsklub_flutter/models/user.dart';
import 'package:katsklub_flutter/providers/theme_provider.dart';
import 'package:katsklub_flutter/screens/messages/chat_thread_screen.dart';
import 'package:katsklub_flutter/screens/messages/messages_inbox_screen.dart';
import 'package:katsklub_flutter/screens/messages/messages_thread_widgets.dart';
import 'package:katsklub_flutter/services/feed_service.dart';
import 'package:katsklub_flutter/services/tencent_chat_service.dart';
import 'package:katsklub_flutter/services/unsent_messages.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _thread = {
  'id': '5',
  'state': 'active',
  'otherUser': {'id': '20', 'username': 'bob', 'fullName': 'Bob'},
};

/// Fake chat with messages 1..75 in thread 5.
class _FakeMessagesApi {
  bool failing = false;
  bool hasThreads = true;
  final Set<int> deleted = {};
  final List<int?> pagesRequested = [];
  final List<String> unsendCalls = [];
  int reads = 0;
  int unread = 0;

  Map<String, dynamic> message(int id) => {
        'id': '$id',
        'conversationId': '5',
        'body': 'message $id',
        'createdAt':
            DateTime.utc(2026, 12, 1).add(Duration(minutes: id)).toIso8601String(),
        'sentByMe': false,
        'sender': {'id': '20', 'username': 'bob', 'fullName': 'Bob'},
      };

  late final http.Client client = MockClient((request) async {
    if (failing) return http.Response('{}', 500);
    final path = request.url.path;
    if (request.method != 'GET') {
      if (path.endsWith('/read')) {
        reads++;
        return http.Response('{"ok":true}', 200);
      }
      unsendCalls.add('${request.method} $path ${request.body}');
      return http.Response('{"ok":true}', 200);
    }
    if (path.endsWith('/api/messages/threads')) {
      return http.Response(
        jsonEncode({
          'ok': true,
          'threads': [
            if (hasThreads)
              {
                ..._thread,
                'unreadCount': unread,
                'lastMessage':
                    message(deleted.contains(75) ? 74 : 75),
              },
          ],
        }),
        200,
      );
    }
    if (path.endsWith('/api/messages/threads/5')) {
      final before = int.tryParse(request.url.queryParameters['beforeId'] ?? '');
      pagesRequested.add(before);
      final ids = [
        for (var i = 1; i < (before ?? 76); i++)
          if (!deleted.contains(i)) i,
      ];
      final page = ids.length > 30 ? ids.sublist(ids.length - 30) : ids;
      return http.Response(
        jsonEncode({
          'ok': true,
          'thread': _thread,
          'messages': page.map(message).toList(),
        }),
        200,
      );
    }
    return http.Response('{}', 404);
  });
}

DirectMessage _tencentCopy({
  required String externalId,
  int id = -20001,
  String createdAt = '2026-12-01T00:00:30.000Z',
}) =>
    DirectMessage(
      id: id,
      externalMsgId: externalId,
      conversationId: 5,
      body: 'tencent copy',
      createdAt: createdAt,
      sender: const User(id: '20', username: 'bob', raw: <String, dynamic>{}),
      sentByMe: false,
    );

Future<void> _settle(WidgetTester tester, [int steps = 8]) async {
  for (var i = 0; i < steps; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Future<void> _pump(WidgetTester tester, _FakeMessagesApi api, Widget screen) =>
    http.runWithClient(() async {
      await tester.pumpWidget(
        ChangeNotifierProvider<ThemeProvider>(
          create: (_) => ThemeProvider(),
          child: ScreenUtilInit(
            designSize: const Size(360, 690),
            child: MaterialApp(home: screen),
          ),
        ),
      );
      await _settle(tester);
    }, () => api.client);

/// Unmounts the screen and lets its delayed work finish.
Future<void> _close(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 6));
}

/// Scrolls towards older messages; the chat list is reversed, so newest is 0.
Future<void> _scrollUntil(WidgetTester tester, bool Function() done) async {
  final list = find.byType(Scrollable);
  for (var i = 0; i < 60 && !done(); i++) {
    final position = tester
        .stateList<ScrollableState>(list)
        .map((s) => s.position)
        .firstWhere((p) => p.maxScrollExtent > 0);
    position.jumpTo(
      (position.pixels + 400).clamp(0, position.maxScrollExtent),
    );
    await _settle(tester, 3);
  }
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({'katsklub_auth_token': 'token'});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => '/tmp',
    );
    UnsentMessages.clear();
    MessagesInboxScreen.clearCache();
    ChatThreadScreen.clearMessageCache();
  });

  group('inbox', () {
    testWidgets('a failed first load offers a retry, not "No chats yet"',
        (tester) async {
      final api = _FakeMessagesApi()..failing = true;
      await _pump(tester, api, const MessagesInboxScreen());
      expect(find.text('No chats yet'), findsNothing);
      expect(find.text('Could not load your chats'), findsOneWidget);

      api.failing = false;
      await tester.tap(find.text('Try again'));
      await _settle(tester);
      expect(find.text('Could not load your chats'), findsNothing);
      expect(find.textContaining('message 75'), findsOneWidget);
      await _close(tester);
    });

    testWidgets('a failed refresh keeps the chats on screen', (tester) async {
      final api = _FakeMessagesApi();
      await _pump(tester, api, const MessagesInboxScreen());
      expect(find.textContaining('message 75'), findsOneWidget);

      api.failing = true;
      await tester
          .widget<RefreshIndicator>(find.byType(RefreshIndicator))
          .onRefresh();
      await _settle(tester);
      expect(find.textContaining('message 75'), findsOneWidget);
      expect(find.text('No chats yet'), findsNothing);
      expect(find.text('Could not refresh your chats.'), findsOneWidget);
      await _close(tester);
    });

    testWidgets('someone without chats still sees "No chats yet"',
        (tester) async {
      final api = _FakeMessagesApi()..hasThreads = false;
      await _pump(tester, api, const MessagesInboxScreen());
      expect(find.text('No chats yet'), findsOneWidget);
      await _close(tester);
    });

    testWidgets('the preview changes when the last message is unsent',
        (tester) async {
      final api = _FakeMessagesApi();
      await _pump(tester, api, const MessagesInboxScreen());
      api.deleted.add(75);
      FeedService.emitMessageUnsent(messageId: 75);
      await _settle(tester);
      expect(find.textContaining('message 75'), findsNothing);
      expect(find.textContaining('message 74'), findsOneWidget);
      await _close(tester);
    });
  });

  group('chat', () {
    testWidgets('history continues after one failed page', (tester) async {
      final api = _FakeMessagesApi();
      await _pump(tester, api, const ChatThreadScreen(initialThreadId: 5));
      expect(api.pagesRequested, [null]);
      await tester.pump(const Duration(milliseconds: 1300)); // catch-up reload
      await _settle(tester);
      api.pagesRequested.clear();

      api.failing = true;
      final retry = find.text('Try again');
      await _scrollUntil(tester, () => retry.evaluate().isNotEmpty);
      expect(retry, findsOneWidget);
      expect(find.text('Could not load messages'), findsOneWidget);

      api.failing = false;
      await tester.tap(retry);
      await _settle(tester);
      expect(api.pagesRequested.first, 46);
      expect(retry, findsNothing);

      final oldest = find.textContaining(RegExp(r'^message 1$'));
      await _scrollUntil(tester, () => oldest.evaluate().isNotEmpty);
      expect(oldest, findsWidgets);
      expect(api.pagesRequested, [46, 16]);
      await _close(tester);
    });

    testWidgets('a chat opened while offline can be retried', (tester) async {
      final api = _FakeMessagesApi()..failing = true;
      await _pump(tester, api, const ChatThreadScreen(initialThreadId: 5));
      expect(find.text('Could not load messages'), findsOneWidget);

      api.failing = false;
      await tester.tap(find.text('Try again'));
      await _settle(tester);
      expect(find.text('Could not load messages'), findsNothing);
      expect(find.textContaining('message 75'), findsWidgets);
      await _close(tester);
    });

    testWidgets('a message unsent by the other person disappears',
        (tester) async {
      final api = _FakeMessagesApi();
      await _pump(tester, api, const ChatThreadScreen(initialThreadId: 5));
      expect(find.textContaining('message 75'), findsWidgets);
      FeedService.emitMessageUnsent(messageId: 75);
      await _settle(tester);
      expect(find.textContaining('message 75'), findsNothing);
      expect(find.textContaining('message 74'), findsWidgets);

      // Even if a reply that was already on its way still contains it
      await tester.pump(const Duration(milliseconds: 1300));
      await _settle(tester);
      expect(find.textContaining('message 75'), findsNothing);
      await _close(tester);
    });
  });

  group('Tencent copies', () {
    List<DirectMessage> merge(List<DirectMessage> copies) =>
        TencentChatService.mergeAndDeduplicateMessages(
          dbMessages: const <DirectMessage>[],
          tencentMessages: copies,
        );

    test('of unsent messages stay hidden, by either id', () {
      UnsentMessages.readThreadResponse(5, {
        'unsent': [
          {'id': '9', 'externalMsgId': null},
          {'id': null, 'externalMsgId': 'x-1'},
        ],
        'clearedAt': null,
      });
      final left = merge([
        _tencentCopy(externalId: 'x-1'),
        _tencentCopy(externalId: 'x-2', id: 9),
        _tencentCopy(externalId: 'x-3', id: -20003),
      ]);
      expect(left.map((m) => m.externalMsgId), ['x-3']);
    });

    test('from before a chat was deleted stay hidden', () {
      UnsentMessages.readThreadResponse(5, {
        'clearedAt': '2026-12-01T00:01:00.000Z',
      });
      final left = merge([
        _tencentCopy(externalId: 'old'),
        _tencentCopy(
          externalId: 'new',
          id: -20002,
          createdAt: '2026-12-01T00:02:00.000Z',
        ),
      ]);
      expect(left.map((m) => m.externalMsgId), ['new']);
    });
  });

  // A message reaches the phone through Tencent first and is saved in the
  // backend a moment later; only then does the socket report it.
  group('reading a message that is not saved yet', () {
    void receive(String externalId, int id) =>
        FeedService.emitExternalDirectMessage(
          DirectMessageEvent(
            threadId: 5,
            message: _tencentCopy(externalId: externalId, id: id),
          ),
        );
    bool saved(String externalId, int id) => FeedService.acceptSocketMessage(
          _tencentCopy(externalId: externalId, id: id),
          5,
        );
    Future<void> run(
      WidgetTester tester,
      _FakeMessagesApi api,
      void Function() action,
    ) async {
      http.runWithClient(action, () => api.client);
      await _settle(tester);
    }

    Future<_FakeMessagesApi> openChat(WidgetTester tester) async {
      final api = _FakeMessagesApi();
      await _pump(tester, api, const ChatThreadScreen(initialThreadId: 5));
      await tester.pump(const Duration(milliseconds: 1300));
      await _settle(tester);
      api.reads = 0;
      return api;
    }

    setUp(() => FeedService.resetRealtimeSync());
    tearDown(() => FeedService.isAppInForeground = true);

    testWidgets('in the open chat is confirmed once it is saved',
        (tester) async {
      final api = await openChat(tester);
      await run(tester, api, () => receive('r-1', -30001));
      expect(api.reads, 1);
      await run(tester, api, () => expect(saved('r-1', 9001), isFalse));
      expect(api.reads, 2);
      await run(tester, api, () => expect(saved('r-1', 9001), isFalse));
      expect(api.reads, 2);
      await _close(tester);
      expect(api.reads, 2);
    });

    testWidgets('is confirmed on leaving when the live event was missed',
        (tester) async {
      final api = await openChat(tester);
      await run(tester, api, () => receive('r-2', -30002));
      expect(api.reads, 1);
      await _close(tester);
      expect(api.reads, 2);
    });

    testWidgets('does not happen while the app is in the background',
        (tester) async {
      final api = await openChat(tester);
      FeedService.isAppInForeground = false;
      await run(tester, api, () => receive('r-3', -30003));
      await run(tester, api, () => saved('r-3', 9003));
      expect(api.reads, 0);
      expect(FeedService.unreadCountInMemory(5), 1);
      await _close(tester);
    });

    testWidgets('does not happen while no chat is open', (tester) async {
      final api = _FakeMessagesApi();
      await run(tester, api, () => receive('r-4', -30004));
      await run(tester, api, () => saved('r-4', 9004));
      expect(api.reads, 0);
      expect(FeedService.unreadCountInMemory(5), 1);
    });
  });

  testWidgets('a chat read from a notification is not bold in the inbox',
      (tester) async {
    tester.view
      ..physicalSize = const Size(360, 690)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    // The inbox copy is kept per signed-in user
    SharedPreferences.setMockInitialValues({
      'katsklub_auth_token': 'token',
      'katsklub_user': jsonEncode({'id': '10', 'username': 'ann'}),
    });
    await FeedService.resetRealtimeSync();
    final api = _FakeMessagesApi()..unread = 2;
    await _pump(tester, api, const MessagesInboxScreen());
    expect(find.byType(UnreadBadge), findsOneWidget);
    await _close(tester);

    http.runWithClient(() => FeedService().markThreadRead(5), () => api.client);
    await _settle(tester);
    api.failing = true; // only the saved copy of the inbox is available
    await _pump(tester, api, const MessagesInboxScreen());
    expect(find.textContaining('message 75'), findsOneWidget);
    expect(find.byType(UnreadBadge), findsNothing);
    await _close(tester);
  });

  test('unsend uses the Tencent id when there is no database id', () async {
    final api = _FakeMessagesApi();
    final service = FeedService(client: api.client);
    expect(
      await service.unsendMessage(5, _tencentCopy(externalId: 'x-1', id: 9)),
      isTrue,
    );
    expect(
      await service.unsendMessage(5, _tencentCopy(externalId: 'x-2')),
      isTrue,
    );
    expect(api.unsendCalls, [
      'DELETE /api/messages/9 ',
      'POST /api/messages/threads/5/unsend {"externalMsgId":"x-2"}',
    ]);

    api.failing = true;
    final kept = _tencentCopy(externalId: 'x-4');
    expect(await service.unsendMessage(5, kept), isFalse);
    expect(UnsentMessages.isUnsent(kept), isFalse);
  });

  testWidgets('synced DB record upgrades a live Tencent message with reply quote',
      (tester) async {
    await FeedService.resetRealtimeSync();
    final api = _FakeMessagesApi();
    await _pump(tester, api, const ChatThreadScreen(initialThreadId: 5));
    await tester.pump(const Duration(milliseconds: 1300));
    await _settle(tester);

    // 1. Arrives via Tencent first with negative id and no replyTo
    FeedService.emitExternalDirectMessage(
      DirectMessageEvent(
        threadId: 5,
        message: DirectMessage(
          id: -40001,
          externalMsgId: 'tc-reply-1',
          conversationId: 5,
          body: 'live reply body',
          createdAt: '2026-12-01T02:00:00.000Z',
          sender: const User(id: '20', username: 'bob', fullName: 'Bob', raw: <String, dynamic>{}),
          sentByMe: false,
        ),
      ),
    );
    await _settle(tester);
    expect(find.text('live reply body'), findsOneWidget);
    expect(find.text('quoted parent text'), findsNothing);

    // 2. Socket.IO delivers the saved DB message with positive id + replyTo
    final dbMessage = DirectMessage(
      id: 9100,
      externalMsgId: 'tc-reply-1',
      conversationId: 5,
      body: 'live reply body',
      createdAt: '2026-12-01T02:00:00.000Z',
      sender: const User(id: '20', username: 'bob', fullName: 'Bob', raw: <String, dynamic>{}),
      sentByMe: false,
      replyTo: const MessageReplyRef(
        id: 75,
        body: 'quoted parent text',
        senderDisplayName: 'Bob',
        sentByMe: false,
      ),
    );
    http.runWithClient(
      () => expect(FeedService.acceptSocketMessage(dbMessage, 5), isFalse),
      () => api.client,
    );
    await _settle(tester);

    // Upgraded in place: still one bubble, now showing the reply quote
    expect(find.text('live reply body'), findsOneWidget);
    expect(find.text('quoted parent text'), findsOneWidget);
    await _close(tester);
  });

  test('mirrorTencentMessage sends replyToExternalMsgId when DB id is negative',
      () async {
    final payloads = <Map<String, dynamic>>[];
    final client = MockClient((request) async {
      payloads.add(jsonDecode(request.body) as Map<String, dynamic>);
      return http.Response(
        jsonEncode({
          'ok': true,
          'message': {
            'id': '9200',
            'externalMsgId': 'tc-out-1',
            'threadId': '5',
            'body': 'my reply',
            'createdAt': '2026-12-01T02:01:00.000Z',
            'sentByMe': true,
            'sender': {'id': '10', 'username': 'ann', 'fullName': 'Ann'},
            'replyTo': {
              'id': 75,
              'body': 'parent msg',
              'senderDisplayName': 'Bob',
              'sentByMe': false,
            },
          },
        }),
        200,
      );
    });
    final service = FeedService(client: client);
    final mirrored = await service.mirrorTencentMessage(
      threadId: 5,
      recipientUserId: '20',
      tencentMsgId: 'tc-out-1',
      body: 'my reply',
      replyToMessageId: -40001,
      replyToExternalMsgId: 'tc-parent-1',
    );
    expect(payloads, hasLength(1));
    expect(payloads.first.containsKey('replyToMessageId'), isFalse);
    expect(payloads.first['replyToExternalMsgId'], 'tc-parent-1');
    expect(mirrored?.replyTo?.id, 75);
    expect(mirrored?.replyTo?.body, 'parent msg');
  });
}
