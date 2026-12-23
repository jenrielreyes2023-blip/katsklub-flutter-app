import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tencent_cloud_chat_sdk/enum/V2TimAdvancedMsgListener.dart';
import 'package:tencent_cloud_chat_sdk/enum/V2TimConversationListener.dart';
import 'package:tencent_cloud_chat_sdk/enum/V2TimSDKListener.dart';
import 'package:tencent_cloud_chat_sdk/enum/log_level_enum.dart';
import 'package:tencent_cloud_chat_sdk/enum/message_elem_type.dart';
import 'package:tencent_cloud_chat_sdk/enum/message_status.dart';
import 'package:tencent_cloud_chat_sdk/models/v2_tim_conversation.dart';
import 'package:tencent_cloud_chat_sdk/models/v2_tim_message.dart';
import 'package:tencent_cloud_chat_sdk/models/v2_tim_message_receipt.dart';
import 'package:tencent_cloud_chat_sdk/models/v2_tim_user_full_info.dart';
import 'package:tencent_cloud_chat_sdk/tencent_cloud_chat_sdk.dart';

import '../config/api_config.dart';
import '../models/user.dart';
import 'auth_service.dart';
import 'feed_service.dart';
import 'unsent_messages.dart';

/// Event emitted when a new C2C message arrives via Tencent Cloud Chat SDK.
class TencentIncomingMessage {
  const TencentIncomingMessage({
    required this.rawMessage,
    required this.mappedMessage,
    required this.peerUserId,
    required this.threadId,
  });

  final V2TimMessage rawMessage;
  final DirectMessage mappedMessage;
  final String peerUserId;
  final int threadId;
}

/// Result of sending a message through Tencent Cloud Chat SDK.
class TencentSendResult {
  const TencentSendResult({
    required this.ok,
    this.tencentMsgId,
    this.rawMessage,
    this.mappedMessage,
    this.uploadedAttachments = const <Map<String, dynamic>>[],
    this.error,
  });

  final bool ok;
  final String? tencentMsgId;
  final V2TimMessage? rawMessage;
  final DirectMessage? mappedMessage;
  final List<Map<String, dynamic>> uploadedAttachments;
  final String? error;
}

/// Official Tencent Cloud Chat SDK integration for KatsKlub 1-on-1 DMs.
///
/// Uses the separate "katschat" Tencent Cloud app (SDKAppID 20047194, Singapore).
/// UserSig is fetched exclusively from KatsKlub backend `GET /api/tencent-chat/usersig`.
/// Never embeds any secret key in the app binary.
class TencentChatService {
  TencentChatService._();
  static final TencentChatService instance = TencentChatService._();
  factory TencentChatService() => instance;

  /// Tencent Cloud Chat ("katschat", Singapore) SDKAppID.
  static const int sdkAppId = 20047194;

  /// Feature flag: flip to false to immediately fall back to Socket.IO DM only.
  static bool featureEnabled = true;

  /// Tencent Cloud Chat Free Plan media size limits.
  static const int maxImageBytes = 28 * 1024 * 1024; // 28 MB
  static const int maxVoiceBytes = 28 * 1024 * 1024; // 28 MB
  static const int maxVideoBytes = 100 * 1024 * 1024; // 100 MB
  static const int maxFileBytes = 100 * 1024 * 1024; // 100 MB

  static int maxBytesForType(String type) {
    final t = type.trim().toLowerCase();
    if (t == 'image' || t == 'photo') return maxImageBytes;
    if (t == 'audio' || t == 'voice' || t == 'sound') return maxVoiceBytes;
    if (t == 'video') return maxVideoBytes;
    return maxFileBytes;
  }

  static String limitExceededMessage(String type) {
    final t = type.trim().toLowerCase();
    if (t == 'image' || t == 'photo') {
      return 'Image must be 28MB or smaller on the current chat plan.';
    }
    if (t == 'audio' || t == 'voice' || t == 'sound') {
      return 'Voice message must be 28MB or smaller on the current chat plan.';
    }
    if (t == 'video') {
      return 'Video must be 100MB or smaller on the current chat plan.';
    }
    return 'File must be 100MB or smaller on the current chat plan.';
  }

  final AuthService _authService = AuthService();

  bool _isInitialized = false;
  bool _isLoggedIn = false;
  bool _isLoggingIn = false;
  String? _loggedInUserId;
  DateTime? _userSigExpireAt;
  Timer? _refreshTimer;

  V2TimAdvancedMsgListener? _advancedMsgListener;
  V2TimConversationListener? _conversationListener;

  // Mapping between KatsKlub threadId <-> peer userId for instant C2C stream bridging
  final Map<String, int> _peerToThreadId = <String, int>{};
  final Map<int, String> _threadToPeerId = <int, String>{};
  final Map<String, User> _peerUsers = <String, User>{};

  final StreamController<TencentIncomingMessage> _incomingC2CController =
      StreamController<TencentIncomingMessage>.broadcast();
  final StreamController<List<V2TimConversation>> _conversationController =
      StreamController<List<V2TimConversation>>.broadcast();
  final StreamController<int> _totalUnreadController =
      StreamController<int>.broadcast();

  final ValueNotifier<int> totalUnreadCountNotifier = ValueNotifier<int>(0);
  final ValueNotifier<bool> isReadyNotifier = ValueNotifier<bool>(false);

  Stream<TencentIncomingMessage> get incomingC2CMessageStream =>
      _incomingC2CController.stream;
  Stream<List<V2TimConversation>> get conversationUpdatedStream =>
      _conversationController.stream;
  Stream<int> get totalUnreadCountStream => _totalUnreadController.stream;

  bool get isInitialized => _isInitialized;
  bool get isLoggedIn => _isLoggedIn;
  bool get isReady => featureEnabled && _isInitialized && _isLoggedIn;
  String? get loggedInUserId => _loggedInUserId;

