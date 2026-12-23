import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:syncfusion_flutter_chat/chat.dart';

import '../../config/api_config.dart';
import '../../models/post.dart';
import '../../models/user.dart';
import '../../services/auth_service.dart';
import '../../services/conversation_theme.dart';
import '../../services/dynamic_bubble_skin_store.dart';
import '../../services/feed_service.dart';
import '../../services/message_sound_service.dart';
import '../../services/tencent_chat_service.dart';
import '../../services/trtc_call_service.dart';
import '../../services/unsent_messages.dart';
import '../../widgets/feed_momentum_scroll_physics.dart';
import '../../widgets/smooth_bottom_sheet.dart';
import '../../widgets/special_name_text.dart';
import 'chat_customization_sheets.dart';
import 'group_management_screens.dart';
import 'message_bubble.dart';
import 'message_composer.dart';
import 'message_overlay_reactions.dart';
import 'messages_thread_widgets.dart';
import 'voice_note_player.dart';

class ChatThreadScreen extends StatefulWidget {
  const ChatThreadScreen({
    super.key,
    this.initialThread,
    this.initialThreadId,
    this.initialGhostPost,
    this.onBack,
  });

  final MessageThread? initialThread;
  final int? initialThreadId;
  final Post? initialGhostPost;
  final VoidCallback? onBack;

  /// Clears in-memory per-thread DM message cache (called on logout).
  static void clearMessageCache() {
    _ChatThreadScreenState._threadMessagesCache.clear();
  }

  @override
  State<ChatThreadScreen> createState() => _ChatThreadScreenState();
}

