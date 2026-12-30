import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:socket_io_client/socket_io_client.dart' as io;

import '../config/api_config.dart';
import '../providers/theme_provider.dart';
import '../models/post.dart';
import '../models/post_comment.dart';
import '../models/story.dart';
import '../models/user.dart';
import '../models/user_note.dart';
import 'auth_service.dart';
import 'conversation_theme.dart';
import 'dynamic_bubble_skin_store.dart';
import 'message_sound_service.dart';
import 'presence_service.dart';
import 'push_notification_service.dart';
import 'unsent_messages.dart';

class HomeFeedData {
  const HomeFeedData({
    required this.posts,
    required this.stories,
    required this.unreadNotifications,
    this.postsOffset = 0,
    this.postsLimit = 0,
    this.postsHasMore = false,
  });

  final List<Post> posts;
  final List<Story> stories;
  final int unreadNotifications;
  final int postsOffset;
  final int postsLimit;
  final bool postsHasMore;
}

class SearchResults {
  const SearchResults({
    required this.people,
    required this.hashtags,
    required this.posts,
  });

  final List<User> people;
  final List<HashtagResult> hashtags;
  final List<Post> posts;
}

class HashtagResult {
  const HashtagResult({
    required this.name,
    required this.postCount,
  });

  final String name;
  final int postCount;

  factory HashtagResult.fromJson(Map<String, dynamic> json) {
    return HashtagResult(
      name: (json['name']?.toString().trim() ?? '')
          .replaceFirst(RegExp(r'^#'), ''),
      postCount: _readStaticInt(json['postCount'] ?? json['post_count']),
    );
  }
}

class HashtagFeedResult {
  const HashtagFeedResult({
    required this.hashtag,
    required this.posts,
  });

  final HashtagResult hashtag;
  final List<Post> posts;
}

class MusicSearchResult {
  const MusicSearchResult({
    required this.id,
    required this.title,
    required this.artist,
    required this.artworkUrl,
    required this.previewUrl,
    required this.source,
  });

  final String id;
  final String title;
  final String artist;
  final String artworkUrl;
  final String previewUrl;
  final String source;

  factory MusicSearchResult.fromJson(Map<String, dynamic> json) {
    return MusicSearchResult(
      id: json['id']?.toString() ?? '',
      title: json['title']?.toString().trim() ?? '',
      artist: json['artist']?.toString().trim() ?? '',
      artworkUrl: json['artworkUrl']?.toString().trim() ?? '',
      previewUrl: json['previewUrl']?.toString().trim() ?? '',
      source: json['source']?.toString().trim() ?? '',
    );
  }
}

class FeedPageResult {
  const FeedPageResult({
    required this.posts,
    required this.offset,
    required this.limit,
    required this.hasMore,
    this.totalCount = 0,
  });

  final List<Post> posts;
  final int offset;
  final int limit;
  final bool hasMore;
  final int totalCount;
}

class CommentPageResult {
  const CommentPageResult({
    required this.comments,
    required this.totalCount,
    required this.hasMore,
    required this.nextBeforeId,
  });

  final List<PostComment> comments;
  final int totalCount;
  final bool hasMore;
  final int? nextBeforeId;
}

class CommentRepliesPageResult {
  const CommentRepliesPageResult({
    required this.replies,
    required this.totalCount,
    required this.hasMore,
    required this.nextAfterId,
  });

  final List<PostComment> replies;
  final int totalCount;
  final bool hasMore;
  final int? nextAfterId;
}

class CommentCreateResult {
  const CommentCreateResult({
    required this.comment,
    required this.commentCount,
    this.slideCommentCount,
  });

  final PostComment comment;
  final int commentCount;
  final int? slideCommentCount;
}

class MessageThread {
  const MessageThread({
    required this.id,
    required this.otherUser,
    this.lastMessage,
    this.lastReadAt,
    this.otherLastReadAt,
    this.unreadCount = 0,
    this.isGroup = false,
    this.name = '',
    this.createdBy = '',
    this.members = const <User>[],
    this.state = 'active',
    this.isPinned = false,
    this.pinnedAt,
    this.wallpaperPath,
    this.wallpaperDim = 0.35,
    this.themeId,
    this.userThemes = const <String, String>{},
  });

  final int id;
  final User otherUser;
  final DirectMessage? lastMessage;
  final String? lastReadAt;
  final String? otherLastReadAt;
  final int unreadCount;
  final bool isGroup;
  final String name;
  final String createdBy;
  final List<User> members;
  final String state;
  final bool isPinned;
  final String? pinnedAt;
  final String? wallpaperPath;
  final double wallpaperDim;
  final String? themeId;
  final Map<String, String> userThemes;

  bool get isActive => state == 'active';
  bool get isRequested => state == 'requested';
  bool get isArchived => state == 'archived';

  factory MessageThread.fromJson(Map<String, dynamic> json) {
    final otherUser = json['otherUser'];
    final lastMessage = json['lastMessage'];
    final rawMembers = json['members'];
    final members = rawMembers is List
        ? rawMembers
            .whereType<Map<String, dynamic>>()
            .map(User.fromJson)
            .toList(growable: false)
        : const <User>[];

    final rawUserThemes = json['userThemes'] ??
        (json['theme'] is Map ? (json['theme'] as Map)['userThemes'] : null);
    final userThemes = <String, String>{};
    if (rawUserThemes is Map) {
      rawUserThemes.forEach((key, value) {
        final k = key.toString().trim();
        final v = value?.toString().trim().toLowerCase() ?? '';
        if (k.isNotEmpty && v.isNotEmpty) {
          userThemes[k] = v;
        }
      });
    }

    return MessageThread(
      id: _readStaticInt(json['id']),
      otherUser: otherUser is Map<String, dynamic>
          ? User.fromJson(otherUser)
          : User.fromJson(const <String, dynamic>{}),
      lastMessage: lastMessage is Map<String, dynamic>
          ? DirectMessage.fromJson(lastMessage)
          : null,
      lastReadAt: json['lastReadAt']?.toString(),
      otherLastReadAt: json['otherLastReadAt']?.toString(),
      unreadCount: _readStaticInt(json['unreadCount']),
      isGroup: json['isGroup'] == true,
      name: json['name']?.toString() ?? '',
      createdBy: json['createdBy']?.toString() ?? '',
      members: members,
      state: json['state']?.toString().trim().isNotEmpty == true
          ? json['state'].toString().trim()
          : (json['isArchived'] == true ? 'archived' : 'active'),
      isPinned: json['isPinned'] == true || json['is_pinned'] == true,
      pinnedAt: (json['pinnedAt'] ?? json['pinned_at'])?.toString(),
      wallpaperPath: (json['wallpaperPath']?.toString() == 'none' ||
              json['wallpaperPath']?.toString().isEmpty == true)
          ? null
          : json['wallpaperPath']?.toString(),
      wallpaperDim: json['wallpaperDim'] is num
          ? (json['wallpaperDim'] as num).toDouble()
          : (double.tryParse(json['wallpaperDim']?.toString() ?? '') ?? 0.35),
      themeId: json['themeId']?.toString(),
      userThemes: userThemes,
    );
  }

  MessageThread copyWith({
    int? id,
    User? otherUser,
    DirectMessage? lastMessage,
    String? lastReadAt,
    String? otherLastReadAt,
    int? unreadCount,
    bool? isGroup,
    String? name,
    String? createdBy,
    List<User>? members,
    String? state,
    bool? isPinned,
    String? pinnedAt,
    bool clearPinnedAt = false,
    String? wallpaperPath,
    double? wallpaperDim,
    String? themeId,
    Map<String, String>? userThemes,
  }) {
    return MessageThread(
      id: id ?? this.id,
      otherUser: otherUser ?? this.otherUser,
      lastMessage: lastMessage ?? this.lastMessage,
      lastReadAt: lastReadAt ?? this.lastReadAt,
      otherLastReadAt: otherLastReadAt ?? this.otherLastReadAt,
      unreadCount: unreadCount ?? this.unreadCount,
      isGroup: isGroup ?? this.isGroup,
      name: name ?? this.name,
      createdBy: createdBy ?? this.createdBy,
      members: members ?? this.members,
      state: state ?? this.state,
      isPinned: isPinned ?? this.isPinned,
      pinnedAt: clearPinnedAt ? null : (pinnedAt ?? this.pinnedAt),
      wallpaperPath: wallpaperPath ?? this.wallpaperPath,
      wallpaperDim: wallpaperDim ?? this.wallpaperDim,
      themeId: themeId ?? this.themeId,
      userThemes: userThemes ?? this.userThemes,
    );
  }
}

class DirectMessageAttachment {
  const DirectMessageAttachment({
    required this.url,
    required this.type,
    required this.name,
    required this.mime,
    required this.size,
  });

  final String url;
  final String type;
  final String name;
  final String mime;
  final int size;

  bool get isImage => type == 'image' || mime.startsWith('image/');
  bool get isAudio {
    final t = type.toLowerCase().trim();
    final m = mime.toLowerCase().trim();
    final u = url.toLowerCase().trim();
    final n = name.toLowerCase().trim();
    return t == 'audio' ||
        t == 'voice' ||
        t == 'voice_note' ||
        t == 'voice-note' ||
        m.startsWith('audio/') ||
        u.endsWith('.m4a') ||
        u.endsWith('.mp3') ||
        u.endsWith('.aac') ||
        u.endsWith('.ogg') ||
        u.endsWith('.wav') ||
        n.endsWith('.m4a') ||
        n.endsWith('.mp3') ||
        n.endsWith('.aac') ||
        n.endsWith('.ogg') ||
        n.endsWith('.wav');
  }
  bool get isVideo => type == 'video' || mime.startsWith('video/');

  factory DirectMessageAttachment.fromJson(Map<String, dynamic> json) {
    final rawUrl = _readStaticString(json['url'] ?? json['attachmentUrl'] ?? json['attachment_url'] ?? json['mediaUrl'] ?? json['media_url']);
    final rawType = _readStaticString(json['type'] ?? json['attachmentType'] ?? json['attachment_type'] ?? json['mediaType'] ?? json['media_type']);
    final rawName = _readStaticString(json['name'] ?? json['attachmentName'] ?? json['attachment_name']);
    final rawMime = _readStaticString(json['mime'] ?? json['attachmentMime'] ?? json['attachment_mime']);
    final rawSize = _readStaticInt(json['size'] ?? json['attachmentSize'] ?? json['attachment_size']);
    return DirectMessageAttachment(
      url: rawUrl,
      type: rawType.isNotEmpty
          ? rawType
          : (rawUrl.endsWith('.m4a') || rawUrl.endsWith('.mp3') || rawUrl.endsWith('.aac') || rawUrl.endsWith('.wav') ? 'audio' : 'image'),
      name: rawName,
      mime: rawMime.isNotEmpty
          ? rawMime
          : (rawUrl.endsWith('.m4a')
              ? 'audio/m4a'
              : (rawUrl.endsWith('.mp3')
                  ? 'audio/mp3'
                  // Guessing "image" for a file or video would show a broken photo
                  : (rawType.isEmpty || rawType == 'image' ? 'image/jpeg' : ''))),
      size: rawSize,
    );
  }
}

class MessageReplyRef {
  const MessageReplyRef({
    required this.id,
    required this.body,
    required this.senderDisplayName,
    required this.sentByMe,
  });

  final int id;
  final String body;
  final String senderDisplayName;
  final bool sentByMe;

  static MessageReplyRef? fromJson(dynamic raw) {
    if (raw is! Map<String, dynamic>) return null;
    final id = _readStaticInt(raw['id']);
    if (id <= 0) return null;
    final sender = raw['sender'];
    String name = (raw['senderDisplayName'] ?? raw['sender_display_name'] ?? raw['senderFullName'] ?? raw['senderUsername'] ?? '').toString();
    if (name.isEmpty && sender is Map) {
      name = (sender['fullName'] ?? sender['username'] ?? '').toString();
    }
    final myId = AuthService.currentUserIdSync;
    final senderId = (sender is Map ? sender['id']?.toString() : null) ?? raw['senderId']?.toString() ?? raw['sender_id']?.toString() ?? '';
    final bool isSentByMe = (myId.isNotEmpty && senderId.isNotEmpty) ? (myId == senderId) : (raw['sentByMe'] == true);

    return MessageReplyRef(
      id: id,
      body: (raw['body'] ?? raw['text'] ?? '').toString(),
      senderDisplayName: name.isNotEmpty ? name : (isSentByMe ? 'You' : 'User'),
      sentByMe: isSentByMe,
    );
  }
}

class MessageReaction {
  const MessageReaction({
    required this.userId,
    required this.emoji,
    this.username,
    this.fullName,
    this.avatarUrl,
  });

  final String userId;
  final String emoji;
  final String? username;
  final String? fullName;
  final String? avatarUrl;

  String get displayName {
    final fn = (fullName ?? '').trim();
    if (fn.isNotEmpty) return fn;
    final un = (username ?? '').trim();
    if (un.isNotEmpty) return un;
    return '';
  }

  factory MessageReaction.fromJson(Map<String, dynamic> json) {
    final fn = (json['fullName'] ?? json['full_name'])?.toString().trim();
    final un = json['username']?.toString().trim();
    final av = (json['avatarUrl'] ?? json['avatar_url'])?.toString().trim();
    return MessageReaction(
      userId: json['userId']?.toString() ?? json['user_id']?.toString() ?? '',
      emoji: json['emoji']?.toString() ?? '',
      username: (un != null && un.isNotEmpty) ? un : null,
      fullName: (fn != null && fn.isNotEmpty) ? fn : null,
      avatarUrl: (av != null && av.isNotEmpty) ? av : null,
    );
  }
}

class ReactionSummary {
  const ReactionSummary({
    required this.emoji,
    required this.count,
  });

  final String emoji;
  final int count;

  factory ReactionSummary.fromJson(Map<String, dynamic> json) {
    return ReactionSummary(
      emoji: json['emoji']?.toString() ?? '',
      count: _readStaticInt(json['count'] ?? json['cnt']),
    );
  }
}

class DirectMessage {
  const DirectMessage({
    required this.id,
    required this.conversationId,
    required this.body,
    required this.createdAt,
    required this.sender,
    required this.sentByMe,
    this.attachment,
    this.attachments = const <DirectMessageAttachment>[],
    this.seenByOther = false,
    this.replyTo,
    this.myReaction,
    this.reactions = const <MessageReaction>[],
    this.reactionSummary = const <ReactionSummary>[],
    this.isEdited = false,
    this.editedAt,
    this.metadata,
    this.externalMsgId,
  });

  final int id;
  final int conversationId;
  final String body;
  final String createdAt;
  final User sender;
  final bool sentByMe;
  final DirectMessageAttachment? attachment;
  final List<DirectMessageAttachment> attachments;
  final bool seenByOther;
  final MessageReplyRef? replyTo;
  final String? myReaction;
  final List<MessageReaction> reactions;
  final List<ReactionSummary> reactionSummary;
  final bool isEdited;
  final String? editedAt;
  final Map<String, dynamic>? metadata;
  final String? externalMsgId;

  bool get isRoomInvite =>
      metadata != null && metadata!['type']?.toString() == 'room_invite';

  bool get isBadgeReward =>
      metadata != null && metadata!['type']?.toString() == 'badge_reward';

  DirectMessage copyWith({
    int? id,
    int? conversationId,
    String? body,
    String? createdAt,
    User? sender,
    bool? sentByMe,
    DirectMessageAttachment? attachment,
    List<DirectMessageAttachment>? attachments,
    bool? seenByOther,
    MessageReplyRef? replyTo,
    String? myReaction,
    List<MessageReaction>? reactions,
    List<ReactionSummary>? reactionSummary,
    bool? isEdited,
    String? editedAt,
    Map<String, dynamic>? metadata,
    String? externalMsgId,
  }) {
    return DirectMessage(
      id: id ?? this.id,
      conversationId: conversationId ?? this.conversationId,
      body: body ?? this.body,
      createdAt: createdAt ?? this.createdAt,
      sender: sender ?? this.sender,
      sentByMe: sentByMe ?? this.sentByMe,
      attachment: attachment ?? this.attachment,
      attachments: attachments ?? this.attachments,
      seenByOther: seenByOther ?? this.seenByOther,
      replyTo: replyTo ?? this.replyTo,
      myReaction: myReaction ?? this.myReaction,
      reactions: reactions ?? this.reactions,
      reactionSummary: reactionSummary ?? this.reactionSummary,
      isEdited: isEdited ?? this.isEdited,
      editedAt: editedAt ?? this.editedAt,
      metadata: metadata ?? this.metadata,
      externalMsgId: externalMsgId ?? this.externalMsgId,
    );
  }

