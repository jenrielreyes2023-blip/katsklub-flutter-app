import 'package:flutter_test/flutter_test.dart';
import 'package:katsklub_flutter/models/user.dart';
import 'package:katsklub_flutter/services/feed_service.dart';
import 'package:katsklub_flutter/services/tencent_chat_service.dart';

void main() {
  const userA = User(
    id: '10',
    username: 'alice',
    fullName: 'Alice',
    raw: <String, dynamic>{},
  );
  const userB = User(
    id: '20',
    username: 'bob',
    fullName: 'Bob',
    raw: <String, dynamic>{},
  );

  group('TencentChatService dual-transport merge & deduplication', () {
    test('merges old DB history and new Tencent messages chronologically without duplicates', () {
      final dbMessages = <DirectMessage>[
        const DirectMessage(
          id: 101,
          conversationId: 5,
          body: 'Old DB history message',
          createdAt: '2026-12-16T08:00:00.000Z',
          sender: userA,
          sentByMe: true,
        ),
        const DirectMessage(
          id: 102,
          externalMsgId: 'tc_msg_abc_1',
          conversationId: 5,
          body: 'New app -> Old app mirrored message',
          createdAt: '2026-12-17T08:01:00.000Z',
          sender: userA,
          sentByMe: true,
          myReaction: '❤️',
        ),
      ];

      final tencentMessages = <DirectMessage>[
        // Duplicate of id 102 via externalMsgId (must NOT appear twice; DB copy with reaction wins)
        const DirectMessage(
          id: -50001,
          externalMsgId: 'tc_msg_abc_1',
          conversationId: 5,
          body: 'New app -> Old app mirrored message',
          createdAt: '2026-12-17T08:01:00.000Z',
          sender: userA,
          sentByMe: true,
        ),
        // Duplicate of id 101 via dbMessageId carried in CloudCustomData
        const DirectMessage(
          id: 101,
          externalMsgId: 'tc_bridge_101',
          conversationId: 5,
          body: 'Old DB history message',
          createdAt: '2026-12-16T08:00:00.000Z',
          sender: userA,
          sentByMe: true,
        ),
        // Brand-new Tencent-only message not yet mirrored into DB
        const DirectMessage(
          id: -50002,
          externalMsgId: 'tc_msg_xyz_2',
          conversationId: 5,
          body: 'Fresh Tencent C2C reply',
          createdAt: '2026-12-17T08:02:00.000Z',
          sender: userB,
          sentByMe: false,
        ),
      ];

      final merged = TencentChatService.mergeAndDeduplicateMessages(
        dbMessages: dbMessages,
        tencentMessages: tencentMessages,
      );

      expect(merged.length, 3);
      expect(merged[0].id, 101);
      expect(merged[1].id, 102);
      expect(merged[1].myReaction, '❤️');
      expect(merged[2].externalMsgId, 'tc_msg_xyz_2');
      expect(merged[2].body, 'Fresh Tencent C2C reply');
    });

    test('isDuplicateMessage detects duplicates by both DB id and externalMsgId', () {
      const existing = <DirectMessage>[
        DirectMessage(
          id: 200,
          externalMsgId: 'tc_999',
          conversationId: 5,
          body: 'Hello',
          createdAt: '2026-12-17T08:00:00.000Z',
          sender: userA,
          sentByMe: true,
        ),
      ];

      expect(
        TencentChatService.isDuplicateMessage(
          existing,
          const DirectMessage(
            id: 200,
            conversationId: 5,
            body: 'Hello',
            createdAt: '2026-12-17T08:00:00.000Z',
            sender: userA,
            sentByMe: true,
          ),
        ),
        isTrue,
      );

      expect(
        TencentChatService.isDuplicateMessage(
          existing,
          const DirectMessage(
            id: -88888,
            externalMsgId: 'tc_999',
            conversationId: 5,
            body: 'Hello',
            createdAt: '2026-12-17T08:00:00.000Z',
            sender: userA,
            sentByMe: true,
          ),
        ),
        isTrue,
      );

      expect(
        TencentChatService.isDuplicateMessage(
          existing,
          const DirectMessage(
            id: 201,
            externalMsgId: 'tc_1000',
            conversationId: 5,
            body: 'New message',
            createdAt: '2026-12-17T08:01:00.000Z',
            sender: userB,
            sentByMe: false,
          ),
        ),
        isFalse,
      );
    });

    test('enforces Tencent free-plan media limits (28MB image/voice, 100MB video/file)', () {
      expect(TencentChatService.maxBytesForType('image'), 28 * 1024 * 1024);
      expect(TencentChatService.maxBytesForType('audio'), 28 * 1024 * 1024);
      expect(TencentChatService.maxBytesForType('voice'), 28 * 1024 * 1024);
      expect(TencentChatService.maxBytesForType('video'), 100 * 1024 * 1024);
      expect(TencentChatService.maxBytesForType('file'), 100 * 1024 * 1024);

      expect(TencentChatService.limitExceededMessage('image'), contains('28MB'));
      expect(TencentChatService.limitExceededMessage('audio'), contains('28MB'));
      expect(TencentChatService.limitExceededMessage('video'), contains('100MB'));
      expect(TencentChatService.limitExceededMessage('file'), contains('100MB'));
    });

    test('feature flag disables Tencent readiness cleanly for Socket.IO fallback', () {
      final prev = TencentChatService.featureEnabled;
      try {
        TencentChatService.featureEnabled = false;
        expect(TencentChatService.instance.isReady, isFalse);
      } finally {
        TencentChatService.featureEnabled = prev;
      }
    });
  });
}
