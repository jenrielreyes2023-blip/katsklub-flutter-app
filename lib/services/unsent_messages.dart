import 'feed_service.dart';

/// Messages that must stay hidden even though Tencent's history on this phone
/// may still contain a copy: unsent messages, and chats the user has deleted.
class UnsentMessages {
  UnsentMessages._();

  static final Set<int> _ids = <int>{};
  static final Set<String> _externalIds = <String>{};
  static final Map<int, DateTime> _clearedAtByThread = <int, DateTime>{};

  static void add({int messageId = 0, String? externalMsgId}) {
    if (messageId > 0) _ids.add(messageId);
    final external = (externalMsgId ?? '').trim();
    if (external.isNotEmpty) _externalIds.add(external);
  }

  /// Reads the `unsent` and `clearedAt` fields of a thread response.
  static void readThreadResponse(int threadId, Map<String, dynamic> data) {
    final unsent = data['unsent'];
    if (unsent is List) {
      for (final item in unsent.whereType<Map>()) {
        add(
          messageId: int.tryParse('${item['id'] ?? ''}') ?? 0,
          externalMsgId: item['externalMsgId']?.toString(),
        );
      }
    }
    final clearedAt = DateTime.tryParse('${data['clearedAt'] ?? ''}');
    if (clearedAt != null) _clearedAtByThread[threadId] = clearedAt;
  }

  static bool isUnsent(DirectMessage message) =>
      _ids.contains(message.id) || _externalIds.contains(message.externalMsgId);

  /// For copies read from Tencent, which does not know about deleted chats.
  static bool hidesTencentCopy(DirectMessage message) {
    if (isUnsent(message)) return true;
    final clearedAt = _clearedAtByThread[message.conversationId];
    final createdAt = DateTime.tryParse(message.createdAt);
    return clearedAt != null &&
        createdAt != null &&
        !createdAt.isAfter(clearedAt);
  }

  static void clear() {
    _ids.clear();
    _externalIds.clear();
    _clearedAtByThread.clear();
  }
}