  void registerThreadPeer(int threadId, String peerUserId, {User? peerUser}) {
    final cleanPeer = peerUserId.trim();
    if (threadId <= 0 || cleanPeer.isEmpty) return;
    _peerToThreadId[cleanPeer] = threadId;
    _threadToPeerId[threadId] = cleanPeer;
    if (peerUser != null) {
      _peerUsers[cleanPeer] = peerUser;
    }
  }

  void registerThreads(List<MessageThread> threads) {
    for (final th in threads) {
      if (th.isGroup) continue;
      final peerId = (th.otherUser.id ?? '').trim();
      if (peerId.isNotEmpty) {
        registerThreadPeer(th.id, peerId, peerUser: th.otherUser);
      }
    }
  }

  int? threadIdForPeer(String peerUserId) => _peerToThreadId[peerUserId.trim()];

  /// Initializes the Tencent Cloud Chat SDK (safe to call repeatedly).
  Future<bool> init() async {
    if (!featureEnabled) return false;
    if (_isInitialized) return true;
    if (kIsWeb) return false;

    try {
      final res = await TencentImSDKPlugin.v2TIMManager.initSDK(
        sdkAppID: sdkAppId,
        loglevel: kDebugMode
            ? LogLevelEnum.V2TIM_LOG_WARN
            : LogLevelEnum.V2TIM_LOG_ERROR,
        showImLog: kDebugMode,
        listener: V2TimSDKListener(
          onConnectSuccess: () {
            debugPrint('[TencentChat] Connected to Tencent Cloud Chat');
          },
          onConnectFailed: (int code, String error) {
            debugPrint('[TencentChat] Connect failed ($code): $error');
          },
          onConnecting: () {},
          onUserSigExpired: () {
            debugPrint('[TencentChat] UserSig expired — refreshing...');
            _setReadyState(false);
            unawaited(_refreshAndRelogin());
          },
          onKickedOffline: () {
            debugPrint('[TencentChat] Kicked offline — scheduling safe reconnect');
            _setReadyState(false);
            unawaited(_handleKickedOffline());
          },
        ),
      );

      if (res.code == 0 && res.data == true) {
        _isInitialized = true;
        _attachListeners();
        debugPrint('[TencentChat] SDK initialized (SDKAppID=$sdkAppId)');
        return true;
      }
      debugPrint(
        '[TencentChat] SDK init failed (${res.code}): ${res.desc} — falling back to Socket.IO DM',
      );
      return false;
    } catch (e) {
      debugPrint('[TencentChat] SDK init exception: $e — falling back to Socket.IO DM');
      return false;
    }
  }

  void _attachListeners() {
    final msgManager = TencentImSDKPlugin.v2TIMManager.getMessageManager();
    final convManager =
        TencentImSDKPlugin.v2TIMManager.getConversationManager();

    if (_advancedMsgListener != null) {
      msgManager.removeAdvancedMsgListener(listener: _advancedMsgListener);
    }
    _advancedMsgListener = V2TimAdvancedMsgListener(
      onRecvNewMessage: (V2TimMessage msg) {
        unawaited(_handleIncomingV2TimMessage(msg));
      },
      onRecvMessageRevoked: _handleRecalledMessage,
      onRecvMessageRevokedWithInfo: (String msgID, _, __) =>
          _handleRecalledMessage(msgID),
      onRecvC2CReadReceipt: (List<V2TimMessageReceipt> receiptList) {
        for (final r in receiptList) {
          final peerId = r.userID.trim();
          final threadId = _peerToThreadId[peerId];
          if (threadId != null && threadId > 0) {
            final readAt = r.timestamp > 0
                ? DateTime.fromMillisecondsSinceEpoch(r.timestamp * 1000)
                    .toUtc()
                    .toIso8601String()
                : DateTime.now().toUtc().toIso8601String();
            FeedService.emitExternalReadEvent(
              DirectMessageReadEvent(
                threadId: threadId,
                readerUserId: peerId,
                readAt: readAt,
              ),
            );
          }
        }
      },
    );
    msgManager.addAdvancedMsgListener(listener: _advancedMsgListener!);

    if (_conversationListener != null) {
      convManager.removeConversationListener(listener: _conversationListener);
    }
    _conversationListener = V2TimConversationListener(
      onConversationChanged: (List<V2TimConversation> conversationList) {
        if (conversationList.isNotEmpty) {
          _conversationController.add(conversationList);
        }
      },
      onNewConversation: (List<V2TimConversation> conversationList) {
        if (conversationList.isNotEmpty) {
          _conversationController.add(conversationList);
        }
      },
      onTotalUnreadMessageCountChanged: (int totalUnreadCount) {
        totalUnreadCountNotifier.value = totalUnreadCount;
        _totalUnreadController.add(totalUnreadCount);
      },
    );
    convManager.addConversationListener(listener: _conversationListener!);
  }

  void _handleRecalledMessage(String msgID) {
    if (msgID.trim().isEmpty) return;
    FeedService.emitMessageUnsent(externalMsgId: msgID.trim());
  }

  void _setReadyState(bool loggedIn) {
    _isLoggedIn = loggedIn;
    final nextReady = featureEnabled && _isInitialized && _isLoggedIn;
    if (isReadyNotifier.value != nextReady) {
      isReadyNotifier.value = nextReady;
    }
  }

