import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:tencent_cloud_chat_sdk/models/v2_tim_conversation.dart';

import '../../config/api_config.dart';
import '../../models/story.dart';
import '../../models/user.dart';
import '../../models/user_note.dart';
import '../../services/auth_service.dart';
import '../../services/conversation_theme.dart';
import '../../services/dynamic_bubble_skin_store.dart';
import '../../services/feed_service.dart';
import '../../services/message_sound_service.dart';
import '../../services/presence_service.dart';
import '../../services/tencent_chat_service.dart';
import 'chat_thread_screen.dart';
import 'group_management_screens.dart';
import 'messages_thread_widgets.dart';
import 'notes_rail.dart';
import 'voice_note_player.dart';

class MessagesInboxScreen extends StatefulWidget {
  const MessagesInboxScreen({
    super.key,
    this.isTabActive = true,
    this.onBack,
  });

  final bool isTabActive;
  final VoidCallback? onBack;

  static String? _cachedUserId;
  static List<MessageThread> _cachedThreads = const <MessageThread>[];
  static List<UserNote> _cachedNotes = const <UserNote>[];
  static List<Story> _cachedStories = const <Story>[];

  static void clearCache() {
    _cachedUserId = null;
    _cachedThreads = const <MessageThread>[];
    _cachedNotes = const <UserNote>[];
    _cachedStories = const <Story>[];
  }

  static void _saveCache({
    required String userId,
    List<MessageThread>? threads,
    List<UserNote>? notes,
    List<Story>? stories,
  }) {
    if (userId.isEmpty) return;
    if (_cachedUserId != userId) {
      _cachedUserId = userId;
      _cachedThreads = const <MessageThread>[];
      _cachedNotes = const <UserNote>[];
      _cachedStories = const <Story>[];
    }
    if (threads != null) _cachedThreads = threads;
    if (notes != null) _cachedNotes = notes;
    if (stories != null) _cachedStories = stories;
  }

  @override
  State<MessagesInboxScreen> createState() => _MessagesInboxScreenState();
}

