import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import '../models/voice_room.dart';
import '../services/voice_room_controller.dart';
import 'custom_icons.dart';
import 'special_name_text.dart';

/// Isolated, high-performance live chat stream for Voice Rooms.
///
/// Rebuilds ONLY when the chat message list or room owner/admin roles actually
/// change—ignoring high-frequency speaking pulses, seat updates, and timers in
/// [VoiceRoomController].
class VoiceRoomChatStream extends StatefulWidget {
  const VoiceRoomChatStream({
    super.key,
    required this.controller,
  });

  final VoiceRoomController controller;

  @override
  State<VoiceRoomChatStream> createState() => _VoiceRoomChatStreamState();
}

class _VoiceRoomChatStreamState extends State<VoiceRoomChatStream> {
  final ScrollController _scrollController = ScrollController();
  final ValueNotifier<int> _unreadCount = ValueNotifier<int>(0);
  final ValueNotifier<bool> _showTopFade = ValueNotifier<bool>(false);

  List<VoiceRoomMessage> _messages = const [];
  String _hostId = '';
  Set<String> _adminIds = const {};

  int _lastCount = 0;
  int _lastMessagesVersion = -1;
  String? _lastFirstId;
  String? _lastLastId;
  String _lastAdminsSignature = '';
  bool _autoScrollInProgress = false;
  bool _pinnedToBottom = true;
  bool _isUserDragging = false;
  int _scrollEpoch = 0;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
    _syncFromController(initial: true);
    widget.controller.addListener(_onControllerChanged);
  }

  @override
  void didUpdateWidget(covariant VoiceRoomChatStream oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onControllerChanged);
      widget.controller.addListener(_onControllerChanged);
      _syncFromController(initial: false);
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onControllerChanged);
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    _unreadCount.dispose();
    _showTopFade.dispose();
    super.dispose();
  }

  void _updateTopFade() {
    final shouldShow =
        _scrollController.hasClients && _scrollController.position.pixels > 2.0;
    if (_showTopFade.value != shouldShow) {
      _showTopFade.value = shouldShow;
    }
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    _updateTopFade();
    final pos = _scrollController.position;
    final distFromBottom = pos.maxScrollExtent - pos.pixels;
    if (distFromBottom <= 40.0) {
      _pinnedToBottom = true;
      if (_unreadCount.value != 0) {
        _unreadCount.value = 0;
      }
    } else if (_isUserDragging || !_autoScrollInProgress) {
      _pinnedToBottom = false;
    }
  }

  void _jumpToBottomSettled({int maxRetries = 6}) {
    final epoch = ++_scrollEpoch;
    _pinnedToBottom = true;
    _autoScrollInProgress = true;

    void step(int attempt) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || epoch != _scrollEpoch || _isUserDragging) {
          if (epoch == _scrollEpoch) _autoScrollInProgress = false;
          return;
        }
        if (!_scrollController.hasClients) {
          if (attempt < maxRetries) {
            step(attempt + 1);
          } else {
            _autoScrollInProgress = false;
          }
          return;
        }
        final pos = _scrollController.position;
        final target = pos.maxScrollExtent;
        final gap = (target - pos.pixels).abs();
        if (gap > 0.5) {
          try {
            _scrollController.jumpTo(target);
          } catch (_) {
            if (epoch == _scrollEpoch) _autoScrollInProgress = false;
            return;
          }
        }
        _updateTopFade();
        // Verify on the next frame in case newly materialized items or loaded
        // images expanded maxScrollExtent past the visible bottom.
        final remaining = _scrollController.hasClients
            ? (_scrollController.position.maxScrollExtent -
                    _scrollController.position.pixels)
                .abs()
            : 0.0;
        if ((attempt == 0 && remaining > 0.5) ||
            (remaining > 0.5 && attempt < maxRetries)) {
          step(attempt + 1);
        } else {
          _autoScrollInProgress = false;
        }
      });
    }

    step(0);
  }

  void _scrollToBottom() {
    HapticFeedback.lightImpact();
    _unreadCount.value = 0;
    _isUserDragging = false;
    _jumpToBottomSettled();
  }

  void _onControllerChanged() {
    if (!mounted) return;
    _syncFromController(initial: false);
  }

  void _syncFromController({required bool initial}) {
    final msgs = widget.controller.messages;
    final count = msgs.length;
    final messagesVersion = widget.controller.messagesVersion;
    final firstId = count > 0 ? msgs.first.id : null;
    final lastId = count > 0 ? msgs.last.id : null;

    final room = widget.controller.currentRoom;
    final hostId = room?.host.id.toString() ?? '';
    final admins = room?.admins ?? const <VoiceRoomUser>[];
    final adminsSig = admins.isEmpty
        ? ''
        : admins.map((a) => a.id.toString()).join(',');

    final messagesChanged =
        count != _lastCount ||
        messagesVersion != _lastMessagesVersion ||
        firstId != _lastFirstId ||
        lastId != _lastLastId;
    final rolesChanged = hostId != _hostId || adminsSig != _lastAdminsSignature;

    if (!initial && !messagesChanged && !rolesChanged) {
      return;
    }

    final wasEmpty = _lastCount == 0;
    final hasNewMessage = count > 0 && (count != _lastCount || lastId != _lastLastId);
    final addedDelta = count > _lastCount ? (count - _lastCount) : 1;

    // Measure BEFORE setState() so a newly added tall bubble doesn't inflate
    // maxScrollExtent and falsely look like the user scrolled up.
    final bool wasNearBottom = !_scrollController.hasClients ||
        (_scrollController.position.maxScrollExtent -
                _scrollController.position.pixels) <=
            120.0;
    final myId = widget.controller.currentUser?.id.toString();
    final isFromMe = myId != null &&
        count > 0 &&
        !msgs.last.isSystem &&
        msgs.last.sender.id.toString() == myId;

    _lastCount = count;
    _lastMessagesVersion = messagesVersion;
    _lastFirstId = firstId;
    _lastLastId = lastId;
    _hostId = hostId;
    _lastAdminsSignature = adminsSig;
    if (rolesChanged || initial) {
      _adminIds = admins.map((a) => a.id.toString()).toSet();
    }
    _messages = List<VoiceRoomMessage>.unmodifiable(msgs);

    if (!initial && mounted) {
      setState(() {});
    }

    if (hasNewMessage) {
      final shouldAutoScroll =
          wasEmpty || wasNearBottom || isFromMe || _autoScrollInProgress || _pinnedToBottom;
      if (shouldAutoScroll) {
        if (_unreadCount.value != 0) _unreadCount.value = 0;
        _isUserDragging = false;
        _jumpToBottomSettled();
      } else {
        _unreadCount.value = (_unreadCount.value + addedDelta).clamp(1, 99);
      }
    }
  }

  static Shader _noFadeShader(Rect bounds) {
    return const LinearGradient(
      colors: [Colors.white, Colors.white],
    ).createShader(bounds);
  }

  static Shader _topFadeShader(Rect bounds) {
    return const LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [
        Colors.transparent,
        Colors.white,
        Colors.white,
      ],
      stops: [0.0, 0.08, 1.0],
    ).createShader(bounds);
  }

  @override
  Widget build(BuildContext context) {
    final listChild = Padding(
      padding: EdgeInsets.symmetric(horizontal: 14.w),
      child: NotificationListener<Notification>(
        onNotification: (notification) {
          if (notification is ScrollStartNotification &&
              notification.dragDetails != null) {
            _isUserDragging = true;
            _scrollEpoch++;
            _autoScrollInProgress = false;
          } else if (notification is ScrollEndNotification) {
            _isUserDragging = false;
            _onScroll();
          } else if (notification is ScrollMetricsNotification) {
            _updateTopFade();
            // When an avatar/image loads asynchronously inside the last
            // bubble and expands maxScrollExtent, keep the bottom visible
            // if the user was pinned to the bottom.
            if (_pinnedToBottom &&
                !_isUserDragging &&
                !_autoScrollInProgress) {
              final m = notification.metrics;
              if ((m.maxScrollExtent - m.pixels) > 0.5) {
                _jumpToBottomSettled(maxRetries: 3);
              }
            }
          }
          return false;
        },
        child: ListView.builder(
          controller: _scrollController,
          padding: EdgeInsets.only(top: 6.h, bottom: 4.h),
          physics: const ClampingScrollPhysics(),
          addAutomaticKeepAlives: false,
          addRepaintBoundaries: true,
          itemCount: _messages.length,
          itemBuilder: (context, index) {
            final msg = _messages[index];
            if (msg.isSystem) {
              return _SystemChatBubble(
                key: ValueKey(msg.id),
                msg: msg,
              );
            }
            final senderId = msg.sender.id.toString();
            return _UserChatBubble(
              key: ValueKey(msg.id),
              msg: msg,
              isOwner: _hostId.isNotEmpty && _hostId == senderId,
              isAdmin: _adminIds.contains(senderId),
            );
          },
        ),
      ),
    );

    return Stack(
      children: [
        RepaintBoundary(
          child: ValueListenableBuilder<bool>(
            valueListenable: _showTopFade,
            child: listChild,
            builder: (_, showFade, child) {
              return ShaderMask(
                shaderCallback: showFade ? _topFadeShader : _noFadeShader,
                blendMode: BlendMode.dstIn,
                child: child,
              );
            },
          ),
        ),
        Positioned(
          left: 14.w,
          bottom: 6.h,
          child: ValueListenableBuilder<int>(
            valueListenable: _unreadCount,
            builder: (_, unread, __) {
              if (unread <= 0) return const SizedBox.shrink();
              final label = unread > 1 ? '$unread new messages' : 'New messages';
              return GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: _scrollToBottom,
                child: Container(
                  padding: EdgeInsets.symmetric(horizontal: 10.w, vertical: 4.5.h),
                  decoration: BoxDecoration(
                    color: const Color(0xEB1C1D22),
                    borderRadius: BorderRadius.circular(14.r),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.14),
                      width: 0.7,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.28),
                        blurRadius: 8,
                        offset: const Offset(0, 2),
                      ),
                    ],
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        label,
                        style: TextStyle(
                          fontFamily: 'SF Pro Rounded',
                          color: const Color(0xFF2CC5F8),
                          fontSize: 10.5.sp,
                          fontWeight: FontWeight.w500,
                          height: 1.1,
                        ),
                      ),
                      SizedBox(width: 3.w),
                      Icon(
                        Icons.arrow_downward_rounded,
                        color: const Color(0xFF2CC5F8),
                        size: 12.r,
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _SystemChatBubble extends StatelessWidget {
  const _SystemChatBubble({
    super.key,
    required this.msg,
  });

  final VoiceRoomMessage msg;

  static final RegExp _noticePrefixRe = RegExp(r'^Notice:\s*');
  static final RegExp _settingsPrefixRe = RegExp(r'^Settings:\s*');
  static final RegExp _systemPrefixRe = RegExp(r'^System:\s*');
  static const String _followSuffix = ' followed the room';

  @override
  Widget build(BuildContext context) {
    final text = msg.message;
    final isFollowRoom = text.endsWith(_followSuffix);

    if (isFollowRoom) {
      final followerDisplay =
          text.substring(0, text.length - _followSuffix.length);
      final followerNameStyle = TextStyle(
        color: Colors.white.withValues(alpha: 0.65),
        fontSize: 11.5.sp,
        fontWeight: FontWeight.w400,
        height: 1.32,
      );
      return Align(
        alignment: Alignment.centerLeft,
        child: Container(
          margin: EdgeInsets.symmetric(vertical: 2.5.h),
          padding: EdgeInsets.symmetric(horizontal: 10.w, vertical: 5.5.h),
          decoration: BoxDecoration(
            color: const Color(0xFF212227),
            borderRadius: BorderRadius.circular(10),
          ),
          child: RichText(
            text: TextSpan(
              children: [
                if (SpecialNameText.isSpecial(msg.sender.username))
                  WidgetSpan(
                    alignment: PlaceholderAlignment.baseline,
                    baseline: TextBaseline.alphabetic,
                    child: SpecialNameText(
                      username: msg.sender.username,
                      roleTitle: msg.sender.roleTitle,
                      displayName: followerDisplay,
                      style: followerNameStyle,
                    ),
                  )
                else
                  TextSpan(
                    text: followerDisplay,
                    style: followerNameStyle,
                  ),
                TextSpan(
                  text: _followSuffix,
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 11.5.sp,
                    fontWeight: FontWeight.w400,
                    height: 1.32,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final isFlirt = text.contains('flirted with');
    final isGift = !isFlirt && text.contains('sent');
    final isNotice = text.startsWith('Notice:') || msg.sender.username == 'Notice';
    final isSettings = text.startsWith('Settings:') || msg.sender.username == 'Settings';
    final isRegulations = text.contains('strictly forbidden') || text.contains('Regulations');
    final isHq = text.contains('high quality mode');
    final isMusic = text.contains('🎵') || text.toLowerCase().contains('queued');

    Color accentColor = const Color(0xFFFFD166);
    String badgePrefix = 'System: ';
    String contentText = text;

    if (isFlirt) {
      accentColor = const Color(0xFFFF4D8D);
      badgePrefix = '';
    } else if (isMusic) {
      badgePrefix = '';
    } else if (isNotice) {
      badgePrefix = 'Notice: ';
      contentText = text.replaceFirst(_noticePrefixRe, '');
    } else if (isSettings) {
      badgePrefix = 'Settings: ';
      contentText = text.replaceFirst(_settingsPrefixRe, '');
    } else if (isRegulations || isHq) {
      badgePrefix = 'System: ';
      contentText = text.replaceFirst(_systemPrefixRe, '');
    } else {
      contentText = text.replaceFirst(_systemPrefixRe, '');
    }

    return Container(
      margin: EdgeInsets.symmetric(vertical: 2.5.h),
      padding: EdgeInsets.symmetric(horizontal: 10.w, vertical: 5.5.h),
      decoration: BoxDecoration(
        color: const Color(0xFF212227),
        borderRadius: BorderRadius.circular(10),
      ),
      child: isFlirt
          ? Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.favorite_rounded,
                  color: accentColor,
                  size: 13.r,
                ),
                SizedBox(width: 5.w),
                Flexible(
                  child: Text(
                    text.replaceFirst('💘 ', ''),
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.95),
                      fontSize: 11.5.sp,
                      fontWeight: FontWeight.w400,
                      fontFamily: 'SF Pro Rounded',
                    ),
                  ),
                ),
              ],
            )
          : isGift
              ? Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    CustomIcons.giftBox(color: accentColor, size: 12),
                    SizedBox(width: 5.w),
                    Flexible(
                      child: Text(
                        text,
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.95),
                          fontSize: 11.5.sp,
                          fontWeight: FontWeight.w400,
                        ),
                      ),
                    ),
                  ],
                )
              : isMusic
                  ? Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.queue_music_rounded, color: accentColor, size: 14.r),
                        SizedBox(width: 5.w),
                        Flexible(
                          child: Text(
                            text,
                            style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.95),
                              fontSize: 11.5.sp,
                              fontWeight: FontWeight.w400,
                              fontFamily: 'SF Pro Rounded',
                            ),
                          ),
                        ),
                      ],
                    )
                  : RichText(
                      text: TextSpan(
                        children: [
                          WidgetSpan(
                            alignment: PlaceholderAlignment.middle,
                            child: Padding(
                              padding: EdgeInsets.only(right: 4.w),
                              child: Icon(
                                isNotice
                                    ? Icons.volume_up_rounded
                                    : Icons.notifications_rounded,
                                color: const Color(0xFFFFD166),
                                size: 13.r,
                              ),
                            ),
                          ),
                          TextSpan(
                            text: badgePrefix,
                            style: TextStyle(
                              color: const Color(0xFFFFD166),
                              fontSize: 11.5.sp,
                              fontWeight: FontWeight.w400,
                              fontFamily: 'SF Pro Rounded',
                            ),
                          ),
                          TextSpan(
                            text: contentText,
                            style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.95),
                              fontSize: 11.5.sp,
                              fontWeight: FontWeight.w400,
                              height: 1.32,
                            ),
                          ),
                        ],
                      ),
                    ),
    );
  }
}

