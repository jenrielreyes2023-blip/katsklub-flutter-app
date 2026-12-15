import 'dart:convert';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:http/http.dart' as http;

import '../config/api_config.dart';
import '../models/voice_room.dart';
import '../screens/voice_room/voice_room_pin_screen.dart';
import '../services/auth_service.dart';
import '../services/voice_room_controller.dart';
import 'voice_room_chat_toast.dart';

/// WePlay-style Voice Room invite card rendered inside DM message bubbles
/// when `message.metadata['type'] == 'room_invite'`.
class VoiceRoomInviteCard extends StatefulWidget {
  const VoiceRoomInviteCard({
    super.key,
    required this.metadata,
    required this.sentByMe,
    required this.bubbleUsesColoredStyle,
  });

  final Map<String, dynamic> metadata;
  final bool sentByMe;
  final bool bubbleUsesColoredStyle;

  @override
  State<VoiceRoomInviteCard> createState() => _VoiceRoomInviteCardState();
}

class _VoiceRoomInviteCardState extends State<VoiceRoomInviteCard> {
  bool _isJoining = false;

  int? get _roomId {
    final raw = widget.metadata['roomId'] ?? widget.metadata['room_id'];
    if (raw is int) return raw;
    return int.tryParse(raw?.toString().trim() ?? '');
  }

  String get _roomCode =>
      (widget.metadata['roomCode'] ?? widget.metadata['room_code'] ?? '')
          .toString()
          .trim();

  String get _title {
    final t = (widget.metadata['title'] ?? '').toString().trim();
    return t.isNotEmpty ? t : 'Voice Room';
  }

  String get _coverUrl {
    final raw = (widget.metadata['coverUrl'] ?? widget.metadata['cover_url'] ?? '')
        .toString()
        .trim();
    return raw.isNotEmpty ? ApiConfig.assetUrl(raw) : '';
  }

  String get _category =>
      (widget.metadata['category'] ?? '').toString().trim();

  String get _subtitle {
    final cat = _category;
    final code = _roomCode.isNotEmpty
        ? _roomCode
        : (_roomId != null ? _roomId.toString() : '');
    if (cat.isNotEmpty && code.isNotEmpty) return '$cat·$code';
    if (cat.isNotEmpty) return cat;
    if (code.isNotEmpty) return code;
    return 'Voice Room';
  }

  Future<VoiceRoom?> _fetchLiveRoom(String? token) async {
    final headers = <String, String>{
      'Content-Type': 'application/json',
      if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
    };

    final targetId = _roomId;
    if (targetId != null && targetId > 0) {
      try {
        final res = await http
            .get(ApiConfig.uri('/api/voice-rooms/$targetId'), headers: headers)
            .timeout(const Duration(seconds: 8));
        if (res.statusCode == 200) {
          final data = jsonDecode(res.body);
          if (data is Map && data['ok'] == true && data['room'] is Map) {
            return VoiceRoom.fromJson(
              Map<String, dynamic>.from(data['room'] as Map),
            );
          }
        }
        if (res.statusCode == 404) {
          return null;
        }
      } catch (_) {}
    }

    // Fallback lookup by roomCode if roomId wasn't available
    final targetCode = _roomCode;
    if (targetCode.isNotEmpty) {
      try {
        final res = await http
            .get(ApiConfig.uri('/api/voice-rooms?includeEmpty=true'), headers: headers)
            .timeout(const Duration(seconds: 8));
        if (res.statusCode == 200) {
          final data = jsonDecode(res.body);
          final rooms = data is Map ? (data['rooms'] ?? data['data']) : null;
          if (rooms is List) {
            for (final item in rooms) {
              if (item is Map) {
                final map = Map<String, dynamic>.from(item);
                final code = (map['roomCode'] ?? map['room_code'] ?? '')
                    .toString()
                    .trim();
                if (code == targetCode) {
                  return VoiceRoom.fromJson(map);
                }
              }
            }
          }
        }
      } catch (_) {}
    }

    return null;
  }