  /// Logs into Tencent Cloud Chat after KatsKlub login using backend-issued UserSig.
  /// Gracefully falls back to Socket.IO DM if disabled or backend returns 503/error.
  Future<bool> loginIfAuthenticated({User? user, bool forceRefresh = false}) async {
    if (!featureEnabled || kIsWeb) return false;
    if (_isLoggingIn) return _isLoggedIn;

    final currentUser = user ?? AuthService.currentMemoryUser ?? await _authService.getSavedUser();
    final myUserId = (currentUser?.id ?? AuthService.currentUserIdSync).trim();
    if (myUserId.isEmpty) return false;

    if (!forceRefresh &&
        _isLoggedIn &&
        _loggedInUserId == myUserId &&
        _userSigExpireAt != null &&
        _userSigExpireAt!.isAfter(DateTime.now().add(const Duration(hours: 2)))) {
      return true;
    }

    _isLoggingIn = true;
    try {
      final initialized = await init();
      if (!initialized) return false;

      // If switching accounts, logout the previous Tencent user first
      if (_isLoggedIn && _loggedInUserId != null && _loggedInUserId != myUserId) {
        try {
          await TencentImSDKPlugin.v2TIMManager.logout();
        } catch (_) {}
        _setReadyState(false);
      }

      final creds = await _fetchUserSigFromBackend();
      if (creds == null) {
        _setReadyState(false);
        return false;
      }

      final loginRes = await TencentImSDKPlugin.v2TIMManager.login(
        userID: creds.userId,
        userSig: creds.userSig,
      );

      if (loginRes.code == 0) {
        _loggedInUserId = creds.userId;
        _userSigExpireAt = creds.expireAt;
        _setReadyState(true);
        _scheduleUserSigRefresh(creds.expireAt);
        debugPrint('[TencentChat] Logged in as uid=${creds.userId}');

        // Best-effort sync of display name & avatar to Tencent profile
        if (currentUser != null) {
          unawaited(_syncSelfProfile(currentUser));
        }
        unawaited(_refreshTotalUnreadCount());
        return true;
      }

      debugPrint(
        '[TencentChat] Login failed (${loginRes.code}): ${loginRes.desc} — using Socket.IO fallback',
      );
      _setReadyState(false);
      return false;
    } catch (e) {
      debugPrint('[TencentChat] Login exception: $e — using Socket.IO fallback');
      _setReadyState(false);
      return false;
    } finally {
      _isLoggingIn = false;
    }
  }

  Future<void> _syncSelfProfile(User user) async {
    try {
      final avatar = (user.avatarUrl ?? '').trim();
      await TencentImSDKPlugin.v2TIMManager.setSelfInfo(
        userFullInfo: V2TimUserFullInfo(
          nickName: user.displayName.isNotEmpty
              ? user.displayName
              : (user.username ?? ''),
          faceUrl: avatar.isNotEmpty ? ApiConfig.assetUrl(avatar) : '',
        ),
      );
    } catch (_) {}
  }

  Future<void> _refreshTotalUnreadCount() async {
    try {
      final res = await TencentImSDKPlugin.v2TIMManager
          .getConversationManager()
          .getTotalUnreadMessageCount();
      if (res.code == 0 && res.data != null) {
        totalUnreadCountNotifier.value = res.data!;
        _totalUnreadController.add(res.data!);
      }
    } catch (_) {}
  }

  Future<({int sdkAppId, String userId, String userSig, DateTime expireAt})?>
      _fetchUserSigFromBackend() async {
    final token = await _authService.getToken();
    final prefs = await SharedPreferences.getInstance();
    final cookie = prefs.getString(AuthService.sessionCookieKey);
    if ((token == null || token.isEmpty) &&
        (cookie == null || cookie.isEmpty)) {
      return null;
    }

    final headers = <String, String>{
      'Accept': 'application/json',
      if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
      if (cookie != null && cookie.isNotEmpty) 'Cookie': cookie,
    };

    try {
      final response = await http
          .get(ApiConfig.uri('/api/tencent-chat/usersig'), headers: headers)
          .timeout(const Duration(seconds: 10));

      if (response.statusCode != 200) {
        debugPrint(
          '[TencentChat] /api/tencent-chat/usersig returned ${response.statusCode} — falling back to Socket.IO DM',
        );
        return null;
      }

      final decoded = jsonDecode(response.body);
      if (decoded is! Map<String, dynamic>) return null;

      final appId = int.tryParse('${decoded['sdkAppId']}') ?? sdkAppId;
      final userId = '${decoded['userId'] ?? ''}'.trim();
      final userSig = '${decoded['userSig'] ?? ''}'.trim();
      final expireRaw = '${decoded['expireAt'] ?? ''}'.trim();
      final expireAt = DateTime.tryParse(expireRaw) ??
          DateTime.now().add(const Duration(days: 7));

      if (userId.isEmpty || userSig.isEmpty) return null;
      return (
        sdkAppId: appId,
        userId: userId,
        userSig: userSig,
        expireAt: expireAt,
      );
    } catch (e) {
      debugPrint('[TencentChat] Failed to fetch UserSig: $e');
      return null;
    }
  }

  void _scheduleUserSigRefresh(DateTime expireAt) {
    _refreshTimer?.cancel();
    final now = DateTime.now();
    // Refresh 2 hours before expiration (minimum 5 minutes delay)
    var delay = expireAt.difference(now) - const Duration(hours: 2);
    if (delay < const Duration(minutes: 5)) {
      delay = const Duration(minutes: 5);
    }
    // Cap timer at 24h to stay resilient across long app lifetimes
    if (delay > const Duration(hours: 24)) {
      delay = const Duration(hours: 24);
    }
    _refreshTimer = Timer(delay, () {
      unawaited(_refreshAndRelogin());
    });
  }

  Future<void> _refreshAndRelogin() async {
    final token = await _authService.getToken();
    if (token == null || token.isEmpty) return;
    await loginIfAuthenticated(forceRefresh: true);
  }

  Future<void> _handleKickedOffline() async {
    await Future<void>.delayed(const Duration(seconds: 3));
    final token = await _authService.getToken();
    if (token == null || token.isEmpty) return;
    await loginIfAuthenticated(forceRefresh: true);
  }

