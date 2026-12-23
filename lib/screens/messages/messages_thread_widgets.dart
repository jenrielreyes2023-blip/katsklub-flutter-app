import 'dart:async';
import 'dart:convert';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:http/http.dart' as http;

import '../../config/api_config.dart';
import '../../models/voice_room.dart';
import '../../services/auth_service.dart';
import '../../services/feed_service.dart';
import '../../services/presence_service.dart';
import '../../services/voice_room_controller.dart';
import '../../theme/app_text_styles.dart';
import '../../utils/emoji_presentation.dart';
import '../../widgets/loading_skeletons.dart';
import '../../widgets/presence_avatar_dot.dart';
import '../../widgets/special_name_text.dart';
import '../../widgets/user_avatar_with_frame.dart';
import '../../widgets/voice_room_chat_toast.dart';
import '../voice_room/voice_room_pin_screen.dart';

enum MessagesPageState { general, groups, requests, archived }

class MessagesPageHeader extends StatelessWidget {
  const MessagesPageHeader({required this.onBack});

  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    return Container(
      color: Theme.of(context).colorScheme.surface,
      height: 54,
      child: Row(
        children: [
          IconButton(
            padding: const EdgeInsets.only(left: 14),
            icon: Icon(
              Icons.arrow_back_rounded,
              color: Theme.of(context).colorScheme.onSurface,
              size: 26,
            ),
            onPressed: onBack ?? () => Navigator.of(context).maybePop(),
          ),
          Expanded(
            child: Center(
              child: Text(
                'Messages',
                style: TextStyle(fontFamily: 'SF Pro Rounded',
                  color: Theme.of(context).colorScheme.onSurface,
                  fontSize: 15.sp,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ),
          const SizedBox(width: 48),
        ],
      ),
    );
  }
}


class MessagesTabPicker extends StatelessWidget {
  const MessagesTabPicker({
    super.key,
    required this.selectedState,
    required this.threads,
    required this.onSelect,
  });

  final MessagesPageState selectedState;
  final List<MessageThread> threads;
  final ValueChanged<MessagesPageState> onSelect;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    // Single pass over threads instead of 4 separate .where() filters
    int generalBadge = 0;
    int groupsBadge = 0;
    int requestsBadge = 0;
    int archivedBadge = 0;
    for (final t in threads) {
      if (t.isRequested) {
        requestsBadge++;
      } else if (t.isArchived) {
        if (t.unreadCount > 0) archivedBadge++;
      } else if (t.isActive && t.unreadCount > 0) {
        if (t.isGroup) {
          groupsBadge++;
        } else {
          generalBadge++;
        }
      }
    }

    final tabs = [
      ('Chats', MessagesPageState.general, generalBadge),
      ('Groups', MessagesPageState.groups, groupsBadge),
      ('Requests', MessagesPageState.requests, requestsBadge),
      ('Archived', MessagesPageState.archived, archivedBadge),
    ];

    final selectedIndex = selectedState == MessagesPageState.general
        ? 0
        : (selectedState == MessagesPageState.groups
            ? 1
            : (selectedState == MessagesPageState.requests ? 2 : 3));

    return Container(
      height: 42,
      padding: const EdgeInsets.all(3.5),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E1F21) : const Color(0xFFF0F2F5),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(
          color: isDark ? const Color(0xFF2C2D30) : const Color(0xFFE4E6EB),
          width: 1,
        ),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final tabWidth = constraints.maxWidth / tabs.length;

          return Stack(
            children: [
              AnimatedPositioned(
                duration: const Duration(milliseconds: 240),
                curve: Curves.easeOutCubic,
                left: selectedIndex * tabWidth,
                top: 0,
                bottom: 0,
                width: tabWidth,
                child: Container(
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [Color(0xFFFF7A45), Color(0xFFF97316)],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    borderRadius: BorderRadius.circular(18),
                    boxShadow: [
                      BoxShadow(
                        color: const Color(0xFFFF7A45).withValues(alpha: 0.35),
                        blurRadius: 8,
                        offset: const Offset(0, 2),
                      ),
                    ],
                  ),
                ),
              ),
              Row(
                children: List.generate(tabs.length, (index) {
                  final tab = tabs[index];
                  final isSelected = selectedIndex == index;
                  final label = tab.$1;
                  final state = tab.$2;
                  final badge = tab.$3;

                  return Expanded(
                    child: Material(
                      color: Colors.transparent,
                      child: InkWell(
                        borderRadius: BorderRadius.circular(18),
                        splashColor: Colors.transparent,
                        highlightColor: Colors.transparent,
                        onTap: () {
                          if (selectedState != state) {
                            HapticFeedback.selectionClick();
                            onSelect(state);
                          }
                        },
                        child: Center(
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Flexible(
                                child: AnimatedDefaultTextStyle(
                                  duration: const Duration(milliseconds: 180),
                                  style: TextStyle(
                                    fontFamily: 'SF Pro Rounded',
                                    color: isSelected
                                        ? Colors.white
                                        : (isDark
                                            ? const Color(0xFF9CA3AF)
                                            : const Color(0xFF6B7280)),
                                    fontWeight: isSelected
                                        ? FontWeight.w700
                                        : FontWeight.w600,
                                    fontSize: 12.sp,
                                  ),
                                  child: Text(
                                    label,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ),
                              if (badge > 0) ...[
                                const SizedBox(width: 4),
                                AnimatedContainer(
                                  duration: const Duration(milliseconds: 180),
                                  constraints:
                                      const BoxConstraints(minWidth: 16),
                                  height: 16,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 4.5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: isSelected
                                        ? Colors.white
                                        : const Color(0xFFEF4444),
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                  alignment: Alignment.center,
                                  child: Text(
                                    badge > 99 ? '99+' : '$badge',
                                    style: TextStyle(
                                      fontFamily: 'SF Pro Rounded',
                                      color: isSelected
                                          ? const Color(0xFFFF7A45)
                                          : Colors.white,
                                      fontWeight: FontWeight.w800,
                                      fontSize: 9.5.sp,
                                      height: 1.0,
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                }),
              ),
            ],
          );
        },
      ),
    );
  }
}

const String _kPinOutlineSvg =
    '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">'
    '<path d="M12 17v5"/>'
    '<path d="M9 10.76a2 2 0 0 1-1.11 1.79l-1.78.9A2 2 0 0 0 5 15.24V16a1 1 0 0 0 1 1h12a1 1 0 0 0 1-1v-.76a2 2 0 0 0-1.11-1.79l-1.78-.9A2 2 0 0 1 15 10.76V7a1 1 0 0 1 1-1 2 2 0 0 0 0-4H8a2 2 0 0 0 0 4 1 1 0 0 1 1 1z"/>'
    '</svg>';

const String _kPinFilledSvg =
    '<svg viewBox="0 0 24 24" fill="currentColor">'
    '<path d="M16 3a2 2 0 0 1 1.41 3.41l-.41.42v3.93a1 1 0 0 0 .55.89l1.79.9A3 3 0 0 1 21 15.24V16a2 2 0 0 1-2 2h-6v3a1 1 0 1 1-2 0v-3H5a2 2 0 0 1-2-2v-.76a3 3 0 0 1 1.66-2.69l1.79-.9a1 1 0 0 0 .55-.89V6.83l-.41-.42A2 2 0 0 1 8 3h8z"/>'
    '</svg>';

const String _kDeleteTrashSvg =
    '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">'
    '<path d="M3 6h18"/>'
    '<path d="M19 6v14a2 2 0 0 1-2 2H7a2 2 0 0 1-2-2V6"/>'
    '<path d="M8 6V4a2 2 0 0 1 2-2h4a2 2 0 0 1 2 2v2"/>'
    '<line x1="10" y1="11" x2="10" y2="17"/>'
    '<line x1="14" y1="11" x2="14" y2="17"/>'
    '</svg>';

/// True lazy-loading Sliver for conversation threads (replaces shrinkWrap ListView).
class MessagesThreadListSliver extends StatelessWidget {
  const MessagesThreadListSliver({
    super.key,
    required this.threads,
    required this.onOpenThread,
    this.onTogglePinThread,
    this.onDeleteThread,
    this.typingThreadIds = const <int>{},
  });

  final List<MessageThread> threads;
  final ValueChanged<MessageThread> onOpenThread;
  final ValueChanged<MessageThread>? onTogglePinThread;
  final ValueChanged<MessageThread>? onDeleteThread;
  final Set<int> typingThreadIds;

  static Future<void> _showThreadActionBubble({
    required BuildContext context,
    required Rect anchorRect,
    required MessageThread thread,
    ValueChanged<MessageThread>? onTogglePin,
    ValueChanged<MessageThread>? onDelete,
  }) async {
    if (onTogglePin == null && onDelete == null) return;
    HapticFeedback.mediumImpact();

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final media = MediaQuery.of(context);
    final screenW = media.size.width;
    final topSafe = media.padding.top + 12;
    const bubbleHeight = 56.0;
    const bubbleWidth = 228.0;

    final showAbove = anchorRect.top - bubbleHeight - 10 >= topSafe;
    final bubbleTop = showAbove
        ? (anchorRect.top - bubbleHeight - 8)
        : (anchorRect.bottom + 8).clamp(
            topSafe,
            media.size.height - media.padding.bottom - bubbleHeight - 12,
          );
    final bubbleLeft = ((screenW - bubbleWidth) / 2).clamp(
      14.0,
      screenW - bubbleWidth - 14.0,
    );

    final action = await showGeneralDialog<String>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Thread actions',
      barrierColor: Colors.black.withValues(alpha: isDark ? 0.45 : 0.25),
      transitionDuration: const Duration(milliseconds: 170),
      pageBuilder: (dialogContext, _, __) {
        final bubbleBg =
            isDark ? const Color(0xFF1F2026) : Colors.white;
        final borderColor = isDark
            ? Colors.white.withValues(alpha: 0.12)
            : const Color(0xFFE5E7EB);
        final dividerColor = isDark
            ? Colors.white.withValues(alpha: 0.10)
            : const Color(0xFFE5E7EB);
        final pinColor = thread.isPinned
            ? const Color(0xFFFF7A45)
            : (isDark ? const Color(0xFFF3F4F6) : const Color(0xFF111827));
        const deleteColor = Color(0xFFEF4444);

        return Stack(
          children: [
            Positioned.fill(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => Navigator.of(dialogContext).pop(),
                child: const SizedBox.expand(),
              ),
            ),
            Positioned(
              left: bubbleLeft,
              top: bubbleTop,
              width: bubbleWidth,
              height: bubbleHeight,
              child: Material(
                color: Colors.transparent,
                child: Container(
                  decoration: BoxDecoration(
                    color: bubbleBg,
                    borderRadius: BorderRadius.circular(28),
                    border: Border.all(color: borderColor, width: 1),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black
                            .withValues(alpha: isDark ? 0.55 : 0.16),
                        blurRadius: 20,
                        offset: const Offset(0, 8),
                      ),
                    ],
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Row(
                    children: [
                      if (onTogglePin != null)
                        Expanded(
                          child: InkWell(
                            onTap: () {
                              HapticFeedback.selectionClick();
                              Navigator.of(dialogContext).pop('pin');
                            },
                            child: Center(
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  SvgPicture.string(
                                    thread.isPinned
                                        ? _kPinFilledSvg
                                        : _kPinOutlineSvg,
                                    width: 18,
                                    height: 18,
                                    colorFilter: ColorFilter.mode(
                                      pinColor,
                                      BlendMode.srcIn,
                                    ),
                                  ),
                                  const SizedBox(width: 7),
                                  Text(
                                    thread.isPinned ? 'Unpin' : 'Pinned',
                                    style: TextStyle(
                                      fontFamily: 'SF Pro Rounded',
                                      fontSize: 13.sp,
                                      fontWeight: FontWeight.w700,
                                      color: pinColor,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      if (onTogglePin != null && onDelete != null)
                        Container(
                          width: 1,
                          height: 26,
                          color: dividerColor,
                        ),
                      if (onDelete != null)
                        Expanded(
                          child: InkWell(
                            onTap: () {
                              HapticFeedback.selectionClick();
                              Navigator.of(dialogContext).pop('delete');
                            },
                            child: Center(
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  SvgPicture.string(
                                    _kDeleteTrashSvg,
                                    width: 18,
                                    height: 18,
                                    colorFilter: const ColorFilter.mode(
                                      deleteColor,
                                      BlendMode.srcIn,
                                    ),
                                  ),
                                  const SizedBox(width: 7),
                                  Text(
                                    'Delete',
                                    style: TextStyle(
                                      fontFamily: 'SF Pro Rounded',
                                      fontSize: 13.sp,
                                      fontWeight: FontWeight.w700,
                                      color: deleteColor,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        );
      },
      transitionBuilder: (_, animation, __, child) {
        final curved = CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutBack,
          reverseCurve: Curves.easeIn,
        );
        return FadeTransition(
          opacity: animation,
          child: ScaleTransition(
            scale: Tween<double>(begin: 0.90, end: 1.0).animate(curved),
            child: child,
          ),
        );
      },
    );

    if (action == 'pin' && onTogglePin != null) {
      onTogglePin(thread);
    } else if (action == 'delete' && onDelete != null) {
      onDelete(thread);
    }
  }

  static String _previewFor(DirectMessage? message) {
    if (message == null) return 'No messages yet';
    final body = message.body.trim();
    if (body.isNotEmpty) return ensureEmojiPresentation(body);
    final attachments = message.attachments;
    if (attachments.isNotEmpty) {
      if (attachments.length > 1 && attachments.every((a) => a.isImage)) {
        return '📷 ${attachments.length} photos';
      }
      final attachment = attachments.first;
      if (attachment.isImage) return '📷 Photo';
      if (attachment.isAudio) return '🎙️ Voice message';
      if (attachment.isVideo) return '🎥 Video';
      return attachment.name.isEmpty
          ? '📁 Attachment'
          : '📁 ${attachment.name}';
    }
    return 'No messages yet';
  }

  static String _formatRelativeTime(String? dateStr) {
    if (dateStr == null || dateStr.isEmpty) return '';
    final dt = DateTime.tryParse(dateStr)?.toLocal();
    if (dt == null) return '';

    final now = DateTime.now();
    final diff = now.difference(dt);

    if (diff.inSeconds < 60) return 'Just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m';
    if (diff.inHours < 24) return '${diff.inHours}h';
    if (diff.inDays < 7) return '${diff.inDays}d';

    return '${dt.month}/${dt.day}';
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final surface = Theme.of(context).colorScheme.surface;
    final dividerColor =
        isDark ? const Color(0xFF2F3031) : const Color(0xFFE5E7EB);

    return SliverList.separated(
      itemCount: threads.length,
      separatorBuilder: (_, __) => ColoredBox(
        color: surface,
        child: Divider(
          height: 1,
          thickness: 1,
          indent: 68,
          color: dividerColor,
        ),
      ),
      itemBuilder: (context, index) {
        final thread = threads[index];
        final otherId = thread.otherUser.id ?? '';
        if (otherId.isNotEmpty) {
          PresenceService.ensureLoaded(otherId);
        }
        final isTyping = typingThreadIds.contains(thread.id);
        final timeLabel = _formatRelativeTime(thread.lastMessage?.createdAt);

        return RepaintBoundary(
          key: ValueKey('thread_tile_${thread.id}'),
          child: ColoredBox(
            color: surface,
            child: Builder(
              builder: (tileContext) => InkWell(
                onTap: () => onOpenThread(thread),
                onLongPress:
                    (onTogglePinThread != null || onDeleteThread != null)
                        ? () {
                            final box = tileContext.findRenderObject()
                                as RenderBox?;
                            if (box == null || !box.hasSize) return;
                            final topLeft = box.localToGlobal(Offset.zero);
                            final rect = topLeft & box.size;
                            _showThreadActionBubble(
                              context: tileContext,
                              anchorRect: rect,
                              thread: thread,
                              onTogglePin: onTogglePinThread,
                              onDelete: onDeleteThread,
                            );
                          }
                        : null,
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  child: Row(
                    children: [
                      MessagesThreadAvatar(thread: thread),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            thread.isGroup == true
                                ? Text(
                                    thread.name.isNotEmpty
                                        ? thread.name
                                        : 'Group chat',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: KatsText.threadName(context),
                                  )
                                : SpecialNameText(
                                    username: thread.otherUser.username ?? '',
                                    displayName: thread.otherUser.displayName,
                                    style: KatsText.threadName(context),
                                  ),
                            const SizedBox(height: 3),
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.center,
                              children: [
                                if (isTyping)
                                  const Expanded(child: ThreadTypingPreview())
                                else ...[
                                  if (thread.lastMessage != null &&
                                      thread.lastMessage!.sentByMe) ...[
                                    Icon(
                                      thread.lastMessage!.seenByOther
                                          ? Icons.done_all_rounded
                                          : Icons.check_rounded,
                                      size: 13.sp,
                                      color: thread.lastMessage!.seenByOther
                                          ? const Color(0xFF3897F0)
                                          : (isDark
                                              ? const Color(0xFF9CA3AF)
                                              : const Color(0xFF6B7280)),
                                    ),
                                    const SizedBox(width: 4),
                                  ],
                                  Expanded(
                                    child: Text(
                                      _previewFor(thread.lastMessage),
                                      maxLines: 1,
                                      softWrap: false,
                                      overflow: TextOverflow.ellipsis,
                                      style: KatsText.threadPreview(
                                        context,
                                        unread: thread.unreadCount > 0,
                                      ),
                                    ),
                                  ),
                                ],
                                if (!thread.isGroup && otherId.isNotEmpty)
                                  _ThreadInVoiceRoomLabel(userId: otherId),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (thread.isPinned) ...[
                                SvgPicture.string(
                                  _kPinFilledSvg,
                                  width: 11.5,
                                  height: 11.5,
                                  colorFilter: const ColorFilter.mode(
                                    Color(0xFFFF7A45),
                                    BlendMode.srcIn,
                                  ),
                                ),
                                const SizedBox(width: 4),
                              ],
                              if (timeLabel.isNotEmpty)
                                Text(
                                  timeLabel,
                                  style: TextStyle(
                                    fontFamily: 'SF Pro Rounded',
                                    color: thread.unreadCount > 0
                                        ? const Color(0xFFFF7A45)
                                        : const Color(0xFF9CA3AF),
                                    fontSize: 10.5.sp,
                                    letterSpacing: -0.1,
                                    fontWeight: thread.unreadCount > 0
                                        ? FontWeight.w700
                                        : FontWeight.w500,
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          if (thread.unreadCount > 0)
                            UnreadBadge(count: thread.unreadCount)
                          else
                            Icon(
                              Icons.chevron_right_rounded,
                              size: 18,
                              color: isDark
                                  ? const Color(0xFF4B5563)
                                  : const Color(0xFFD1D5DB),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _ThreadInVoiceRoomLabel extends StatefulWidget {
  const _ThreadInVoiceRoomLabel({required this.userId});

  final String userId;

  @override
  State<_ThreadInVoiceRoomLabel> createState() =>
      _ThreadInVoiceRoomLabelState();
}

class _ThreadInVoiceRoomLabelState extends State<_ThreadInVoiceRoomLabel> {
  bool _joining = false;

  Future<void> _openVoiceRoom(int roomId) async {
    if (_joining || roomId <= 0) return;
    HapticFeedback.lightImpact();

    final authUser =
        AuthService().currentUser ?? await AuthService().getCurrentUser();
    if (!mounted) return;
    if (authUser == null) {
      VoiceRoomChatToast.show(context, 'Please sign in to join this room');
      return;
    }

    final activeRoom = VoiceRoomController().currentRoom;
    if (activeRoom != null && activeRoom.id == roomId) {
      VoiceRoomController.openActiveRoom();
      return;
    }

    setState(() => _joining = true);
    try {
      final token = await AuthService().getToken();
      final headers = <String, String>{
        'Content-Type': 'application/json',
        if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
      };
      final res = await http
          .get(ApiConfig.uri('/api/voice-rooms/$roomId'), headers: headers)
          .timeout(const Duration(seconds: 8));
      if (!mounted) return;

      VoiceRoom? room;
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        if (data is Map && data['ok'] == true && data['room'] is Map) {
          room = VoiceRoom.fromJson(
            Map<String, dynamic>.from(data['room'] as Map),
          );
        }
      }

      final isExpired =
          room?.expiresAt != null && room!.expiresAt!.isBefore(DateTime.now());
      if (room == null || !room.isActive || isExpired) {
        VoiceRoomChatToast.show(context, 'This voice room is no longer active');
        PresenceService.refresh(widget.userId);
        return;
      }

      await VoiceRoomPinScreen.tryOpen(context, room, authUser);
    } catch (_) {
      if (mounted) {
        VoiceRoomChatToast.show(context, 'Unable to join voice room');
      }
    } finally {
      if (mounted) {
        setState(() => _joining = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    // Yellow-green, normal font weight (not bold)
    final labelColor =
        isDark ? const Color(0xFFA3E635) : const Color(0xFF7CB342);

    return ValueListenableBuilder<Map<String, PresenceState>>(
      valueListenable: PresenceService.presenceNotifier,
      builder: (context, map, _) {
        final roomId = map[widget.userId]?.activeVoiceRoomId;
        if (roomId == null || roomId <= 0) {
          return const SizedBox.shrink();
        }

        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => _openVoiceRoom(roomId),
          child: Padding(
            padding: const EdgeInsets.only(left: 8),
            child: Text(
              'In a voiceroom',
              maxLines: 1,
              softWrap: false,
              style: TextStyle(
                fontFamily: 'SF Pro Rounded',
                color: labelColor,
                fontSize: 11.sp,
                letterSpacing: -0.1,
                fontWeight: FontWeight.normal,
                height: 1.0,
              ),
            ),
          ),
        );
      },
    );
  }
}

/// True lazy-loading Sliver for message requests.
class MessagesRequestListSliver extends StatelessWidget {
  const MessagesRequestListSliver({
    super.key,
    required this.threads,
    required this.onOpen,
    required this.onAccept,
    required this.onDecline,
  });

  final List<MessageThread> threads;
  final ValueChanged<MessageThread> onOpen;
  final Future<void> Function(MessageThread) onAccept;
  final Future<void> Function(MessageThread) onDecline;

  String _previewFor(DirectMessage? message) {
    if (message == null) return 'Wants to start a conversation';
    final body = message.body.trim();
    if (body.isNotEmpty) return ensureEmojiPresentation(body);
    return 'Sent an attachment';
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final surface = Theme.of(context).colorScheme.surface;
    final dividerColor =
        isDark ? const Color(0xFF2F3031) : const Color(0xFFE5E7EB);

    return SliverList.separated(
      itemCount: threads.length,
      separatorBuilder: (_, __) => ColoredBox(
        color: surface,
        child: Divider(
          height: 1,
          thickness: 1,
          indent: 14,
          endIndent: 14,
          color: dividerColor,
        ),
      ),
      itemBuilder: (context, index) {
        final thread = threads[index];
        return RepaintBoundary(
          key: ValueKey('req_thread_${thread.id}'),
          child: ColoredBox(
            color: surface,
            child: InkWell(
              onTap: () => onOpen(thread),
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        MessagesThreadAvatar(thread: thread),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              thread.isGroup == true
                                  ? Text(
                                      thread.name.isNotEmpty
                                          ? thread.name
                                          : 'Group chat',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: KatsText.threadName(context),
                                    )
                                  : SpecialNameText(
                                      username: thread.otherUser.username ?? '',
                                      displayName: thread.otherUser.displayName,
                                      style: KatsText.threadName(context),
                                    ),
                              const SizedBox(height: 3),
                              Text(
                                _previewFor(thread.lastMessage),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: KatsText.threadPreview(context),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton(
                            style: OutlinedButton.styleFrom(
                              foregroundColor: isDark
                                  ? Colors.white
                                  : const Color(0xFF111827),
                              side: BorderSide(
                                color: isDark
                                    ? const Color(0xFF374151)
                                    : const Color(0xFFE5E7EB),
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                            ),
                            onPressed: () => onDecline(thread),
                            child: const Text(
                              'Decline',
                              style: TextStyle(
                                fontFamily: 'SF Pro Rounded',
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: FilledButton(
                            style: FilledButton.styleFrom(
                              backgroundColor: const Color(0xFFFF7A45),
                              foregroundColor: Colors.white,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                            ),
                            onPressed: () => onAccept(thread),
                            child: const Text(
                              'Accept',
                              style: TextStyle(
                                fontFamily: 'SF Pro Rounded',
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class MessagesThreadListSkeleton extends StatelessWidget {
  const MessagesThreadListSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
      ),
      child: ListView.separated(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        itemCount: 5,
        separatorBuilder: (_, __) => Divider(
          height: 1,
          thickness: 1,
          indent: 68,
          color: isDark ? const Color(0xFF2F3031) : const Color(0xFFE5E7EB),
        ),
        itemBuilder: (_, __) => const _MessagesThreadSkeletonTile(),
      ),
    );
  }
}

class _MessagesThreadSkeletonTile extends StatelessWidget {
  const _MessagesThreadSkeletonTile();

  @override
  Widget build(BuildContext context) {
    return const SkeletonPulse(
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          children: [
            SkeletonBox(width: 42, height: 42, radius: 21),
            SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SkeletonBox(width: 126, height: 14, radius: 7),
                  SizedBox(height: 8),
                  SkeletonBox(width: 180, height: 12, radius: 6),
                ],
              ),
            ),
            SizedBox(width: 8),
            SkeletonBox(width: 18, height: 18, radius: 9),
          ],
        ),
      ),
    );
  }
}

class MessageThreadSkeleton extends StatelessWidget {
  const MessageThreadSkeleton();

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(14),
      children: const [
        _IncomingMessageSkeleton(),
        SizedBox(height: 10),
        _OutgoingMessageSkeleton(),
        SizedBox(height: 10),
        _IncomingMessageSkeleton(short: true),
        SizedBox(height: 10),
        _OutgoingMessageSkeleton(short: true),
      ],
    );
  }
}

class _IncomingMessageSkeleton extends StatelessWidget {
  const _IncomingMessageSkeleton({
    this.short = false,
  });

  final bool short;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.centerLeft,
      child: SkeletonPulse(
        child: Container(
          width: short ? 134 : 224,
          height: short ? 42 : 54,
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(18),
          ),
        ),
      ),
    );
  }
}

class _OutgoingMessageSkeleton extends StatelessWidget {
  const _OutgoingMessageSkeleton({
    this.short = false,
  });

  final bool short;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.centerRight,
      child: SkeletonPulse(
        child: Container(
          width: short ? 120 : 210,
          height: short ? 42 : 54,
          decoration: BoxDecoration(
            color: const Color(0xFFE5E7EB),
            borderRadius: BorderRadius.circular(18),
          ),
        ),
      ),
    );
  }
}

/// Intro panel shown above the composer when a 1:1 conversation is opened
/// but no messages have been exchanged yet.
///
/// Layout (top to bottom):
///   * Large circular avatar of the other user
///   * Display name + @username
class ThreadAvatar extends StatelessWidget {
  const ThreadAvatar({super.key, required this.thread});

  final MessageThread? thread;

  @override
  Widget build(BuildContext context) {
    if (thread?.isGroup == true) {
      return const CircleAvatar(
        radius: 18,
        backgroundColor: Color(0xFFE5E7EB),
        child: Icon(
          Icons.group_rounded,
          color: Color(0xFF111827),
          size: 20,
        ),
      );
    }

    final user = thread?.otherUser;
    final avatarUrl = user?.avatarUrl?.trim() ?? '';

    final avatar = UserAvatarWithFrame(
      avatarUrl: avatarUrl,
      initials: user?.initials ?? 'K',
      radius: 18,
      isAdmin: false,
      avatarFrame: user?.avatarFrame,
    );

    return PresenceAvatarDot(
      userId: user?.id,
      size: 11,
      child: avatar,
    );
  }
}

class ConversationPresenceLabel extends StatefulWidget {
  const ConversationPresenceLabel({required this.userId});

  final String userId;

  @override
  State<ConversationPresenceLabel> createState() =>
      _ConversationPresenceLabelState();
}

class _ConversationPresenceLabelState
    extends State<ConversationPresenceLabel> {
  Timer? _pollingTimer;

  @override
  void initState() {
    super.initState();
    PresenceService.ensureLoaded(widget.userId, force: true);
    // Periodically refresh presence while looking at this active conversation
    _pollingTimer = Timer.periodic(const Duration(seconds: 20), (_) {
      if (mounted) {
        PresenceService.ensureLoaded(widget.userId, force: true);
      }
    });
  }

  @override
  void didUpdateWidget(ConversationPresenceLabel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.userId != widget.userId) {
      PresenceService.ensureLoaded(widget.userId, force: true);
    }
  }

  @override
  void dispose() {
    _pollingTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<Map<String, PresenceState>>(
      valueListenable: PresenceService.presenceNotifier,
      builder: (context, map, _) {
        final state = map[widget.userId];
        final label = presenceLabel(state);
        if (label == null) {
          return const SizedBox.shrink();
        }

        final isOnline = state?.isOnline == true;

        return Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontFamily: 'SF Pro Rounded',
            color: isOnline
                ? const Color(0xFF22C55E)
                : const Color(0xFF6B7280),
            fontSize: 11.5.sp,
            fontWeight: FontWeight.w400,
            letterSpacing: -0.15,
          ),
        );
      },
    );
  }
}

class MessagesThreadAvatar extends StatelessWidget {
  const MessagesThreadAvatar({required this.thread});

  final MessageThread thread;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    if (thread.isGroup) {
      return CircleAvatar(
        radius: 21,
        backgroundColor: isDark ? const Color(0xFF2D2E30) : const Color(0xFFE5E7EB),
        child: Icon(
          Icons.group_rounded,
          color: isDark ? const Color(0xFFE4E6EB) : const Color(0xFF111827),
          size: 22,
        ),
      );
    }

    final avatarUrl = thread.otherUser.avatarUrl?.trim() ?? '';
    final resolvedUrl = avatarUrl.isNotEmpty ? ApiConfig.assetUrl(avatarUrl) : '';

    // Clean frameless circular avatar in Messages Inbox (frames apply inside conversations only)
    final avatar = CircleAvatar(
      radius: 21,
      backgroundColor: isDark ? const Color(0xFF2D2E30) : const Color(0xFFE5E7EB),
      backgroundImage: resolvedUrl.isNotEmpty
          ? CachedNetworkImageProvider(
              resolvedUrl,
              maxWidth: 120,
              maxHeight: 120,
            )
          : null,
      child: resolvedUrl.isEmpty
          ? Text(
              thread.otherUser.initials,
              style: TextStyle(
                fontFamily: 'SF Pro Rounded',
                fontSize: 14.sp,
                fontWeight: FontWeight.w800,
                color: isDark ? const Color(0xFFD1D5DB) : const Color(0xFF4B5563),
              ),
            )
          : null,
    );

    return RepaintBoundary(
      child: PresenceAvatarDot(
        userId: thread.otherUser.id,
        child: avatar,
      ),
    );
  }
}

class MessagesRetryRow extends StatelessWidget {
  const MessagesRetryRow({
    super.key,
    required this.text,
    required this.onRetry,
  });

  final String text;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            text,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: 'SF Pro Rounded',
              color: const Color(0xFF9CA3AF),
              fontSize: 13.sp,
              fontWeight: FontWeight.w600,
            ),
          ),
          TextButton(onPressed: onRetry, child: const Text('Try again')),
        ],
      ),
    );
  }
}

class MessagesInfoState extends StatelessWidget {
  const MessagesInfoState({
    required this.icon,
    required this.title,
    required this.description,
    required this.emptyText,
  });

  final IconData icon;
  final String title;
  final String description;
  final String emptyText;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = Theme.of(context).colorScheme.surface;
    final borderColor = isDark ? const Color(0xFF2F3031) : const Color(0xFFE5E7EB);
    final titleColor = isDark ? Colors.white : const Color(0xFF111827);
    final descColor = isDark ? const Color(0xFF9CA3AF) : const Color(0xFF6B7280);
    final iconBg = isDark ? const Color(0xFF28292C) : const Color(0xFFF3F4F6);

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: borderColor, width: 1),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: iconBg,
                ),
                child: Icon(
                  icon,
                  color: isDark ? const Color(0xFFFF7A45) : const Color(0xFF111827),
                  size: 20,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontFamily: 'SF Pro Rounded',
                        color: titleColor,
                        fontSize: 13.5.sp,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      description,
                      style: TextStyle(
                        fontFamily: 'SF Pro Rounded',
                        color: descColor,
                        fontSize: 12.sp,
                        height: 1.35,
                        fontWeight: FontWeight.w400,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        SizedBox(
          height: 120,
          child: Center(
            child: Text(
              emptyText,
              style: TextStyle(
                fontFamily: 'SF Pro Rounded',
                color: const Color(0xFF9CA3AF),
                fontSize: 13.sp,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class ThreadTypingPreview extends StatefulWidget {
  const ThreadTypingPreview();

  @override
  State<ThreadTypingPreview> createState() => _ThreadTypingPreviewState();
}

class _ThreadTypingPreviewState extends State<ThreadTypingPreview>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1100),
    )..repeat();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const accent = Color(0xFF2563EB);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          'typing',
          style: TextStyle(
            fontFamily: 'SF Pro Rounded',
            color: accent,
            fontSize: 13.sp,
            letterSpacing: -0.2,
            height: 1.33,
            fontStyle: FontStyle.italic,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(width: 4),
        AnimatedBuilder(
          animation: _ctrl,
          builder: (_, __) {
            return Row(
              mainAxisSize: MainAxisSize.min,
              children: List.generate(3, (i) {
                final t = ((_ctrl.value + (i * 0.15)) % 1.0);
                final opacity =
                    (0.3 + 0.7 * (1 - (t - 0.5).abs() * 2)).clamp(0.3, 1.0);
                return Padding(
                  padding: EdgeInsets.only(right: i < 2 ? 3 : 0),
                  child: Opacity(
                    opacity: opacity.toDouble(),
                    child: Container(
                      width: 4,
                      height: 4,
                      decoration: const BoxDecoration(
                        color: accent,
                        shape: BoxShape.circle,
                      ),
                    ),
                  ),
                );
              }),
            );
          },
        ),
      ],
    );
  }
}

class UnreadBadge extends StatelessWidget {
  const UnreadBadge({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    final label = count > 99 ? '99+' : count.toString();
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3.5),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFFFF7A45), Color(0xFFF97316)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(999),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFFFF7A45).withValues(alpha: 0.35),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Text(
        label,
        style: TextStyle(fontFamily: 'SF Pro Rounded',
          color: Colors.white,
          fontSize: 11.5.sp,
          fontWeight: FontWeight.w900,
          height: 1.0,
        ),
      ),
    );
  }
}

class CreateGroupButton extends StatelessWidget {
  const CreateGroupButton({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = Theme.of(context).colorScheme.surface;
    final textColor = isDark ? Colors.white : const Color(0xFF111827);
    final borderColor = isDark ? const Color(0xFF2F3031) : const Color(0xFFE5E7EB);

    return Material(
      color: cardBg,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: borderColor, width: 1),
          ),
          child: Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: const BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: LinearGradient(
                    colors: [Color(0xFFFF7A45), Color(0xFFF97316)],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                ),
                child: const Icon(Icons.add_rounded, color: Colors.white, size: 22),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'Create new group',
                      style: TextStyle(
                        fontFamily: 'SF Pro Rounded',
                        color: textColor,
                        fontSize: 13.sp,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      'Start a group chat with friends',
                      style: TextStyle(
                        fontFamily: 'SF Pro Rounded',
                        color: const Color(0xFF9CA3AF),
                        fontSize: 12.sp,
                        fontWeight: FontWeight.w400,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                Icons.chevron_right_rounded,
                color: isDark ? const Color(0xFF6B7280) : const Color(0xFF9CA3AF),
                size: 20,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