class _ChatThreadScreenState extends State<ChatThreadScreen>
    with WidgetsBindingObserver {
  static final Map<int, List<DirectMessage>> _threadMessagesCache =
      <int, List<DirectMessage>>{};
  static const int _maxCachedThreads = 40;

  final FeedService _feedService = FeedService();
  final ScrollController _scrollController = ScrollController();

  MessageThread? _thread;
  List<DirectMessage> _messages = const <DirectMessage>[];
  bool _hasMoreMessages = true;
  bool _isLoadingMoreMessages = false;
  bool _olderLoadFailed = false;

  /// Where the next older page starts. Null until the newest page is loaded.
  int? _oldestDbMessageId;

  void _cacheCurrentMessages(int? threadId, List<DirectMessage> msgs) {
    if (threadId == null || threadId <= 0) return;
    _threadMessagesCache.remove(threadId);
    if (_threadMessagesCache.length >= _maxCachedThreads) {
      _threadMessagesCache.remove(_threadMessagesCache.keys.first);
    }
    _threadMessagesCache[threadId] = List<DirectMessage>.unmodifiable(msgs);
  }

  bool get _allowReactionsModal =>
      (_thread?.isGroup == true) || ((_thread?.members.length ?? 0) >= 3);

  DirectMessage? _replyTarget;
  DirectMessage? _editingTarget;
  Post? _replyingGhostPost;

  User? _currentUser;
  User? _otherUserProfile;

  int? _pendingReactionEffectMessageId;
  String? _pendingReactionEffectEmoji;
  OverlayEntry? _activeMessageOverlayEntry;

  int _highestSeenOwnMessageIndex = -1;

  String? _chatWallpaperPath;
  double _chatWallpaperDim = 0.35;

  static const String _mediaRetentionNoticeKey =
      'katsklub_dm_media_7day_notice_seen_v1';
  bool _showMediaRetentionNotice = false;

  final Set<String> _typingUserIds = <String>{};
  final Map<String, Timer> _typingExpireTimers = <String, Timer>{};

  StreamSubscription<DirectMessageEvent>? _dmMessageSub;
  StreamSubscription<DirectMessageEvent>? _dmMessageSyncedSub;
  StreamSubscription<MessageThread>? _dmThreadSub;
  StreamSubscription<DirectTypingEvent>? _dmTypingSub;
  StreamSubscription<DirectMessageReadEvent>? _dmReadSub;
  StreamSubscription<DirectMessageReactionEvent>? _dmReactionSub;
  StreamSubscription<DirectMessageDeletedEvent>? _dmDeletedSub;
  StreamSubscription<DirectMessageEditedEvent>? _dmEditedSub;
  StreamSubscription<UserBubbleThemeEvent>? _userBubbleThemeSub;
  StreamSubscription<ThreadThemeUpdatedEvent>? _dmThreadThemeSub;

  @override
  void initState() {
    super.initState();
    _thread = widget.initialThread;
    _replyingGhostPost = widget.initialGhostPost;
    final initialId = widget.initialThread?.id ?? widget.initialThreadId;
    if (initialId != null && initialId > 0) {
      final cached = _threadMessagesCache[initialId];
      if (cached != null && cached.isNotEmpty) {
        _messages =
            cached.where((m) => !UnsentMessages.isUnsent(m)).toList();
        _hasMoreMessages = cached.length >= 30;
      }
    }
    WidgetsBinding.instance.addObserver(this);
    ConversationThemeStore.ensureInitialized();
    ConversationThemeStore.selections.addListener(_onThemeChanged);
    DynamicBubbleSkinStore.ensureInitialized();
    DynamicBubbleSkinStore.skinsNotifier.addListener(_onThemeChanged);
    MessageSoundService.ensureInitialized();

    _dmMessageSub = FeedService.dmMessageStream.listen(_onDmMessage);
    _dmMessageSyncedSub =
        FeedService.dmMessageSyncedStream.listen(_onDmMessageSynced);
    _dmThreadSub = FeedService.dmThreadUpdatedStream.listen(_onDmThreadUpdated);
    _dmTypingSub = FeedService.dmTypingStream.listen(_onDmTyping);
    _dmReadSub = FeedService.dmReadStream.listen(_onDmRead);
    _dmReactionSub = FeedService.dmReactionStream.listen(_onDmMessageReaction);
    _dmDeletedSub = FeedService.onDmMessageDeleted.listen(_onDmMessageDeleted);
    _dmEditedSub = _feedService.onDmMessageEdited.listen(_onDmMessageEdited);
    _userBubbleThemeSub =
        FeedService.userBubbleThemeStream.listen(_onUserBubbleThemeUpdated);
    _dmThreadThemeSub =
        FeedService.dmThreadThemeUpdatedStream.listen(_onDmThreadThemeUpdated);

    _loadCurrentUser();
    _loadWallpaperSettings();
    unawaited(_checkMediaRetentionNotice());

    if (widget.initialThread != null) {
      if (!widget.initialThread!.isGroup &&
          (widget.initialThread!.otherUser.id ?? '').isNotEmpty) {
        TencentChatService.instance.registerThreadPeer(
          widget.initialThread!.id,
          widget.initialThread!.otherUser.id!,
          peerUser: widget.initialThread!.otherUser,
        );
        // Kick off fast local Tencent C2C history read immediately in parallel with DB load
        unawaited(_mergeTencentHistoryForThread(widget.initialThread!));
      }
      _loadThread();
    } else if (widget.initialThreadId != null) {
      _loadThreadById(widget.initialThreadId!);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      final t = _thread;
      if (t != null) {
        unawaited(FeedService.ensureRealtimeSync());
        _loadThread();
        _feedService.markThreadRead(t.id);
      }
    }
  }

  @override
  void didChangeMetrics() {
    super.didChangeMetrics();
    _scrollToBottomSoon();
  }

  @override
  void dispose() {
    GlobalVoicePlayerManager.stopAll();
    _dismissActiveMessageOverlay();
    WidgetsBinding.instance.removeObserver(this);
    ConversationThemeStore.selections.removeListener(_onThemeChanged);
    DynamicBubbleSkinStore.skinsNotifier.removeListener(_onThemeChanged);
    final t = _thread;
    if (t != null) {
      _feedService.leaveThread(t.id);
    }
    for (final timer in _typingExpireTimers.values) {
      timer.cancel();
    }
    _typingExpireTimers.clear();
    _dmMessageSub?.cancel();
    _dmMessageSyncedSub?.cancel();
    _dmThreadSub?.cancel();
    _dmTypingSub?.cancel();
    _dmReadSub?.cancel();
    _dmReactionSub?.cancel();
    _dmDeletedSub?.cancel();
    _dmEditedSub?.cancel();
    _userBubbleThemeSub?.cancel();
    _dmThreadThemeSub?.cancel();
    _scrollController.dispose();
    super.dispose();
  }

  bool _consumePendingReactionEffect(int messageId, String emoji) {
    if (_pendingReactionEffectMessageId == messageId &&
        _pendingReactionEffectEmoji == emoji) {
      _pendingReactionEffectMessageId = null;
      _pendingReactionEffectEmoji = null;
      return true;
    }
    return false;
  }

  void _dismissActiveMessageOverlay() {
    if (_activeMessageOverlayEntry != null &&
        _activeMessageOverlayEntry!.mounted) {
      _activeMessageOverlayEntry!.remove();
    }
    _activeMessageOverlayEntry = null;
  }

  void _onThemeChanged() {
    if (mounted) setState(() {});
  }

  void _loadCurrentUser() async {
    final user = await AuthService().getSavedUser();
    if (mounted) {
      setState(() {
        _currentUser = user;
      });
    }
  }

  void _onUserBubbleThemeUpdated(UserBubbleThemeEvent event) {
    if (!mounted || event.userId.isEmpty) return;
    final nextBubbleTheme = (event.bubbleTheme ?? '').trim().toLowerCase();

    User patchUser(User u) {
      if (u.id != event.userId) return u;
      return u.copyWith(bubbleTheme: nextBubbleTheme);
    }

    MessageThread patchThread(MessageThread th) {
      final patchedOther = patchUser(th.otherUser);
      final patchedMembers = th.members.map(patchUser).toList(growable: false);
      final lastMsg = th.lastMessage;
      final patchedLastMsg =
          lastMsg != null && lastMsg.sender.id == event.userId
              ? lastMsg.copyWith(sender: patchUser(lastMsg.sender))
              : lastMsg;
      return th.copyWith(
        otherUser: patchedOther,
        members: patchedMembers,
        lastMessage: patchedLastMsg,
      );
    }

    setState(() {
      if (_currentUser?.id == event.userId) {
        _currentUser = _currentUser!.copyWith(bubbleTheme: nextBubbleTheme);
      }
      if (_otherUserProfile?.id == event.userId) {
        _otherUserProfile =
            _otherUserProfile!.copyWith(bubbleTheme: nextBubbleTheme);
      }
      if (_messages.isNotEmpty) {
        _messages = _messages
            .map(
              (m) => m.sender.id == event.userId
                  ? m.copyWith(sender: patchUser(m.sender))
                  : m,
            )
            .toList(growable: false);
      }
      if (_thread != null) {
        _thread = patchThread(_thread!);
      }
    });
  }

  void _onDmThreadThemeUpdated(ThreadThemeUpdatedEvent event) {
    if (!mounted || event.threadId <= 0) return;
    final t = _thread;
    if (t == null || t.id != event.threadId) return;

    final myId = _currentUser?.id ?? AuthService.currentUserIdSync;
    final myTheme = myId.isNotEmpty ? (event.userThemes[myId] ?? '') : '';

    for (final skinKey in event.userThemes.values) {
      if (skinKey.isEmpty) continue;
      unawaited(
        DynamicBubbleSkinStore.ensureKeyLoaded(skinKey).then((_) {
          if (!mounted) return;
          final skin = DynamicBubbleSkinStore.byKey(skinKey);
          if (skin != null && skin.isImageSkin) {
            unawaited(
              precacheImage(
                DynamicBubbleSkinStore.providerFor(skin.bubbleImageUrl),
                context,
              ).catchError((_) {}),
            );
          }
          setState(() {});
        }),
      );
    }

    setState(() {
      _thread = t.copyWith(
        themeId: myTheme,
        userThemes: Map<String, String>.from(event.userThemes),
      );
    });
  }

  void _onDmRead(DirectMessageReadEvent event) {
    final t = _thread;
    if (t == null || t.id != event.threadId) return;
    if (event.readerUserId.isNotEmpty &&
        event.readerUserId == t.otherUser.id) {
      if (mounted) {
        setState(() {
          _highestSeenOwnMessageIndex = _messages.length - 1;
          _thread = t.copyWith(otherLastReadAt: event.readAt);
        });
      }
    }
  }

  void _onDmMessageReaction(DirectMessageReactionEvent event) {
    final t = _thread;
    if (t == null || event.threadId != t.id || !mounted) return;

    final myId = AuthService.currentUserIdSync;
    final idx = _messages.indexWhere((m) => m.id == event.messageId);
    if (idx < 0) return;

    setState(() {
      final next = List<DirectMessage>.from(_messages);
      final currentMsg = next[idx];
      final isMine = event.userId.isNotEmpty &&
          myId.isNotEmpty &&
          event.userId == myId;
      next[idx] = currentMsg.copyWith(
        myReaction: isMine ? (event.myReaction ?? '') : currentMsg.myReaction,
        reactions: event.reactions,
        reactionSummary: event.reactionSummary,
      );
      _messages = next;
      _cacheCurrentMessages(t.id, next);
    });
  }

  void _onDmMessageDeleted(DirectMessageDeletedEvent event) {
    if (!mounted || !_messages.any(event.matches)) return;

    setState(() {
      _messages = _messages.where((m) => !event.matches(m)).toList();
      _cacheCurrentMessages(_thread?.id, _messages);
    });
  }

  void _onDmMessageEdited(DirectMessageEditedEvent event) {
    final t = _thread;
    if (t == null || event.threadId != t.id || !mounted) return;

    final index = _messages.indexWhere((m) => m.id == event.messageId);
    if (index == -1) return;

    setState(() {
      final next = List<DirectMessage>.from(_messages);
      next[index] = next[index].copyWith(
        body: event.body,
        isEdited: true,
        editedAt: event.editedAt,
      );
      _messages = next;
      _cacheCurrentMessages(t.id, next);
    });
  }

  Future<void> _checkMediaRetentionNotice() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final seen = prefs.getBool(_mediaRetentionNoticeKey) ?? false;
      if (!seen && mounted) {
        setState(() => _showMediaRetentionNotice = true);
      }
    } catch (_) {}
  }

  Future<void> _dismissMediaRetentionNotice() async {
    if (mounted) {
      setState(() => _showMediaRetentionNotice = false);
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_mediaRetentionNoticeKey, true);
    } catch (_) {}
  }

  Future<void> _mergeTencentHistoryForThread(MessageThread thread) async {
    if (thread.isGroup || !TencentChatService.instance.isReady) return;
    final peerId = (thread.otherUser.id ?? '').trim();
    if (peerId.isEmpty) return;

    TencentChatService.instance.registerThreadPeer(
      thread.id,
      peerId,
      peerUser: thread.otherUser,
    );
    unawaited(TencentChatService.instance.markC2CAsRead(peerId));

    final tencentMsgs =
        await TencentChatService.instance.getC2CHistoryMessages(
      peerUserId: peerId,
      threadId: thread.id,
      peerUser: thread.otherUser,
      count: 30,
    );
    if (!mounted || _thread?.id != thread.id || tencentMsgs.isEmpty) return;

    final merged = TencentChatService.mergeAndDeduplicateMessages(
      dbMessages: _messages,
      tencentMessages: tencentMsgs,
    );
    if (merged.length != _messages.length) {
      setState(() {
        _messages = merged;
        _cacheCurrentMessages(thread.id, merged);
      });
      _scrollToBottomSoon();
    }
  }

  DirectMessage _mergeSyncedMessage(
    DirectMessage current,
    DirectMessage synced,
  ) {
    return synced.copyWith(
      attachment: synced.attachment ?? current.attachment,
      attachments: synced.attachments.isNotEmpty
          ? synced.attachments
          : current.attachments,
      replyTo: synced.replyTo ?? current.replyTo,
      myReaction: (synced.myReaction ?? '').isNotEmpty
          ? synced.myReaction
          : current.myReaction,
      reactions:
          synced.reactions.isNotEmpty ? synced.reactions : current.reactions,
      reactionSummary: synced.reactionSummary.isNotEmpty
          ? synced.reactionSummary
          : current.reactionSummary,
    );
  }

  int _findMatchingMessageIndex(
    List<DirectMessage> list,
    DirectMessage incoming,
  ) {
    final incomingExt = (incoming.externalMsgId ?? '').trim();
    for (int i = list.length - 1; i >= 0; i--) {
      final m = list[i];
      if (incoming.id > 0 && m.id == incoming.id) return i;
      if (incomingExt.isNotEmpty &&
          (m.externalMsgId ?? '').trim() == incomingExt) {
        return i;
      }
    }
    return -1;
  }

  void _onDmMessageSynced(DirectMessageEvent event) {
    final t = _thread;
    if (t == null || event.threadId != t.id || !mounted) return;
    final incoming = event.message;
    final incomingExt = (incoming.externalMsgId ?? '').trim();
    if (incomingExt.isEmpty) return;

    final idx = _findMatchingMessageIndex(_messages, incoming);
    final updatesReplyTarget = _replyTarget != null &&
        (_replyTarget!.externalMsgId ?? '').trim() == incomingExt;
    final updatesEditTarget = _editingTarget != null &&
        (_editingTarget!.externalMsgId ?? '').trim() == incomingExt;
    if (idx < 0 && !updatesReplyTarget && !updatesEditTarget) return;

    setState(() {
      if (idx >= 0) {
        final next = List<DirectMessage>.from(_messages);
        next[idx] = _mergeSyncedMessage(next[idx], incoming);
        _messages = next;
        _cacheCurrentMessages(t.id, next);
      }
      if (updatesReplyTarget) {
        _replyTarget = _mergeSyncedMessage(_replyTarget!, incoming);
      }
      if (updatesEditTarget) {
        _editingTarget = _mergeSyncedMessage(_editingTarget!, incoming);
      }
    });
  }

  void _onDmMessage(DirectMessageEvent event) {
    final t = _thread;
    if (t == null || event.threadId != t.id || !mounted) return;

    final existingIdx = _findMatchingMessageIndex(_messages, event.message);
    if (existingIdx >= 0) {
      final existing = _messages[existingIdx];
      final shouldUpgrade = (existing.id <= 0 && event.message.id > 0) ||
          (existing.replyTo == null && event.message.replyTo != null);
      if (shouldUpgrade || event.thread != null) {
        setState(() {
          if (shouldUpgrade) {
            final next = List<DirectMessage>.from(_messages);
            next[existingIdx] = _mergeSyncedMessage(existing, event.message);
            _messages = next;
            _cacheCurrentMessages(t.id, next);
            final ext = (event.message.externalMsgId ?? '').trim();
            if (ext.isNotEmpty &&
                _replyTarget != null &&
                (_replyTarget!.externalMsgId ?? '').trim() == ext) {
              _replyTarget = _mergeSyncedMessage(_replyTarget!, event.message);
            }
          }
          if (event.thread != null) {
            _thread = event.thread;
          }
        });
      }
      return;
    }

    setState(() {
      _messages = [..._messages, event.message];
      _cacheCurrentMessages(t.id, _messages);
      if (event.thread != null) {
        _thread = event.thread;
      }

      for (final att in event.message.attachments) {
        if (att.url.startsWith('wallpaper|')) {
          final parts = att.url.split('|');
          if (parts.length >= 3) {
            final wPath = parts[1] == 'none' ? null : parts[1];
            final wDim = double.tryParse(parts[2]) ?? 0.35;
            _saveWallpaperSettings(wPath, wDim, broadcast: false);
          }
        } else if (att.url.startsWith('theme|')) {
          final parts = att.url.split('|');
          if (parts.length >= 2) {
            final themeId = parts[1];
            final senderId = event.message.sender.id ?? '';
            if (senderId.isNotEmpty) {
              ConversationThemeStore.setUserSkinForThread(
                t.id,
                senderId,
                themeId,
              );
            }
            if (event.message.sentByMe) {
              ConversationThemeStore.setTheme(
                t.id,
                themeId,
                currentUserId: senderId.isNotEmpty ? senderId : null,
              );
            }
          }
        }
      }

      if (!event.message.sentByMe) {
        final senderId = event.message.sender.id ?? '';
        if (senderId.isNotEmpty) {
          _clearTyping(senderId);
        }
      }
    });
    _scrollToBottomSoon();

    // While the app is in the background nobody has seen it yet; coming back
    // to the app marks it as read
    if (!event.message.sentByMe && FeedService.isAppInForeground) {
      _feedService.markThreadRead(t.id);
    }
  }

  void _onDmThreadUpdated(MessageThread updated) {
    final t = _thread;
    if (t == null || updated.id != t.id || !mounted) return;
    setState(() {
      _thread = updated;
      _chatWallpaperPath = updated.wallpaperPath;
      _chatWallpaperDim = updated.wallpaperDim;
    });
    final myId = _currentUser?.id ?? AuthService.currentUserIdSync;
    if (updated.userThemes.isNotEmpty) {
      ConversationThemeStore.setThreadUserThemes(
        updated.id,
        updated.userThemes,
        currentUserId: myId.isNotEmpty ? myId : null,
      );
    } else if (updated.themeId != null && updated.themeId!.isNotEmpty) {
      ConversationThemeStore.setTheme(
        updated.id,
        updated.themeId!,
        currentUserId: myId.isNotEmpty ? myId : null,
      );
    }
  }

  void _onDmTyping(DirectTypingEvent event) {
    final t = _thread;
    if (t == null || event.threadId != t.id) return;
    if (event.typing) {
      _markTyping(event.userId);
    } else {
      _clearTyping(event.userId);
    }
  }

  void _markTyping(String userId) {
    _typingExpireTimers[userId]?.cancel();
    _typingExpireTimers[userId] = Timer(const Duration(seconds: 5), () {
      _clearTyping(userId);
    });
    if (!_typingUserIds.contains(userId)) {
      if (!mounted) return;
      setState(() => _typingUserIds.add(userId));
      _scrollToBottomSoon();
    }
  }

  void _clearTyping(String userId) {
    _typingExpireTimers.remove(userId)?.cancel();
    if (_typingUserIds.contains(userId)) {
      if (!mounted) return;
      setState(() => _typingUserIds.remove(userId));
      _scrollToBottomSoon();
    }
  }

  void _scrollToBottomSoon({bool animate = false}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollController.hasClients) return;
      final target = _scrollController.position.maxScrollExtent;
      if (animate) {
        _scrollController.animateTo(
          target,
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOut,
        );
      } else {
        _scrollController.jumpTo(target);
      }
    });
  }

  ConversationTheme _getTheme() {
    final theme = _thread != null
        ? ConversationThemeStore.themeFor(_thread!.id)
        : ConversationTheme.classic;
    return theme.resolveForBrightness(Theme.of(context).brightness);
  }

  Future<void> _loadOtherUserProfile(MessageThread thread) async {
    if (thread.isGroup) return;
    final username = thread.otherUser.username;
    if (username == null || username.isEmpty) return;
    try {
      final profile = await _feedService.loadUserProfile(username);
      if (mounted && _thread?.id == thread.id) {
        setState(() {
          _otherUserProfile = profile;
        });
      }
    } catch (_) {}
  }

  Future<void> _loadThread() async {
    final thread = _thread;
    if (thread == null) return;

    _feedService.joinThread(thread.id);
    unawaited(_feedService.markThreadRead(thread.id));
    _otherUserProfile = null;

    try {
      final page = await _feedService.loadMessageThread(thread.id);
      if (!mounted) return;

      if (page != null) {
        _showNewestPage(page);
      } else if (_oldestDbMessageId == null) {
        setState(() => _olderLoadFailed = true);
      }

      _loadWallpaperSettings(thread.id);
      _scrollToBottomSoon();
      _feedService.markThreadRead(thread.id);
      _scheduleStaleCatchup(thread.id);

      if (page != null) {
        final myId = _currentUser?.id ?? AuthService.currentUserIdSync;
        unawaited(
          ConversationThemeStore.setThreadUserThemes(
            page.thread.id,
            page.thread.userThemes,
            currentUserId: myId.isNotEmpty ? myId : null,
          ),
        );
        _loadOtherUserProfile(page.thread);
        _ensureThreadSkinsLoaded(page);
        unawaited(_mergeTencentHistoryForThread(page.thread));
      }
    } catch (_) {}
  }

  Future<void> _loadThreadById(int threadId) async {
    _feedService.joinThread(threadId);
    unawaited(_feedService.markThreadRead(threadId));
    _otherUserProfile = null;

    try {
      final page = await _feedService.loadMessageThread(threadId);
      if (!mounted) return;

      if (page != null) {
        _showNewestPage(page);
      } else if (_oldestDbMessageId == null) {
        setState(() => _olderLoadFailed = true);
      }
      _scrollToBottomSoon();
      if (page != null) {
        _feedService.markThreadRead(threadId);
        _loadOtherUserProfile(page.thread);
        _loadWallpaperSettings(threadId);
        _ensureThreadSkinsLoaded(page);
        unawaited(_mergeTencentHistoryForThread(page.thread));
      }
      _scheduleStaleCatchup(threadId);
    } catch (_) {}
  }

  void _ensureThreadSkinsLoaded(MessageThreadPage page) {
    final keys = <String>{
      if ((page.thread.themeId ?? '').trim().isNotEmpty)
        page.thread.themeId!.trim().toLowerCase(),
      for (final skinKey in page.thread.userThemes.values)
        if (skinKey.trim().isNotEmpty) skinKey.trim().toLowerCase(),
      if (ConversationThemeStore.activeBubbleThemeId.trim().isNotEmpty)
        ConversationThemeStore.activeBubbleThemeId.trim().toLowerCase(),
      if ((page.thread.otherUser.bubbleTheme ?? '').trim().isNotEmpty)
        page.thread.otherUser.bubbleTheme!.trim().toLowerCase(),
      for (final m in page.messages)
        if ((m.sender.bubbleTheme ?? '').trim().isNotEmpty)
          m.sender.bubbleTheme!.trim().toLowerCase(),
    };
    for (final k in keys) {
      unawaited(
        DynamicBubbleSkinStore.ensureKeyLoaded(k).then((_) {
          if (!mounted) return;
          final skin = DynamicBubbleSkinStore.byKey(k);
          if (skin != null && skin.isImageSkin) {
            unawaited(
              precacheImage(
                DynamicBubbleSkinStore.providerFor(skin.bubbleImageUrl),
                context,
              ).catchError((_) {}),
            );
          }
        }),
      );
    }
  }

  void _showNewestPage(MessageThreadPage page) {
    final merged = TencentChatService.mergeAndDeduplicateMessages(
      dbMessages: page.messages,
      tencentMessages: _messages.where((m) => m.id < 0).toList(),
    );
    setState(() {
      _thread = page.thread;
      _messages = merged;
      _oldestDbMessageId = page.oldestMessageId;
      _hasMoreMessages = page.messages.length >= 30;
      _olderLoadFailed = false;
      _cacheCurrentMessages(page.thread.id, merged);
    });
  }

  Future<void> _loadOlderMessages() async {
    final thread = _thread;
    // Paging follows the database only: Tencent copies on this phone can be
    // older than the loaded page, and starting from them would skip messages.
    final beforeId = _oldestDbMessageId;
    if (thread == null ||
        beforeId == null ||
        _isLoadingMoreMessages ||
        !_hasMoreMessages) {
      return;
    }

    setState(() {
      _isLoadingMoreMessages = true;
      _olderLoadFailed = false;
    });

    MessageThreadPage? page;
    try {
      page = await _feedService.loadMessageThread(
        thread.id,
        beforeId: beforeId,
      );
    } catch (_) {}
    if (!mounted) return;

    setState(() {
      _isLoadingMoreMessages = false;
      // The newest page was reloaded meanwhile, so this page may leave a gap
      if (_oldestDbMessageId != beforeId) return;
      if (page == null) {
        _olderLoadFailed = true;
        return;
      }
      _messages = TencentChatService.mergeAndDeduplicateMessages(
        dbMessages: [...page.messages, ..._messages.where((m) => m.id > 0)],
        tencentMessages: _messages.where((m) => m.id < 0).toList(),
      );
      _oldestDbMessageId = page.oldestMessageId ?? beforeId;
      _hasMoreMessages = page.messages.length >= 30;
    });
  }

  void _retryLoadingMessages() {
    if (_oldestDbMessageId != null) {
      _loadOlderMessages();
      return;
    }
    setState(() => _olderLoadFailed = false);
    final initialId = widget.initialThreadId;
    if (_thread == null && initialId != null) {
      _loadThreadById(initialId);
    } else {
      _loadThread();
    }
  }

  void _scheduleStaleCatchup(int threadId) {
    Future.delayed(const Duration(milliseconds: 1200), () async {
      if (!mounted) return;
      final t = _thread;
      if (t == null || t.id != threadId) return;
      try {
        final page = await _feedService.loadMessageThread(threadId);
        if (!mounted || page == null) return;
        final currentIds = _messages.map((m) => m.id).toSet();
        final hasFresh = page.messages.any(
          (m) => !currentIds.contains(m.id) && !UnsentMessages.isUnsent(m),
        );
        if (!hasFresh) return;
        setState(() {
          _thread = page.thread;
          _messages = TencentChatService.mergeAndDeduplicateMessages(
            dbMessages: [...page.messages, ..._messages.where((m) => m.id > 0)],
            tencentMessages: _messages.where((m) => m.id < 0).toList(),
          );
        });
        _scrollToBottomSoon();
        _feedService.markThreadRead(threadId);
      } catch (_) {}
    });
  }

  Future<void> _loadWallpaperSettings([int? targetThreadId]) async {
    final tId = targetThreadId ?? _thread?.id;
    if (!mounted) return;

    if (tId == null || tId <= 0) {
      setState(() {
        _chatWallpaperPath = null;
        _chatWallpaperDim = 0.35;
      });
      return;
    }

    try {
      String? path = _thread?.wallpaperPath;
      if (path == 'none' || path?.isEmpty == true) {
        path = null;
      }
      double dim = _thread?.wallpaperDim ?? 0.35;
      final themeId = _thread?.themeId;

      if (path == null || path.isEmpty) {
        final prefs = await SharedPreferences.getInstance();
        final savedPath = prefs.getString('chat_wallpaper_path_$tId');
        path = (savedPath == null || savedPath == 'none' || savedPath.isEmpty)
            ? null
            : savedPath;
        dim = prefs.getDouble('chat_wallpaper_dim_$tId') ?? 0.35;

        for (final m in _messages.reversed) {
          for (final att in m.attachments) {
            if (att.url.startsWith('wallpaper|')) {
              final parts = att.url.split('|');
              if (parts.length >= 3) {
                path =
                    (parts[1] == 'none' || parts[1].isEmpty) ? null : parts[1];
                dim = double.tryParse(parts[2]) ?? 0.35;
                break;
              }
            }
          }
        }
      }

      final myId = _currentUser?.id ?? AuthService.currentUserIdSync;
      final threadUserThemes = _thread?.userThemes;
      if (threadUserThemes != null && threadUserThemes.isNotEmpty) {
        await ConversationThemeStore.setThreadUserThemes(
          tId,
          threadUserThemes,
          currentUserId: myId.isNotEmpty ? myId : null,
        );
      } else if (themeId != null && themeId.isNotEmpty) {
        await ConversationThemeStore.setTheme(
          tId,
          themeId,
          currentUserId: myId.isNotEmpty ? myId : null,
        );
      }

      if (!mounted) return;
      setState(() {
        _chatWallpaperPath =
            (path == 'none' || path?.isEmpty == true) ? null : path;
        _chatWallpaperDim = dim;
      });
    } catch (e) {
      debugPrint('[Wallpaper] Error loading wallpaper: $e');
    }
  }

  Future<void> _saveWallpaperSettings(
    String? path,
    double dim, {
    bool broadcast = true,
    String? dataUrl,
    String? mime,
  }) async {
    final tId = _thread?.id;
    if (tId == null || tId <= 0) return;

    final sanitizedPath =
        (path == null || path.isEmpty || path == 'none') ? null : path;

    try {
      final prefs = await SharedPreferences.getInstance();
      final keyPath = 'chat_wallpaper_path_$tId';
      final keyDim = 'chat_wallpaper_dim_$tId';

      if (sanitizedPath != null) {
        await prefs.setString(keyPath, sanitizedPath);
      } else {
        await prefs.remove(keyPath);
      }
      await prefs.setDouble(keyDim, dim);

      if (!mounted) return;
      setState(() {
        _chatWallpaperPath = sanitizedPath;
        _chatWallpaperDim = dim;
      });

      if (broadcast) {
        final updated = await _feedService.updateThreadWallpaper(
          tId,
          wallpaperPath: sanitizedPath,
          wallpaperDim: dim,
          dataUrl: dataUrl,
          mime: mime,
        );
        if (updated != null && mounted) {
          final sPath = updated.wallpaperPath;
          setState(() {
            _thread = updated;
            _chatWallpaperPath =
                (sPath == null || sPath == 'none' || sPath.isEmpty)
                    ? null
                    : sPath;
            _chatWallpaperDim = updated.wallpaperDim;
          });
        }
      }
    } catch (e) {
      debugPrint('[Wallpaper] Error saving wallpaper: $e');
    }
  }

  void _restoreMessage(DirectMessage message) {
    if (TencentChatService.isDuplicateMessage(_messages, message)) return;
    setState(() {
      _messages = TencentChatService.mergeAndDeduplicateMessages(
        dbMessages: [..._messages, message],
        tencentMessages: const <DirectMessage>[],
      );
    });
  }

  void _startReplyTo(DirectMessage message) {
    if (!mounted) return;
    setState(() {
      _replyTarget = message;
      _editingTarget = null;
    });
  }

  void _clearReplyTarget() {
    if (!mounted) return;
    setState(() => _replyTarget = null);
  }

  void _startEditMessage(DirectMessage message) {
    if (!mounted) return;
    setState(() {
      _editingTarget = message;
      _replyTarget = null;
    });
  }

  void _clearEditTarget() {
    if (!mounted) return;
    setState(() => _editingTarget = null);
  }

  void _showReactionsListModal(DirectMessage message, {String? initialEmoji}) {
    if (!_allowReactionsModal) return;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Theme.of(context).brightness == Brightness.dark
          ? const Color(0xFF242526)
          : Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetContext) {
        return ReactionsListModalContent(
          message: message,
          initialEmoji: initialEmoji,
          feedService: _feedService,
          members: _thread?.members ?? const <User>[],
        );
      },
    );
  }

  void _showMessengerOverlay(
    DirectMessage message,
    BuildContext bubbleContext,
    DirectMessage? previous,
    DirectMessage? next,
    bool isLastOwn,
    bool seenByOther,
    ConversationTheme theme,
  ) {
    HapticFeedback.selectionClick();

    final renderBox = bubbleContext.findRenderObject() as RenderBox?;
    if (renderBox == null || !renderBox.hasSize) return;

    final bubbleOffset = renderBox.localToGlobal(Offset.zero);
    final bubbleSize = renderBox.size;

    _dismissActiveMessageOverlay();

    late OverlayEntry overlayEntry;

    overlayEntry = OverlayEntry(
      builder: (overlayContext) {
        return MessengerOverlayContent(
          message: message,
          bubbleOffset: bubbleOffset,
          bubbleSize: bubbleSize,
          previous: previous,
          next: next,
          isLastOwn: isLastOwn,
          seenByOther: seenByOther,
          theme: theme,
          onDismiss: () {
            if (_activeMessageOverlayEntry == overlayEntry) {
              _activeMessageOverlayEntry = null;
            }
            if (overlayEntry.mounted) {
              overlayEntry.remove();
            }
          },
          onSelectReaction: (emoji) async {
            final isSelected = message.myReaction == emoji;
            final newReaction = isSelected ? null : emoji;
            setState(() {
              final nextMsgs = List<DirectMessage>.from(_messages);
              final idx = nextMsgs.indexWhere((m) => m.id == message.id);
              if (idx >= 0) {
                nextMsgs[idx] = nextMsgs[idx].copyWith(myReaction: newReaction);
                _messages = nextMsgs;
              }
              if (newReaction != null) {
                _pendingReactionEffectMessageId = message.id;
                _pendingReactionEffectEmoji = newReaction;
              }
            });
            await _feedService.reactToMessage(message.id, newReaction ?? '');
          },
          onReply: () => _startReplyTo(message),
          onCopy: message.body.trim().isNotEmpty
              ? () {
                  Clipboard.setData(ClipboardData(text: message.body));
                  HapticFeedback.mediumImpact();
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Copied to clipboard'),
                      duration: Duration(seconds: 2),
                    ),
                  );
                }
              : null,
          onForward: () => _showForwardPicker(message),
          onTranslate: () => _showTranslationModal(message),
          onEdit: message.sentByMe ? () => _startEditMessage(message) : null,
          onUnsend: message.sentByMe
              ? () async {
                  HapticFeedback.mediumImpact();
                  setState(() {
                    _messages =
                        _messages.where((m) => m.id != message.id).toList();
                  });
                  final ok = await _feedService.unsendMessage(
                    _thread?.id ?? message.conversationId,
                    message,
                  );
                  if (mounted) {
                    if (!ok) _restoreMessage(message);
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          ok ? 'Message unsent' : 'Failed to unsend message',
                        ),
                        duration: const Duration(seconds: 2),
                      ),
                    );
                  }
                }
              : null,
        );
      },
    );

    _activeMessageOverlayEntry = overlayEntry;
    Overlay.of(context).insert(overlayEntry);
  }

  void _showTranslationModal(DirectMessage message) {
    if (message.body.trim().isEmpty) return;
    showDialog<void>(
      context: context,
      builder: (dialogContext) {
        final isDark = Theme.of(context).brightness == Brightness.dark;
        return AlertDialog(
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
          backgroundColor: Theme.of(context).colorScheme.surface,
          title: Row(
            children: [
              const Icon(Icons.translate_rounded, color: Color(0xFF3B82F6)),
              const SizedBox(width: 8),
              Text(
                'Translation',
                style: TextStyle(
                  fontFamily: 'SF Pro Rounded',
                  fontSize: 18.sp,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Original:',
                style: TextStyle(
                  fontFamily: 'SF Pro Rounded',
                  fontSize: 12.sp,
                  fontWeight: FontWeight.w600,
                  color: isDark ? Colors.grey[400] : Colors.grey[600],
                ),
              ),
              const SizedBox(height: 2),
              Text(
                message.body,
                style: TextStyle(
                  fontFamily: 'SF Pro Rounded',
                  fontSize: 13.sp,
                  color: Theme.of(context).colorScheme.onSurface,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                'Translated:',
                style: TextStyle(
                  fontFamily: 'SF Pro Rounded',
                  fontSize: 12.sp,
                  fontWeight: FontWeight.w600,
                  color: const Color(0xFF3B82F6),
                ),
              ),
              const SizedBox(height: 2),
              Text(
                message.body,
                style: TextStyle(
                  fontFamily: 'SF Pro Rounded',
                  fontSize: 13.sp,
                  fontWeight: FontWeight.w500,
                  color: Theme.of(context).colorScheme.onSurface,
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Close'),
            ),
          ],
        );
      },
    );
  }

  Future<void> _showForwardPicker(DirectMessage message) async {
    final threadsFuture = _feedService.loadMessageThreads();
    threadsFuture.ignore(); // the sheet below shows the error
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Theme.of(context).colorScheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetContext) {
        final isDark = Theme.of(context).brightness == Brightness.dark;
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 38,
                height: 4,
                margin: const EdgeInsets.only(top: 10, bottom: 12),
                decoration: BoxDecoration(
                  color: isDark ? Colors.white24 : const Color(0xFFE5E7EB),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                child: Text(
                  'Forward Message to...',
                  style: TextStyle(
                    fontFamily: 'SF Pro Rounded',
                    fontSize: 16.sp,
                    fontWeight: FontWeight.bold,
                    color: Theme.of(context).colorScheme.onSurface,
                  ),
                ),
              ),
              Divider(
                height: 1,
                color: isDark ? Colors.white12 : const Color(0xFFF3F4F6),
              ),
              Flexible(
                child: FutureBuilder<List<MessageThread>>(
                  future: threadsFuture,
                  builder: (futureContext, snapshot) {
                    if (snapshot.connectionState == ConnectionState.waiting) {
                      return const Padding(
                        padding: EdgeInsets.all(24),
                        child: Center(
                          child: SizedBox(
                            width: 24,
                            height: 24,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                        ),
                      );
                    }
                    final threads = snapshot.data ?? const <MessageThread>[];
                    if (threads.isEmpty) {
                      return Padding(
                        padding: const EdgeInsets.all(24),
                        child: Center(
                          child: Text(
                            snapshot.hasError
                                ? 'Could not load your chats'
                                : 'No conversations found',
                          ),
                        ),
                      );
                    }
                    return ListView.builder(
                      shrinkWrap: true,
                      itemCount: threads.length,
                      itemBuilder: (itemContext, index) {
                        final targetThread = threads[index];
                        final otherUser = targetThread.otherUser;
                        final avatarUrl =
                            ApiConfig.assetUrl(otherUser.avatarUrl ?? '');
                        return ListTile(
                          leading: CircleAvatar(
                            radius: 20,
                            backgroundImage: avatarUrl.isNotEmpty
                                ? CachedNetworkImageProvider(
                                    avatarUrl,
                                    maxWidth: 100,
                                    maxHeight: 100,
                                  )
                                : null,
                            child: avatarUrl.isEmpty
                                ? Text(
                                    otherUser.displayName.isNotEmpty
                                        ? otherUser.displayName[0]
                                        : '?',
                                  )
                                : null,
                          ),
                          title: Text(
                            targetThread.isGroup
                                ? (targetThread.name.isNotEmpty
                                    ? targetThread.name
                                    : 'Group chat')
                                : (otherUser.displayName.isNotEmpty
                                    ? otherUser.displayName
                                    : (otherUser.username ?? 'User')),
                            style: TextStyle(
                              fontFamily: 'SF Pro Rounded',
                              fontWeight: FontWeight.w600,
                              color: Theme.of(context).colorScheme.onSurface,
                            ),
                          ),
                          trailing: const Icon(
                            Icons.send_rounded,
                            size: 18,
                            color: Color(0xFF3B82F6),
                          ),
                          onTap: () async {
                            Navigator.of(sheetContext).pop();
                            HapticFeedback.lightImpact();
                            final sent = await _feedService.sendDirectMessage(
                              targetThread.id,
                              message.body,
                              attachmentDataUrl: message.attachment?.url,
                              attachmentType: message.attachment?.type,
                              attachmentName: message.attachment?.name,
                              attachmentMime: message.attachment?.mime,
                            );
                            if (mounted && sent != null) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(
                                    'Message forwarded to ${otherUser.displayName.isNotEmpty ? otherUser.displayName : 'user'}',
                                  ),
                                  duration: const Duration(seconds: 2),
                                ),
                              );
                            }
                          },
                        );
                      },
                    );
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _archiveCurrentThread() async {
    final t = _thread;
    if (t == null) return;
    try {
      final updated = await _feedService.archiveMessageThread(t.id);
      if (!mounted) return;
      if (updated != null) {
        setState(() => _thread = updated);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Chat archived')),
        );
        Navigator.of(context).maybePop();
      }
    } catch (_) {}
  }

  Future<void> _unarchiveCurrentThread() async {
    final t = _thread;
    if (t == null) return;
    try {
      final updated = await _feedService.unarchiveMessageThread(t.id);
      if (!mounted) return;
      if (updated != null) {
        setState(() => _thread = updated);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Chat unarchived')),
        );
      }
    } catch (_) {}
  }

  void _startAudioCall() {
    final t = _thread;
    if (t == null ||
        t.isGroup ||
        t.otherUser.id == null ||
        t.otherUser.id!.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Audio calls are available in 1-on-1 chats.'),
        ),
      );
      return;
    }

    TRTCCallService().startCall(
      targetUserId: t.otherUser.id!,
      targetUsername: t.otherUser.username ?? '',
      targetFullName: t.otherUser.fullName ?? t.otherUser.username ?? '',
      targetAvatarUrl: t.otherUser.avatarUrl ?? '',
      threadId: t.id,
      isVideo: false,
    );
  }

  void _startVideoCall() {
    final t = _thread;
    if (t == null ||
        t.isGroup ||
        t.otherUser.id == null ||
        t.otherUser.id!.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Video calls are available in 1-on-1 chats.'),
        ),
      );
      return;
    }

    TRTCCallService().startCall(
      targetUserId: t.otherUser.id!,
      targetUsername: t.otherUser.username ?? '',
      targetFullName: t.otherUser.fullName ?? t.otherUser.username ?? '',
      targetAvatarUrl: t.otherUser.avatarUrl ?? '',
      threadId: t.id,
      isVideo: true,
    );
  }

  Future<void> _openAddMembersSheet(MessageThread thread) async {
    final updated = await Navigator.of(context).push<MessageThread>(
      MaterialPageRoute(
        builder: (_) => AddMembersScreen(thread: thread),
      ),
    );
    if (!mounted || updated == null) return;
    setState(() => _thread = updated);
  }

  void _openThemePicker() {
    final t = _thread;
    if (t == null) return;
    showChatThemePickerSheet(
      context: context,
      thread: t,
      currentUser: _currentUser,
      feedService: _feedService,
      onThemeApplied: (themeId) {
        if (!mounted) return;
        final myId = _currentUser?.id ?? AuthService.currentUserIdSync;
        setState(() {
          final nextUserThemes = Map<String, String>.from(
            _thread?.userThemes ?? const <String, String>{},
          );
          if (myId.isNotEmpty) {
            if (themeId.isEmpty) {
              nextUserThemes.remove(myId);
            } else {
              nextUserThemes[myId] = themeId.trim().toLowerCase();
            }
          }
          _thread = _thread?.copyWith(
            themeId: themeId,
            userThemes: nextUserThemes,
          );
        });
      },
    );
  }

  void _openWallpaperPicker() {
    showChatWallpaperPickerSheet(
      context: context,
      theme: _getTheme(),
      currentPath: _chatWallpaperPath,
      currentDim: _chatWallpaperDim,
      onSave: (path, dim, {dataUrl, mime}) => _saveWallpaperSettings(
        path,
        dim,
        dataUrl: dataUrl,
        mime: mime,
      ),
    );
  }

  Future<void> _toggleBlockUserFromChat(User user) async {
    final username = user.username ?? '';
    final displayName = user.displayName;
    if (username.isEmpty) return;

    final isBlocked = _otherUserProfile?.isBlocked ?? false;
    final titleText =
        isBlocked ? 'Unblock $displayName?' : 'Block $displayName?';
    final contentText = isBlocked
        ? 'You will be able to message each other and see each other\'s posts again.'
        : 'They won\'t be able to message you, see your posts, or find your profile. You will not see their content either.';
    final actionText = isBlocked ? 'Unblock' : 'Block';

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: Text(titleText),
          content: Text(contentText),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () => Navigator.of(context).pop(true),
              style: TextButton.styleFrom(
                foregroundColor: isBlocked ? null : const Color(0xFFDC2626),
              ),
              child: Text(actionText),
            ),
          ],
        );
      },
    );

    if (confirmed != true || !mounted) return;

    final ok = isBlocked
        ? await _feedService.unblockUser(username)
        : await _feedService.blockUser(username);

    if (!mounted) return;

    if (!ok) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Could not $actionText this user. Please try again.'),
        ),
      );
      return;
    }

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('${isBlocked ? "Unblocked" : "Blocked"} $displayName.'),
      ),
    );

    if (!isBlocked) {
      if (widget.onBack != null) {
        widget.onBack!();
      } else if (Navigator.of(context).canPop()) {
        Navigator.of(context).pop();
      }
    } else if (_thread != null) {
      _loadOtherUserProfile(_thread!);
    }
  }

  Future<void> _toggleMuteUserFromChat(User user) async {
    final username = user.username ?? '';
    final displayName = user.displayName;
    if (username.isEmpty) return;

    final isMuted = _otherUserProfile?.isMuted ?? false;
    final titleText = isMuted ? 'Unmute $displayName?' : 'Mute $displayName?';
    final contentText = isMuted
        ? 'You will start seeing their posts in your feed again.'
        : 'KatsKlub won\'t let them know you muted them. You will stop seeing their posts in your feed.';
    final actionText = isMuted ? 'Unmute' : 'Mute';

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: Text(titleText),
          content: Text(contentText),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () => Navigator.of(context).pop(true),
              style: TextButton.styleFrom(
                foregroundColor: isMuted ? null : const Color(0xFFDC2626),
              ),
              child: Text(actionText),
            ),
          ],
        );
      },
    );

    if (confirmed != true || !mounted) return;

    final ok = isMuted
        ? await _feedService.unmuteUser(username)
        : await _feedService.muteUser(username);

    if (!mounted) return;

    if (!ok) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Could not $actionText this user. Please try again.'),
        ),
      );
      return;
    }

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('${isMuted ? "Unmuted" : "Muted"} $displayName.'),
      ),
    );

    if (_thread != null) {
      _loadOtherUserProfile(_thread!);
    }
  }

  void _openMoreMenu() {
    final t = _thread;
    if (t == null) return;

    KatsBottomSheet.showMenu(
      context,
      iconOnRight: false,
      items: [
        if (t.isGroup)
          KatsSheetItem(
            title: 'Add members',
            icon: Icons.group_add_outlined,
            showIconOnRight: false,
            onTap: () {
              Navigator.of(context).pop();
              _openAddMembersSheet(t);
            },
          ),
        if (t.isGroup)
          KatsSheetItem(
            title: 'Members (${t.members.length})',
            icon: Icons.people_outline_rounded,
            showIconOnRight: false,
            onTap: () {
              Navigator.of(context).pop();
              showGroupMembersSheet(context, t);
            },
          ),
        KatsSheetItem(
          title: 'Chat Bubble Skin',
          subtitle: 'Customize your sent message bubbles',
          icon: Icons.chat_bubble_outline_rounded,
          showIconOnRight: false,
          onTap: () {
            Navigator.of(context).pop();
            _openThemePicker();
          },
        ),
        KatsSheetItem(
          title: 'Chat Wallpaper',
          subtitle:
              _chatWallpaperPath != null && _chatWallpaperPath!.isNotEmpty
                  ? 'Custom background active'
                  : 'Default background',
          icon: Icons.wallpaper_rounded,
          showIconOnRight: false,
          onTap: () {
            Navigator.of(context).pop();
            _openWallpaperPicker();
          },
        ),
        if (t.isActive)
          KatsSheetItem(
            title: 'Archive chat',
            icon: Icons.archive_outlined,
            showIconOnRight: false,
            onTap: () {
              Navigator.of(context).pop();
              _archiveCurrentThread();
            },
          ),
        if (t.isArchived)
          KatsSheetItem(
            title: 'Unarchive chat',
            icon: Icons.unarchive_outlined,
            showIconOnRight: false,
            onTap: () {
              Navigator.of(context).pop();
              _unarchiveCurrentThread();
            },
          ),
        if (!t.isGroup) ...[
          KatsSheetItem(
            title: (_otherUserProfile?.isMuted == true)
                ? 'Unmute @${t.otherUser.username}'
                : 'Mute @${t.otherUser.username}',
            icon: (_otherUserProfile?.isMuted == true)
                ? Icons.volume_up_outlined
                : Icons.volume_off_outlined,
            isDestructive: true,
            showIconOnRight: false,
            onTap: () {
              Navigator.of(context).pop();
              _toggleMuteUserFromChat(t.otherUser);
            },
          ),
          KatsSheetItem(
            title: (_otherUserProfile?.isBlocked == true)
                ? 'Unblock @${t.otherUser.username}'
                : 'Block @${t.otherUser.username}',
            icon: (_otherUserProfile?.isBlocked == true)
                ? Icons.lock_open_rounded
                : Icons.block,
            isDestructive: true,
            showIconOnRight: false,
            onTap: () {
              Navigator.of(context).pop();
              _toggleBlockUserFromChat(t.otherUser);
            },
          ),
        ],
      ],
    );
  }

  int _findLastOwnIndex() {
    for (int i = _messages.length - 1; i >= 0; i--) {
      if (_messages[i].sentByMe) return i;
    }
    return -1;
  }

  Widget _buildComposer(ConversationTheme theme) {
    return MessageComposer(
      thread: _thread,
      theme: theme,
      feedService: _feedService,
      replyTarget: _replyTarget,
      editingTarget: _editingTarget,
      replyingGhostPost: _replyingGhostPost,
      onClearReplyTarget: _clearReplyTarget,
      onClearEditTarget: _clearEditTarget,
      onClearGhostPost: () {
        if (mounted) setState(() => _replyingGhostPost = null);
      },
      onMessagesSent: (sentMessages) {
        if (!mounted) return;
        setState(() {
          final next = List<DirectMessage>.from(_messages);
          for (final m in sentMessages) {
            final idx = _findMatchingMessageIndex(next, m);
            if (idx >= 0) {
              next[idx] = _mergeSyncedMessage(next[idx], m);
            } else {
              next.add(m);
            }
          }
          _messages = next;
          _cacheCurrentMessages(_thread?.id, next);
          _replyTarget = null;
          _replyingGhostPost = null;
        });
        _scrollToBottomSoon();
      },
      onMessageEdited: (messageId, newBody) {
        if (!mounted) return;
        setState(() {
          final idx = _messages.indexWhere((m) => m.id == messageId);
          if (idx >= 0) {
            final next = List<DirectMessage>.from(_messages);
            next[idx] = next[idx].copyWith(
              body: newBody,
              isEdited: true,
              editedAt: DateTime.now().toIso8601String(),
            );
            _messages = next;
          }
          _editingTarget = null;
        });
      },
    );
  }

  Widget _buildMessagesList(ConversationTheme theme) {
    final ownLastIndex = _findLastOwnIndex();
    final isKatswipeBot =
        _thread?.otherUser.username?.toLowerCase() == 'katswipe';
    final otherLastReadAtStr = _thread?.otherLastReadAt;
    final otherLastReadAt = otherLastReadAtStr != null
        ? DateTime.tryParse(otherLastReadAtStr)?.toLocal()
        : null;
    final threadSeen = _thread?.lastMessage?.seenByOther ?? false;

    if (ownLastIndex >= 0 && ownLastIndex < _messages.length) {
      final lastOwnMsg = _messages[ownLastIndex];
      final lastOwnTime = DateTime.tryParse(lastOwnMsg.createdAt)?.toLocal();
      final lastOwnSeen = threadSeen ||
          (otherLastReadAt != null &&
              lastOwnTime != null &&
              !lastOwnTime.isAfter(otherLastReadAt));
      if (lastOwnSeen && ownLastIndex > _highestSeenOwnMessageIndex) {
        _highestSeenOwnMessageIndex = ownLastIndex;
      }
    }

    final t = _thread;
    final showTyping = t != null &&
        _typingUserIds.isNotEmpty &&
        _typingUserIds.contains(t.otherUser.id) &&
        !isKatswipeBot;

    final chatMessages = <ChatMessage>[];

    if ((_hasMoreMessages && _messages.isNotEmpty) || _olderLoadFailed) {
      final sentinelTime = DateTime.now().subtract(const Duration(days: 365));
      chatMessages.add(
        SfDirectChatMessage(
          directMessage: DirectMessage(
            id: -998,
            conversationId: t?.id ?? 0,
            body: '',
            createdAt: sentinelTime.toIso8601String(),
            sender: User.fromJson(const <String, dynamic>{}),
            sentByMe: false,
          ),
          text: '',
          time: sentinelTime,
          author: const ChatAuthor(id: '-998', name: ''),
        ),
      );
    }

    for (int index = 0; index < _messages.length; index++) {
      final message = _messages[index];
      final prev = index > 0 ? _messages[index - 1] : null;
      final next = index < _messages.length - 1 ? _messages[index + 1] : null;
      final isLastOwn = index == ownLastIndex;
      final messageTime =
          DateTime.tryParse(message.createdAt)?.toLocal() ?? DateTime.now();
      final seenByOther = message.sentByMe &&
          (message.seenByOther ||
              index <= _highestSeenOwnMessageIndex ||
              (index <= ownLastIndex && threadSeen) ||
              (otherLastReadAt != null &&
                  !messageTime.isAfter(otherLastReadAt)));

      chatMessages.add(
        SfDirectChatMessage(
          directMessage: message,
          text: message.body,
          time: messageTime,
          // showAuthorAvatar is false, so skip creating NetworkImage per message
          author: ChatAuthor(
            id: message.sentByMe
                ? 'outgoing_me'
                : (message.sender.id?.toString().isNotEmpty == true
                    ? message.sender.id!.toString()
                    : 'incoming_other'),
            name: message.sender.displayName.isNotEmpty
                ? message.sender.displayName
                : (message.sender.username ?? ''),
          ),
          seenByOther: seenByOther,
          isLastOwn: isLastOwn,
          prevMessage: prev,
          nextMessage: next,
        ),
      );
    }

    if (showTyping) {
      final now = DateTime.now();
      chatMessages.add(
        SfDirectChatMessage(
          directMessage: DirectMessage(
            id: -999,
            conversationId: t.id,
            body: '',
            createdAt: now.toIso8601String(),
            sender: t.otherUser,
            sentByMe: false,
          ),
          text: '',
          time: now,
          author: ChatAuthor(
            id: t.otherUser.id?.toString().isNotEmpty == true
                ? t.otherUser.id!.toString()
                : 'incoming_other',
            name: t.otherUser.displayName.isNotEmpty
                ? t.otherUser.displayName
                : (t.otherUser.username ?? ''),
          ),
        ),
      );
    }

    final chatWidget = ScrollConfiguration(
      behavior: const _FastChatScrollBehavior(),
      child: SfChat(
      key: ValueKey('sfchat_${t?.id}_${Theme.of(context).brightness}'),
      messages: chatMessages,
      outgoingUser: 'outgoing_me',
      incomingMessageSettings: const ChatMessageSettings(
        backgroundColor: Colors.transparent,
        showAuthorAvatar: false,
        showAuthorName: false,
        showTimestamp: false,
        padding: EdgeInsets.zero,
      ),
      outgoingMessageSettings: const ChatMessageSettings(
        backgroundColor: Colors.transparent,
        showAuthorAvatar: false,
        showAuthorName: false,
        showTimestamp: false,
        padding: EdgeInsets.zero,
      ),
      messageContentBuilder:
          (BuildContext context, int index, ChatMessage chatMessage) {
        if (chatMessage is SfDirectChatMessage) {
          final message = chatMessage.directMessage;
          if (message.id == -998 && _olderLoadFailed) {
            return MessagesRetryRow(
              text: 'Could not load messages',
              onRetry: _retryLoadingMessages,
            );
          }
          if (message.id == -998) {
            if (!_isLoadingMoreMessages) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                _loadOlderMessages();
              });
            }
            return const RepaintBoundary(
              child: Center(
                child: Padding(
                  padding: EdgeInsets.symmetric(vertical: 12),
                  child: SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      valueColor: AlwaysStoppedAnimation<Color>(Colors.grey),
                    ),
                  ),
                ),
              ),
            );
          }

          if (message.id == -999 && t != null) {
            return RepaintBoundary(
              child: Padding(
                padding: const EdgeInsets.only(top: 6, bottom: 8),
                child: TypingRow(otherUser: t.otherUser),
              ),
            );
          }

          if (message.attachments.any((a) => a.url.startsWith('wallpaper|')) ||
              message.body.contains('Changed the chat wallpaper')) {
            final isDark = Theme.of(context).brightness == Brightness.dark;
            return RepaintBoundary(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Center(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: isDark
                          ? const Color(0xFF2A2B2E)
                          : const Color(0xFFE5E7EB),
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.wallpaper_rounded,
                          size: 14,
                          color: Color(0xFF3B82F6),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          message.sentByMe
                              ? 'You changed the chat wallpaper'
                              : '${message.sender.displayName.isNotEmpty ? message.sender.displayName : (message.sender.username ?? 'Someone')} changed the chat wallpaper',
                          style: TextStyle(
                            fontFamily: 'SF Pro Rounded',
                            fontSize: 12.sp,
                            fontWeight: FontWeight.w600,
                            color:
                                isDark ? Colors.grey[300] : Colors.grey[700],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          }

          if (message.attachments.any((a) => a.url.startsWith('theme|')) ||
              message.body.contains('Changed the chat theme')) {
            final isDark = Theme.of(context).brightness == Brightness.dark;
            final themeName = message.attachments.isNotEmpty &&
                    message.attachments.first.url.startsWith('theme|')
                ? message.attachments.first.url.split('|').length > 1
                    ? message.attachments.first.url.split('|')[1]
                    : null
                : null;
            final displayName = themeName != null && themeName.isNotEmpty
                ? ' to $themeName'
                : '';
            return RepaintBoundary(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Center(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: isDark
                          ? const Color(0xFF2A2B2E)
                          : const Color(0xFFE5E7EB),
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.chat_bubble_outline_rounded,
                          size: 14,
                          color: Color(0xFFFF7A59),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          message.sentByMe
                              ? 'You equipped the chat bubble skin$displayName'
                              : '${message.sender.displayName.isNotEmpty ? message.sender.displayName : (message.sender.username ?? 'Someone')} equipped the chat bubble skin$displayName',
                          style: TextStyle(
                            fontFamily: 'SF Pro Rounded',
                            fontSize: 12.sp,
                            fontWeight: FontWeight.w600,
                            color:
                                isDark ? Colors.grey[300] : Colors.grey[700],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          }

          final prev = chatMessage.prevMessage;
          final next = chatMessage.nextMessage;
          final isLastOwn = chatMessage.isLastOwn;
          final seenByOther = chatMessage.seenByOther;

          final bubble = Builder(
            builder: (bubbleContext) {
              return GestureDetector(
                behavior: HitTestBehavior.opaque,
                onLongPress: isKatswipeBot
                    ? null
                    : () => _showMessengerOverlay(
                          message,
                          bubbleContext,
                          prev,
                          next,
                          isLastOwn,
                          seenByOther,
                          theme,
                        ),
                child: MessageBubble(
                  message: message,
                  threadId: t?.id,
                  previous: prev,
                  next: next,
                  isLastOwn: isLastOwn,
                  seenByOther: seenByOther,
                  theme: theme,
                ),
              );
            },
          );

          if (isKatswipeBot) {
            return RepaintBoundary(
              key: ValueKey('msg_bubble_${message.id}'),
              child: bubble,
            );
          }

          return RepaintBoundary(
            key: ValueKey('msg_bubble_${message.id}'),
            child: SwipeToReply(
              onSwipeReply: () => _startReplyTo(message),
              child: bubble,
            ),
          );
        }
        return Text(chatMessage.text);
      },
      composer: ChatComposer.builder(
        builder: (BuildContext context) => _buildComposer(theme),
      ),
    ),
    );

    if (_chatWallpaperPath != null &&
        _chatWallpaperPath!.isNotEmpty &&
        _chatWallpaperPath != 'none') {
      return Stack(
        children: [
          Positioned.fill(
            child: RepaintBoundary(
              child: ChatWallpaperView(path: _chatWallpaperPath!),
            ),
          ),
          Positioned.fill(
            child: Container(
              color: Colors.black
                  .withValues(alpha: _chatWallpaperDim.clamp(0.0, 0.9)),
            ),
          ),
          Positioned.fill(child: chatWidget),
        ],
      );
    }

    return chatWidget;
  }

  @override
  Widget build(BuildContext context) {
    final theme = _getTheme();
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return ChatThreadScope(
      allowReactionsModal: _allowReactionsModal,
      onShowReactionsModal: _showReactionsListModal,
      consumePendingReactionEffect: _consumePendingReactionEffect,
      child: Scaffold(
        backgroundColor: theme.background,
        appBar: AppBar(
          backgroundColor: theme.background,
          elevation: 0,
          titleSpacing: 0,
          iconTheme: IconThemeData(
            color: isDark ? Colors.white : const Color(0xFF111827),
          ),
          title: Row(
            children: [
              ThreadAvatar(thread: _thread),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    _thread?.isGroup == true
                        ? Text(
                            _thread!.name.isNotEmpty
                                ? _thread!.name
                                : 'Group chat',
                            overflow: TextOverflow.ellipsis,
                            maxLines: 1,
                            style: TextStyle(
                              fontFamily: 'SF Pro Rounded',
                              color: isDark
                                  ? Colors.white
                                  : const Color(0xFF111827),
                              fontSize: 13.5.sp,
                              fontWeight: FontWeight.w700,
                            ),
                          )
                        : SpecialNameText(
                            username: _thread?.otherUser.username ?? '',
                            displayName:
                                _thread?.otherUser.displayName ?? 'Messages',
                            style: TextStyle(
                              fontFamily: 'SF Pro Rounded',
                              color: isDark
                                  ? Colors.white
                                  : const Color(0xFF111827),
                              fontSize: 13.5.sp,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                    if (_thread?.isGroup == true)
                      Text(
                        '${_thread!.members.length} members',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: 'SF Pro Rounded',
                          color: isDark
                              ? const Color(0xFF9CA3AF)
                              : const Color(0xFF6B7280),
                          fontSize: 11.5.sp,
                          fontWeight: FontWeight.w500,
                        ),
                      )
                    else if (_thread?.otherUser.id != null)
                      ConversationPresenceLabel(
                        userId: _thread!.otherUser.id!,
                      ),
                  ],
                ),
              ),
            ],
          ),
          actions: [
            IconButton(
              tooltip: 'Voice Call',
              icon: Icon(
                Icons.call_outlined,
                color: isDark ? Colors.white : const Color(0xFF111827),
                size: 22,
              ),
              onPressed: _startAudioCall,
            ),
            IconButton(
              tooltip: 'Video Call',
              icon: Icon(
                Icons.videocam_outlined,
                color: isDark ? Colors.white : const Color(0xFF111827),
                size: 24,
              ),
              onPressed: _startVideoCall,
            ),
            IconButton(
              tooltip: 'Wallpaper',
              icon: Icon(
                Icons.wallpaper_rounded,
                color: isDark ? Colors.white70 : const Color(0xFF4B5563),
                size: 22,
              ),
              onPressed: _openWallpaperPicker,
            ),
            IconButton(
              tooltip: 'More',
              icon: Icon(
                Icons.more_vert_rounded,
                color: isDark ? Colors.white : const Color(0xFF111827),
                size: 22,
              ),
              onPressed: _openMoreMenu,
            ),
            const SizedBox(width: 4),
          ],
        ),
        body: Column(
          children: [
            if (_showMediaRetentionNotice) _buildMediaRetentionNotice(isDark),
            Expanded(
              child: _buildMessagesList(theme),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMediaRetentionNotice(bool isDark) {
    final langCode =
        (Localizations.maybeLocaleOf(context)?.languageCode ?? 'en')
            .toLowerCase();
    final isTagalog = langCode == 'tl' || langCode == 'fil';
    final noticeText = isTagalog
        ? 'Ang mga media sa chat (larawan, video, voice, at file) ay naka-store sa Tencent Cloud at mananatili ng 7 araw sa kasalukuyang plan, pagkatapos ay maaaring mag-expire.'
        : 'Chat media (photos, videos, voice, and files) is stored by Tencent Cloud and kept for 7 days on the current plan, then may expire.';
    final dismissLabel = isTagalog ? 'Naiintindihan' : 'Got it';

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1F2430) : const Color(0xFFFFF7ED),
        border: Border(
          bottom: BorderSide(
            color: isDark
                ? Colors.white.withValues(alpha: 0.08)
                : const Color(0xFFFED7AA),
            width: 1,
          ),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Icon(
            Icons.info_outline_rounded,
            size: 16,
            color: isDark ? const Color(0xFFFDBA74) : const Color(0xFFEA580C),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              noticeText,
              style: TextStyle(
                fontFamily: 'SF Pro Rounded',
                fontSize: 11.sp,
                fontWeight: FontWeight.w500,
                height: 1.3,
                color:
                    isDark ? const Color(0xFFE5E7EB) : const Color(0xFF7C2D12),
              ),
            ),
          ),
          const SizedBox(width: 6),
          TextButton(
            onPressed: _dismissMediaRetentionNotice,
            style: TextButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              minimumSize: Size.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            child: Text(
              dismissLabel,
              style: TextStyle(
                fontFamily: 'SF Pro Rounded',
                fontSize: 11.5.sp,
                fontWeight: FontWeight.w700,
                color:
                    isDark ? const Color(0xFFFDBA74) : const Color(0xFFEA580C),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// High-momentum, low-friction scroll behavior for Chat Room (`SfChat`) so
/// flinging through chat history glides fast and effortlessly like Telegram/Messenger.
class _FastChatScrollBehavior extends ScrollBehavior {
  const _FastChatScrollBehavior();

  @override
  ScrollPhysics getScrollPhysics(BuildContext context) {
    return const _FastChatScrollPhysics();
  }
}

class _FastChatScrollPhysics extends FeedMomentumScrollPhysics {
  const _FastChatScrollPhysics({super.parent})
      : super(
          downwardMaxBallisticVelocity: 6500,
          upwardMaxBallisticVelocity: 6500,
          downwardFriction: 0.0135,
          upwardFriction: 0.0135,
          downwardMomentumFactor: 0.55,
          upwardMomentumFactor: 0.55,
        );

  @override
  _FastChatScrollPhysics applyTo(ScrollPhysics? ancestor) {
    return _FastChatScrollPhysics(parent: buildParent(ancestor));
  }
}