  Future<void> _handleTap() async {
    if (_isJoining) return;
    HapticFeedback.lightImpact();

    final authUser =
        AuthService().currentUser ?? await AuthService().getCurrentUser();
    if (!mounted) return;
    if (authUser == null) {
      VoiceRoomChatToast.show(context, 'Please sign in to join this room');
      return;
    }

    // If user is already inside this exact room (e.g. minimized), reopen it directly
    final controller = VoiceRoomController();
    final activeRoom = controller.currentRoom;
    final targetId = _roomId;
    final targetCode = _roomCode;
    if (activeRoom != null &&
        ((targetId != null && activeRoom.id == targetId) ||
            (targetCode.isNotEmpty && activeRoom.roomCode == targetCode))) {
      VoiceRoomController.openActiveRoom();
      return;
    }

    setState(() => _isJoining = true);
    try {
      final token = await AuthService().getToken();
      final room = await _fetchLiveRoom(token);
      if (!mounted) return;

      final isExpired =
          room?.expiresAt != null && room!.expiresAt!.isBefore(DateTime.now());
      if (room == null || !room.isActive || isExpired) {
        VoiceRoomChatToast.show(context, 'This room is no longer available');
        return;
      }

      await VoiceRoomPinScreen.tryOpen(context, room, authUser);
    } catch (_) {
      if (!mounted) return;
      VoiceRoomChatToast.show(context, 'This room is no longer available');
    } finally {
      if (mounted) {
        setState(() => _isJoining = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final useLightCard = widget.bubbleUsesColoredStyle || !isDark;
    final cardBg = widget.bubbleUsesColoredStyle
        ? Colors.white.withValues(alpha: 0.96)
        : (isDark ? const Color(0xFF2B2E36) : const Color(0xFFF3F4F7));
    final borderColor = widget.bubbleUsesColoredStyle
        ? Colors.black.withValues(alpha: 0.06)
        : (isDark
            ? Colors.white.withValues(alpha: 0.08)
            : const Color(0xFFE5E7EB));
    final titleColor =
        useLightCard ? const Color(0xFF1F2329) : const Color(0xFFF3F4F6);
    final subtitleColor =
        useLightCard ? const Color(0xFF8C929C) : const Color(0xFF9CA3AF);

    final cover = _coverUrl;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: _handleTap,
      child: ConstrainedBox(
        constraints: BoxConstraints(minWidth: 195.w),
        child: Container(
          padding: EdgeInsets.all(7.r),
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: BorderRadius.circular(11.r),
            border: Border.all(color: borderColor, width: 0.8),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Rounded-square room cover thumbnail
              ClipRRect(
                borderRadius: BorderRadius.circular(8.r),
                child: SizedBox(
                  width: 40.r,
                  height: 40.r,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      if (cover.isNotEmpty)
                        CachedNetworkImage(
                          imageUrl: cover,
                          fit: BoxFit.cover,
                          memCacheWidth: 120,
                          memCacheHeight: 120,
                          fadeInDuration: Duration.zero,
                          fadeOutDuration: Duration.zero,
                          placeholder: (_, __) => _buildFallbackCover(),
                          errorWidget: (_, __, ___) => _buildFallbackCover(),
                        )
                      else
                        _buildFallbackCover(),
                      if (_isJoining)
                        Container(
                          color: Colors.black.withValues(alpha: 0.48),
                          alignment: Alignment.center,
                          child: SizedBox(
                            width: 15.r,
                            height: 15.r,
                            child: const CircularProgressIndicator(
                              strokeWidth: 2.0,
                              color: Colors.white,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              SizedBox(width: 9.w),

              // Room title + category·roomCode
              Flexible(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: 'SF Pro Rounded',
                        color: titleColor,
                        fontSize: 12.sp,
                        fontWeight: FontWeight.w700,
                        height: 1.2,
                      ),
                    ),
                    SizedBox(height: 2.5.h),
                    Text(
                      _subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: 'SF Pro Rounded',
                        color: subtitleColor,
                        fontSize: 10.sp,
                        fontWeight: FontWeight.w500,
                        height: 1.2,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildFallbackCover() {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF334155), Color(0xFF1E293B)],
        ),
      ),
      alignment: Alignment.center,
      child: Icon(
        Icons.graphic_eq_rounded,
        size: 20.r,
        color: Colors.white.withValues(alpha: 0.85),
      ),
    );
  }
}