  /// Logs out of Tencent Cloud Chat SDK on KatsKlub logout.
  Future<void> logout() async {
    _refreshTimer?.cancel();
    _refreshTimer = null;
    _loggedInUserId = null;
    _userSigExpireAt = null;
    _peerToThreadId.clear();
    _threadToPeerId.clear();
    _peerUsers.clear();
    totalUnreadCountNotifier.value = 0;
    _setReadyState(false);

    if (!_isInitialized || kIsWeb) return;
    try {
      await TencentImSDKPlugin.v2TIMManager.logout();
      debugPrint('[TencentChat] Logged out');
    } catch (e) {
      debugPrint('[TencentChat] Logout error: $e');
    }
  }

  /// Marks a 1-on-1 Tencent conversation as read.
  Future<void> markC2CAsRead(String peerUserId) async {
    if (!isReady) return;
    final cleanPeer = peerUserId.trim();
    if (cleanPeer.isEmpty) return;
    try {
      await TencentImSDKPlugin.v2TIMManager
          .getMessageManager()
          .markC2CMessageAsRead(userID: cleanPeer);
      unawaited(_refreshTotalUnreadCount());
    } catch (_) {}
  }

  /// Fetches C2C history from Tencent Cloud Chat and maps to KatsKlub DirectMessage list.
  Future<List<DirectMessage>> getC2CHistoryMessages({
    required String peerUserId,
    required int threadId,
    User? peerUser,
    int count = 30,
    String? lastMsgID,
  }) async {
    if (!isReady) return const <DirectMessage>[];
    final cleanPeer = peerUserId.trim();
    if (cleanPeer.isEmpty) return const <DirectMessage>[];

    if (threadId > 0) {
      registerThreadPeer(threadId, cleanPeer, peerUser: peerUser);
    }

    try {
      final res = await TencentImSDKPlugin.v2TIMManager
          .getMessageManager()
          .getC2CHistoryMessageList(
            userID: cleanPeer,
            count: count,
            lastMsgID: lastMsgID,
          );
      if (res.code != 0 || res.data == null) return const <DirectMessage>[];

      final out = <DirectMessage>[];
      for (final raw in res.data!) {
        final mapped = await mapV2TimMessageToDirectMessage(
          raw,
          threadId: threadId,
          peerUser: peerUser ?? _peerUsers[cleanPeer],
        );
        if (mapped != null) {
          out.add(mapped);
        }
      }
      return out;
    } catch (e) {
      debugPrint('[TencentChat] getC2CHistoryMessages error: $e');
      return const <DirectMessage>[];
    }
  }

  /// Sends a C2C text message through Tencent Cloud Chat SDK.
  Future<TencentSendResult> sendTextMessage({
    required String receiverUserId,
    required int threadId,
    required String text,
    Map<String, dynamic>? cloudCustomData,
  }) async {
    if (!isReady) {
      return const TencentSendResult(ok: false, error: 'Tencent Chat not ready');
    }
    try {
      final msgManager = TencentImSDKPlugin.v2TIMManager.getMessageManager();
      final created = await msgManager.createTextMessage(text: text);
      if (created.code != 0 || created.data == null) {
        return TencentSendResult(ok: false, error: created.desc);
      }

      final sendRes = await msgManager.sendMessage(
        id: created.data!.id,
        message: created.data!.messageInfo,
        receiver: receiverUserId,
        groupID: '',
        cloudCustomData: cloudCustomData != null
            ? jsonEncode(cloudCustomData)
            : null,
      );

      if (sendRes.code != 0 || sendRes.data == null) {
        return TencentSendResult(ok: false, error: sendRes.desc);
      }

      final sentMsg = sendRes.data!;
      final mapped = await mapV2TimMessageToDirectMessage(
        sentMsg,
        threadId: threadId,
        peerUser: _peerUsers[receiverUserId],
      );
      return TencentSendResult(
        ok: true,
        tencentMsgId: sentMsg.msgID,
        rawMessage: sentMsg,
        mappedMessage: mapped,
      );
    } catch (e) {
      return TencentSendResult(ok: false, error: e.toString());
    }
  }

  /// Uploads and sends a C2C image message directly through Tencent Cloud Chat SDK (NOT R2).
  Future<TencentSendResult> sendImageMessage({
    required String receiverUserId,
    required int threadId,
    required String imagePath,
    String? imageName,
    Map<String, dynamic>? cloudCustomData,
  }) async {
    if (!isReady) {
      return const TencentSendResult(ok: false, error: 'Tencent Chat not ready');
    }
    try {
      final file = File(imagePath);
      if (!await file.exists()) {
        return const TencentSendResult(ok: false, error: 'Image file not found');
      }
      final size = await file.length();
      if (size > maxImageBytes) {
        return TencentSendResult(
          ok: false,
          error: limitExceededMessage('image'),
        );
      }

      final msgManager = TencentImSDKPlugin.v2TIMManager.getMessageManager();
      final created = await msgManager.createImageMessage(
        imagePath: imagePath,
        imageName: imageName,
      );
      if (created.code != 0 || created.data == null) {
        return TencentSendResult(ok: false, error: created.desc);
      }

      final sendRes = await msgManager.sendMessage(
        id: created.data!.id,
        message: created.data!.messageInfo,
        receiver: receiverUserId,
        groupID: '',
        cloudCustomData: cloudCustomData != null
            ? jsonEncode(cloudCustomData)
            : null,
      );
      if (sendRes.code != 0 || sendRes.data == null) {
        return TencentSendResult(ok: false, error: sendRes.desc);
      }

      final sentMsg = sendRes.data!;
      final attachments = await _extractMediaAttachments(
        sentMsg,
        fallbackName: imageName ?? '',
        fallbackSize: size,
      );
      final mapped = await mapV2TimMessageToDirectMessage(
        sentMsg,
        threadId: threadId,
        peerUser: _peerUsers[receiverUserId],
        resolvedAttachments: attachments,
      );
      return TencentSendResult(
        ok: true,
        tencentMsgId: sentMsg.msgID,
        rawMessage: sentMsg,
        mappedMessage: mapped,
        uploadedAttachments: attachments
            .map(
              (a) => <String, dynamic>{
                'url': a.url,
                'type': a.type,
                'name': a.name,
                'mime': a.mime,
                'size': a.size,
              },
            )
            .toList(),
      );
    } catch (e) {
      return TencentSendResult(ok: false, error: e.toString());
    }
  }