  factory DirectMessage.fromJson(Map<String, dynamic> json) {
    final sender = json['sender'];
    final parsedAttachments = <DirectMessageAttachment>[];
    final attachmentItems = json['attachments'] ?? json['attachmentItems'];
    if (attachmentItems is List) {
      for (final item in attachmentItems) {
        if (item is Map<String, dynamic>) {
          final attachment = DirectMessageAttachment.fromJson(item);
          if (attachment.url.isNotEmpty) {
            parsedAttachments.add(attachment);
          }
        }
      }
    }

    final attachmentUrl = _readStaticString(
      json['attachmentUrl'] ?? json['attachment_url'] ?? json['mediaUrl'] ?? json['media_url'],
    );
    if (parsedAttachments.isEmpty && attachmentUrl.isNotEmpty) {
      final rawType = _readStaticString(
        json['attachmentType'] ?? json['attachment_type'] ?? json['mediaType'] ?? json['media_type'],
      );
      parsedAttachments.add(
        DirectMessageAttachment(
          url: attachmentUrl,
          type: rawType.isNotEmpty
              ? rawType
              : (attachmentUrl.endsWith('.m4a') || attachmentUrl.endsWith('.mp3') || attachmentUrl.endsWith('.aac') || attachmentUrl.endsWith('.wav') ? 'audio' : 'image'),
          name: _readStaticString(
            json['attachmentName'] ?? json['attachment_name'],
          ),
          mime: _readStaticString(
            json['attachmentMime'] ?? json['attachment_mime'],
          ),
          size: _readStaticInt(
            json['attachmentSize'] ?? json['attachment_size'],
          ),
        ),
      );
    }

    final parsedReactions = <MessageReaction>[];
    if (json['reactions'] is List) {
      for (final r in json['reactions']) {
        if (r is Map<String, dynamic>) {
          parsedReactions.add(MessageReaction.fromJson(r));
        }
      }
    }

    final parsedSummary = <ReactionSummary>[];
    final summaryRaw = json['reactionSummary'] ?? json['reaction_summary'];
    if (summaryRaw is List) {
      for (final s in summaryRaw) {
        if (s is Map<String, dynamic>) {
          parsedSummary.add(ReactionSummary.fromJson(s));
        }
      }
    }

    final myReaction = json['myReaction']?.toString() ?? json['my_reaction']?.toString() ?? json['reaction']?.toString();

    final myId = AuthService.currentUserIdSync;
    final senderId = (sender is Map<String, dynamic> ? sender['id']?.toString() : null) ??
        json['senderId']?.toString() ??
        json['sender_id']?.toString() ??
        '';

    final bool isSentByMe = (myId.isNotEmpty && senderId.isNotEmpty)
        ? (myId == senderId)
        : (json['sentByMe'] == true);

    Map<String, dynamic>? parsedMetadata;
    final rawMeta = json['metadata'];
    if (rawMeta is Map) {
      parsedMetadata = Map<String, dynamic>.from(
        rawMeta.map((k, v) => MapEntry(k.toString(), v)),
      );
    } else if (rawMeta is String && rawMeta.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(rawMeta);
        if (decoded is Map) {
          parsedMetadata = Map<String, dynamic>.from(
            decoded.map((k, v) => MapEntry(k.toString(), v)),
          );
        }
      } catch (_) {}
    }

    return DirectMessage(
      id: _readStaticInt(json['id']),
      conversationId: _readStaticInt(
        json['conversationId'] ?? json['threadId'] ?? json['thread_id'],
      ),
      body: json['body']?.toString() ?? '',
      createdAt: json['createdAt']?.toString() ?? '',
      sender: sender is Map<String, dynamic>
          ? User.fromJson(sender)
          : User.fromJson(const <String, dynamic>{}),
      sentByMe: isSentByMe,
      attachment: parsedAttachments.isEmpty ? null : parsedAttachments.first,
      attachments: List<DirectMessageAttachment>.unmodifiable(
        parsedAttachments,
      ),
      seenByOther: json['seenByOther'] == true,
      replyTo: MessageReplyRef.fromJson(json['replyTo']),
      myReaction: myReaction,
      reactions: List<MessageReaction>.unmodifiable(parsedReactions),
      reactionSummary: List<ReactionSummary>.unmodifiable(parsedSummary),
      isEdited: json['isEdited'] == true || json['is_edited'] == true,
      editedAt: json['editedAt']?.toString() ?? json['edited_at']?.toString(),
      metadata: parsedMetadata,
      externalMsgId: _readStaticString(
        json['externalMsgId'] ?? json['external_msg_id'],
      ).isNotEmpty
          ? _readStaticString(
              json['externalMsgId'] ?? json['external_msg_id'],
            )
          : null,
    );
  }
}

class MessageThreadPage {
  const MessageThreadPage({
    required this.thread,
    required this.messages,
  });

  final MessageThread thread;
  final List<DirectMessage> messages;

  int? get oldestMessageId => messages.isEmpty
      ? null
      : messages.map((m) => m.id).reduce((a, b) => a < b ? a : b);
}

class CommentCountChange {
  const CommentCountChange({
    required this.postId,
    required this.commentCount,
  });

  final String postId;
  final int commentCount;
}

class ProfileStatsChange {
  const ProfileStatsChange({
    required this.username,
    this.followersCount,
    this.followingCount,
    this.isFollowing,
    this.user,
  });

  final String username;
  final int? followersCount;
  final int? followingCount;
  final bool? isFollowing;
  final User? user;
}

class DirectMessageEvent {
  const DirectMessageEvent({
    required this.threadId,
    required this.message,
    this.thread,
  });

  final int threadId;
  final DirectMessage message;
  final MessageThread? thread;
}

class DirectMessageReadEvent {
  const DirectMessageReadEvent({
    required this.threadId,
    required this.readerUserId,
    required this.readAt,
  });

  final int threadId;
  final String readerUserId;
  final String readAt;
}

class DirectTypingEvent {
  const DirectTypingEvent({
    required this.threadId,
    required this.userId,
    required this.typing,
  });

  final int threadId;
  final String userId;
  final bool typing;
}

class DirectMessageReactionEvent {
  const DirectMessageReactionEvent({
    required this.threadId,
    required this.messageId,
    required this.userId,
    this.myReaction,
    this.reactions = const <MessageReaction>[],
    this.reactionSummary = const <ReactionSummary>[],
  });

  final int threadId;
  final int messageId;
  final String userId;
  final String? myReaction;
  final List<MessageReaction> reactions;
  final List<ReactionSummary> reactionSummary;
}

class DirectMessageDeletedEvent {
  const DirectMessageDeletedEvent({
    required this.messageId,
    this.externalMsgId,
  });

  /// 0 when only the Tencent id is known.
  final int messageId;
  final String? externalMsgId;

  bool matches(DirectMessage message) {
    if (messageId > 0 && message.id == messageId) return true;
    final external = (externalMsgId ?? '').trim();
    return external.isNotEmpty && message.externalMsgId == external;
  }
}

/// The chat list could not be loaded, which is not the same as having no chats.
class MessageThreadsLoadException implements Exception {
  const MessageThreadsLoadException();
}

class DirectMessageEditedEvent {
  const DirectMessageEditedEvent({
    required this.threadId,
    required this.messageId,
    required this.body,
    required this.isEdited,
    this.editedAt,
  });

  final int threadId;
  final int messageId;
  final String body;
  final bool isEdited;
  final String? editedAt;
}

class UserBubbleThemeEvent {
  const UserBubbleThemeEvent({
    required this.userId,
    this.username = '',
    this.bubbleTheme,
  });

  final String userId;
  final String username;
  final String? bubbleTheme;
}

class ThreadThemeUpdatedEvent {
  const ThreadThemeUpdatedEvent({
    required this.threadId,
    required this.userId,
    required this.themeId,
    required this.userThemes,
  });

  final int threadId;
  final String userId;
  final String themeId;
  final Map<String, String> userThemes;
}

class _UnsavedDm {
  _UnsavedDm(this.threadId, {required this.wasRead});

  final int threadId;
  bool wasRead;
}

class FeedService {
  static const String _cachedDiscoverPostsKey = 'cached_discover_posts';
  static const String _cachedHomePostsKey = 'cached_home_posts';
  static const String _cachedStoriesKey = 'cached_stories';
  static const String _cachedHiddenPostsKey = 'cached_hidden_post_ids';
  static final Set<String> _hiddenPostIds = <String>{};
  static bool _hiddenPostIdsLoaded = false;