class _UserChatBubble extends StatelessWidget {
  const _UserChatBubble({
    super.key,
    required this.msg,
    required this.isOwner,
    required this.isAdmin,
  });

  final VoiceRoomMessage msg;
  final bool isOwner;
  final bool isAdmin;

  static bool _isMediaUrl(String value) {
    if (!value.startsWith('http')) return false;
    return value.contains('.gif') ||
        value.contains('giphy.com') ||
        value.contains('tenor.com') ||
        value.contains('/attachments/') ||
        value.contains('.webp') ||
        value.contains('.png') ||
        value.contains('.jpg') ||
        value.contains('.jpeg');
  }

  static bool _isAnimatedMedia(String value) {
    return value.contains('.gif') ||
        value.contains('giphy.com') ||
        value.contains('tenor.com');
  }

  Widget _buildInitialAvatar() {
    return Container(
      color: const Color(0xFFFF7A45),
      alignment: Alignment.center,
      child: Text(
        msg.sender.fullName.isNotEmpty
            ? msg.sender.fullName[0].toUpperCase()
            : '?',
        style: TextStyle(
          color: Colors.white,
          fontSize: 7.5.sp,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final avatarUrl = msg.sender.avatarUrl.trim();
    final isMedia = !msg.isGiftMessage && _isMediaUrl(msg.message);

    return Container(
      margin: EdgeInsets.symmetric(vertical: 2.5.h),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          // 1. User Header: Lite Avatar + Name + Owner/Admin Badge + Charm Badge
          Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              ClipOval(
                child: SizedBox(
                  width: 14.r,
                  height: 14.r,
                  child: avatarUrl.isNotEmpty
                      ? CachedNetworkImage(
                          imageUrl: avatarUrl,
                          width: 14.r,
                          height: 14.r,
                          memCacheWidth: 48,
                          memCacheHeight: 48,
                          fadeInDuration: Duration.zero,
                          fadeOutDuration: Duration.zero,
                          fit: BoxFit.cover,
                          placeholder: (_, __) => const ColoredBox(
                            color: Colors.white12,
                          ),
                          errorWidget: (_, __, ___) => _buildInitialAvatar(),
                        )
                      : _buildInitialAvatar(),
                ),
              ),
              SizedBox(width: 4.5.w),
              Flexible(
                child: SpecialNameText(
                  username: msg.sender.username,
                  roleTitle: msg.sender.roleTitle,
                  displayName: msg.sender.fullName.isNotEmpty
                      ? msg.sender.fullName
                      : msg.sender.username,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.92),
                    fontSize: 11.5.sp,
                    fontWeight: FontWeight.w400,
                  ),
                ),
              ),
              if (isOwner) ...[
                SizedBox(width: 4.w),
                Container(
                  padding: EdgeInsets.symmetric(
                    horizontal: 5.5.w,
                    vertical: 1.5.h,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFEAB308),
                    borderRadius: BorderRadius.circular(999.r),
                  ),
                  child: Text(
                    'Owner',
                    style: TextStyle(
                      fontFamily: 'SF Pro Rounded',
                      color: Colors.white,
                      fontSize: 8.5.sp,
                      fontWeight: FontWeight.w400,
                      height: 1.0,
                    ),
                  ),
                ),
              ] else if (isAdmin) ...[
                SizedBox(width: 4.w),
                Container(
                  padding: EdgeInsets.symmetric(
                    horizontal: 5.5.w,
                    vertical: 1.5.h,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFF38BDF8),
                    borderRadius: BorderRadius.circular(999.r),
                  ),
                  child: Text(
                    'Admin',
                    style: TextStyle(
                      fontFamily: 'SF Pro Rounded',
                      color: Colors.white,
                      fontSize: 8.5.sp,
                      fontWeight: FontWeight.w400,
                      height: 1.0,
                    ),
                  ),
                ),
              ],
              SizedBox(width: 4.w),
              Image.asset(
                msg.sender.charmBadgeAsset,
                height: 11.5.h,
                cacheHeight: 36,
                gaplessPlayback: true,
                fit: BoxFit.contain,
                errorBuilder: (_, __, ___) => const SizedBox.shrink(),
              ),
            ],
          ),
          SizedBox(height: 3.h),

          // 2. Message Bubble (Gift message, Media, or Text)
          if (msg.isGiftMessage)
            Padding(
              padding: EdgeInsets.only(left: 18.w),
              child: Container(
                padding: EdgeInsets.symmetric(horizontal: 10.w, vertical: 6.h),
                decoration: BoxDecoration(
                  color: const Color(0xFF212227),
                  borderRadius: BorderRadius.circular(12.r),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    RichText(
                      text: TextSpan(
                        style: TextStyle(
                          fontFamily: 'SF Pro Rounded',
                          color: Colors.white.withValues(alpha: 0.94),
                          fontSize: 11.5.sp,
                          fontWeight: FontWeight.w400,
                          height: 1.32,
                        ),
                        children: [
                          WidgetSpan(
                            alignment: PlaceholderAlignment.middle,
                            child: Padding(
                              padding: EdgeInsets.only(right: 4.w),
                              child: CustomIcons.giftBox(
                                color: const Color(0xFFFFB800),
                                size: 12,
                              ),
                            ),
                          ),
                          const TextSpan(text: 'Send '),
                          if (msg.giftReceiver != null &&
                              SpecialNameText.isSpecial(
                                  msg.giftReceiver!.username))
                            WidgetSpan(
                              alignment: PlaceholderAlignment.baseline,
                              baseline: TextBaseline.alphabetic,
                              child: SpecialNameText(
                                username: msg.giftReceiver!.username,
                                roleTitle: msg.giftReceiver!.roleTitle,
                                displayName: msg.giftReceiver!.fullName,
                                style: TextStyle(
                                  fontFamily: 'SF Pro Rounded',
                                  color: Colors.white.withValues(alpha: 0.94),
                                  fontSize: 11.5.sp,
                                  fontWeight: FontWeight.w400,
                                  height: 1.32,
                                ),
                              ),
                            )
                          else
                            TextSpan(
                              text: msg.giftReceiver?.fullName ?? '',
                            ),
                          const TextSpan(text: ' '),
                          TextSpan(
                            text: '${msg.gift?.name ?? 'Gift'} x${msg.giftQuantity}',
                          ),
                          if (msg.giftComboCount > 1)
                            TextSpan(
                              text: ' (${msg.giftComboCount} combo)',
                            ),
                          TextSpan(
                            text: ', ${msg.gift?.chatCaption ?? ''}',
                          ),
                        ],
                      ),
                    ),
                    Container(
                      margin: EdgeInsets.symmetric(vertical: 4.5.h),
                      width: 150.w,
                      height: 0.7,
                      color: Colors.white.withValues(alpha: 0.14),
                    ),
                    RichText(
                      text: TextSpan(
                        style: TextStyle(
                          fontFamily: 'SF Pro Rounded',
                          fontSize: 10.5.sp,
                          fontWeight: FontWeight.w400,
                          height: 1.25,
                        ),
                        children: [
                          TextSpan(
                            text: 'Receiver received ',
                            style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.90),
                              fontWeight: FontWeight.w400,
                            ),
                          ),
                          if (msg.rebateCoins > 0) ...[
                            TextSpan(
                              text: 'Gold +${msg.rebateCoins}',
                              style: const TextStyle(
                                color: Color(0xFFFFD166),
                                fontWeight: FontWeight.w400,
                              ),
                            ),
                            TextSpan(
                              text: ', ',
                              style: TextStyle(
                                color: Colors.white.withValues(alpha: 0.90),
                                fontWeight: FontWeight.w400,
                              ),
                            ),
                          ],
                          TextSpan(
                            text: 'Charm +${msg.charmGained}',
                            style: const TextStyle(
                              color: Color(0xFFFFD166),
                              fontWeight: FontWeight.w400,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            )
          else
            Padding(
              padding: EdgeInsets.only(left: 18.w),
              child: Container(
                padding: isMedia
                    ? EdgeInsets.all(3.r)
                    : EdgeInsets.symmetric(horizontal: 10.w, vertical: 5.5.h),
                decoration: BoxDecoration(
                  color: const Color(0xFF212227),
                  borderRadius: BorderRadius.circular(12.r),
                ),
                child: isMedia
                    ? ClipRRect(
                        borderRadius: BorderRadius.circular(9.r),
                        child: CachedNetworkImage(
                          imageUrl: msg.message,
                          height: 95.h,
                          memCacheHeight: _isAnimatedMedia(msg.message) ? null : 285,
                          fadeInDuration: Duration.zero,
                          fadeOutDuration: Duration.zero,
                          fit: BoxFit.cover,
                          placeholder: (_, __) => Container(
                            width: 95.w,
                            height: 95.h,
                            color: Colors.white10,
                            child: const Center(
                              child: SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Color(0xFFFF7A45),
                                ),
                              ),
                            ),
                          ),
                          errorWidget: (_, __, ___) => const Icon(
                            Icons.broken_image_rounded,
                            color: Colors.white38,
                            size: 24,
                          ),
                        ),
                      )
                    : Text(
                        msg.message,
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.95),
                          fontSize: 11.5.sp,
                          fontWeight: FontWeight.w400,
                          height: 1.28,
                        ),
                      ),
              ),
            ),
        ],
      ),
    );
  }
}