  /// Uploads and sends a C2C voice message directly through Tencent Cloud Chat SDK (NOT R2).
  Future<TencentSendResult> sendVoiceMessage({
    required String receiverUserId,
    required int threadId,
    required String soundPath,
    required int durationSeconds,
    String? displayName,
    Map<String, dynamic>? cloudCustomData,
  }) async {
    if (!isReady) {
      return const TencentSendResult(ok: false, error: 'Tencent Chat not ready');
    }
    try {
      final file = File(soundPath);
      if (!await file.exists()) {
        return const TencentSendResult(ok: false, error: 'Voice file not found');
      }
      final size = await file.length();
      if (size > maxVoiceBytes) {
        return TencentSendResult(
          ok: false,
          error: limitExceededMessage('audio'),
        );
      }

      final msgManager = TencentImSDKPlugin.v2TIMManager.getMessageManager();
      final created = await msgManager.createSoundMessage(
        soundPath: soundPath,
        duration: durationSeconds > 0 ? durationSeconds : 1,
      );
      if (created.code != 0 || created.data == null) {
        return TencentSendResult(ok: false, error: created.desc);
      }

      final sendRes = await msgManager.sendMessage(
        id: created.data!.id,
        message: created.data!.messageInfo,
        receiver: receiverUserId,
        groupID: '',
        cloudCustomData: cloudCustomData != null
            ? jsonEncode(cloudCustomData)
            : null,
      );
      if (sendRes.code != 0 || sendRes.data == null) {
        return TencentSendResult(ok: false, error: sendRes.desc);
      }

      final sentMsg = sendRes.data!;
      final resolvedName = (displayName ?? '').isNotEmpty
          ? displayName!
          : 'Voice message (${durationSeconds > 0 ? durationSeconds : 1}s).m4a';
      final attachments = await _extractMediaAttachments(
        sentMsg,
        fallbackName: resolvedName,
        fallbackSize: size,
      );
      final mapped = await mapV2TimMessageToDirectMessage(
        sentMsg,
        threadId: threadId,
        peerUser: _peerUsers[receiverUserId],
        resolvedAttachments: attachments,
      );
      return TencentSendResult(
        ok: true,
        tencentMsgId: sentMsg.msgID,
        rawMessage: sentMsg,
        mappedMessage: mapped,
        uploadedAttachments: attachments
            .map(
              (a) => <String, dynamic>{
                'url': a.url,
                'type': a.type,
                'name': a.name,
                'mime': a.mime,
                'size': a.size,
              },
            )
            .toList(),
      );
    } catch (e) {
      return TencentSendResult(ok: false, error: e.toString());
    }
  }

  /// Uploads and sends a C2C video message directly through Tencent Cloud Chat SDK (NOT R2).
  Future<TencentSendResult> sendVideoMessage({
    required String receiverUserId,
    required int threadId,
    required String videoPath,
    required String fileName,
    int durationSeconds = 1,
    String? snapshotPath,
    Map<String, dynamic>? cloudCustomData,
  }) async {
    if (!isReady) {
      return const TencentSendResult(ok: false, error: 'Tencent Chat not ready');
    }
    try {
      final file = File(videoPath);
      if (!await file.exists()) {
        return const TencentSendResult(ok: false, error: 'Video file not found');
      }
      final size = await file.length();
      if (size > maxVideoBytes) {
        return TencentSendResult(
          ok: false,
          error: limitExceededMessage('video'),
        );
      }

      final ext = videoPath.contains('.')
          ? videoPath.split('.').last.toLowerCase()
          : 'mp4';
      final resolvedSnapshot = await _ensureVideoSnapshotPath(snapshotPath);

      final msgManager = TencentImSDKPlugin.v2TIMManager.getMessageManager();
      final created = await msgManager.createVideoMessage(
        videoFilePath: videoPath,
        type: ext,
        duration: durationSeconds > 0 ? durationSeconds : 1,
        snapshotPath: resolvedSnapshot,
      );
      if (created.code != 0 || created.data == null) {
        return TencentSendResult(ok: false, error: created.desc);
      }

      final sendRes = await msgManager.sendMessage(
        id: created.data!.id,
        message: created.data!.messageInfo,
        receiver: receiverUserId,
        groupID: '',
        cloudCustomData: cloudCustomData != null
            ? jsonEncode(cloudCustomData)
            : null,
      );
      if (sendRes.code != 0 || sendRes.data == null) {
        return TencentSendResult(ok: false, error: sendRes.desc);
      }

      final sentMsg = sendRes.data!;
      final attachments = await _extractMediaAttachments(
        sentMsg,
        fallbackName: fileName,
        fallbackSize: size,
      );
      final mapped = await mapV2TimMessageToDirectMessage(
        sentMsg,
        threadId: threadId,
        peerUser: _peerUsers[receiverUserId],
        resolvedAttachments: attachments,
      );
      return TencentSendResult(
        ok: true,
        tencentMsgId: sentMsg.msgID,
        rawMessage: sentMsg,
        mappedMessage: mapped,
        uploadedAttachments: attachments
            .map(
              (a) => <String, dynamic>{
                'url': a.url,
                'type': a.type,
                'name': a.name,
                'mime': a.mime,
                'size': a.size,
              },
            )
            .toList(),
      );
    } catch (e) {
      return TencentSendResult(ok: false, error: e.toString());
    }
  }