  static Future<void> _ensureHiddenPostsLoaded() async {
    if (_hiddenPostIdsLoaded) return;
    _hiddenPostIdsLoaded = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final list = prefs.getStringList(_cachedHiddenPostsKey);
      if (list != null && list.isNotEmpty) {
        _hiddenPostIds.addAll(list);
      }
    } catch (_) {}
  }
  static final StreamController<String> _postDeletedController =
      StreamController<String>.broadcast();
  static final StreamController<String> _postHiddenController =
      StreamController<String>.broadcast();
  static final StreamController<Post> _postCreatedController =
      StreamController<Post>.broadcast();
  static final StreamController<Post> _postUpdatedController =
      StreamController<Post>.broadcast();
  static final StreamController<CommentCountChange>
      _commentCountChangedController =
      StreamController<CommentCountChange>.broadcast();
  static final StreamController<ProfileStatsChange>
      _profileStatsChangedController =
      StreamController<ProfileStatsChange>.broadcast();
  static final StreamController<void> _postcardThemesResetController =
      StreamController<void>.broadcast();
  static final StreamController<void> _storyCreatedController =
      StreamController<void>.broadcast();
  static final StreamController<String> _storyViewedController =
      StreamController<String>.broadcast();
  static final StreamController<DirectMessageEvent> _dmMessageController =
      StreamController<DirectMessageEvent>.broadcast();
  static final StreamController<DirectMessageEvent> _dmMessageSyncedController =
      StreamController<DirectMessageEvent>.broadcast();
  static final StreamController<MessageThread> _dmThreadUpdatedController =
      StreamController<MessageThread>.broadcast();
  static final StreamController<DirectTypingEvent> _dmTypingController =
      StreamController<DirectTypingEvent>.broadcast();
  static final StreamController<DirectMessageReadEvent> _dmReadController =
      StreamController<DirectMessageReadEvent>.broadcast();
  static final StreamController<DirectMessageReactionEvent> _dmReactionController =
      StreamController<DirectMessageReactionEvent>.broadcast();
  static final StreamController<DirectMessageDeletedEvent>
      _dmDeletedController =
      StreamController<DirectMessageDeletedEvent>.broadcast();
  static final StreamController<DirectMessageEditedEvent>
      _dmEditedController =
      StreamController<DirectMessageEditedEvent>.broadcast();
  static final StreamController<void> _notesUpdatedController =
      StreamController<void>.broadcast();
  static final StreamController<UserBubbleThemeEvent>
      _userBubbleThemeController =
      StreamController<UserBubbleThemeEvent>.broadcast();
  static final StreamController<ThreadThemeUpdatedEvent>
      _dmThreadThemeUpdatedController =
      StreamController<ThreadThemeUpdatedEvent>.broadcast();
  static final StreamController<Map<String, dynamic>>
      _notificationReceivedController =
      StreamController<Map<String, dynamic>>.broadcast();
  static final ValueNotifier<int> unreadNotificationsNotifier =
      ValueNotifier<int>(0);
  static final ValueNotifier<int> unreadMessagesNotifier =
      ValueNotifier<int>(0);
  static final Map<int, int> _unreadByThread = <int, int>{};
  static final Set<int> _pendingReadThreadIds = <int>{};
  static final Map<int, DateTime> _recentlyReadThreadAt = <int, DateTime>{};
  static final Set<String> _seenExternalDmMsgIds = <String>{};

  /// Received Tencent messages the backend has not confirmed saving yet, by
  /// Tencent id. They arrive before they are saved, so reading them now would
  /// store a read time older than the message and leave the chat unread.
  static final Map<String, _UnsavedDm> _unsavedDms = <String, _UnsavedDm>{};

  static bool _isViewingThread(int threadId) =>
      isAppInForeground && threadId > 0 && activeChatThreadId == threadId;

  /// The unread count known on this phone, or null when the chat is unknown.
  static int? unreadCountInMemory(int threadId) => _unreadByThread[threadId];

  /// False when this message was already shown, e.g. received through Tencent.
  @visibleForTesting
  static bool acceptSocketMessage(DirectMessage message, int threadId) {
    if (message.id > 0 && !_seenDmMessageIds.add(message.id)) return false;
    final externalId = (message.externalMsgId ?? '').trim();
    if (externalId.isEmpty) return true;
    // It is saved now, so a read from before this moment has to be sent again
    final wasRead = _unsavedDms.remove(externalId)?.wasRead ?? false;
    if (wasRead) unawaited(FeedService().markThreadRead(threadId));
    final isNewExternal = markExternalDmSeen(externalId);
    if (!isNewExternal && message.id > 0) {
      _dmMessageSyncedController.add(
        DirectMessageEvent(threadId: threadId, message: message),
      );
    }
    return isNewExternal;
  }

  static bool markExternalDmSeen(String? externalMsgId) {
    final clean = (externalMsgId ?? '').trim();
    if (clean.isEmpty) return true;
    final added = _seenExternalDmMsgIds.add(clean);
    if (_seenExternalDmMsgIds.length > 300) {
      _seenExternalDmMsgIds.remove(_seenExternalDmMsgIds.first);
    }
    return added;
  }

  /// Injects a DM event from an external transport (Tencent Cloud Chat SDK)
  /// into FeedService's shared dmMessageStream with deduplication.
  static void emitExternalDirectMessage(DirectMessageEvent event) {
    final msg = event.message;
    if (UnsentMessages.isUnsent(msg)) return;
    if (msg.id > 0 && !_seenDmMessageIds.add(msg.id)) {
      return;
    }
    if (_seenDmMessageIds.length > 200) {
      _seenDmMessageIds.remove(_seenDmMessageIds.first);
    }
    if ((msg.externalMsgId ?? '').isNotEmpty &&
        !markExternalDmSeen(msg.externalMsgId)) {
      return;
    }

    final resolvedThreadId =
        event.threadId > 0 ? event.threadId : msg.conversationId;
    final isViewingThisThread = _isViewingThread(resolvedThreadId);

    if (!msg.sentByMe && resolvedThreadId > 0) {
      final externalId = (msg.externalMsgId ?? '').trim();
      if (externalId.isNotEmpty) {
        _unsavedDms[externalId] =
            _UnsavedDm(resolvedThreadId, wasRead: isViewingThisThread);
        if (_unsavedDms.length > 100) {
          _unsavedDms.remove(_unsavedDms.keys.first);
        }
      }
      if (isViewingThisThread) {
        _unreadByThread[resolvedThreadId] = 0;
      } else {
        _unreadByThread[resolvedThreadId] =
            (_unreadByThread[resolvedThreadId] ?? 0) + 1;
      }
      _recomputeUnreadMessagesTotal();
    }

    _dmMessageController.add(event);

    if (!msg.sentByMe && isAppInForeground) {
      if (activeChatThreadId == resolvedThreadId) {
        MessageSoundService.playIncoming();
      }
    }
  }

  /// Hides an unsent message everywhere in the app, now and after reloads.
  static void emitMessageUnsent({int messageId = 0, String? externalMsgId}) {
    UnsentMessages.add(messageId: messageId, externalMsgId: externalMsgId);
    _dmDeletedController.add(
      DirectMessageDeletedEvent(
        messageId: messageId,
        externalMsgId: externalMsgId,
      ),
    );
  }

  static void emitExternalReadEvent(DirectMessageReadEvent event) {
    _dmReadController.add(event);
  }

  static void _recomputeUnreadMessagesTotal() {
    int total = 0;
    for (final n in _unreadByThread.values) {
      if (n > 0) total += n;
    }
    if (unreadMessagesNotifier.value != total) {
      unreadMessagesNotifier.value = total;
    }
  }

  static void _markThreadReadInMemory(int threadId) {
    if (threadId <= 0) return;
    final now = DateTime.now();
    _recentlyReadThreadAt[threadId] = now;
    _unreadByThread[threadId] = 0;
    for (final dm in _unsavedDms.values) {
      if (dm.threadId == threadId) dm.wasRead = true;
    }
    _recomputeUnreadMessagesTotal();
    _dmReadController.add(
      DirectMessageReadEvent(
        threadId: threadId,
        readerUserId: AuthService.currentUserIdSync,
        readAt: now.toIso8601String(),
      ),
    );
  }

  static final ValueNotifier<List<Map<String, dynamic>>> notificationsNotifier =
      ValueNotifier<List<Map<String, dynamic>>>(const []);
  static io.Socket? _socket;
  static bool _realtimeInitialized = false;
  static String? _realtimeAuthToken;
  static Future<void>? _realtimeSyncInFlight;
  static final Set<int> _seenDmMessageIds = <int>{};
  static final Set<String> _seenNotificationIds = <String>{};
  static Timer? _notificationsPollTimer;
  static bool isAppInForeground = true;
  static int? activeChatThreadId;

  final http.Client _client;
  final AuthService _authService;

  FeedService({http.Client? client, AuthService? authService})
      : _client = client ?? http.Client(),
        _authService = authService ?? AuthService() {
    unawaited(_ensureHiddenPostsLoaded());
  }

  static Stream<String> get postDeletedStream => _postDeletedController.stream;
  static Stream<String> get postHiddenStream => _postHiddenController.stream;
  static Stream<Post> get postCreatedStream => _postCreatedController.stream;
  static Stream<Post> get postUpdatedStream => _postUpdatedController.stream;
  static Stream<CommentCountChange> get commentCountChangedStream =>
      _commentCountChangedController.stream;
  static Stream<ProfileStatsChange> get profileStatsChangedStream =>
      _profileStatsChangedController.stream;
  static Stream<void> get postcardThemesResetStream =>
      _postcardThemesResetController.stream;
  static Stream<void> get storyCreatedStream => _storyCreatedController.stream;
  static Stream<String> get storyViewedStream => _storyViewedController.stream;
  static Stream<DirectMessageEvent> get dmMessageStream =>
      _dmMessageController.stream;
  static Stream<DirectMessageEvent> get dmMessageSyncedStream =>
      _dmMessageSyncedController.stream;
  static Stream<MessageThread> get dmThreadUpdatedStream =>
      _dmThreadUpdatedController.stream;
  static Stream<DirectTypingEvent> get dmTypingStream =>
      _dmTypingController.stream;
  static Stream<DirectMessageReadEvent> get dmReadStream =>
      _dmReadController.stream;
  static Stream<DirectMessageReactionEvent> get dmReactionStream =>
      _dmReactionController.stream;
  static  Stream<DirectMessageDeletedEvent> get onDmMessageDeleted =>
      _dmDeletedController.stream;
  Stream<DirectMessageEditedEvent> get onDmMessageEdited =>
      _dmEditedController.stream;
  static Stream<void> get notesUpdatedStream => _notesUpdatedController.stream;
  static Stream<UserBubbleThemeEvent> get userBubbleThemeStream =>
      _userBubbleThemeController.stream;
  static Stream<ThreadThemeUpdatedEvent> get dmThreadThemeUpdatedStream =>
      _dmThreadThemeUpdatedController.stream;

  static void _emitUserBubbleThemeChange({
    required String userId,
    String username = '',
    String? bubbleTheme,
  }) {
    if (userId.isEmpty) return;
    final normalized = (bubbleTheme ?? '').trim().toLowerCase();
    _userBubbleThemeController.add(
      UserBubbleThemeEvent(
        userId: userId,
        username: username,
        bubbleTheme: normalized.isEmpty ? null : normalized,
      ),
    );
  }
  static Stream<Map<String, dynamic>> get notificationReceivedStream =>
      _notificationReceivedController.stream;

  static void notifyPostcardThemesReset() {
    _postcardThemesResetController.add(null);
  }

  static void notifyStoryCreated() {
    _storyCreatedController.add(null);
  }

  static void notifyStoryViewed(String storyId) {
    final cleanId = storyId.trim();
    if (cleanId.isNotEmpty) {
      _storyViewedController.add(cleanId);
    }
  }

  static void notifyPostDeleted(String postId) {
    final cleanPostId = postId.trim();
    if (cleanPostId.isNotEmpty) {
      _postDeletedController.add(cleanPostId);
    }
  }

  static void notifyPostHidden(String postId) {
    final cleanPostId = postId.trim();
    if (cleanPostId.isNotEmpty) {
      _postHiddenController.add(cleanPostId);
    }
  }

  static void notifyPostCreated(Post post) {
    if (post.id.trim().isNotEmpty) {
      _postCreatedController.add(post);
    }
  }

  static void notifyPostUpdated(Post post) {
    if (post.id.trim().isNotEmpty) {
      _postUpdatedController.add(post);
    }
  }

  static void notifyCommentCountChanged({
    required String postId,
    required int commentCount,
  }) {
    final cleanPostId = postId.trim();
    if (cleanPostId.isNotEmpty) {
      _commentCountChangedController.add(
        CommentCountChange(
          postId: cleanPostId,
          commentCount: commentCount,
        ),
      );
    }
  }

  static io.Socket? getSocket() => _socket;

  @visibleForTesting
  static set debugSocket(io.Socket? socket) => _socket = socket;

  static final List<void Function(io.Socket)> _onSocketConnectedCallbacks = [];

  static void onSocketReady(void Function(io.Socket) callback) {
    if (_socket != null) {
      try {
        callback(_socket!);
      } catch (_) {}
    }
    _onSocketConnectedCallbacks.add(callback);
  }

  static void notifyProfileStatsChanged({
    required String username,
    int? followersCount,
    int? followingCount,
    bool? isFollowing,
    User? user,
  }) {
    final cleanUsername = username.trim().toLowerCase();
    if (cleanUsername.isEmpty) {
      return;
    }

    _profileStatsChangedController.add(
      ProfileStatsChange(
        username: cleanUsername,
        followersCount: followersCount,
        followingCount: followingCount,
        isFollowing: isFollowing,
        user: user,
      ),
    );
  }

  static Future<void> ensureRealtimeSync() {
    final inFlight = _realtimeSyncInFlight;
    if (inFlight != null) {
      return inFlight;
    }
    final future = _ensureRealtimeSyncInternal();
    _realtimeSyncInFlight = future;
    future.whenComplete(() {
      if (identical(_realtimeSyncInFlight, future)) {
        _realtimeSyncInFlight = null;
      }
    });
    return future;
  }

  static Future<void> _ensureRealtimeSyncInternal() async {
    final service = FeedService();
    final token = await service._authService.getToken();

    if (token == null || token.isEmpty) {
      await resetRealtimeSync();
      return;
    }

    if (_realtimeInitialized &&
        _socket != null &&
        _realtimeAuthToken == token) {
      return;
    }

    await resetRealtimeSync(clearNotifiers: false);

    _realtimeInitialized = true;
    _realtimeAuthToken = token;

    // Pre-load message ping sounds so the first message doesn't miss the cue.
    MessageSoundService.ensureInitialized();
    unawaited(DynamicBubbleSkinStore.ensureInitialized());

    final socketOptions = io.OptionBuilder()
        .setTransports(['websocket'])
        .disableAutoConnect()
        .enableForceNew()
        .enableWithCredentials()
        .setAuth({'token': token})
        .setQuery({'token': token})
        .setExtraHeaders({'Authorization': 'Bearer $token'})
        .setTransportOptions({
          'websocket': {
            'extraHeaders': {'Authorization': 'Bearer $token'},
          },
        })
        .build();

    final socket = io.io(
      ApiConfig.apiBaseUrl,
      socketOptions,
    );

    socket.onConnect((_) async {
      try {
        final currentUser = await service._authService.getSavedUser();
        socket.emit('auth', {
          'token': token,
          'userId': currentUser?.id,
        });
      } catch (_) {}

      for (final cb in List.of(_onSocketConnectedCallbacks)) {
        try {
          cb(socket);
        } catch (_) {}
      }
      await service.refreshUnreadNotificationsCount();
      if (notificationsNotifier.value.isNotEmpty) {
        await service.loadNotifications();
      }
      // Seed unread DM count
      try {
        await service.loadMessageThreads();
      } catch (_) {}
      // Preload following cache so reel friend reaction overlays render immediately
      unawaited(service.loadFollowingCache());
    });

    socket.on('notification:new', (payload) {
      if (payload is! Map) {
        return;
      }

      final notification = Map<String, dynamic>.from(
        payload.map((key, value) => MapEntry(key.toString(), value)),
      );
      final notifId = (notification['id'] ?? '').toString().trim();
      final isDuplicate =
          notifId.isNotEmpty && !_seenNotificationIds.add(notifId);
      if (_seenNotificationIds.length > 200) {
        _seenNotificationIds.remove(_seenNotificationIds.first);
      }
      _upsertNotification(notification);
      if (!isDuplicate && notification['isRead'] != true) {
        unreadNotificationsNotifier.value =
            unreadNotificationsNotifier.value + 1;
        if (isAppInForeground) {
          MessageSoundService.playNotification();
        }
        _notificationReceivedController.add(notification);
      }
    });

    socket.on('notification:unread-count', (payload) {
      if (payload is! Map) {
        return;
      }

      final count = _readStaticInt(payload['unreadCount'] ?? payload['count']);
      unreadNotificationsNotifier.value = count < 0 ? 0 : count;
    });

    socket.on('dm:message', (payload) {
      if (payload is! Map) {
        return;
      }

      final map = Map<String, dynamic>.from(
        payload.map((key, value) => MapEntry(key.toString(), value)),
      );
      final messageJson = map['message'];
      if (messageJson is! Map) {
        return;
      }

      final threadId = _readStaticInt(map['threadId']);
      final message = DirectMessage.fromJson(
        Map<String, dynamic>.from(
          messageJson.map((key, value) => MapEntry(key.toString(), value)),
        ),
      );
      final resolvedThreadId = threadId > 0 ? threadId : message.conversationId;
      if (!acceptSocketMessage(message, resolvedThreadId)) {
        return;
      }
      if (_seenDmMessageIds.length > 200) {
        _seenDmMessageIds.remove(_seenDmMessageIds.first);
      }

      final isViewingThisThread = _isViewingThread(resolvedThreadId);

      MessageThread? thread;
      final threadJson = map['thread'];
      if (threadJson is Map) {
        thread = MessageThread.fromJson(
          Map<String, dynamic>.from(
            threadJson.map((key, value) => MapEntry(key.toString(), value)),
          ),
        );
        final effectiveThread =
            isViewingThisThread ? thread.copyWith(unreadCount: 0) : thread;
        _unreadByThread[effectiveThread.id] = effectiveThread.unreadCount;
        _recomputeUnreadMessagesTotal();
        _dmThreadUpdatedController.add(effectiveThread);
        thread = effectiveThread;
      } else if (!message.sentByMe) {
        if (resolvedThreadId > 0) {
          if (isViewingThisThread) {
            _unreadByThread[resolvedThreadId] = 0;
          } else {
            _unreadByThread[resolvedThreadId] =
                (_unreadByThread[resolvedThreadId] ?? 0) + 1;
          }
          _recomputeUnreadMessagesTotal();
        }
      }

      _dmMessageController.add(
        DirectMessageEvent(
          threadId: threadId > 0 ? threadId : message.conversationId,
          message: message,
          thread: thread,
        ),
      );

      final senderSkin = (message.sender.bubbleTheme ?? '').trim().toLowerCase();
      if (senderSkin.isNotEmpty && DynamicBubbleSkinStore.byKey(senderSkin) == null) {
        DynamicBubbleSkinStore.ensureKeyLoaded(senderSkin).then((_) {
          if (DynamicBubbleSkinStore.byKey(senderSkin) != null &&
              (message.sender.id ?? '').isNotEmpty) {
            _emitUserBubbleThemeChange(
              userId: message.sender.id!,
              username: message.sender.username ?? '',
              bubbleTheme: senderSkin,
            );
          }
        });
      }

      if (!message.sentByMe && isAppInForeground) {
        final incomingThreadId =
            threadId > 0 ? threadId : message.conversationId;
        if (activeChatThreadId != null &&
            activeChatThreadId == incomingThreadId) {
          MessageSoundService.playIncoming();
        } else {
          MessageSoundService.playMessageAlert();
        }
      }
    });

    socket.on('dm:thread-updated', (payload) {
      if (payload is! Map) {
        return;
      }

      final map = Map<String, dynamic>.from(
        payload.map((key, value) => MapEntry(key.toString(), value)),
      );
      final threadJson = map['thread'];
      if (threadJson is! Map) {
        return;
      }

      final parsedThread = MessageThread.fromJson(
        Map<String, dynamic>.from(
          threadJson.map((key, value) => MapEntry(key.toString(), value)),
        ),
      );
      final isViewingThisThread = isAppInForeground &&
          activeChatThreadId != null &&
          activeChatThreadId == parsedThread.id;
      final thread = isViewingThisThread
          ? parsedThread.copyWith(unreadCount: 0)
          : parsedThread;
      _unreadByThread[thread.id] = thread.unreadCount;
      _recomputeUnreadMessagesTotal();
      _dmThreadUpdatedController.add(thread);
    });

    socket.on('dm:message-reaction', (payload) {
      if (payload is! Map) return;
      final map = Map<String, dynamic>.from(
        payload.map((key, value) => MapEntry(key.toString(), value)),
      );
      final threadId = _readStaticInt(map['threadId']);
      final messageId = _readStaticInt(map['messageId']);
      final userId = map['userId']?.toString() ?? '';
      final myReaction = map['myReaction']?.toString() ?? map['emoji']?.toString();

      final parsedReactions = <MessageReaction>[];
      if (map['reactions'] is List) {
        for (final r in map['reactions']) {
          if (r is Map<String, dynamic>) {
            parsedReactions.add(MessageReaction.fromJson(r));
          }
        }
      }

      final parsedSummary = <ReactionSummary>[];
      if (map['reactionSummary'] is List) {
        for (final s in map['reactionSummary']) {
          if (s is Map<String, dynamic>) {
            parsedSummary.add(ReactionSummary.fromJson(s));
          }
        }
      }

      print('[Reactions Socket Client] Received dm:message-reaction for messageId: $messageId, myReaction: "$myReaction", summaryCount: ${parsedSummary.length}');

      _dmReactionController.add(
        DirectMessageReactionEvent(
          threadId: threadId,
          messageId: messageId,
          userId: userId,
          myReaction: myReaction,
          reactions: parsedReactions,
          reactionSummary: parsedSummary,
        ),
      );
    });

    socket.on('dm:message-deleted', (payload) {
      if (payload is! Map) return;
      final map = Map<String, dynamic>.from(
        payload.map((key, value) => MapEntry(key.toString(), value)),
      );
      emitMessageUnsent(
        messageId: _readStaticInt(map['messageId']),
        externalMsgId: map['externalMsgId']?.toString(),
      );
    });

    socket.on('dm:message-edited', (payload) {
      if (payload is! Map) return;
      final map = Map<String, dynamic>.from(
        payload.map((key, value) => MapEntry(key.toString(), value)),
      );
      final threadId = _readStaticInt(map['conversationId'] ?? map['threadId']);
      final messageId = _readStaticInt(map['messageId']);
      final body = map['body']?.toString() ?? '';
      final isEdited = map['isEdited'] == true;
      final editedAt = map['editedAt']?.toString();

      _dmEditedController.add(
        DirectMessageEditedEvent(
          threadId: threadId,
          messageId: messageId,
          body: body,
          isEdited: isEdited,
          editedAt: editedAt,
        ),
      );
    });

    socket.on('dm:typing', (payload) {
      if (payload is! Map) {
        return;
      }

      final map = Map<String, dynamic>.from(
        payload.map((key, value) => MapEntry(key.toString(), value)),
      );
      final threadId = _readStaticInt(map['threadId']);
      final user = map['user'];
      final userId = (user is Map ? user['id']?.toString() : null) ??
          map['userId']?.toString() ??
          '';
      if (threadId <= 0 || userId.isEmpty) {
        return;
      }

      _dmTypingController.add(
        DirectTypingEvent(
          threadId: threadId,
          userId: userId,
          typing: map['typing'] == true,
        ),
      );
    });

    socket.on('dm:read', (payload) {
      if (payload is! Map) return;
      final map = Map<String, dynamic>.from(
        payload.map((key, value) => MapEntry(key.toString(), value)),
      );
      final threadId = _readStaticInt(map['threadId']);
      final readerUserId = map['readerUserId']?.toString() ??
          map['userId']?.toString() ??
          '';
      final readAt =
          map['readAt']?.toString() ?? DateTime.now().toIso8601String();
      if (threadId <= 0) return;

      final myId = AuthService.currentUserIdSync;
      if (myId.isNotEmpty && readerUserId == myId) {
        _unreadByThread[threadId] = 0;
        _recentlyReadThreadAt[threadId] = DateTime.now();
        _recomputeUnreadMessagesTotal();
      }

      _dmReadController.add(
        DirectMessageReadEvent(
          threadId: threadId,
          readerUserId: readerUserId,
          readAt: readAt,
        ),
      );
    });

    socket.on('note:updated', (_) {
      _notesUpdatedController.add(null);
    });

    socket.on('bubble-skins:updated', (_) {
      unawaited(DynamicBubbleSkinStore.refresh(force: true));
    });

    socket.on('app:theme-updated', (payload) {
      ThemeProvider.applyRemoteThemePayload(payload);
    });

    socket.on('user:bubble-theme-updated', (payload) async {
      try {
        if (payload is! Map) return;
        final map = Map<String, dynamic>.from(
          payload.map((key, value) => MapEntry(key.toString(), value)),
        );
        final userId = map['userId']?.toString() ?? '';
        if (userId.isEmpty) return;
        final username = map['username']?.toString() ?? '';
        final rawTheme = map['bubbleTheme']?.toString() ?? '';
        final normalized = rawTheme.trim().toLowerCase();

        if (normalized.isNotEmpty) {
          await DynamicBubbleSkinStore.ensureKeyLoaded(normalized);
        }

        _emitUserBubbleThemeChange(
          userId: userId,
          username: username,
          bubbleTheme: normalized,
        );

        final currentSaved = await AuthService().getSavedUser();
        final myId = currentSaved?.id ?? AuthService.currentUserIdSync;
        if (myId.isNotEmpty && myId == userId) {
          await ConversationThemeStore.setGlobalBubbleTheme(normalized);
          if (currentSaved != null) {
            await AuthService().saveCurrentUser(
              currentSaved.copyWith(bubbleTheme: normalized),
            );
          }
        }
      } catch (_) {}
    });

    socket.on('dm:thread-theme-updated', (payload) async {
      try {
        if (payload is! Map) return;
        final map = Map<String, dynamic>.from(
          payload.map((key, value) => MapEntry(key.toString(), value)),
        );
        final threadId = _readStaticInt(map['threadId']);
        if (threadId <= 0) return;
        final userId = map['userId']?.toString().trim() ?? '';
        final themeId = map['themeId']?.toString().trim().toLowerCase() ?? '';
        final userThemes = <String, String>{};
        final rawUserThemes = map['userThemes'];
        if (rawUserThemes is Map) {
          rawUserThemes.forEach((k, v) {
            final uid = k.toString().trim();
            final skin = v?.toString().trim().toLowerCase() ?? '';
            if (uid.isNotEmpty && skin.isNotEmpty) {
              userThemes[uid] = skin;
            }
          });
        }

        final keysToLoad = <String>{
          if (themeId.isNotEmpty) themeId,
          ...userThemes.values,
        };
        for (final key in keysToLoad) {
          await DynamicBubbleSkinStore.ensureKeyLoaded(key);
        }

        final currentSaved = await AuthService().getSavedUser();
        final myId = currentSaved?.id ?? AuthService.currentUserIdSync;
        await ConversationThemeStore.setThreadUserThemes(
          threadId,
          userThemes,
          currentUserId: myId.isNotEmpty ? myId : null,
        );

        _dmThreadThemeUpdatedController.add(
          ThreadThemeUpdatedEvent(
            threadId: threadId,
            userId: userId,
            themeId: themeId,
            userThemes: userThemes,
          ),
        );
      } catch (_) {}
    });

    socket.on('user:updated', (payload) async {
      try {
        if (payload is Map) {
          final rawUser = payload['user'];
          if (rawUser is Map) {
            final userMap = Map<String, dynamic>.from(
              rawUser.map((key, value) => MapEntry(key.toString(), value)),
            );
            final user = User.fromJson(userMap);
            final currentSaved = await AuthService().getSavedUser();
            if (currentSaved != null &&
                currentSaved.username?.trim().toLowerCase() == user.username?.trim().toLowerCase()) {
              await AuthService().saveCurrentUser(user);
              await ConversationThemeStore.setGlobalBubbleTheme(
                (user.bubbleTheme ?? '').trim().toLowerCase(),
              );
            }
            _emitUserBubbleThemeChange(
              userId: user.id ?? '',
              username: user.username ?? '',
              bubbleTheme: user.bubbleTheme,
            );
            FeedService.notifyProfileStatsChanged(username: user.username ?? '', user: user);
          }
        }
      } catch (_) {}
    });

    socket.connect();
    _socket = socket;
    for (final cb in List.of(_onSocketConnectedCallbacks)) {
      try {
        cb(socket);
      } catch (_) {}
    }
    PresenceService.attach(socket);

    _notificationsPollTimer?.cancel();
    _notificationsPollTimer = Timer.periodic(
      const Duration(seconds: 30),
      (_) async {
        await service.refreshUnreadNotificationsCount();
      },
    );
  }

  static Future<void> resetRealtimeSync({bool clearNotifiers = true}) async {
    _notificationsPollTimer?.cancel();
    _notificationsPollTimer = null;

    final socket = _socket;
    _socket = null;
    _realtimeInitialized = false;
    _realtimeAuthToken = null;
    PresenceService.detach();

    if (socket != null) {
      socket.dispose();
      socket.disconnect();
    }

    if (clearNotifiers) {
      notificationsNotifier.value = const <Map<String, dynamic>>[];
      unreadNotificationsNotifier.value = 0;
      _unreadByThread.clear();
      _unsavedDms.clear();
      _pendingReadThreadIds.clear();
      _recentlyReadThreadAt.clear();
      unreadMessagesNotifier.value = 0;
      _followingCache.clear();
      _followingLoaded = false;
      _followingLoadInFlight = null;
      followingCacheVersionNotifier.value++;
      _seenDmMessageIds.clear();
      _seenExternalDmMsgIds.clear();
      _seenNotificationIds.clear();
      await clearUserFeedCache();
    }
  }

  static Future<void> clearUserFeedCache() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_cachedHomePostsKey);
      await prefs.remove(_cachedDiscoverPostsKey);
      await prefs.remove(_cachedStoriesKey);
      await prefs.remove(_cachedHiddenPostsKey);
      _hiddenPostIds.clear();
      _hiddenPostIdsLoaded = false;
    } catch (_) {}
  }

  Future<HomeFeedData> loadHomeFeed() async {
    return _loadHomeData();
  }

  Future<FeedPageResult> loadHomePosts({
    required int offset,
    required int limit,
  }) async {
    final token = await _authService.getToken();
    if (token == null || token.isEmpty) {
      return const FeedPageResult(
        posts: [],
        offset: 0,
        limit: 0,
        hasMore: false,
      );
    }

    final cleanOffset = offset < 0 ? 0 : offset;
    final cleanLimit = limit < 1 ? 10 : limit;
    final data = await _getJson(
      ApiConfig.uri('/api/posts?feed=home&offset=$cleanOffset&limit=$cleanLimit'),
      _authHeaders(token),
    );
    final posts = _readPosts(data);

    final resolvedOffset = _readInt(data['offset'] ?? data['postsOffset']);
    final effectiveOffset =
        (resolvedOffset == 0 && cleanOffset > 0) ? cleanOffset : resolvedOffset;
    final resolvedLimit = _readInt(data['limit'] ?? data['postsLimit']);
    final effectiveLimit =
        resolvedLimit == 0 ? cleanLimit : resolvedLimit;
    final hasMore =
        (data['hasMore'] == true || data['postsHasMore'] == true) &&
            posts.isNotEmpty &&
            posts.length >= effectiveLimit;

    return FeedPageResult(
      posts: posts,
      offset: effectiveOffset,
      limit: effectiveLimit,
      hasMore: hasMore,
    );
  }

  Future<FeedPageResult> loadFeed({
    int offset = 0,
    int limit = 10,
  }) async {
    return loadFeedPage(offset: offset, limit: limit);
  }

  Future<FeedPageResult> loadReels({
    int offset = 0,
    int limit = 20,
  }) async {
    final cleanOffset = offset < 0 ? 0 : offset;
    final cleanLimit = limit < 1 ? 20 : limit;
    final data = await _authenticatedGet(
      '/api/reels?offset=$cleanOffset&limit=$cleanLimit',
    );
    final posts = _readPosts(data);

    final resolvedOffset = _readInt(data['offset'] ?? data['reelsOffset']);
    final effectiveOffset =
        (resolvedOffset == 0 && cleanOffset > 0) ? cleanOffset : resolvedOffset;
    final resolvedLimit = _readInt(data['limit'] ?? data['reelsLimit']);
    final effectiveLimit =
        resolvedLimit == 0 ? cleanLimit : resolvedLimit;
    final hasMore = data['hasMore'] == true &&
        posts.isNotEmpty &&
        posts.length >= effectiveLimit;

    return FeedPageResult(
      posts: posts,
      offset: effectiveOffset,
      limit: effectiveLimit,
      hasMore: hasMore,
      totalCount: _readInt(data['totalCount']),
    );
  }

  Future<FeedPageResult> loadFeedPage({
    required int offset,
    required int limit,
  }) async {
    final token = await _authService.getToken();
    if (token == null || token.isEmpty) {
      return const FeedPageResult(
        posts: [],
        offset: 0,
        limit: 0,
        hasMore: false,
      );
    }

    final cleanOffset = offset < 0 ? 0 : offset;
    final cleanLimit = limit < 1 ? 10 : limit;
    final data = await _getJson(
      ApiConfig.uri(
          '${ApiConfig.feedPath}?offset=$cleanOffset&limit=$cleanLimit'),
      _authHeaders(token),
    );
    final posts = _readPosts(data);
    if (cleanOffset == 0 && posts.isNotEmpty) {
      await _saveCachedPosts(_cachedDiscoverPostsKey, posts);
    }

    final resolvedOffset = _readInt(data['offset'] ?? data['postsOffset']);
    final effectiveOffset =
        (resolvedOffset == 0 && cleanOffset > 0) ? cleanOffset : resolvedOffset;
    final resolvedLimit = _readInt(data['limit'] ?? data['postsLimit']);
    final effectiveLimit =
        resolvedLimit == 0 ? cleanLimit : resolvedLimit;
    final hasMore =
        (data['hasMore'] == true || data['postsHasMore'] == true) &&
            posts.isNotEmpty &&
            posts.length >= effectiveLimit;

    return FeedPageResult(
      posts: posts,
      offset: effectiveOffset,
      limit: effectiveLimit,
      hasMore: hasMore,
      totalCount: _readInt(data['totalCount']),
    );
  }

  Future<List<Post>> loadCachedFeedPosts() async {
    return _loadCachedPosts(_cachedDiscoverPostsKey);
  }

  Future<List<Post>> loadCachedHomePosts() async {
    return _loadCachedPosts(_cachedHomePostsKey);
  }

  Future<List<Story>> loadCachedStories() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_cachedStoriesKey);
    if (raw == null || raw.isEmpty) {
      return [];
    }

    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) {
        return [];
      }

      return decoded
          .whereType<Map<String, dynamic>>()
          .map(Story.fromJson)
          .where((s) => s.id.isNotEmpty)
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> saveCachedStories(List<Story> stories) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final normalized = stories.take(20).map((story) {
        return {
          'id': story.id,
          'authorFullName': story.authorFullName,
          'authorUsername': story.authorUsername,
          'authorAvatarUrl': story.authorAvatarUrl,
          'ownedByMe': story.ownedByMe,
          'text': story.text,
          'imageUrl': story.imageUrl,
          'videoUrl': story.videoUrl,
          'videoPosterUrl': story.videoPosterUrl,
          'createdAt': story.createdAt,
          'backgroundStartColor': story.backgroundStartColor,
          'backgroundEndColor': story.backgroundEndColor,
          'musicTitle': story.musicTitle,
          'musicArtist': story.musicArtist,
          'musicArtworkUrl': story.musicArtworkUrl,
          'musicPreviewUrl': story.musicPreviewUrl,
          'musicSource': story.musicSource,
          'isSensitive': story.isSensitive,
        };
      }).toList();
      await prefs.setString(_cachedStoriesKey, jsonEncode(normalized));
    } catch (_) {}
  }

  Future<Post?> loadPost(String postId) async {
    final data = await _authenticatedGet('/api/posts/$postId');
    final post = data['post'];
    if (post is Map<String, dynamic>) {
      return Post.fromJson(post);
    }

    return null;
  }

  Future<Post> toggleLike(Post post) async {
    final data = await _authenticatedPost('/api/posts/${post.id}/like');
    if (data['ok'] != true) {
      throw StateError('Failed to toggle like.');
    }
    final likeCount = _readInt(data['likeCount']);
    final liked = data['liked'] == true;
    final updatedPost = post.copyWith(
      likeCount: likeCount,
      likedByMe: liked,
    );
    await _replaceCachedPost(updatedPost);
    notifyPostUpdated(updatedPost);
    return updatedPost;
  }

  Future<Post> toggleSlideLike({required Post post, required int slideId}) async {
    final data = await _authenticatedPost('/api/posts/${post.id}/slides/$slideId/like');
    if (data['ok'] != true) {
      throw StateError('Failed to toggle slide like.');
    }
    final likeCount = _readInt(data['likeCount']);
    final liked = data['liked'] == true;

    final updatedSlides = post.slides.map((slide) {
      if (slide.id == slideId) {
        return slide.copyWith(
          likeCount: likeCount,
          likedByMe: liked,
        );
      }
      return slide;
    }).toList();

    final updatedPost = post.copyWith(slides: updatedSlides);
    await _replaceCachedPost(updatedPost);
    notifyPostUpdated(updatedPost);
    return updatedPost;
  }

  Future<List<Map<String, dynamic>>> loadSlideComments(String postId, int slideId) async {
    final data = await _authenticatedGet('/api/posts/$postId/slides/$slideId/comments');
    final comments = data['comments'];
    if (comments is! List) {
      return [];
    }
    return comments.whereType<Map<String, dynamic>>().toList();
  }

  Future<Map<String, dynamic>> postSlideComment(String postId, int slideId, String body) async {
    final data = await _authenticatedPost(
      '/api/posts/$postId/slides/$slideId/comments',
      body: {'body': body},
    );
    if (data['ok'] != true) {
      throw StateError('Failed to post slide comment.');
    }
    return data;
  }

  Future<Post> votePoll(Post post, int optionIndex) async {
    final data = await _authenticatedPost(
      '/api/posts/${post.id}/poll-vote',
      body: {'optionIndex': optionIndex},
    );
    if (data['ok'] != true) {
      throw StateError('Failed to vote in poll.');
    }

    final postJson = data['post'];
    if (postJson is! Map<String, dynamic>) {
      throw StateError('Updated poll was not returned.');
    }

    final updatedPost = Post.fromJson(postJson);
    await _replaceCachedPost(updatedPost);
    notifyPostUpdated(updatedPost);
    return updatedPost;
  }

  Future<Post> toggleBookmark(Post post) async {
    final data = await _authenticatedPost('/api/posts/${post.id}/bookmark');
    if (data['ok'] != true) {
      throw StateError('Failed to toggle bookmark.');
    }
    final bookmarked = data['bookmarked'] == true;
    final updatedPost = post.copyWith(
      bookmarkedByMe: bookmarked,
    );
    await _replaceCachedPost(updatedPost);
    notifyPostUpdated(updatedPost);
    return updatedPost;
  }

  Future<Post> pinPost(Post post) async {
    final data = await _authenticatedPost('/api/posts/${post.id}/pin');
    if (data['ok'] != true) {
      throw StateError(data['error'] ?? 'Failed to pin post.');
    }
    final updatedPost = post.copyWith(isPinned: true);
    await _replaceCachedPost(updatedPost);
    notifyPostUpdated(updatedPost);
    return updatedPost;
  }

  Future<Post> unpinPost(Post post) async {
    final data = await _authenticatedPost('/api/posts/${post.id}/unpin');
    if (data['ok'] != true) {
      throw StateError(data['error'] ?? 'Failed to unpin post.');
    }
    final updatedPost = post.copyWith(isPinned: false);
    await _replaceCachedPost(updatedPost);
    notifyPostUpdated(updatedPost);
    return updatedPost;
  }

  Future<List<Post>> getBookmarkedPosts() async {
    final data = await _authenticatedGet('/api/bookmarks');
    final postsList = data['posts'] as List?;
    if (postsList == null) return [];
    return postsList
        .map((p) => Post.fromJson(Map<String, dynamic>.from(p)))
        .toList();
  }

  Future<Post> repostPost({
    required String originalPostId,
    required String text,
    required String visibility,
  }) async {
    final cleanOriginalPostId = originalPostId.trim();
    if (cleanOriginalPostId.isEmpty) {
      throw StateError('Original post id is required.');
    }

    final token = await _authService.getToken();
    if (token == null || token.isEmpty) {
      throw StateError('You need to sign in again.');
    }

    final response = await _client.post(
      ApiConfig.uri('/api/posts'),
      headers: _authHeaders(token, includeJsonContentType: true),
      body: jsonEncode({
        'text': text,
        'visibility': visibility,
        'repostOriginalPostId': cleanOriginalPostId,
      }),
    );

    final decodedBody = jsonDecode(response.body);
    final decoded =
        decodedBody is Map<String, dynamic> ? decodedBody : <String, dynamic>{};
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw StateError(
        _readErrorMessage(decoded) ?? 'Failed to repost post.',
      );
    }

    final postJson = decoded['post'];
    if (postJson is! Map<String, dynamic>) {
      throw StateError('Reposted post was not returned.');
    }

    final repostedPost = Post.fromJson(postJson);
    await prependCachedHomePost(repostedPost);
    notifyPostCreated(repostedPost);

    final updatedOriginalPost = repostedPost.originalPost;
    if (updatedOriginalPost != null &&
        updatedOriginalPost.id.trim().isNotEmpty) {
      await _replaceCachedPost(updatedOriginalPost);
      notifyPostUpdated(updatedOriginalPost);
    }

    return repostedPost;
  }

  Future<Post> updatePost({
    required String postId,
    required String text,
    required String visibility,
    bool removeMedia = false,
    List<String> withUserIds = const <String>[],
    String? location,
    String? feeling,
    String? postBackground,
    bool includePostBackground = false,
  }) async {
    final cleanPostId = postId.trim();
    if (cleanPostId.isEmpty) {
      throw StateError('Post id is required.');
    }

    final token = await _authService.getToken();
    if (token == null || token.isEmpty) {
      throw StateError('You need to sign in again.');
    }

    final response = await _client.put(
      ApiConfig.uri('/api/posts/$cleanPostId'),
      headers: _authHeaders(token, includeJsonContentType: true),
      body: jsonEncode({
        'text': text,
        'visibility': visibility,
        'removeMedia': removeMedia,
        'withUserIds': withUserIds,
        if (location != null) 'location': location,
        if (feeling != null) 'feeling': feeling,
        if (includePostBackground) 'post_background': postBackground,
        if (includePostBackground) 'postBackground': postBackground,
      }),
    );

    final decodedBody = jsonDecode(response.body);
    final decoded =
        decodedBody is Map<String, dynamic> ? decodedBody : <String, dynamic>{};
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw StateError(
        _readErrorMessage(decoded) ?? 'Failed to update post.',
      );
    }

    final postJson = decoded['post'];
    if (postJson is! Map<String, dynamic>) {
      throw StateError('Updated post was not returned.');
    }

    final updatedPost = Post.fromJson(postJson);
    await _replaceCachedPost(updatedPost);
    notifyPostUpdated(updatedPost);
    return updatedPost;
  }

  Future<void> deletePost(String postId) async {
    final cleanPostId = postId.trim();
    if (cleanPostId.isEmpty) {
      throw StateError('Post id is required.');
    }

    final data = await _authenticatedDelete('/api/posts/$cleanPostId');
    if (data['ok'] != true) {
      throw StateError('Failed to delete post.');
    }

    await _removeCachedPostById(cleanPostId);
    notifyPostDeleted(cleanPostId);
  }

  Future<void> hidePost(String postId) async {
    final cleanPostId = postId.trim();
    if (cleanPostId.isEmpty) {
      throw StateError('Post id is required.');
    }

    _hiddenPostIds.add(cleanPostId);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(_cachedHiddenPostsKey, _hiddenPostIds.toList());
    } catch (_) {}

    final data = await _authenticatedPost('/api/posts/$cleanPostId/hide');
    if (data['ok'] != true) {
      throw StateError('Failed to hide post.');
    }

    await _removeCachedPostById(cleanPostId);
    notifyPostHidden(cleanPostId);
  }

  Future<CommentPageResult> loadComments(
    String postId, {
    int limit = 15,
    int? beforeId,
    int? slideId,
    String sort = 'relevance',
  }) async {
    final cleanPostId = postId.trim();
    if (cleanPostId.isEmpty) {
      return const CommentPageResult(
        comments: [],
        totalCount: 0,
        hasMore: false,
        nextBeforeId: null,
      );
    }

    final cleanLimit = limit < 1
        ? 15
        : limit > 50
            ? 50
            : limit;
    final cleanSort = sort == 'newest' ? 'newest' : 'relevance';
    final basePath = slideId != null
        ? '/api/posts/$cleanPostId/slides/$slideId/comments'
        : '/api/posts/$cleanPostId/comments';
    final query =
        StringBuffer('$basePath?limit=$cleanLimit&sort=$cleanSort');
    if (beforeId != null && beforeId > 0) {
      query.write('&beforeId=$beforeId');
    }

    final data = await _authenticatedGet(query.toString());
    final comments = data['comments'];
    final pagination = data['pagination'];

    final bool hasMore =
        (pagination is Map<String, dynamic> && pagination['hasMore'] == true) ||
            data['hasMore'] == true;
    final int? nextBeforeId = pagination is Map<String, dynamic>
        ? _readNullableInt(pagination['nextBeforeId'])
        : _readNullableInt(data['nextBeforeId']);

    return CommentPageResult(
      comments: comments is List
          ? comments
              .whereType<Map<String, dynamic>>()
              .map(PostComment.fromJson)
              .where((comment) => comment.id > 0)
              .toList()
          : [],
      totalCount: _readInt(data['totalCount']),
      hasMore: hasMore,
      nextBeforeId: nextBeforeId,
    );
  }

  Future<CommentCreateResult> createComment(
    String postId,
    String body, {
    int? parentCommentId,
    String? replyToUserId,
    int? slideId,
  }) async {
    final cleanPostId = postId.trim();
    final cleanBody = body.trim();
    if (cleanPostId.isEmpty || cleanBody.isEmpty) {
      throw StateError('Comment body is required.');
    }

    final endpoint = slideId != null
        ? '/api/posts/$cleanPostId/slides/$slideId/comments'
        : '/api/posts/$cleanPostId/comments';

    final data = await _authenticatedPost(
      endpoint,
      body: {
        'body': cleanBody,
        if (parentCommentId != null) 'parentCommentId': parentCommentId,
        if (replyToUserId != null && replyToUserId.trim().isNotEmpty)
          'replyToUserId': replyToUserId.trim(),
      },
    );
    final comment = data['comment'];
    if (data['ok'] != true || comment is! Map<String, dynamic>) {
      throw StateError('Failed to create comment.');
    }

    final commentCount = _readInt(data['commentCount']);

    if (slideId == null) {
      await _updateCachedCommentCount(cleanPostId, commentCount);
      notifyCommentCountChanged(
        postId: cleanPostId,
        commentCount: commentCount,
      );
    }

    return CommentCreateResult(
      comment: PostComment.fromJson(comment),
      commentCount: commentCount,
    );
  }

  Future<List<PostComment>> loadCommentReplies(int commentId) async {
    if (commentId <= 0) {
      return const <PostComment>[];
    }

    final data = await _authenticatedGet('/api/comments/$commentId/replies');
    final replies = data['replies'];
    if (replies is! List) {
      return const <PostComment>[];
    }

    return replies
        .whereType<Map<String, dynamic>>()
        .map(PostComment.fromJson)
        .where((comment) => comment.id > 0)
        .toList();
  }

  Future<CommentRepliesPageResult> loadCommentRepliesPage(
    int commentId, {
    int limit = 5,
    int? afterId,
  }) async {
    if (commentId <= 0) {
      return const CommentRepliesPageResult(
        replies: <PostComment>[],
        totalCount: 0,
        hasMore: false,
        nextAfterId: null,
      );
    }

    final cleanLimit = limit < 1
        ? 5
        : limit > 50
            ? 50
            : limit;
    final query = StringBuffer('/api/comments/$commentId/replies?limit=$cleanLimit');
    if (afterId != null && afterId > 0) {
      query.write('&afterId=$afterId');
    }

    final data = await _authenticatedGet(query.toString());
    final rawReplies = data['replies'];
    final parsedReplies = rawReplies is List
        ? rawReplies
            .whereType<Map<String, dynamic>>()
            .map(PostComment.fromJson)
            .where((comment) => comment.id > 0)
            .toList()
        : const <PostComment>[];
    final totalCount =
        _readNullableInt(data['totalCount']) ?? parsedReplies.length;
    final hasMore = data['hasMore'] == true;
    final nextAfterId = _readNullableInt(data['nextAfterId']);

    return CommentRepliesPageResult(
      replies: parsedReplies,
      totalCount: totalCount,
      hasMore: hasMore,
      nextAfterId: nextAfterId,
    );
  }

  Future<User?> loadUserProfile(String username) async {
    final cleanUsername = username.trim().replaceFirst(RegExp(r'^@'), '');
    if (cleanUsername.isEmpty) {
      return null;
    }

    final data = await _authenticatedGet('/api/users/$cleanUsername');
    final user = data['user'];
    if (user is Map<String, dynamic>) {
      return User.fromJson(user);
    }

    return null;
  }

  static List<User>? _cachedLeaderboardAllTime;
  static DateTime? _cachedLeaderboardTime;

  Future<List<User>> loadLeaderboard({
    String period = 'all-time',
    bool forceRefresh = false,
  }) async {
    if (!forceRefresh &&
        period == 'all-time' &&
        _cachedLeaderboardAllTime != null &&
        _cachedLeaderboardTime != null) {
      if (DateTime.now().difference(_cachedLeaderboardTime!) <
          const Duration(minutes: 5)) {
        return _cachedLeaderboardAllTime!;
      }
    }
    try {
      final data = await _authenticatedGet('/api/users/leaderboard?limit=50&period=$period');
      final list = data['leaderboard'];
      if (list is List) {
        final users = list
            .map((item) => User.fromJson(item as Map<String, dynamic>))
            .toList();
        if (period == 'all-time' && users.isNotEmpty) {
          _cachedLeaderboardAllTime = users;
          _cachedLeaderboardTime = DateTime.now();
        }
        return users;
      }
    } catch (_) {}
    return _cachedLeaderboardAllTime ?? const [];
  }

  Future<List<User>> loadProfileVisitors() async {
    try {
      final data = await _authenticatedGet('/api/me/visitors');
      final list = data['visitors'];
      if (list is List) {
        return list
            .map((item) => User.fromJson(item as Map<String, dynamic>))
            .toList();
      }
    } catch (_) {}
    return const [];
  }

  /// The latest visitors and the number of new ones for the owner's profile.
  /// Null when it could not be loaded, so the caller keeps what it has.
  Future<VisitorsPreview?> loadVisitorsPreview(String username) async {
    try {
      // Without a last check the server counts the past 24 hours.
      final since = await getLastCheckedVisitorsTime(username);
      final query = since == null
          ? ''
          : '?since=${Uri.encodeQueryComponent(since.toUtc().toIso8601String())}';
      final data = await _authenticatedGet('/api/me/visitors/preview$query')
          .timeout(const Duration(seconds: 10));
      final list = data['visitors'];
      if (data['ok'] != true || list is! List) return null;
      return VisitorsPreview(
        visitors: list
            .whereType<Map<String, dynamic>>()
            .map(ProfileVisitorInfo.fromJson)
            .where((visitor) => visitor.username.isNotEmpty)
            .toList(),
        newCount: (data['newCount'] as num?)?.toInt() ?? 0,
      );
    } catch (_) {
      return null;
    }
  }

  Future<DateTime?> getLastCheckedVisitorsTime(String username) async {
    final clean = username.trim().toLowerCase();
    if (clean.isEmpty) return null;
    try {
      final prefs = await SharedPreferences.getInstance();
      final iso = prefs.getString('last_checked_visitors_at_$clean');
      if (iso != null && iso.isNotEmpty) {
        return DateTime.tryParse(iso)?.toLocal();
      }
    } catch (_) {}
    return null;
  }

  Future<void> markVisitorsAsChecked(String username, [DateTime? time]) async {
    final clean = username.trim().toLowerCase();
    if (clean.isEmpty) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final target = time ?? DateTime.now();
      await prefs.setString(
        'last_checked_visitors_at_$clean',
        target.toUtc().toIso8601String(),
      );
    } catch (_) {}
  }

  Future<User> updateCurrentUserPostcardTheme(String postcardTheme) async {
    final normalizedTheme = postcardTheme.trim().toLowerCase();
    final data = await _authenticatedPatch(
      '/api/me/postcard-theme',
      body: {'postcardTheme': normalizedTheme},
    );
    final user = data['user'];
    if (data['ok'] != true || user is! Map<String, dynamic>) {
      throw StateError(
        _readErrorMessage(data) ?? 'Failed to update postcard theme.',
      );
    }

    final updatedUser = User.fromJson(user);
    await _authService.saveCurrentUser(updatedUser);

    final username = updatedUser.username?.trim().toLowerCase() ?? '';
    if (username.isNotEmpty) {
      await _replaceCachedAuthorPostcardTheme(
        username,
        updatedUser.postcardTheme ?? '',
      );
      notifyProfileStatsChanged(username: username, user: updatedUser);
    }

    return updatedUser;
  }

  Future<User> updateCurrentUserBubbleTheme(String bubbleTheme) async {
    final normalizedTheme = bubbleTheme.trim().toLowerCase();
    final data = await _authenticatedPatch(
      '/api/me/bubble-theme',
      body: {'bubbleTheme': normalizedTheme},
    );
    final user = data['user'];
    if (data['ok'] != true || user is! Map<String, dynamic>) {
      throw StateError(
        _readErrorMessage(data) ?? 'Failed to update bubble theme.',
      );
    }

    final updatedUser = User.fromJson(user);
    await _authService.saveCurrentUser(updatedUser);
    _emitUserBubbleThemeChange(
      userId: updatedUser.id ?? AuthService.currentUserIdSync,
      username: updatedUser.username ?? '',
      bubbleTheme: updatedUser.bubbleTheme,
    );

    final username = updatedUser.username?.trim().toLowerCase() ?? '';
    if (username.isNotEmpty) {
      notifyProfileStatsChanged(username: username, user: updatedUser);
    }

    return updatedUser;
  }

  Future<({User user, double? newBalance})> buyDynamicBubbleSkin(
    String skinKey,
  ) async {
    final token = await _authService.getToken();
    if (token == null || token.isEmpty) {
      throw StateError('Please sign in to unlock this chat bubble skin.');
    }

    final normalizedKey = skinKey.trim().toLowerCase();
    final response = await _client.post(
      ApiConfig.uri('/api/bubble-skins/buy'),
      headers: _authHeaders(token, includeJsonContentType: true),
      body: jsonEncode({'skinKey': normalizedKey}),
    );

    final decoded = jsonDecode(response.body);
    final data = decoded is Map
        ? Map<String, dynamic>.from(
            decoded.map((k, v) => MapEntry(k.toString(), v)),
          )
        : <String, dynamic>{};

    final rawUser = data['user'];
    if (response.statusCode < 200 ||
        response.statusCode >= 300 ||
        data['ok'] != true ||
        rawUser is! Map) {
      throw StateError(
        _readErrorMessage(data) ?? 'Failed to purchase chat bubble skin.',
      );
    }

    final updatedUser = User.fromJson(
      Map<String, dynamic>.from(
        rawUser.map((k, v) => MapEntry(k.toString(), v)),
      ),
    );
    await _authService.saveCurrentUser(updatedUser);
    DynamicBubbleSkinStore.markOwnedLocally(normalizedKey);
    await ConversationThemeStore.setGlobalBubbleTheme(normalizedKey);
    _emitUserBubbleThemeChange(
      userId: updatedUser.id ?? AuthService.currentUserIdSync,
      username: updatedUser.username ?? '',
      bubbleTheme: updatedUser.bubbleTheme,
    );

    final username = updatedUser.username?.trim().toLowerCase() ?? '';
    if (username.isNotEmpty) {
      notifyProfileStatsChanged(username: username, user: updatedUser);
    }

    final newBalance = (data['newBalance'] as num?)?.toDouble();
    return (user: updatedUser, newBalance: newBalance);
  }

  Future<User> equipDynamicBubbleSkin(String skinKey) async {
    final token = await _authService.getToken();
    if (token == null || token.isEmpty) {
      throw StateError('Please sign in to equip this chat bubble skin.');
    }

    final normalizedKey = skinKey.trim().toLowerCase();
    final response = await _client.post(
      ApiConfig.uri('/api/bubble-skins/equip'),
      headers: _authHeaders(token, includeJsonContentType: true),
      body: jsonEncode({'skinKey': normalizedKey}),
    );

    final decoded = jsonDecode(response.body);
    final data = decoded is Map
        ? Map<String, dynamic>.from(
            decoded.map((k, v) => MapEntry(k.toString(), v)),
          )
        : <String, dynamic>{};

    final rawUser = data['user'];
    if (response.statusCode < 200 ||
        response.statusCode >= 300 ||
        data['ok'] != true ||
        rawUser is! Map) {
      throw StateError(
        _readErrorMessage(data) ?? 'Failed to equip chat bubble skin.',
      );
    }

    final updatedUser = User.fromJson(
      Map<String, dynamic>.from(
        rawUser.map((k, v) => MapEntry(k.toString(), v)),
      ),
    );
    await _authService.saveCurrentUser(updatedUser);
    await ConversationThemeStore.setGlobalBubbleTheme(
      (updatedUser.bubbleTheme ?? '').trim().toLowerCase(),
    );
    _emitUserBubbleThemeChange(
      userId: updatedUser.id ?? AuthService.currentUserIdSync,
      username: updatedUser.username ?? '',
      bubbleTheme: updatedUser.bubbleTheme,
    );

    final username = updatedUser.username?.trim().toLowerCase() ?? '';
    if (username.isNotEmpty) {
      notifyProfileStatsChanged(username: username, user: updatedUser);
    }

    return updatedUser;
  }

  Future<User> updateCurrentUserAvatarFrame(String avatarFrame) async {
    final normalizedFrame = avatarFrame.trim();
    final data = await _authenticatedPatch(
      '/api/me/avatar-frame',
      body: {'avatarFrame': normalizedFrame},
    );
    final user = data['user'];
    if (data['ok'] != true || user is! Map<String, dynamic>) {
      throw StateError(
        _readErrorMessage(data) ?? 'Failed to update avatar frame.',
      );
    }

    final updatedUser = User.fromJson(user);
    await _authService.saveCurrentUser(updatedUser);

    final username = updatedUser.username?.trim().toLowerCase() ?? '';
    if (username.isNotEmpty) {
      notifyProfileStatsChanged(username: username, user: updatedUser);
    }

    return updatedUser;
  }

  Future<User> updateCurrentUserProfileEffect(String profileEffect) async {
    final normalizedEffect = profileEffect.trim();
    final data = await _authenticatedPatch(
      '/api/me/profile-effect',
      body: {'profileEffect': normalizedEffect},
    );
    final user = data['user'];
    if (data['ok'] != true || user is! Map<String, dynamic>) {
      throw StateError(
        _readErrorMessage(data) ?? 'Failed to update profile effect.',
      );
    }

    final updatedUser = User.fromJson(user);
    await _authService.saveCurrentUser(updatedUser);

    final username = updatedUser.username?.trim().toLowerCase() ?? '';
    if (username.isNotEmpty) {
      notifyProfileStatsChanged(username: username, user: updatedUser);
    }

    return updatedUser;
  }

  Future<User?> followUser(String username) async {
    final cleanUsername = username.trim().replaceFirst(RegExp(r'^@'), '');
    if (cleanUsername.isEmpty) {
      return null;
    }

    final data = await _authenticatedPost('/api/users/$cleanUsername/follow');
    final user = data['user'];
    if (data['ok'] == true && user is Map<String, dynamic>) {
      final updatedUser = User.fromJson(user);
      // A private account only gets a request; it is not a follow yet.
      if (updatedUser.isFollowing) {
        _followingCache.add(cleanUsername.toLowerCase());
      }
      followingCacheVersionNotifier.value++;
      await _applyFollowStateUpdate(
        updatedUser,
        followingDelta: updatedUser.isFollowing ? 1 : 0,
      );
      return updatedUser;
    }

    return null;
  }

  Future<User?> unfollowUser(String username) async {
    final cleanUsername = username.trim().replaceFirst(RegExp(r'^@'), '');
    if (cleanUsername.isEmpty) {
      return null;
    }

    final data = await _authenticatedDelete('/api/users/$cleanUsername/follow');
    final user = data['user'];
    if (data['ok'] == true && user is Map<String, dynamic>) {
      final updatedUser = User.fromJson(user);
      _followingCache.remove(cleanUsername.toLowerCase());
      followingCacheVersionNotifier.value++;
      await _applyFollowStateUpdate(
        updatedUser,
        // Cancelling a request does not change how many people I follow.
        followingDelta: data['wasFollowing'] == false ? 0 : -1,
      );
      return updatedUser;
    }

    return null;
  }

  /// Toggle the current user's private-account setting. Returns the updated
  /// User on success, or null on failure.
  Future<User?> setPrivateAccount(bool isPrivate) async {
    final data = await _authenticatedPatch(
      '/api/me/private',
      body: {'isPrivate': isPrivate},
    );
    final user = data['user'];
    if (data['ok'] == true && user is Map<String, dynamic>) {
      return User.fromJson(user);
    }
    return null;
  }

  /// Fetch pending follow requests addressed to the current user.
  Future<List<User>> fetchFollowRequests() async {
    final data = await _authenticatedGet('/api/me/follow-requests');
    final requests = data['requests'];
    if (data['ok'] == true && requests is List) {
      return requests
          .whereType<Map<String, dynamic>>()
          .map(User.fromJson)
          .toList(growable: false);
    }
    return const <User>[];
  }

  /// Accept a pending follow request from [username].
  Future<bool> acceptFollowRequest(String username) async {
    final cleanUsername = username.trim().replaceFirst(RegExp(r'^@'), '');
    if (cleanUsername.isEmpty) {
      return false;
    }
    final data = await _authenticatedPost(
      '/api/me/follow-requests/$cleanUsername/accept',
    );
    return data['ok'] == true;
  }

  /// Reject a pending follow request from [username].
  Future<bool> rejectFollowRequest(String username) async {
    final cleanUsername = username.trim().replaceFirst(RegExp(r'^@'), '');
    if (cleanUsername.isEmpty) {
      return false;
    }
    final data = await _authenticatedPost(
      '/api/me/follow-requests/$cleanUsername/reject',
    );
    return data['ok'] == true;
  }

  Future<bool> blockUser(String username) async {
    final cleanUsername = username.trim().replaceFirst(RegExp(r'^@'), '');
    if (cleanUsername.isEmpty) {
      return false;
    }

    final data = await _authenticatedPost('/api/users/$cleanUsername/block');
    return data['ok'] == true;
  }

  Future<bool> unblockUser(String username) async {
    final cleanUsername = username.trim().replaceFirst(RegExp(r'^@'), '');
    if (cleanUsername.isEmpty) {
      return false;
    }

    final data = await _authenticatedDelete('/api/users/$cleanUsername/block');
    return data['ok'] == true;
  }

  Future<bool> muteUser(String username) async {
    final cleanUsername = username.trim().replaceFirst(RegExp(r'^@'), '');
    if (cleanUsername.isEmpty) {
      return false;
    }

    final data = await _authenticatedPost('/api/users/$cleanUsername/mute');
    return data['ok'] == true;
  }

  Future<bool> unmuteUser(String username) async {
    final cleanUsername = username.trim().replaceFirst(RegExp(r'^@'), '');
    if (cleanUsername.isEmpty) {
      return false;
    }

    final data = await _authenticatedDelete('/api/users/$cleanUsername/mute');
    return data['ok'] == true;
  }

  Future<bool> reportPost(int postId, String reason) async {
    final data = await _authenticatedPost(
      '/api/posts/$postId/report',
      body: {'reason': reason},
    );
    return data['ok'] == true;
  }

  Future<bool> reportStory(int storyId, String reason) async {
    final data = await _authenticatedPost(
      '/api/stories/$storyId/report',
      body: {'reason': reason},
    );
    return data['ok'] == true;
  }

  Future<bool> deleteStory(String storyId) async {
    final data = await _authenticatedDelete('/api/stories/$storyId');
    return data['ok'] == true;
  }

  Future<bool> recordStoryView(String storyId) async {
    notifyStoryViewed(storyId);
    final data = await _authenticatedPost('/api/stories/$storyId/view');
    return data['ok'] == true;
  }

  Future<Map<String, dynamic>> reactToStory(String storyId, {String reaction = 'heart'}) async {
    return await _authenticatedPost(
      '/api/stories/$storyId/react',
      body: {'reaction': reaction},
    );
  }

  Future<bool> replyToStory(String storyId, String text) async {
    final data = await _authenticatedPost(
      '/api/stories/$storyId/reply',
      body: {'text': text},
    );
    return data['ok'] == true;
  }

  Future<List<Map<String, dynamic>>> getStoryViewers(String storyId) async {
    final data = await _authenticatedGet('/api/stories/$storyId/viewers');
    if (data['ok'] == true && data['viewers'] is List) {
      return List<Map<String, dynamic>>.from(data['viewers']);
    }
    return [];
  }

  Future<bool> reportUser(String username, String reason) async {
    final cleanUsername = username.trim().replaceFirst(RegExp(r'^@'), '');
    if (cleanUsername.isEmpty) {
      return false;
    }
    final data = await _authenticatedPost(
      '/api/users/$cleanUsername/report',
      body: {'reason': reason},
    );
    return data['ok'] == true;
  }

  Future<bool> reportComment(int commentId, String reason) async {
    final data = await _authenticatedPost(
      '/api/comments/$commentId/report',
      body: {'reason': reason},
    );
    return data['ok'] == true;
  }

  Future<PostComment> toggleCommentLike(PostComment comment) async {
    try {
      final data = await _authenticatedPost('/api/comments/${comment.id}/like');
      if (data['ok'] == true) {
        final likeCount = _readInt(data['likeCount'] ?? data['like_count']);
        final liked = data['liked'] == true || data['liked_by_me'] == true;
        return comment.copyWith(
          likeCount: likeCount,
          likedByMe: liked,
        );
      }
    } catch (_) {}

    final newLiked = !comment.likedByMe;
    final newCount = comment.likeCount + (newLiked ? 1 : -1);
    return comment.copyWith(
      likeCount: newCount < 0 ? 0 : newCount,
      likedByMe: newLiked,
    );
  }

  Future<void> _applyFollowStateUpdate(
    User targetUser, {
    required int followingDelta,
  }) async {
    final targetUsername = targetUser.username?.trim().toLowerCase() ?? '';
    if (targetUsername.isEmpty) {
      return;
    }

    notifyProfileStatsChanged(
      username: targetUsername,
      followersCount:
          targetUser.followersCount < 0 ? 0 : targetUser.followersCount,
      isFollowing: targetUser.isFollowing,
      user: targetUser,
    );

    final currentUser = await _authService.getSavedUser();
    final currentUsername = currentUser?.username?.trim().toLowerCase() ?? '';
    if (currentUser == null ||
        currentUsername.isEmpty ||
        currentUsername == targetUsername) {
      return;
    }

    if (followingDelta == 0) {
      return;
    }
    final nextFollowingCount =
        (currentUser.followingCount + followingDelta).clamp(0, 1 << 31);
    final updatedCurrentUser = currentUser.copyWith(
      followingCount: nextFollowingCount,
    );
    await _authService.saveCurrentUser(updatedCurrentUser);
    notifyProfileStatsChanged(
      username: currentUsername,
      followingCount: nextFollowingCount,
      user: updatedCurrentUser,
    );
  }

  Future<MessageThread?> startMessageThread(String username, {String? targetUserId}) async {
    final cleanUsername = username.trim().replaceFirst(RegExp(r'^@'), '');
    if (cleanUsername.isEmpty && (targetUserId == null || targetUserId.isEmpty)) {
      return null;
    }

    final data = await _authenticatedPost(
      '/api/messages/start',
      body: {
        if (cleanUsername.isNotEmpty) 'username': cleanUsername,
        if (targetUserId != null && targetUserId.isNotEmpty) 'recipientUserId': targetUserId,
      },
    );
    final thread = data['thread'];
    if (data['ok'] == true && thread is Map<String, dynamic>) {
      return MessageThread.fromJson(thread);
    }

    return null;
  }

  Future<MessageThread?> createGroupThread({
    required String name,
    required List<String> usernames,
  }) async {
    final cleanName = name.trim();
    final cleanUsernames = usernames
        .map((u) => u.trim().replaceFirst(RegExp(r'^@'), ''))
        .where((u) => u.isNotEmpty)
        .toList();
    if (cleanName.isEmpty || cleanUsernames.isEmpty) {
      return null;
    }

    final data = await _authenticatedPost(
      '/api/messages/groups',
      body: {'name': cleanName, 'usernames': cleanUsernames},
    );
    final thread = data['thread'];
    if (data['ok'] == true && thread is Map<String, dynamic>) {
      return MessageThread.fromJson(thread);
    }
    return null;
  }

  Future<MessageThread?> addMembersToGroup({
    required int threadId,
    required List<String> usernames,
  }) async {
    if (threadId <= 0) return null;
    final cleanUsernames = usernames
        .map((u) => u.trim().replaceFirst(RegExp(r'^@'), ''))
        .where((u) => u.isNotEmpty)
        .toList();
    if (cleanUsernames.isEmpty) return null;

    final data = await _authenticatedPost(
      '/api/messages/threads/$threadId/members',
      body: {'usernames': cleanUsernames},
    );
    final thread = data['thread'];
    if (data['ok'] == true && thread is Map<String, dynamic>) {
      return MessageThread.fromJson(thread);
    }
    return null;
  }

  Future<bool> removeGroupMember({
    required int threadId,
    required String userId,
  }) async {
    if (threadId <= 0 || userId.isEmpty) return false;
    final data = await _authenticatedDelete(
      '/api/messages/threads/$threadId/members/$userId',
    );
    return data['ok'] == true;
  }

  Future<MessageThread?> acceptMessageThread(int threadId) async {
    if (threadId <= 0) return null;
    final data = await _authenticatedPost('/api/messages/threads/$threadId/accept');
    final thread = data['thread'];
    if (data['ok'] == true && thread is Map<String, dynamic>) {
      return MessageThread.fromJson(thread);
    }
    return null;
  }

  Future<bool> declineMessageThread(int threadId) async {
    if (threadId <= 0) return false;
    final data = await _authenticatedPost('/api/messages/threads/$threadId/decline');
    return data['ok'] == true;
  }

  Future<Map<String, dynamic>> getMessageReactions(int messageId) async {
    if (messageId <= 0) return const {'ok': false, 'reactions': []};
    try {
      final res = await _authenticatedGet('/api/messages/$messageId/reactions');
      return res;
    } catch (_) {
      return const {'ok': false, 'reactions': []};
    }
  }

  Future<bool> editDirectMessage(int messageId, String newBody) async {
    if (messageId <= 0 || newBody.trim().isEmpty) return false;
    try {
      final res = await _authenticatedPut('/api/messages/$messageId', body: {'body': newBody.trim()});
      return res['ok'] == true;
    } catch (_) {
      return false;
    }
  }

  Future<MessageThread?> archiveMessageThread(int threadId) async {
    if (threadId <= 0) return null;
    final data = await _authenticatedPost('/api/messages/threads/$threadId/archive');
    final thread = data['thread'];
    if (data['ok'] == true && thread is Map<String, dynamic>) {
      return MessageThread.fromJson(thread);
    }
    return null;
  }

  Future<MessageThread?> unarchiveMessageThread(int threadId) async {
    if (threadId <= 0) return null;
    final data = await _authenticatedPost('/api/messages/threads/$threadId/unarchive');
    final thread = data['thread'];
    if (data['ok'] == true && thread is Map<String, dynamic>) {
      return MessageThread.fromJson(thread);
    }
    return null;
  }

  Future<bool> setMessageThreadPinned(int threadId, {required bool pinned}) async {
    if (threadId <= 0) return false;
    final endpoint = pinned
        ? '/api/messages/threads/$threadId/pin'
        : '/api/messages/threads/$threadId/unpin';
    final data = await _authenticatedPost(endpoint);
    return data['ok'] == true;
  }

  Future<bool> deleteMessageThread(int threadId) async {
    if (threadId <= 0) return false;
    final data = await _authenticatedDelete('/api/messages/threads/$threadId');
    return data['ok'] == true;
  }

  Future<MessageThread?> updateThreadWallpaper(
    int threadId, {
    String? wallpaperPath,
    double wallpaperDim = 0.35,
    String? dataUrl,
    String? mime,
  }) async {
    if (threadId <= 0) return null;
    final payload = <String, dynamic>{
      'wallpaperPath': wallpaperPath ?? 'none',
      'wallpaperDim': wallpaperDim,
    };
    if (dataUrl != null && dataUrl.isNotEmpty) {
      payload['dataUrl'] = dataUrl;
      payload['mime'] = mime ?? 'image/jpeg';
    }
    final data = await _authenticatedPut(
      '/api/messages/threads/$threadId/wallpaper',
      body: payload,
    );
    final thread = data['thread'];
    if (data['ok'] == true && thread is Map<String, dynamic>) {
      return MessageThread.fromJson(thread);
    }
    return null;
  }

  Future<MessageThread?> updateThreadTheme(int threadId, String themeId) async {
    if (threadId <= 0) return null;
    final data = await _authenticatedPut(
      '/api/messages/threads/$threadId/theme',
      body: {'themeId': themeId},
    );
    final thread = data['thread'];
    if (data['ok'] == true && thread is Map<String, dynamic>) {
      return MessageThread.fromJson(thread);
    }
    return null;
  }

  /// Throws [MessageThreadsLoadException] when offline or on a server error.
  Future<List<MessageThread>> loadMessageThreads() async {
    final startedAt = DateTime.now();
    final data = await _authenticatedGet('/api/messages/threads');
    final threads = data['threads'];
    if (threads is! List) {
      throw const MessageThreadsLoadException();
    }

    final parsed = threads
        .whereType<Map<String, dynamic>>()
        .map(MessageThread.fromJson)
        .where((thread) => thread.id > 0)
        .map((thread) {
          final isActive = isAppInForeground && activeChatThreadId == thread.id;
          final isPendingRead = _pendingReadThreadIds.contains(thread.id);
          final readAt = _recentlyReadThreadAt[thread.id];
          final readAfterStart = readAt != null && !readAt.isBefore(startedAt);
          if ((isActive || isPendingRead || readAfterStart) &&
              thread.unreadCount > 0) {
            return thread.copyWith(unreadCount: 0);
          }
          return thread;
        })
        .toList();

    _unreadByThread
      ..clear()
      ..addEntries(parsed.map((t) => MapEntry(t.id, t.unreadCount)));
    _recomputeUnreadMessagesTotal();

    return parsed;
  }

  Future<MessageThreadPage?> loadMessageThread(int threadId, {int? beforeId, int limit = 30}) async {
    if (threadId <= 0) {
      return null;
    }

    String path = '/api/messages/threads/$threadId?limit=$limit';
    if (beforeId != null) {
      path += '&beforeId=$beforeId';
    }

    final data = await _authenticatedGet(path);
    final thread = data['thread'];
    final messages = data['messages'];
    if (data['ok'] != true || thread is! Map<String, dynamic>) {
      return null;
    }
    UnsentMessages.readThreadResponse(threadId, data);

    return MessageThreadPage(
      thread: MessageThread.fromJson(thread),
      messages: messages is List
          ? messages
              .whereType<Map<String, dynamic>>()
              .map(DirectMessage.fromJson)
              .where((message) => message.id > 0)
              .toList()
          : [],
    );
  }

  /// Removes the user's own message for everyone in the chat.
  Future<bool> unsendMessage(int threadId, DirectMessage message) async {
    final externalMsgId = (message.externalMsgId ?? '').trim();
    final Map<String, dynamic> res;
    if (message.id > 0) {
      res = await _authenticatedDelete('/api/messages/${message.id}');
    } else if (externalMsgId.isNotEmpty) {
      res = await _authenticatedPost(
        '/api/messages/threads/$threadId/unsend',
        body: {'externalMsgId': externalMsgId},
      );
    } else {
      return false;
    }
    if (res['ok'] != true) return false;
    emitMessageUnsent(
      messageId: message.id > 0 ? message.id : 0,
      externalMsgId: externalMsgId,
    );
    return true;
  }

  Future<bool> reactToMessage(int messageId, String emoji) async {
    if (messageId <= 0) return false;
    print('[Reactions Log] Step 1 & 2: Sending API request POST /api/messages/$messageId/reactions with emoji: "$emoji"');
    try {
      final res = await _authenticatedPost('/api/messages/$messageId/reactions', body: {
        'emoji': emoji,
      });
      print('[Reactions Log] Step 3: API response received: $res');
      return res['ok'] == true;
    } catch (e) {
      print('[Reactions Log] API Error in reactToMessage: $e');
      return false;
    }
  }

  Future<DirectMessage?> sendDirectMessage(
    int threadId,
    String body, {
    String? attachmentDataUrl,
    String? attachmentType,
    String? attachmentName,
    String? attachmentMime,
    List<Map<String, String>> attachmentItems = const <Map<String, String>>[],
    int? replyToMessageId,
    String? replyToExternalMsgId,
    Map<String, dynamic>? metadata,
  }) async {
    final cleanBody = body.trim();
    final cleanAttachmentDataUrl = attachmentDataUrl?.trim() ?? '';
    final cleanAttachmentItems = attachmentItems
        .map(
          (item) => <String, String>{
            'dataUrl': item['dataUrl']?.trim() ?? '',
            'type': item['type']?.trim() ?? '',
            'name': item['name']?.trim() ?? '',
            'mime': item['mime']?.trim() ?? '',
          },
        )
        .where((item) => item['dataUrl']!.isNotEmpty)
        .toList();
    final hasMetadata = metadata != null && metadata.isNotEmpty;
    if (threadId <= 0 ||
        (cleanBody.isEmpty &&
            cleanAttachmentDataUrl.isEmpty &&
            cleanAttachmentItems.isEmpty &&
            !hasMetadata)) {
      return null;
    }

    final payload = <String, dynamic>{'body': cleanBody};
    if (hasMetadata) {
      payload['metadata'] = metadata;
    }
    if (cleanAttachmentItems.isNotEmpty) {
      payload['attachments'] = cleanAttachmentItems;
    } else if (cleanAttachmentDataUrl.isNotEmpty) {
      payload['attachmentDataUrl'] = cleanAttachmentDataUrl;
      payload['attachmentType'] = attachmentType?.trim() ?? '';
      payload['attachmentName'] = attachmentName?.trim() ?? '';
      payload['attachmentMime'] = attachmentMime?.trim() ?? '';
    }
    if (replyToMessageId != null && replyToMessageId > 0) {
      payload['replyToMessageId'] = replyToMessageId;
    }
    final cleanReplyExt = (replyToExternalMsgId ?? '').trim();
    if (cleanReplyExt.isNotEmpty) {
      payload['replyToExternalMsgId'] = cleanReplyExt;
    }

    final data = await _authenticatedPost(
      '/api/messages/threads/$threadId/messages',
      body: payload,
    );
    final message = data['message'];
    if (data['ok'] == true && message is Map<String, dynamic>) {
      return DirectMessage.fromJson(message);
    }

    return null;
  }

  /// Mirrors a message already sent via Tencent Cloud Chat SDK into KatsKlub's
  /// backend DB + Socket.IO + FCM so old-app users receive it seamlessly and
  /// reactions/history/Dino AI stay unified. Media URLs are Tencent-hosted (not R2).
  Future<DirectMessage?> mirrorTencentMessage({
    required int threadId,
    required String recipientUserId,
    required String tencentMsgId,
    required String body,
    List<Map<String, dynamic>> attachments = const <Map<String, dynamic>>[],
    int? replyToMessageId,
    String? replyToExternalMsgId,
    Map<String, dynamic>? metadata,
  }) async {
    final cleanReplyExt = (replyToExternalMsgId ?? '').trim();
    final payload = <String, dynamic>{
      'threadId': threadId,
      'recipientUserId': recipientUserId,
      'tencentMsgId': tencentMsgId,
      'body': body,
      if (attachments.isNotEmpty) 'attachments': attachments,
      if (replyToMessageId != null && replyToMessageId > 0)
        'replyToMessageId': replyToMessageId,
      if (cleanReplyExt.isNotEmpty) 'replyToExternalMsgId': cleanReplyExt,
      if (metadata != null && metadata.isNotEmpty) 'metadata': metadata,
    };

    try {
      final data = await _authenticatedPost(
        '/api/tencent-chat/mirror',
        body: payload,
      );
      final message = data['message'];
      if (data['ok'] == true && message is Map<String, dynamic>) {
        final parsed = DirectMessage.fromJson(message);
        if (parsed.id > 0) _seenDmMessageIds.add(parsed.id);
        markExternalDmSeen(tencentMsgId);
        return parsed;
      }
    } catch (_) {}
    return null;
  }

  void joinThread(int threadId) {
    if (threadId <= 0) return;
    activeChatThreadId = threadId;
    final socket = _socket;
    if (socket != null && socket.connected) {
      socket.emit('dm:join', {'threadId': threadId});
    }
  }

  void leaveThread(int threadId) {
    if (threadId <= 0) return;
    if (activeChatThreadId == threadId) {
      activeChatThreadId = null;
    }
    // The live "saved" event may have been missed on a weak connection
    final missed = _unsavedDms.values.any((dm) => dm.threadId == threadId);
    if (missed) {
      _unsavedDms.removeWhere((_, dm) => dm.threadId == threadId);
      unawaited(markThreadRead(threadId));
    }
    final socket = _socket;
    if (socket != null && socket.connected) {
      socket.emit('dm:leave', {'threadId': threadId});
    }
  }

  Future<void> markThreadRead(int threadId) async {
    if (threadId <= 0) {
      return;
    }
    _markThreadReadInMemory(threadId);
    _pendingReadThreadIds.add(threadId);
    unawaited(PushNotificationService().clearMessageNotification(threadId));
    try {
      await _authenticatedPost('/api/messages/threads/$threadId/read');
    } catch (_) {
      // best-effort; UI will reconverge on next dm:thread-updated or thread refresh
    } finally {
      _pendingReadThreadIds.remove(threadId);
      _recentlyReadThreadAt[threadId] = DateTime.now();
    }
  }

  void emitTyping(int threadId, bool typing) {
    if (threadId <= 0) {
      return;
    }
    final socket = _socket;
    if (socket == null || !socket.connected) {
      return;
    }
    final user = AuthService.currentMemoryUser;
    socket.emit('dm:typing', {
      'threadId': threadId,
      'typing': typing,
      'userId': user?.id?.toString() ?? '',
      'user': {
        'id': user?.id?.toString() ?? '',
        'username': user?.username ?? '',
        'fullName': user?.fullName ?? user?.username ?? '',
        'avatarUrl': user?.avatarUrl ?? '',
      },
    });
  }

  Future<FeedPageResult> loadUserPosts(
    String username, {
    int offset = 0,
    int limit = 20,
  }) async {
    final cleanUsername = username.trim().replaceFirst(RegExp(r'^@'), '');
    if (cleanUsername.isEmpty) {
      return const FeedPageResult(
        posts: [],
        offset: 0,
        limit: 0,
        hasMore: false,
      );
    }

    final cleanOffset = offset < 0 ? 0 : offset;
    final cleanLimit = limit < 1
        ? 20
        : limit > 20
            ? 20
            : limit;
    final encodedUsername = Uri.encodeComponent(cleanUsername);
    final data = await _authenticatedGet(
      '/api/users/$encodedUsername/posts?offset=$cleanOffset&limit=$cleanLimit',
    );
    // _authenticatedGet returns an empty map on network/HTTP errors. Surface
    // that as a failure so callers never mistake it for "this user has no posts".
    if ((data['posts'] ?? data['reels']) is! List) {
      throw StateError('Failed to load user posts.');
    }
    final posts = _readPosts(data);

    return FeedPageResult(
      posts: posts,
      offset: _readInt(data['offset']),
      limit:
          _readInt(data['limit']) == 0 ? cleanLimit : _readInt(data['limit']),
      hasMore: data['hasMore'] == true,
      totalCount: _readInt(data['totalCount'] ?? data['postCount']),
    );
  }

  Future<SearchResults> search(String query) async {
    final cleanQuery = query.trim();
    final normalizedQuery = cleanQuery.replaceFirst(RegExp(r'^@'), '');
    if (normalizedQuery.length < 2) {
      return const SearchResults(people: [], hashtags: [], posts: []);
    }

    List<User> peopleResults = [];
    try {
      peopleResults = await searchUsers(normalizedQuery);
    } catch (_) {}

    List<HashtagResult> hashtagResults = [];
    if (cleanQuery.contains('#')) {
      final tag = cleanQuery.replaceAll('#', '').trim();
      if (tag.isNotEmpty) {
        try {
          final data = await _authenticatedGet(
              '/api/hashtags/search?q=${Uri.encodeQueryComponent(tag)}');
          if (data['posts'] is List) {
            final posts = (data['posts'] as List)
                .whereType<Map<String, dynamic>>()
                .map(Post.fromJson)
                .toList();
            hashtagResults = [
              HashtagResult(
                name: tag,
                postCount: posts.length,
              )
            ];
          }
        } catch (_) {}
      }
    }

    return SearchResults(
      people: peopleResults,
      hashtags: hashtagResults,
      posts: const [],
    );
  }

  Future<List<User>> searchUsers(String query) async {
    final cleanQuery = query.trim().replaceFirst(RegExp(r'^@'), '');
    if (cleanQuery.isEmpty) {
      return const <User>[];
    }

    final encodedQuery = Uri.encodeQueryComponent(cleanQuery);
    final data = await _authenticatedGet('/api/users/search?q=$encodedQuery');
    final users = data['users'];
    if (users is! List) {
      return const <User>[];
    }

    return users
        .whereType<Map<String, dynamic>>()
        .map(
          (json) => User.fromJson({
            ...json,
            'fullName': json['displayName'] ?? json['fullName'],
          }),
        )
        .toList();
  }

  Future<List<User>> loadFollowSuggestions({int limit = 15}) async {
    final data = await _authenticatedGet('/api/users/suggestions?limit=$limit');
    final users = data['users'];
    if (users is! List) {
      return const <User>[];
    }

    return users
        .whereType<Map<String, dynamic>>()
        .map(
          (json) => User.fromJson({
            ...json,
            'fullName': json['displayName'] ?? json['fullName'],
          }),
        )
        .toList();
  }

  Future<List<MusicSearchResult>> searchAppleMusic(String query) async {
    final cleanQuery = query.trim();
    if (cleanQuery.length < 2) {
      return const <MusicSearchResult>[];
    }

    final encodedQuery = Uri.encodeQueryComponent(cleanQuery);
    final data =
        await _authenticatedGet('/api/music/apple/search?q=$encodedQuery');
    final songs = data['songs'];
    if (songs is! List) {
      return const <MusicSearchResult>[];
    }

    return songs
        .whereType<Map<String, dynamic>>()
        .map(MusicSearchResult.fromJson)
        .where((song) => song.title.isNotEmpty && song.previewUrl.isNotEmpty)
        .toList();
  }

  Future<List<Map<String, dynamic>>> loadTrendingHashtags({
    int limit = 10,
    bool forceRefresh = false,
  }) async {
    final query = forceRefresh ? 'limit=$limit&force=1' : 'limit=$limit';
    final data = await _authenticatedGet('/api/hashtags/trending?$query');
    final topics = data['topics'];
    if (topics is! List) {
      return const <Map<String, dynamic>>[];
    }
    return topics.whereType<Map<String, dynamic>>().toList(growable: false);
  }

  Future<HashtagFeedResult> loadHashtag(String tag) async {
    final cleanTag = tag.trim().replaceFirst(RegExp(r'^#'), '').toLowerCase();
    final encodedTag = Uri.encodeComponent(cleanTag);
    final data = await _authenticatedGet('/api/hashtags/$encodedTag');
    final hashtagJson = data['hashtag'];
    final postsJson = data['posts'];

    return HashtagFeedResult(
      hashtag: hashtagJson is Map<String, dynamic>
          ? HashtagResult.fromJson(hashtagJson)
          : HashtagResult(name: cleanTag, postCount: 0),
      posts: postsJson is List
          ? postsJson
              .whereType<Map<String, dynamic>>()
              .map(Post.fromJson)
              .toList()
          : const [],
    );
  }

  Future<List<Map<String, dynamic>>> loadNotifications({
    String? status,
    int limit = 60,
  }) async {
    final statusQuery =
        status != null && status.isNotEmpty ? '&status=$status' : '';
    final data =
        await _authenticatedGet('/api/notifications?limit=$limit$statusQuery');
    final notifications = data['notifications'];
    if (notifications is! List) {
      return [];
    }

    final list = notifications.whereType<Map<String, dynamic>>().toList();
    notificationsNotifier.value = List<Map<String, dynamic>>.unmodifiable(list);
    final unreadCount = list.where((n) => n['isRead'] != true).length;
    unreadNotificationsNotifier.value = unreadCount;
    return list;
  }

  Future<List<User>> loadFriends() async {
    final data = await _authenticatedGet('/api/me/friends');
    final friends = data['friends'] ?? data['users'];
    if (friends is! List) {
      return const <User>[];
    }

    return friends
        .whereType<Map<String, dynamic>>()
        .map(
          (json) => User.fromJson({
            ...json,
            'fullName': json['displayName'] ?? json['fullName'],
          }),
        )
        .toList();
  }

  Future<Set<String>> loadFriendUsernames() async {
    final data = await _authenticatedGet('/api/me/friends');
    final friends = data['friends'];
    if (friends is! List) {
      return <String>{};
    }

    final usernames = friends
        .whereType<Map<String, dynamic>>()
        .map((friend) =>
            friend['username']?.toString().trim().toLowerCase() ?? '')
        .where((username) => username.isNotEmpty)
        .toSet();
    _followingCache
      ..clear()
      ..addAll(usernames);
    _followingLoaded = true;
    followingCacheVersionNotifier.value++;
    return usernames;
  }

  Future<void> markNotificationRead(String id) async {
    if (id.trim().isEmpty) {
      return;
    }

    await markNotificationsRead([id]);
  }

  Future<void> markNotificationsRead(List<String> ids) async {
    final cleanIds = ids
        .map((id) => id.trim())
        .where((id) => id.isNotEmpty)
        .toSet()
        .toList();
    if (cleanIds.isEmpty) {
      return;
    }

    await _authenticatedPatch(
      '/api/notifications/read',
      body: {
        'notificationIds': cleanIds,
      },
    );

    // Keep all notifications in memory, mark isRead = true for read items
    notificationsNotifier.value = List<Map<String, dynamic>>.unmodifiable(
      notificationsNotifier.value.map((notification) {
        if (cleanIds.contains(notification['id']?.toString())) {
          return <String, dynamic>{
            ...notification,
            'isRead': true,
          };
        }
        return notification;
      }).toList(),
    );

    final unreadLeft = notificationsNotifier.value
        .where((notification) => notification['isRead'] != true)
        .length;
    unreadNotificationsNotifier.value = unreadLeft < 0 ? 0 : unreadLeft;
  }

  Future<void> clearAllNotifications() async {
    await _authenticatedDelete('/api/notifications');
    notificationsNotifier.value = const <Map<String, dynamic>>[];
    unreadNotificationsNotifier.value = 0;
  }

  Future<HomeFeedData> _loadHomeData() async {
    final token = await _authService.getToken();
    if (token == null || token.isEmpty) {
      return const HomeFeedData(
        posts: [],
        stories: [],
        unreadNotifications: 0,
      );
    }

    final headers = _authHeaders(token);

    // ── Step 1: fetch posts first so the feed can render immediately ──
    final feedData =
        await _getJson(ApiConfig.uri('/api/posts?feed=home'), headers);

    final posts = _readPosts(feedData);
    final offset = _readInt(feedData['postsOffset'] ?? feedData['offset']);
    final limit = _readInt(feedData['postsLimit'] ?? feedData['limit']);
    final effectiveLimit = limit == 0 ? 20 : limit;
    final hasMore =
        (feedData['postsHasMore'] == true || feedData['hasMore'] == true) &&
            posts.isNotEmpty &&
            posts.length >= effectiveLimit;

    if (posts.isNotEmpty) {
      // fire-and-forget cache save — don't block the return
      _saveCachedPosts(_cachedHomePostsKey, posts);
    }

    // ── Step 2: fetch stories + unread count in parallel (background) ──
    // These are secondary data — we return posts immediately and let the
    // caller update stories/notifs when this resolves.
    final secondaryResults = await Future.wait([
      _getJson(ApiConfig.uri(ApiConfig.storiesPath), headers),
      _getJson(ApiConfig.uri(ApiConfig.notificationsUnreadCountPath), headers),
    ]);

    final storiesData = secondaryResults[0];
    final unreadData = secondaryResults[1];
    final unreadCount =
        _readInt(unreadData['unreadCount'] ?? unreadData['count']);

    unreadNotificationsNotifier.value = unreadCount;

    final stories = _readStories(storiesData);
    if (stories.isNotEmpty) {
      saveCachedStories(stories);
    }

    return HomeFeedData(
      posts: posts,
      stories: stories,
      unreadNotifications: unreadCount,
      postsOffset: offset,
      postsLimit: limit,
      postsHasMore: hasMore,
    );
  }

  Future<int> refreshUnreadNotificationsCount() async {
    final data =
        await _authenticatedGet(ApiConfig.notificationsUnreadCountPath);
    final unreadCount = _readInt(data['unreadCount'] ?? data['count']);
    unreadNotificationsNotifier.value = unreadCount < 0 ? 0 : unreadCount;
    return unreadNotificationsNotifier.value;
  }

  Future<List<Post>> _loadCachedPosts(String key) async {
    await _ensureHiddenPostsLoaded();
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(key);
    if (raw == null || raw.isEmpty) {
      return [];
    }

    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) {
        return [];
      }

      return decoded
          .whereType<Map<String, dynamic>>()
          .map(Post.fromJson)
          .where((post) => post.id.isNotEmpty && !_hiddenPostIds.contains(post.id))
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> _saveCachedPosts(String key, List<Post> posts) async {
    final prefs = await SharedPreferences.getInstance();
    final normalized = posts.take(10).map((post) => post.toJson()).toList();
    await prefs.setString(key, jsonEncode(normalized));
  }

  Future<void> prependCachedHomePost(Post createdPost) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_cachedHomePostsKey);
    final nextItems = <dynamic>[createdPost.toJson()];

    if (raw != null && raw.isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is List) {
          nextItems.addAll(
            decoded.where((item) {
              if (item is! Map<String, dynamic>) {
                return false;
              }
              return item['id']?.toString() != createdPost.id;
            }),
          );
        }
      } catch (_) {
        // Ignore cache parse failures and just overwrite with the new post.
      }
    }

    await prefs.setString(
      _cachedHomePostsKey,
      jsonEncode(nextItems.take(10).toList()),
    );
  }

  Future<void> _removeCachedPostById(String postId) async {
    final prefs = await SharedPreferences.getInstance();
    for (final key in const [_cachedDiscoverPostsKey, _cachedHomePostsKey]) {
      final raw = prefs.getString(key);
      if (raw == null || raw.isEmpty) {
        continue;
      }

      try {
        final decoded = jsonDecode(raw);
        if (decoded is! List) {
          continue;
        }

        final filtered = decoded.where((item) {
          if (item is! Map<String, dynamic>) {
            return true;
          }
          return item['id']?.toString() != postId;
        }).toList();
        await prefs.setString(key, jsonEncode(filtered));
      } catch (_) {
        // Ignore cache cleanup failures so hide-post still succeeds.
      }
    }
  }

  Future<void> _replaceCachedPost(Post updatedPost) async {
    final prefs = await SharedPreferences.getInstance();
    for (final key in const [_cachedDiscoverPostsKey, _cachedHomePostsKey]) {
      final raw = prefs.getString(key);
      if (raw == null || raw.isEmpty) {
        continue;
      }

      try {
        final decoded = jsonDecode(raw);
        if (decoded is! List) {
          continue;
        }

        final replaced = decoded.map((item) {
          if (item is! Map<String, dynamic>) {
            return item;
          }
          if (item['id']?.toString() == updatedPost.id) {
            return updatedPost.toJson();
          }

          final originalPost = item['originalPost'];
          if (originalPost is Map<String, dynamic> &&
              originalPost['id']?.toString() == updatedPost.id) {
            return {
              ...item,
              'originalPost': updatedPost.toJson(),
            };
          }

          return item;
        }).toList();
        await prefs.setString(key, jsonEncode(replaced));
      } catch (_) {
        // Ignore cache update failures so post edit still succeeds.
      }
    }
  }

  Future<void> _updateCachedCommentCount(
    String postId,
    int commentCount,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    for (final key in const [_cachedDiscoverPostsKey, _cachedHomePostsKey]) {
      final raw = prefs.getString(key);
      if (raw == null || raw.isEmpty) {
        continue;
      }

      try {
        final decoded = jsonDecode(raw);
        if (decoded is! List) {
          continue;
        }

        final replaced = decoded.map((item) {
          if (item is! Map<String, dynamic>) {
            return item;
          }
          if (item['id']?.toString() != postId) {
            return item;
          }
          return {
            ...item,
            'commentCount': commentCount,
          };
        }).toList();
        await prefs.setString(key, jsonEncode(replaced));
      } catch (_) {
        // Ignore cache update failures so comment sync still succeeds.
      }
    }
  }

  Future<void> _replaceCachedAuthorPostcardTheme(
    String username,
    String postcardTheme,
  ) async {
    final cleanUsername = username.trim().toLowerCase();
    if (cleanUsername.isEmpty) {
      return;
    }

    final prefs = await SharedPreferences.getInstance();
    for (final key in const [_cachedDiscoverPostsKey, _cachedHomePostsKey]) {
      final raw = prefs.getString(key);
      if (raw == null || raw.isEmpty) {
        continue;
      }

      try {
        final decoded = jsonDecode(raw);
        if (decoded is! List) {
          continue;
        }

        final replaced = decoded.map((item) {
          if (item is! Map<String, dynamic>) {
            return item;
          }
          return _replacePostcardThemeInCachedPost(
            item,
            cleanUsername,
            postcardTheme,
          );
        }).toList();
        await prefs.setString(key, jsonEncode(replaced));
      } catch (_) {
        // Ignore cache update failures so profile theme sync still succeeds.
      }
    }
  }

  Future<void> clearAllCachedPostcardThemes() async {
    final prefs = await SharedPreferences.getInstance();
    for (final key in const [_cachedDiscoverPostsKey, _cachedHomePostsKey]) {
      final raw = prefs.getString(key);
      if (raw == null || raw.isEmpty) {
        continue;
      }
      try {
        final decoded = jsonDecode(raw);
        if (decoded is! List) continue;

        final replaced = decoded.map((item) {
          if (item is! Map<String, dynamic>) return item;
          final updated = Map<String, dynamic>.from(item);
          updated['authorPostcardTheme'] = '';
          updated['author_postcard_theme'] = '';

          final original = updated['originalPost'] ?? updated['original_post'];
          if (original is Map<String, dynamic>) {
            final updatedOriginal = Map<String, dynamic>.from(original);
            updatedOriginal['authorPostcardTheme'] = '';
            updatedOriginal['author_postcard_theme'] = '';
            updated['originalPost'] = updatedOriginal;
            if (updated.containsKey('original_post')) {
              updated['original_post'] = updatedOriginal;
            }
          }
          return updated;
        }).toList();

        await prefs.setString(key, jsonEncode(replaced));
      } catch (_) {
        // Ignore cache errors
      }
    }
  }

  static Map<String, dynamic> _replacePostcardThemeInCachedPost(
    Map<String, dynamic> item,
    String username,
    String postcardTheme,
  ) {
    final updated = Map<String, dynamic>.from(item);
    final authorUsername =
        ((updated['authorUsername'] ?? updated['author_username'])
                    ?.toString() ??
                '')
            .trim()
            .toLowerCase();
    if (authorUsername == username) {
      updated['authorPostcardTheme'] = postcardTheme;
      updated['author_postcard_theme'] = postcardTheme;
    }

    final originalPost = updated['originalPost'] ?? updated['original_post'];
    if (originalPost is Map<String, dynamic>) {
      final replacedOriginal = _replacePostcardThemeInCachedPost(
        originalPost,
        username,
        postcardTheme,
      );
      updated['originalPost'] = replacedOriginal;
      if (updated.containsKey('original_post')) {
        updated['original_post'] = replacedOriginal;
      }
    }

    return updated;
  }

  Future<List<Story>> loadStories() async {
    final token = await _authService.getToken();
    if (token == null || token.isEmpty) return [];
    try {
      final headers = _authHeaders(token);
      final data = await _getJson(ApiConfig.uri(ApiConfig.storiesPath), headers);
      return _readStories(data);
    } catch (_) {
      return [];
    }
  }

  Future<List<UserNote>> loadUserNotes() async {
    final data = await _authenticatedGet('/api/notes');
    final notes = data['notes'];
    if (notes is! List) {
      return [];
    }
    return notes
        .whereType<Map<String, dynamic>>()
        .map(UserNote.fromJson)
        .toList();
  }

  Future<UserNote?> saveUserNote(String text) async {
    final data = await _authenticatedPost('/api/notes', body: {'text': text});
    if (data['ok'] == true) {
      if (data['note'] is Map<String, dynamic>) {
        return UserNote.fromJson(data['note'] as Map<String, dynamic>);
      }
      return UserNote(
        userId: AuthService.currentUserIdSync,
        username: '',
        fullName: '',
        avatarUrl: '',
        text: text,
        createdAt: DateTime.now().toIso8601String(),
        expiresAt: DateTime.now().add(const Duration(hours: 24)).toIso8601String(),
      );
    }
    return null;
  }

  Future<bool> deleteUserNote() async {
    final data = await _authenticatedDelete('/api/notes');
    return data['ok'] == true;
  }

  Future<Map<String, dynamic>> _authenticatedGet(String path) async {
    final token = await _authService.getToken();
    if (token == null || token.isEmpty) {
      return <String, dynamic>{};
    }

    return _getJson(ApiConfig.uri(path), _authHeaders(token));
  }

  Future<Map<String, dynamic>> _authenticatedPost(
    String path, {
    Map<String, dynamic>? body,
  }) async {
    final token = await _authService.getToken();
    if (token == null || token.isEmpty) {
      return <String, dynamic>{};
    }

    try {
      final response = await _client.post(
        ApiConfig.uri(path),
        headers: _authHeaders(token, includeJsonContentType: body != null),
        body: body == null ? null : jsonEncode(body),
      );
      if (response.statusCode < 200 || response.statusCode >= 300) {
        return <String, dynamic>{};
      }
      final decoded = jsonDecode(response.body);
      return decoded is Map<String, dynamic> ? decoded : <String, dynamic>{};
    } catch (_) {
      return <String, dynamic>{};
    }
  }

  Future<Map<String, dynamic>> _authenticatedPut(
    String path, {
    Map<String, dynamic>? body,
  }) async {
    final token = await _authService.getToken();
    if (token == null || token.isEmpty) {
      return <String, dynamic>{};
    }

    try {
      final response = await _client.put(
        ApiConfig.uri(path),
        headers: _authHeaders(token, includeJsonContentType: body != null),
        body: body == null ? null : jsonEncode(body),
      );
      if (response.statusCode < 200 || response.statusCode >= 300) {
        return <String, dynamic>{};
      }
      final decoded = jsonDecode(response.body);
      return decoded is Map<String, dynamic> ? decoded : <String, dynamic>{};
    } catch (_) {
      return <String, dynamic>{};
    }
  }

  Future<Map<String, dynamic>> _authenticatedPatch(
    String path, {
    required Map<String, dynamic> body,
  }) async {
    final token = await _authService.getToken();
    if (token == null || token.isEmpty) {
      return <String, dynamic>{};
    }

    try {
      final response = await _client.patch(
        ApiConfig.uri(path),
        headers: _authHeaders(token, includeJsonContentType: true),
        body: jsonEncode(body),
      );
      if (response.statusCode < 200 || response.statusCode >= 300) {
        return <String, dynamic>{};
      }
      final decoded = jsonDecode(response.body);
      return decoded is Map<String, dynamic> ? decoded : <String, dynamic>{};
    } catch (_) {
      return <String, dynamic>{};
    }
  }

  String? _readErrorMessage(Map<String, dynamic> data) {
    final error = data['error'];
    if (error is String && error.trim().isNotEmpty) {
      return error.trim();
    }
    return null;
  }

  Future<Map<String, dynamic>> _authenticatedDelete(String path) async {
    final token = await _authService.getToken();
    if (token == null || token.isEmpty) {
      return <String, dynamic>{};
    }

    try {
      final response = await _client.delete(
        ApiConfig.uri(path),
        headers: _authHeaders(token),
      );
      if (response.statusCode < 200 || response.statusCode >= 300) {
        return <String, dynamic>{};
      }
      final decoded = jsonDecode(response.body);
      return decoded is Map<String, dynamic> ? decoded : <String, dynamic>{};
    } catch (_) {
      return <String, dynamic>{};
    }
  }

  static void _upsertNotification(Map<String, dynamic> notification) {
    final id = notification['id']?.toString();
    if (id == null || id.isEmpty) {
      return;
    }

    final existing = notificationsNotifier.value;
    final filtered =
        existing.where((item) => item['id']?.toString() != id).toList();
    notificationsNotifier.value = List<Map<String, dynamic>>.unmodifiable(
      [notification, ...filtered],
    );
  }

  Future<Map<String, dynamic>> _getJson(
    Uri uri,
    Map<String, String> headers,
  ) async {
    try {
      final response = await _client.get(uri, headers: headers);
      if (response.statusCode < 200 || response.statusCode >= 300) {
        return <String, dynamic>{};
      }

      final decoded = jsonDecode(response.body);
      if (decoded is Map<String, dynamic>) {
        return decoded;
      }
    } catch (_) {
      return <String, dynamic>{};
    }

    return <String, dynamic>{};
  }

  List<Post> _readPosts(Map<String, dynamic> data) {
    final posts = data['posts'] ?? data['reels'];
    if (posts is! List) {
      return [];
    }

    final list = <Post>[];
    for (final json in posts) {
      if (json is! Map) continue;
      try {
        final post = Post.fromJson(Map<String, dynamic>.from(json));
        if (post.id.isNotEmpty && !_hiddenPostIds.contains(post.id)) {
          list.add(post);
        }
      } catch (e, stack) {
        print('DEBUG: Error parsing post JSON: $e');
        print(stack);
      }
    }
    return list;
  }

  List<Story> _readStories(Map<String, dynamic> data) {
    final stories = data['stories'];
    if (stories is! List) {
      return [];
    }

    final list = <Story>[];
    for (final json in stories) {
      if (json is! Map) continue;
      try {
        final story = Story.fromJson(Map<String, dynamic>.from(json));
        if (story.id.isNotEmpty) {
          list.add(story);
        }
      } catch (e, stack) {
        print('DEBUG: Error parsing story JSON: $e');
        print(stack);
      }
    }
    return list;
  }

  int _readInt(Object? value) {
    return _readStaticInt(value);
  }

  int? _readNullableInt(Object? value) {
    if (value == null) {
      return null;
    }
    if (value is int) {
      return value;
    }

    return int.tryParse(value.toString());
  }

  Map<String, String> _authHeaders(
    String token, {
    bool includeJsonContentType = false,
  }) {
    final headers = <String, String>{
      'Accept': 'application/json',
      'Authorization': 'Bearer $token',
    };

    if (includeJsonContentType) {
      headers['Content-Type'] = 'application/json';
    }

    return headers;
  }

  Future<List<User>> getUserFollowers(String username) async {
    final cleanUsername = username.trim().toLowerCase();
    try {
      final token = await _authService.getToken();
      if (token == null || token.isEmpty) return [];
      final response = await _client.get(
        ApiConfig.uri('/api/users/$cleanUsername/followers'),
        headers: _authHeaders(token),
      );
      if (response.statusCode < 200 || response.statusCode >= 300) {
        return [];
      }
      final decoded = jsonDecode(response.body);
      if (decoded is List) {
        return decoded.map((item) => User.fromJson(item)).toList();
      } else if (decoded is Map<String, dynamic>) {
        final list = decoded['users'] ?? decoded['followers'] ?? decoded['data'];
        if (list is List) {
          return list.map((item) => User.fromJson(item)).toList();
        }
      }
      return [];
    } catch (_) {
      return [];
    }
  }

  Future<List<User>> getUserFollowing(String username) async {
    final cleanUsername = username.trim().toLowerCase();
    try {
      final token = await _authService.getToken();
      if (token == null || token.isEmpty) return [];
      final response = await _client.get(
        ApiConfig.uri('/api/users/$cleanUsername/following'),
        headers: _authHeaders(token),
      );
      if (response.statusCode < 200 || response.statusCode >= 300) {
        return [];
      }
      final decoded = jsonDecode(response.body);
      if (decoded is List) {
        return decoded.map((item) => User.fromJson(item)).toList();
      } else if (decoded is Map<String, dynamic>) {
        final list = decoded['users'] ?? decoded['following'] ?? decoded['data'];
        if (list is List) {
          return list.map((item) => User.fromJson(item)).toList();
        }
      }
      return [];
    } catch (_) {
      return [];
    }
  }

  static final Set<String> _followingCache = <String>{};
  static bool _followingLoaded = false;
  static Future<Set<String>>? _followingLoadInFlight;
  static final ValueNotifier<int> followingCacheVersionNotifier =
      ValueNotifier<int>(0);

  static Set<String> get followingCache => _followingCache;
  static bool get isFollowingCacheLoaded => _followingLoaded;

  static bool isUserFollowed(String username) {
    final clean = username.trim().toLowerCase().replaceFirst(RegExp(r'^@'), '');
    if (clean.isEmpty) return false;
    return _followingCache.contains(clean);
  }

  Future<Set<String>> loadFollowingCache({bool forceRefresh = false}) async {
    if (_followingLoaded && !forceRefresh) return _followingCache;
    if (_followingLoadInFlight != null && !forceRefresh) {
      return _followingLoadInFlight!;
    }
    final future = () async {
      final currentUser =
          _authService.currentUser ?? await _authService.getSavedUser();
      final username = currentUser?.username?.trim().toLowerCase() ?? '';
      if (username.isEmpty) return _followingCache;
      try {
        final list = await getUserFollowing(username);
        _followingCache.clear();
        for (final u in list) {
          final uName =
              u.username?.trim().toLowerCase().replaceFirst(RegExp(r'^@'), '') ??
                  '';
          if (uName.isNotEmpty) {
            _followingCache.add(uName);
          }
        }
        _followingLoaded = true;
        followingCacheVersionNotifier.value++;
      } catch (_) {}
      return _followingCache;
    }();
    _followingLoadInFlight = future;
    try {
      return await future;
    } finally {
      if (identical(_followingLoadInFlight, future)) {
        _followingLoadInFlight = null;
      }
    }
  }
}

String _readStaticString(Object? value) {
  final stringValue = value?.toString().trim() ?? '';
  return stringValue;
}

int _readStaticInt(Object? value) {
  if (value is int) {
    return value;
  }

  return int.tryParse(value?.toString() ?? '') ?? 0;
}