class _MessagesInboxScreenState extends State<MessagesInboxScreen>
    with WidgetsBindingObserver {
  final FeedService _feedService = FeedService();

  List<MessageThread> _threads = const <MessageThread>[];
  bool _isLoadingThreads = false;
  bool _hasLoadedThreadsOnce = false;
  bool _hasTriggeredInboxLoad = false;
  bool _threadsLoadFailed = false;

  MessagesPageState _state = MessagesPageState.general;
  User? _currentUser;
  List<UserNote> _notes = const <UserNote>[];
  List<Story> _stories = const <Story>[];

  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';
  List<User> _searchedUsers = const <User>[];
  bool _isSearchingUsers = false;
  Timer? _searchDebounce;

  StreamSubscription<DirectMessageEvent>? _dmMessageSub;
  StreamSubscription<MessageThread>? _dmThreadSub;
  StreamSubscription<DirectTypingEvent>? _dmTypingSub;
  StreamSubscription<DirectMessageReadEvent>? _dmReadSub;
  StreamSubscription<DirectMessageDeletedEvent>? _dmDeletedSub;
  StreamSubscription<void>? _notesUpdatedSub;
  StreamSubscription<UserBubbleThemeEvent>? _userBubbleThemeSub;
  StreamSubscription<ThreadThemeUpdatedEvent>? _dmThreadThemeSub;
  StreamSubscription<List<V2TimConversation>>? _tencentConvSub;

  final Map<int, Set<String>> _typingByThread = <int, Set<String>>{};
  final Map<String, Timer> _typingExpireTimers = <String, Timer>{};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    ConversationThemeStore.ensureInitialized();
    DynamicBubbleSkinStore.ensureInitialized();
    MessageSoundService.ensureInitialized();

    _dmMessageSub = FeedService.dmMessageStream.listen(_onDmMessage);
    _dmThreadSub = FeedService.dmThreadUpdatedStream.listen(_onDmThreadUpdated);
    _dmTypingSub = FeedService.dmTypingStream.listen(_onDmTyping);
    _dmReadSub = FeedService.dmReadStream.listen(_onDmRead);
    _dmDeletedSub = FeedService.onDmMessageDeleted.listen(_onDmMessageDeleted);
    _notesUpdatedSub =
        FeedService.notesUpdatedStream.listen((_) => _reloadNotesOnly());
    _userBubbleThemeSub =
        FeedService.userBubbleThemeStream.listen(_onUserBubbleThemeUpdated);
    _dmThreadThemeSub =
        FeedService.dmThreadThemeUpdatedStream.listen(_onDmThreadThemeUpdated);
    _tencentConvSub = TencentChatService.instance.conversationUpdatedStream
        .listen(_onTencentConversationsUpdated);

    _loadCurrentUser();

    // Hydrate instantly from in-memory cache so opening Messages as a pushed
    // page feels completely seamless (no loading skeleton flash), then refresh
    // silently in the background.
    final cachedUid = AuthService.currentUserIdSync;
    if (cachedUid.isNotEmpty &&
        MessagesInboxScreen._cachedUserId == cachedUid &&
        MessagesInboxScreen._cachedThreads.isNotEmpty) {
      // Chats opened elsewhere (e.g. from a notification) may be read by now
      _threads = [
        for (final thread in MessagesInboxScreen._cachedThreads)
          FeedService.unreadCountInMemory(thread.id) == 0
              ? thread.copyWith(unreadCount: 0)
              : thread,
      ];
      _notes = List<UserNote>.from(MessagesInboxScreen._cachedNotes);
      _stories = List<Story>.from(MessagesInboxScreen._cachedStories);
      _hasLoadedThreadsOnce = true;
      _isLoadingThreads = false;
    }

    if (widget.isTabActive) {
      _hasTriggeredInboxLoad = true;
      _loadThreads();
    }
  }

  @override
  void didUpdateWidget(covariant MessagesInboxScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isTabActive && !widget.isTabActive) {
      GlobalVoicePlayerManager.stopAll();
    }
    if (!_hasTriggeredInboxLoad && widget.isTabActive) {
      _hasTriggeredInboxLoad = true;
      _loadThreads();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && widget.isTabActive) {
      unawaited(FeedService.ensureRealtimeSync());
      _loadThreads();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    for (final timer in _typingExpireTimers.values) {
      timer.cancel();
    }
    _typingExpireTimers.clear();
    _dmMessageSub?.cancel();
    _dmThreadSub?.cancel();
    _dmTypingSub?.cancel();
    _dmReadSub?.cancel();
    _dmDeletedSub?.cancel();
    _notesUpdatedSub?.cancel();
    _userBubbleThemeSub?.cancel();
    _dmThreadThemeSub?.cancel();
    _tencentConvSub?.cancel();
    _searchController.dispose();
    _searchDebounce?.cancel();
    super.dispose();
  }

  void _loadCurrentUser() async {
    final user = await AuthService().getSavedUser();
    if (mounted) {
      setState(() {
        _currentUser = user;
      });
    }
  }

  void _syncCache() {
    final uid = _currentUser?.id ?? AuthService.currentUserIdSync;
    if (uid.isNotEmpty) {
      MessagesInboxScreen._saveCache(
        userId: uid,
        threads: _threads,
        notes: _notes,
        stories: _stories,
      );
    }
  }

  Future<void> _reloadNotesOnly() async {
    if (!mounted) return;
    try {
      final notes = await _feedService.loadUserNotes();
      if (mounted) {
        setState(() {
          _notes = notes;
        });
        _syncCache();
      }
    } catch (_) {}
  }

  Future<void> _loadNotes() async {
    if (!mounted) return;
    try {
      final results = await Future.wait([
        _feedService.loadUserNotes(),
        _feedService.loadStories(),
      ]);
      if (mounted) {
        setState(() {
          _notes = results[0] as List<UserNote>;
          _stories = results[1] as List<Story>;
        });
        _syncCache();
      }
    } catch (_) {}
  }

  Future<void> _loadThreads() async {
    setState(() {
      _isLoadingThreads = !_hasLoadedThreadsOnce && _threads.isEmpty;
    });

    _loadNotes();

    try {
      final threads = await _feedService.loadMessageThreads();
      if (!mounted) return;

      setState(() {
        _threads = _sortThreadsPinnedFirst(threads);
        _isLoadingThreads = false;
        _hasLoadedThreadsOnce = true;
        _threadsLoadFailed = false;
      });
      _syncCache();

      TencentChatService.instance.registerThreads(threads);

      final myId = _currentUser?.id ?? AuthService.currentUserIdSync;
      for (final th in threads) {
        unawaited(
          ConversationThemeStore.setThreadUserThemes(
            th.id,
            th.userThemes,
            currentUserId: myId.isNotEmpty ? myId : null,
          ),
        );
      }

      final otherIds = threads
          .map((t) => t.otherUser.id)
          .whereType<String>()
          .where((id) => id.isNotEmpty);
      if (otherIds.isNotEmpty) {
        PresenceService.refreshAll(otherIds);
      }
    } catch (_) {
      if (!mounted) return;
      // Keep whatever is on screen: a failed refresh says nothing about the chats
      setState(() {
        _isLoadingThreads = false;
        _threadsLoadFailed = true;
      });
    }
  }

  Future<void> _refreshThreads() async {
    await _loadThreads();
    if (!mounted || !_threadsLoadFailed || _threads.isEmpty) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Could not refresh your chats.'),
        duration: Duration(seconds: 2),
      ),
    );
  }

  void _onTencentConversationsUpdated(List<V2TimConversation> conversations) {
    if (!mounted || !widget.isTabActive) return;
    // Sync thread list if a brand-new Tencent C2C conversation arrives that isn't mapped locally yet
    for (final conv in conversations) {
      final peerId = (conv.userID ?? '').trim();
      if (peerId.isNotEmpty &&
          TencentChatService.instance.threadIdForPeer(peerId) == null) {
        unawaited(_loadThreads());
        break;
      }
    }
  }

  List<MessageThread> _sortThreadsPinnedFirst(List<MessageThread> list) {
    final pinned = list.where((t) => t.isPinned).toList();
    final unpinned = list.where((t) => !t.isPinned).toList();
    pinned.sort((a, b) {
      final at = DateTime.tryParse(a.pinnedAt ?? '') ?? DateTime.fromMillisecondsSinceEpoch(0);
      final bt = DateTime.tryParse(b.pinnedAt ?? '') ?? DateTime.fromMillisecondsSinceEpoch(0);
      return bt.compareTo(at);
    });
    return [...pinned, ...unpinned];
  }

  Future<void> _togglePinThread(MessageThread thread) async {
    final nextPinned = !thread.isPinned;
    final previous = _threads;
    final nowIso = DateTime.now().toUtc().toIso8601String();

    setState(() {
      final updated = _threads
          .map((t) => t.id == thread.id
              ? t.copyWith(
                  isPinned: nextPinned,
                  pinnedAt: nextPinned ? nowIso : null,
                  clearPinnedAt: !nextPinned,
                )
              : t)
          .toList();
      _threads = _sortThreadsPinnedFirst(updated);
    });
    _syncCache();

    final ok = await _feedService.setMessageThreadPinned(
      thread.id,
      pinned: nextPinned,
    );
    if (!mounted) return;
    if (!ok) {
      setState(() => _threads = previous);
      _syncCache();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            nextPinned
                ? 'Failed to pin conversation.'
                : 'Failed to unpin conversation.',
          ),
        ),
      );
      return;
    }

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          nextPinned ? 'Conversation pinned.' : 'Conversation unpinned.',
        ),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  Future<void> _confirmAndDeleteThread(MessageThread thread) async {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final title = thread.isGroup
        ? (thread.name.isNotEmpty ? thread.name : 'this group chat')
        : thread.otherUser.displayName;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        backgroundColor: isDark ? const Color(0xFF1E1E22) : Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: Text(
          'Delete conversation?',
          style: TextStyle(
            fontFamily: 'SF Pro Rounded',
            fontWeight: FontWeight.w800,
            fontSize: 16.sp,
            color: isDark ? Colors.white : const Color(0xFF111827),
          ),
        ),
        content: Text(
          'This removes your chat history with $title from your inbox. The other person will still keep their copy.',
          style: TextStyle(
            fontFamily: 'SF Pro Rounded',
            fontSize: 13.sp,
            color: isDark ? const Color(0xFFA1A1AA) : const Color(0xFF4B5563),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop(false),
            child: Text(
              'Cancel',
              style: TextStyle(
                fontFamily: 'SF Pro Rounded',
                fontWeight: FontWeight.w600,
                color: isDark ? const Color(0xFF9CA3AF) : const Color(0xFF6B7280),
              ),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop(true),
            child: Text(
              'Delete',
              style: TextStyle(
                fontFamily: 'SF Pro Rounded',
                fontWeight: FontWeight.w700,
                color: const Color(0xFFEF4444),
              ),
            ),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    final previous = _threads;
    setState(() {
      _threads = _threads.where((t) => t.id != thread.id).toList();
    });
    _syncCache();

    final ok = await _feedService.deleteMessageThread(thread.id);
    if (!mounted) return;
    if (!ok) {
      setState(() => _threads = previous);
      _syncCache();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Failed to delete conversation.')),
      );
      return;
    }

    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Conversation deleted.'),
        duration: Duration(seconds: 2),
      ),
    );
  }

  void _onDmMessage(DirectMessageEvent event) {
    if (!mounted) return;
    var needsReloadThreads = false;
    setState(() {
      final next = List<MessageThread>.from(_threads);
      final idx = next.indexWhere((th) => th.id == event.threadId);
      if (idx >= 0) {
        final existing = next.removeAt(idx);
        final isActivelyViewing = FeedService.isAppInForeground &&
            FeedService.activeChatThreadId == event.threadId;
        final updated = existing.copyWith(
          lastMessage: event.message,
          unreadCount: isActivelyViewing
              ? 0
              : (event.message.sentByMe
                  ? existing.unreadCount
                  : (existing.unreadCount + 1)),
        );
        next.insert(0, updated);
        _threads = _sortThreadsPinnedFirst(next);
      } else {
        needsReloadThreads = true;
      }
    });
    _syncCache();

    if (needsReloadThreads && (widget.isTabActive || _hasTriggeredInboxLoad)) {
      _loadThreads();
    }

    final senderId = event.message.sender.id ?? '';
    if (!event.message.sentByMe && senderId.isNotEmpty) {
      _clearTyping(event.threadId, senderId);
    }
  }

  void _onDmMessageDeleted(DirectMessageDeletedEvent event) {
    final isPreview = _threads.any((t) {
      final last = t.lastMessage;
      return last != null && event.matches(last);
    });
    if (mounted && isPreview) _loadThreads();
  }

  void _onDmThreadUpdated(MessageThread updated) {
    if (_threads.isEmpty || !mounted) return;
    final idx = _threads.indexWhere((th) => th.id == updated.id);
    if (idx < 0) return;
    setState(() {
      final next = List<MessageThread>.from(_threads);
      next[idx] = updated;
      _threads = next;
    });
  }

  void _onDmRead(DirectMessageReadEvent event) {
    if (!mounted || _threads.isEmpty) return;
    final myId = _currentUser?.id ?? AuthService.currentUserIdSync;
    final isSelfRead = event.readerUserId.isEmpty ||
        (myId.isNotEmpty && event.readerUserId == myId);
    final idx = _threads.indexWhere((th) => th.id == event.threadId);
    if (idx < 0) return;

    final cur = _threads[idx];
    if (event.readerUserId.isNotEmpty &&
        event.readerUserId == cur.otherUser.id) {
      final lastMsg = cur.lastMessage;
      final updatedLastMsg = lastMsg != null && lastMsg.sentByMe
          ? lastMsg.copyWith(seenByOther: true)
          : lastMsg;
      setState(() {
        final next = List<MessageThread>.from(_threads);
        next[idx] = cur.copyWith(
          otherLastReadAt: event.readAt,
          lastMessage: updatedLastMsg,
        );
        _threads = next;
      });
    } else if (isSelfRead && cur.unreadCount != 0) {
      setState(() {
        final next = List<MessageThread>.from(_threads);
        next[idx] = cur.copyWith(unreadCount: 0);
        _threads = next;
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
      if (_threads.isNotEmpty) {
        _threads = _threads.map(patchThread).toList(growable: false);
      }
    });
  }

  void _onDmThreadThemeUpdated(ThreadThemeUpdatedEvent event) {
    if (!mounted || event.threadId <= 0 || _threads.isEmpty) return;
    final myId = _currentUser?.id ?? AuthService.currentUserIdSync;
    final myTheme = myId.isNotEmpty ? (event.userThemes[myId] ?? '') : '';

    setState(() {
      _threads = _threads
          .map(
            (th) => th.id == event.threadId
                ? th.copyWith(
                    themeId: myTheme,
                    userThemes: Map<String, String>.from(event.userThemes),
                  )
                : th,
          )
          .toList(growable: false);
    });
  }

  void _onDmTyping(DirectTypingEvent event) {
    if (event.typing) {
      _markTyping(event.threadId, event.userId);
    } else {
      _clearTyping(event.threadId, event.userId);
    }
  }

  String _typingKey(int threadId, String userId) => '$threadId:$userId';

  void _markTyping(int threadId, String userId) {
    final key = _typingKey(threadId, userId);
    _typingExpireTimers[key]?.cancel();
    _typingExpireTimers[key] = Timer(const Duration(seconds: 5), () {
      _clearTyping(threadId, userId);
    });
    final set = _typingByThread.putIfAbsent(threadId, () => <String>{});
    if (!set.contains(userId)) {
      if (!mounted) return;
      setState(() => set.add(userId));
    }
  }

  void _clearTyping(int threadId, String userId) {
    _typingExpireTimers.remove(_typingKey(threadId, userId))?.cancel();
    final set = _typingByThread[threadId];
    if (set != null && set.contains(userId)) {
      if (!mounted) return;
      setState(() {
        set.remove(userId);
        if (set.isEmpty) _typingByThread.remove(threadId);
      });
    }
  }

  void _markThreadReadLocally(int threadId) {
    if (!mounted || _threads.isEmpty) return;
    final idx = _threads.indexWhere((th) => th.id == threadId);
    if (idx < 0 || _threads[idx].unreadCount == 0) return;
    setState(() {
      final next = List<MessageThread>.from(_threads);
      next[idx] = next[idx].copyWith(unreadCount: 0);
      _threads = next;
    });
  }

  Future<void> _openThread(MessageThread thread) async {
    _markThreadReadLocally(thread.id);
    _feedService.markThreadRead(thread.id);
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ChatThreadScreen(initialThread: thread),
      ),
    );
    if (mounted) {
      _loadThreads();
    }
  }

  Future<void> _openCreateGroupSheet() async {
    final created = await Navigator.of(context).push<MessageThread>(
      MaterialPageRoute(builder: (_) => const CreateGroupScreen()),
    );
    if (!mounted) return;
    if (created != null) {
      await _loadThreads();
      if (!mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => ChatThreadScreen(initialThread: created),
        ),
      );
    }
  }

  Future<void> _acceptRequest(MessageThread thread) async {
    try {
      final updated = await _feedService.acceptMessageThread(thread.id);
      if (!mounted) return;
      if (updated != null) {
        setState(() {
          final next = List<MessageThread>.from(_threads);
          final idx = next.indexWhere((t) => t.id == updated.id);
          if (idx >= 0) next[idx] = updated;
          _threads = next;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Request accepted')),
        );
      }
    } catch (_) {}
  }

  Future<void> _declineRequest(MessageThread thread) async {
    try {
      final ok = await _feedService.declineMessageThread(thread.id);
      if (!mounted) return;
      if (ok) {
        setState(() {
          _threads = _threads.where((t) => t.id != thread.id).toList();
        });
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Request declined')),
        );
      }
    } catch (_) {}
  }

  void _onSearchQueryChanged(String query) {
    final trimmed = query.trim();
    if (_searchQuery != trimmed) {
      setState(() {
        _searchQuery = trimmed;
      });
    }

    _searchDebounce?.cancel();
    if (trimmed.isEmpty) {
      if (_searchedUsers.isNotEmpty || _isSearchingUsers) {
        setState(() {
          _searchedUsers = const <User>[];
          _isSearchingUsers = false;
        });
      }
      return;
    }

    _searchDebounce = Timer(const Duration(milliseconds: 300), () async {
      if (!mounted) return;
      setState(() {
        _isSearchingUsers = true;
      });

      try {
        final users = await _feedService.searchUsers(trimmed);
        if (mounted && _searchQuery.trim().isNotEmpty) {
          setState(() {
            _searchedUsers = users;
            _isSearchingUsers = false;
          });
        }
      } catch (_) {
        if (mounted) {
          setState(() {
            _isSearchingUsers = false;
          });
        }
      }
    });
  }

  Future<void> _startChatWithUser(User user) async {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => const Center(child: CircularProgressIndicator()),
    );

    try {
      final thread = await _feedService.startMessageThread(user.username ?? '');
      if (!mounted) return;
      Navigator.of(context).pop();

      if (thread != null) {
        await Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => ChatThreadScreen(initialThread: thread),
          ),
        );
        if (mounted) _loadThreads();
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Failed to start chat.')),
        );
      }
    } catch (_) {
      if (!mounted) return;
      Navigator.of(context).pop();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Error starting chat.')),
      );
    }
  }

  Set<int> get _typingThreadIds => _typingByThread.entries
      .where((e) => e.value.isNotEmpty)
      .map((e) => e.key)
      .toSet();

  List<Widget> _buildSearchSlivers(BuildContext context) {
    final query = _searchQuery.toLowerCase();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final primaryTextColor = isDark
        ? Theme.of(context).colorScheme.onSurface
        : const Color(0xFF111827);
    final secondaryTextColor =
        isDark ? const Color(0xFF9CA3AF) : const Color(0xFF6B7280);
    final headerTextColor =
        isDark ? const Color(0xFFE4E6EB) : const Color(0xFF374151);
    final containerBg =
        isDark ? Theme.of(context).colorScheme.surface : Colors.white;
    final dividerColor =
        isDark ? const Color(0xFF2F3031) : const Color(0xFFE5E7EB);

    final matchedThreads = _threads.where((t) {
      if (t.isGroup) {
        return t.name.toLowerCase().contains(query);
      } else {
        final other = t.otherUser;
        final name = other.displayName.toLowerCase();
        final username = (other.username ?? '').toLowerCase();
        return name.contains(query) || username.contains(query);
      }
    }).toList(growable: false);

    return <Widget>[
      if (matchedThreads.isNotEmpty) ...[
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 6),
            child: Text(
              'Chats',
              style: TextStyle(
                fontFamily: 'SF Pro Rounded',
                fontSize: 13.sp,
                fontWeight: FontWeight.w800,
                color: headerTextColor,
              ),
            ),
          ),
        ),
        MessagesThreadListSliver(
          threads: matchedThreads,
          typingThreadIds: _typingThreadIds,
          onOpenThread: _openThread,
        ),
        const SliverToBoxAdapter(child: SizedBox(height: 20)),
      ],
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
          child: Text(
            'KatsKlub Users',
            style: TextStyle(
              fontFamily: 'SF Pro Rounded',
              fontSize: 13.sp,
              fontWeight: FontWeight.w800,
              color: headerTextColor,
            ),
          ),
        ),
      ),
      if (_isSearchingUsers)
        const SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.symmetric(vertical: 20),
            child: Center(
              child: SizedBox(
                width: 24,
                height: 24,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: Color(0xFFFF7A45),
                ),
              ),
            ),
          ),
        )
      else if (_searchedUsers.isEmpty)
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 20),
            child: Center(
              child: Text(
                'No users found',
                style: TextStyle(
                  fontFamily: 'SF Pro Rounded',
                  fontSize: 13.sp,
                  color: secondaryTextColor,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        )
      else
        SliverList.separated(
          itemCount: _searchedUsers.length,
          separatorBuilder: (_, __) => ColoredBox(
            color: containerBg,
            child: Divider(
              height: 1,
              thickness: 1,
              indent: 72,
              color: dividerColor,
            ),
          ),
          itemBuilder: (context, index) {
            final user = _searchedUsers[index];
            final resolvedAvatar = ApiConfig.assetUrl(user.avatarUrl ?? '');
            return RepaintBoundary(
              key: ValueKey('search_user_${user.id}'),
              child: ColoredBox(
                color: containerBg,
                child: InkWell(
                  onTap: () => _startChatWithUser(user),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      vertical: 12,
                      horizontal: 14,
                    ),
                    child: Row(
                      children: [
                        CircleAvatar(
                          radius: 22,
                          backgroundColor: const Color(0xFFE5E7EB),
                          backgroundImage: resolvedAvatar.isNotEmpty
                              ? CachedNetworkImageProvider(
                                  resolvedAvatar,
                                  maxWidth: 100,
                                  maxHeight: 100,
                                )
                              : null,
                          child: resolvedAvatar.isEmpty
                              ? Text(
                                  user.initials,
                                  style: TextStyle(
                                    fontFamily: 'SF Pro Rounded',
                                    fontSize: 13.sp,
                                    fontWeight: FontWeight.w800,
                                    color: const Color(0xFF4B5563),
                                  ),
                                )
                              : null,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                user.displayName.isNotEmpty
                                    ? user.displayName
                                    : '@${user.username}',
                                style: TextStyle(
                                  fontFamily: 'SF Pro Rounded',
                                  fontSize: 13.5.sp,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: -0.2,
                                  color: primaryTextColor,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                '@${user.username}',
                                style: TextStyle(
                                  fontFamily: 'SF Pro Rounded',
                                  fontSize: 11.5.sp,
                                  letterSpacing: -0.1,
                                  color: secondaryTextColor,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Icon(
                          Icons.chevron_right_rounded,
                          color: secondaryTextColor,
                          size: 20,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        ),
    ];
  }

  List<Widget> _buildTabBodySlivers() {
    final isInitialLoading =
        _isLoadingThreads && !_hasLoadedThreadsOnce && _threads.isEmpty;

    if (_threadsLoadFailed && !_hasLoadedThreadsOnce && _threads.isEmpty) {
      return [
        SliverToBoxAdapter(
          child: SizedBox(
            height: 180,
            child: _isLoadingThreads
                ? const Center(child: CircularProgressIndicator())
                : MessagesRetryRow(
                    text: 'Could not load your chats',
                    onRetry: _loadThreads,
                  ),
          ),
        ),
      ];
    }

    switch (_state) {
      case MessagesPageState.groups:
        if (isInitialLoading) {
          return const [
            SliverToBoxAdapter(child: MessagesThreadListSkeleton()),
          ];
        }
        final groupThreads = _threads
            .where((t) => t.isGroup && t.isActive)
            .toList(growable: false);
        return [
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
              child: CreateGroupButton(onTap: _openCreateGroupSheet),
            ),
          ),
          if (groupThreads.isEmpty)
            const SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: 14),
                child: MessagesInfoState(
                  icon: Icons.group_outlined,
                  title: 'Groups',
                  description:
                      'Create or join groups to chat with multiple people at once. Share moments and stay connected.',
                  emptyText: 'No groups yet',
                ),
              ),
            )
          else
            MessagesThreadListSliver(
              threads: groupThreads,
              typingThreadIds: _typingThreadIds,
              onOpenThread: _openThread,
              onTogglePinThread: _togglePinThread,
              onDeleteThread: _confirmAndDeleteThread,
            ),
        ];

      case MessagesPageState.requests:
        if (isInitialLoading) {
          return const [
            SliverToBoxAdapter(child: MessagesThreadListSkeleton()),
          ];
        }
        final reqThreads =
            _threads.where((t) => t.isRequested).toList(growable: false);
        if (reqThreads.isEmpty) {
          return const [
            SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: 14),
                child: MessagesInfoState(
                  icon: Icons.info_outline_rounded,
                  title: 'Requests',
                  description:
                      'Request from people to join to some groups or chats. You can accept or decline them at any time.',
                  emptyText: 'No requests yet',
                ),
              ),
            ),
          ];
        }
        return [
          MessagesRequestListSliver(
            threads: reqThreads,
            onOpen: _openThread,
            onAccept: _acceptRequest,
            onDecline: _declineRequest,
          ),
        ];

      case MessagesPageState.archived:
        if (isInitialLoading) {
          return const [
            SliverToBoxAdapter(child: MessagesThreadListSkeleton()),
          ];
        }
        final arThreads =
            _threads.where((t) => t.isArchived).toList(growable: false);
        if (arThreads.isEmpty) {
          return const [
            SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: 14),
                child: MessagesInfoState(
                  icon: Icons.archive_outlined,
                  title: 'Archived chats',
                  description:
                      'Here you can find all your archived chats. You can unarchive them at any time.',
                  emptyText: 'No archived chats',
                ),
              ),
            ),
          ];
        }
        return [
          MessagesThreadListSliver(
            threads: arThreads,
            typingThreadIds: _typingThreadIds,
            onOpenThread: _openThread,
            onTogglePinThread: _togglePinThread,
            onDeleteThread: _confirmAndDeleteThread,
          ),
        ];

      case MessagesPageState.general:
        if (isInitialLoading) {
          return const [
            SliverToBoxAdapter(child: MessagesThreadListSkeleton()),
          ];
        }
        final directThreads = _threads
            .where((t) => !t.isGroup && t.isActive)
            .toList(growable: false);
        return [
          SliverToBoxAdapter(
            child: MessagesNotesRail(
              currentUser: _currentUser,
              notes: _notes,
              stories: _stories,
              feedService: _feedService,
              onNotesChanged: (next) {
                if (mounted) setState(() => _notes = next);
              },
              onReloadNotes: _reloadNotesOnly,
              onOpenThread: _openThread,
            ),
          ),
          if (directThreads.isEmpty)
            SliverToBoxAdapter(
              child: SizedBox(
                height: 180,
                child: Center(
                  child: Text(
                    'No chats yet',
                    style: TextStyle(
                      fontFamily: 'SF Pro Rounded',
                      color: const Color(0xFF9CA3AF),
                      fontSize: 13.sp,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            )
          else
            MessagesThreadListSliver(
              threads: directThreads,
              typingThreadIds: _typingThreadIds,
              onOpenThread: _openThread,
              onTogglePinThread: _togglePinThread,
              onDeleteThread: _confirmAndDeleteThread,
            ),
        ];
    }
  }

  @override
  Widget build(BuildContext context) {
    final showSearch = _searchQuery.isNotEmpty;

    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      body: SafeArea(
        child: Column(
          children: [
            MessagesPageHeader(onBack: widget.onBack),
            Expanded(
              child: RefreshIndicator(
                onRefresh: _refreshThreads,
                child: CustomScrollView(
                  cacheExtent: 500,
                  physics: const AlwaysScrollableScrollPhysics(),
                  slivers: [
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
                      sliver: SliverToBoxAdapter(
                        child: _MessagesSearchBar(
                          controller: _searchController,
                          hasQuery: _searchQuery.isNotEmpty,
                          onChanged: _onSearchQueryChanged,
                          onClear: () {
                            _searchController.clear();
                            _onSearchQueryChanged('');
                          },
                        ),
                      ),
                    ),
                    if (showSearch)
                      ..._buildSearchSlivers(context)
                    else ...[
                      SliverPadding(
                        padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
                        sliver: SliverToBoxAdapter(
                          child: MessagesTabPicker(
                            selectedState: _state,
                            threads: _threads,
                            onSelect: (next) => setState(() => _state = next),
                          ),
                        ),
                      ),
                      ..._buildTabBodySlivers(),
                    ],
                    const SliverToBoxAdapter(child: SizedBox(height: 12)),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MessagesSearchBar extends StatelessWidget {
  const _MessagesSearchBar({
    required this.controller,
    required this.hasQuery,
    required this.onChanged,
    required this.onClear,
  });

  final TextEditingController controller;
  final bool hasQuery;
  final ValueChanged<String> onChanged;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      height: 40,
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF2D2E30) : const Color(0xFFE5E7EB),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 10),
            child: Icon(
              Icons.search_rounded,
              color: Color(0xFF6B7280),
              size: 20,
            ),
          ),
          Expanded(
            child: TextField(
              controller: controller,
              onChanged: onChanged,
              style: TextStyle(
                fontFamily: 'SF Pro Rounded',
                fontSize: 13.sp,
                color: Theme.of(context).colorScheme.onSurface,
                fontWeight: FontWeight.w600,
              ),
              decoration: InputDecoration(
                hintText: 'Search chats or users...',
                hintStyle: TextStyle(
                  fontFamily: 'SF Pro Rounded',
                  fontSize: 13.sp,
                  color: const Color(0xFF9CA3AF),
                  fontWeight: FontWeight.w500,
                ),
                border: InputBorder.none,
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(vertical: 10),
              ),
            ),
          ),
          if (hasQuery)
            GestureDetector(
              onTap: onClear,
              child: const Padding(
                padding: EdgeInsets.symmetric(horizontal: 10),
                child: Icon(
                  Icons.close_rounded,
                  color: Color(0xFF6B7280),
                  size: 18,
                ),
              ),
            ),
        ],
      ),
    );
  }
}