  /// Uploads and sends a C2C file message directly through Tencent Cloud Chat SDK (NOT R2).
  Future<TencentSendResult> sendFileMessage({
    required String receiverUserId,
    required int threadId,
    required String filePath,
    required String fileName,
    Map<String, dynamic>? cloudCustomData,
  }) async {
    if (!isReady) {
      return const TencentSendResult(ok: false, error: 'Tencent Chat not ready');
    }
    try {
      final file = File(filePath);
      if (!await file.exists()) {
        return const TencentSendResult(ok: false, error: 'File not found');
      }
      final size = await file.length();
      if (size > maxFileBytes) {
        return TencentSendResult(
          ok: false,
          error: limitExceededMessage('file'),
        );
      }

      final msgManager = TencentImSDKPlugin.v2TIMManager.getMessageManager();
      final created = await msgManager.createFileMessage(
        filePath: filePath,
        fileName: fileName,
      );
      if (created.code != 0 || created.data == null) {
        return TencentSendResult(ok: false, error: created.desc);
      }

      final sendRes = await msgManager.sendMessage(
        id: created.data!.id,
        message: created.data!.messageInfo,
        receiver: receiverUserId,
        groupID: '',
        cloudCustomData: cloudCustomData != null
            ? jsonEncode(cloudCustomData)
            : null,
      );
      if (sendRes.code != 0 || sendRes.data == null) {
        return TencentSendResult(ok: false, error: sendRes.desc);
      }

      final sentMsg = sendRes.data!;
      final attachments = await _extractMediaAttachments(
        sentMsg,
        fallbackName: fileName,
        fallbackSize: size,
      );
      final mapped = await mapV2TimMessageToDirectMessage(
        sentMsg,
        threadId: threadId,
        peerUser: _peerUsers[receiverUserId],
        resolvedAttachments: attachments,
      );
      return TencentSendResult(
        ok: true,
        tencentMsgId: sentMsg.msgID,
        rawMessage: sentMsg,
        mappedMessage: mapped,
        uploadedAttachments: attachments
            .map(
              (a) => <String, dynamic>{
                'url': a.url,
                'type': a.type,
                'name': a.name,
                'mime': a.mime,
                'size': a.size,
              },
            )
            .toList(),
      );
    } catch (e) {
      return TencentSendResult(ok: false, error: e.toString());
    }
  }

  /// Ensures a valid PNG snapshot file exists for Tencent `createVideoMessage`.
  Future<String> _ensureVideoSnapshotPath(String? snapshotPath) async {
    if (snapshotPath != null && snapshotPath.isNotEmpty) {
      final f = File(snapshotPath);
      if (await f.exists()) return snapshotPath;
    }
    final dir = await getTemporaryDirectory();
    final placeholder = File('${dir.path}/katsklub_video_thumb.png');
    if (!await placeholder.exists()) {
      // Minimal valid 1x1 dark PNG
      const pngBytes = <int>[
        0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A,
        0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
        0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
        0x08, 0x02, 0x00, 0x00, 0x00, 0x90, 0x77, 0x53,
        0xDE, 0x00, 0x00, 0x00, 0x0C, 0x49, 0x44, 0x41,
        0x54, 0x08, 0xD7, 0x63, 0x60, 0x60, 0x60, 0x00,
        0x00, 0x00, 0x04, 0x00, 0x01, 0x27, 0x34, 0x27,
        0x0A, 0x00, 0x00, 0x00, 0x00, 0x49, 0x45, 0x4E,
        0x44, 0xAE, 0x42, 0x60, 0x82,
      ];
      await placeholder.writeAsBytes(pngBytes, flush: true);
    }
    return placeholder.path;
  }

  Future<void> _handleIncomingV2TimMessage(V2TimMessage msg) async {
    // Only handle 1-on-1 C2C messages here (group chats stay on KatsKlub socket/DB)
    if ((msg.groupID ?? '').isNotEmpty) return;

    final senderId = (msg.sender ?? '').trim();
    final peerId = (msg.userID ?? senderId).trim();
    if (peerId.isEmpty) return;

    final cloudMeta = _parseCloudCustomData(msg.cloudCustomData);
    final customThreadId = int.tryParse('${cloudMeta?['threadId'] ?? ''}') ?? 0;
    final resolvedThreadId =
        customThreadId > 0 ? customThreadId : (_peerToThreadId[peerId] ?? 0);

    final mapped = await mapV2TimMessageToDirectMessage(
      msg,
      threadId: resolvedThreadId,
      peerUser: _peerUsers[peerId],
    );
    if (mapped == null) return;

    _incomingC2CController.add(
      TencentIncomingMessage(
        rawMessage: msg,
        mappedMessage: mapped,
        peerUserId: peerId,
        threadId: resolvedThreadId,
      ),
    );

    if (resolvedThreadId > 0) {
      FeedService.emitExternalDirectMessage(
        DirectMessageEvent(
          threadId: resolvedThreadId,
          message: mapped,
        ),
      );
    }
  }

  static Map<String, dynamic>? _parseCloudCustomData(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        return Map<String, dynamic>.from(
          decoded.map((k, v) => MapEntry(k.toString(), v)),
        );
      }
    } catch (_) {}
    return null;
  }

  /// Extracts attachment URLs from a V2TimMessage, calling `getMessageOnlineUrl`
  /// when Tencent omits online URLs for sound/video/file elements.
  Future<List<DirectMessageAttachment>> _extractMediaAttachments(
    V2TimMessage msg, {
    String fallbackName = '',
    int fallbackSize = 0,
  }) async {
    final attachments = <DirectMessageAttachment>[];
    final msgManager = TencentImSDKPlugin.v2TIMManager.getMessageManager();

    switch (msg.elemType) {
      case MessageElemType.V2TIM_ELEM_TYPE_IMAGE:
        final images = msg.imageElem?.imageList ?? const [];
        String? chosenUrl;
        int chosenSize = fallbackSize;
        // Prefer original (type == 0), then large (type == 2), then any available URL
        for (final preferredType in [0, 2, 1]) {
          for (final img in images) {
            if (img != null &&
                img.type == preferredType &&
                (img.url ?? '').isNotEmpty) {
              chosenUrl = img.url;
              chosenSize = img.size ?? chosenSize;
              break;
            }
          }
          if (chosenUrl != null) break;
        }
        chosenUrl ??= images
            .where((img) => img != null && (img.url ?? '').isNotEmpty)
            .map((img) => img!.url!)
            .firstOrNull;
        if (chosenUrl != null && chosenUrl.isNotEmpty) {
          attachments.add(
            DirectMessageAttachment(
              url: chosenUrl,
              type: 'image',
              name: fallbackName,
              mime: 'image/jpeg',
              size: chosenSize,
            ),
          );
        }
        break;

      case MessageElemType.V2TIM_ELEM_TYPE_SOUND:
        String? url = msg.soundElem?.url;
        if ((url == null || url.isEmpty) && (msg.msgID ?? '').isNotEmpty) {
          try {
            final online = await msgManager.getMessageOnlineUrl(
              message: msg,
              msgID: msg.msgID!,
            );
            url = online.data?.soundElem?.url;
          } catch (_) {}
        }
        final dur = msg.soundElem?.duration ?? 0;
        final name = fallbackName.isNotEmpty
            ? fallbackName
            : (dur > 0 ? 'Voice message (${dur}s).m4a' : 'Voice message.m4a');
        if (url != null && url.isNotEmpty) {
          attachments.add(
            DirectMessageAttachment(
              url: url,
              type: 'audio',
              name: name,
              mime: 'audio/mp4',
              size: msg.soundElem?.dataSize ?? fallbackSize,
            ),
          );
        }
        break;

      case MessageElemType.V2TIM_ELEM_TYPE_VIDEO:
        String? url = msg.videoElem?.videoUrl;
        if ((url == null || url.isEmpty) && (msg.msgID ?? '').isNotEmpty) {
          try {
            final online = await msgManager.getMessageOnlineUrl(
              message: msg,
              msgID: msg.msgID!,
            );
            url = online.data?.videoElem?.videoUrl;
          } catch (_) {}
        }
        if (url != null && url.isNotEmpty) {
          attachments.add(
            DirectMessageAttachment(
              url: url,
              type: 'video',
              name: fallbackName.isNotEmpty ? fallbackName : 'Video.mp4',
              mime: 'video/${msg.videoElem?.videoType ?? 'mp4'}',
              size: msg.videoElem?.videoSize ?? fallbackSize,
            ),
          );
        }
        break;

      case MessageElemType.V2TIM_ELEM_TYPE_FILE:
        String? url = msg.fileElem?.url;
        if ((url == null || url.isEmpty) && (msg.msgID ?? '').isNotEmpty) {
          try {
            final online = await msgManager.getMessageOnlineUrl(
              message: msg,
              msgID: msg.msgID!,
            );
            url = online.data?.fileElem?.url;
          } catch (_) {}
        }
        if (url != null && url.isNotEmpty) {
          final fname = (msg.fileElem?.fileName ?? '').isNotEmpty
              ? msg.fileElem!.fileName!
              : (fallbackName.isNotEmpty ? fallbackName : 'Attachment');
          attachments.add(
            DirectMessageAttachment(
              url: url,
              type: 'file',
              name: fname,
              mime: 'application/octet-stream',
              size: msg.fileElem?.fileSize ?? fallbackSize,
            ),
          );
        }
        break;

      case MessageElemType.V2TIM_ELEM_TYPE_CUSTOM:
        final customRaw = msg.customElem?.data;
        if (customRaw != null && customRaw.isNotEmpty) {
          try {
            final decoded = jsonDecode(customRaw);
            if (decoded is Map &&
                decoded['type'] == 'katsklub_media_bridge' &&
                decoded['attachments'] is List) {
              for (final item in decoded['attachments'] as List) {
                if (item is Map) {
                  final att = DirectMessageAttachment.fromJson(
                    Map<String, dynamic>.from(
                      item.map((k, v) => MapEntry(k.toString(), v)),
                    ),
                  );
                  if (att.url.isNotEmpty) attachments.add(att);
                }
              }
            }
          } catch (_) {}
        }
        break;
    }

    return attachments;
  }

  /// Maps a Tencent `V2TimMessage` into KatsKlub's existing `DirectMessage` model
  /// so bubbles, reactions, themes, and media viewers stay 100% unchanged.
  Future<DirectMessage?> mapV2TimMessageToDirectMessage(
    V2TimMessage msg, {
    required int threadId,
    User? peerUser,
    List<DirectMessageAttachment>? resolvedAttachments,
  }) async {
    final msgIdStr = (msg.msgID ?? '').trim();
    if (msg.status == MessageStatus.V2TIM_MSG_STATUS_LOCAL_REVOKED) {
      UnsentMessages.add(externalMsgId: msgIdStr);
      return null;
    }
    final cloudMeta = _parseCloudCustomData(msg.cloudCustomData);

    // Bridge metadata from old-app socket mirror carries dbMessageId & attachments
    final dbMsgId = int.tryParse('${cloudMeta?['dbMessageId'] ?? ''}') ?? 0;
    final myId = _loggedInUserId ?? AuthService.currentUserIdSync;
    final senderId = (msg.sender ?? '').trim();
    final isSelf = msg.isSelf == true || (myId.isNotEmpty && senderId == myId);

    String body = '';
    if (msg.elemType == MessageElemType.V2TIM_ELEM_TYPE_TEXT) {
      body = msg.textElem?.text ?? '';
    }

    final attachments = resolvedAttachments ??
        await _extractMediaAttachments(msg);

    // If bridge metadata carried R2 attachments alongside text, include them
    if (attachments.isEmpty && cloudMeta?['attachments'] is List) {
      for (final item in cloudMeta!['attachments'] as List) {
        if (item is Map) {
          final att = DirectMessageAttachment.fromJson(
            Map<String, dynamic>.from(
              item.map((k, v) => MapEntry(k.toString(), v)),
            ),
          );
          if (att.url.isNotEmpty) attachments.add(att);
        }
      }
    }

    if (body.trim().isEmpty && attachments.isEmpty) {
      return null;
    }

    final timestampSec = msg.timestamp ?? 0;
    final createdAt = timestampSec > 0
        ? DateTime.fromMillisecondsSinceEpoch(timestampSec * 1000)
            .toUtc()
            .toIso8601String()
        : DateTime.now().toUtc().toIso8601String();

    final sender = isSelf
        ? (AuthService.currentMemoryUser ??
            User(
              id: myId,
              username: msg.nickName ?? myId,
              fullName: msg.nickName ?? myId,
              avatarUrl: msg.faceUrl,
              raw: const <String, dynamic>{},
            ))
        : (peerUser ??
            User(
              id: senderId,
              username: msg.nickName ?? senderId,
              fullName: msg.nickName ?? senderId,
              avatarUrl: msg.faceUrl,
              raw: const <String, dynamic>{},
            ));

    Map<String, dynamic>? extraMeta;
    if (cloudMeta?['metadata'] is Map) {
      extraMeta = Map<String, dynamic>.from(
        (cloudMeta!['metadata'] as Map).map((k, v) => MapEntry(k.toString(), v)),
      );
    }

    MessageReplyRef? parsedReplyTo;
    final rawReply = cloudMeta?['replyTo'];
    if (rawReply is Map) {
      final replyMap = Map<String, dynamic>.from(
        rawReply.map((k, v) => MapEntry(k.toString(), v)),
      );
      parsedReplyTo = MessageReplyRef.fromJson(replyMap);
      if (parsedReplyTo == null) {
        final replyBody = (replyMap['body'] ?? replyMap['text'] ?? '').toString();
        final replySenderId = (replyMap['senderId'] ?? '').toString().trim();
        final replySenderName =
            (replyMap['senderDisplayName'] ?? '').toString().trim();
        if (replyBody.isNotEmpty || replySenderName.isNotEmpty) {
          final replySentByMe = myId.isNotEmpty && replySenderId == myId;
          parsedReplyTo = MessageReplyRef(
            id: int.tryParse('${replyMap['id'] ?? ''}') ?? 0,
            body: replyBody,
            senderDisplayName: replySenderName.isNotEmpty
                ? replySenderName
                : (replySentByMe ? 'You' : 'User'),
            sentByMe: replySentByMe,
          );
        }
      }
    }

    final resolvedId =
        dbMsgId > 0 ? dbMsgId : _stableNegativeId(msgIdStr.isNotEmpty ? msgIdStr : '${senderId}_$timestampSec');

    return DirectMessage(
      id: resolvedId,
      externalMsgId: msgIdStr.isNotEmpty ? msgIdStr : null,
      conversationId: threadId,
      body: body,
      createdAt: createdAt,
      sender: sender,
      sentByMe: isSelf,
      attachment: attachments.isEmpty ? null : attachments.first,
      attachments: List<DirectMessageAttachment>.unmodifiable(attachments),
      seenByOther: msg.isPeerRead == true,
      replyTo: parsedReplyTo,
      metadata: extraMeta,
    );
  }

  static int _stableNegativeId(String seed) {
    int hash = 2166136261;
    for (int i = 0; i < seed.length; i++) {
      hash ^= seed.codeUnitAt(i);
      hash = (hash * 16777619) & 0x7FFFFFFF;
    }
    if (hash == 0) hash = 1;
    // Stay below -10000 to avoid colliding with ChatThreadScreen sentinel IDs (-997, -998, -999)
    return -(hash + 10000);
  }

  /// Merges existing DB messages with Tencent C2C history messages,
  /// deduplicating by `id` and `externalMsgId`, and ordering chronologically.
  /// Leaves out unsent messages and Tencent copies from a chat the user deleted.
  static List<DirectMessage> mergeAndDeduplicateMessages({
    required List<DirectMessage> dbMessages,
    required List<DirectMessage> tencentMessages,
  }) {
    final merged = <DirectMessage>[];
    final seenIds = <int>{};
    final seenExternalIds = <String>{};

    // 1. Keep all DB messages first (authoritative for reactions, edits, replies, and old history)
    for (final m in dbMessages) {
      if (UnsentMessages.isUnsent(m)) continue;
      if (m.id > 0 && !seenIds.add(m.id)) continue;
      final ext = (m.externalMsgId ?? '').trim();
      if (ext.isNotEmpty) {
        seenExternalIds.add(ext);
      }
      merged.add(m);
    }

    // 2. Append any Tencent messages not already present in DB history
    for (final tm in tencentMessages) {
      if (UnsentMessages.hidesTencentCopy(tm)) continue;
      if (tm.id > 0 && seenIds.contains(tm.id)) continue;
      final ext = (tm.externalMsgId ?? '').trim();
      if (ext.isNotEmpty && seenExternalIds.contains(ext)) continue;

      if (tm.id > 0) seenIds.add(tm.id);
      if (ext.isNotEmpty) seenExternalIds.add(ext);
      merged.add(tm);
    }

    merged.sort((a, b) {
      final ta = DateTime.tryParse(a.createdAt)?.millisecondsSinceEpoch ?? 0;
      final tb = DateTime.tryParse(b.createdAt)?.millisecondsSinceEpoch ?? 0;
      if (ta != tb) return ta.compareTo(tb);
      return a.id.compareTo(b.id);
    });

    return merged;
  }

  /// Checks whether `incoming` is already represented in `existing` by DB id or externalMsgId.
  static bool isDuplicateMessage(
    List<DirectMessage> existing,
    DirectMessage incoming,
  ) {
    final incomingExt = (incoming.externalMsgId ?? '').trim();
    for (final m in existing) {
      if (incoming.id > 0 && m.id == incoming.id) return true;
      if (incomingExt.isNotEmpty &&
          (m.externalMsgId ?? '').trim() == incomingExt) {
        return true;
      }
    }
    return false;
  }
}
