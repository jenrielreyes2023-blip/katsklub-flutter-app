import 'dart:convert';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:http/http.dart' as http;
import '../../config/api_config.dart';
import '../../models/user.dart';
import '../../models/voice_room.dart';
import '../../services/auth_service.dart';
import 'subscribe_advanced_voice_room_screen.dart';
import 'voice_room_screen.dart';

class _RoomModeOption {
  final String label;
  final String? iconUrl;
  final IconData fallbackIcon;
  final Color fallbackColor;
  final bool isNew;

  const _RoomModeOption({
    required this.label,
    this.iconUrl,
    required this.fallbackIcon,
    required this.fallbackColor,
    this.isNew = false,
  });
}

/// WePlay-inspired clean white & cyan Create Voice Room screen.
class CreateVoiceRoomScreen extends StatefulWidget {
  final User currentUser;
  final List<VoiceRoom> existingRooms;

  const CreateVoiceRoomScreen({
    super.key,
    required this.currentUser,
    required this.existingRooms,
  });

  @override
  State<CreateVoiceRoomScreen> createState() => _CreateVoiceRoomScreenState();
}

class _CreateVoiceRoomScreenState extends State<CreateVoiceRoomScreen> {
  static const Color _cyan = Color(0xFF13C2F8);
  static const Color _darkText = Color(0xFF181C24);
  static const Color _mutedGray = Color(0xFF9CA3AF);

  static const List<_RoomModeOption> _modeOptions = [
    _RoomModeOption(
      label: 'Normal',
      iconUrl: 'https://pub-fd1ebd25ee774b489fc5e915acd642a5.r2.dev/room-modes/normal.webp',
      fallbackIcon: Icons.home_rounded,
      fallbackColor: Color(0xFF22B8F6),
    ),
    _RoomModeOption(
      label: 'Match',
      iconUrl: 'https://pub-fd1ebd25ee774b489fc5e915acd642a5.r2.dev/room-modes/match.webp',
      fallbackIcon: Icons.chat_bubble_rounded,
      fallbackColor: Color(0xFFFF6B6B),
    ),
    _RoomModeOption(
      label: 'Auction',
      iconUrl: 'https://pub-fd1ebd25ee774b489fc5e915acd642a5.r2.dev/room-modes/auction.webp',
      fallbackIcon: Icons.gavel_rounded,
      fallbackColor: Color(0xFF9B6BFF),
    ),
    _RoomModeOption(
      label: 'Video',
      iconUrl: 'https://pub-fd1ebd25ee774b489fc5e915acd642a5.r2.dev/room-modes/video.webp',
      fallbackIcon: Icons.live_tv_rounded,
      fallbackColor: Color(0xFFFF5C5C),
    ),
    _RoomModeOption(
      label: 'Game',
      iconUrl: 'https://pub-fd1ebd25ee774b489fc5e915acd642a5.r2.dev/room-modes/game.webp',
      fallbackIcon: Icons.sports_esports_rounded,
      fallbackColor: Color(0xFF7B74FF),
    ),
    _RoomModeOption(
      label: 'Team Up',
      fallbackIcon: Icons.bolt_rounded,
      fallbackColor: Color(0xFF28BDF8),
      isNew: true,
    ),
  ];

  static const List<String> _categories = ['Chill', 'Music', 'Gaming', 'Chat'];

  final TextEditingController _titleController = TextEditingController();
  final TextEditingController _pinController = TextEditingController();
  final FocusNode _titleFocusNode = FocusNode();

  String _roomMode = 'Normal';
  String _category = 'Chill';
  bool _enablePassword = false;
  bool _isSubmitting = false;

  VoiceRoom? _userActiveTempRoom;
  VoiceRoom? _userActivePermRoom;

  @override
  void initState() {
    super.initState();
    _findActiveRooms();
  }

  @override
  void dispose() {
    _titleController.dispose();
    _pinController.dispose();
    _titleFocusNode.dispose();
    super.dispose();
  }

  void _findActiveRooms() {
    for (final r in widget.existingRooms) {
      if (r.host.id.toString() == widget.currentUser.id.toString() && r.isActive) {
        if (!r.isPermanent && !r.isExpired) {
          _userActiveTempRoom = r;
        } else if (r.isPermanent) {
          _userActivePermRoom = r;
        }
      }
    }
  }

  void _showSnack(String message, {bool isError = true}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: isError ? Colors.redAccent : const Color(0xFF10B981),
      ),
    );
  }

  Future<void> _confirmDissolveActiveRoom() async {
    if (_userActiveTempRoom == null) return;
    final active = _userActiveTempRoom!;

    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16.r)),
        title: const Text(
          'Dissolve Room?',
          style: TextStyle(color: _darkText, fontWeight: FontWeight.w700),
        ),
        content: Text(
          'Are you sure you want to dissolve "${active.title}"?\n\nAll participants will be disconnected and the room will be closed.',
          style: const TextStyle(color: Color(0xFF6B7280), height: 1.35),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel', style: TextStyle(color: _mutedGray)),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.redAccent,
              foregroundColor: Colors.white,
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8.r),
              ),
            ),
            child: const Text('Dissolve'),
          ),
        ],
      ),
    );

    if (confirm != true) return;

    try {
      final token = await AuthService().getToken();
      var res = await http.post(
        ApiConfig.uri('/api/voice-rooms/${active.id}/close'),
        headers: {
          'Content-Type': 'application/json',
          if (token != null) 'Authorization': 'Bearer $token',
        },
      );

      if (res.statusCode == 404) {
        res = await http.post(
          ApiConfig.uri('/api/voice-rooms/${active.id}/dissolve'),
          headers: {
            'Content-Type': 'application/json',
            if (token != null) 'Authorization': 'Bearer $token',
          },
        );
      }

      if (res.statusCode == 200) {
        if (mounted) {
          setState(() => _userActiveTempRoom = null);
          _showSnack('Room "${active.title}" dissolved.', isError: false);
        }
      } else {
        _showSnack('Failed to dissolve room. Please try again.');
      }
    } catch (e) {
      debugPrint('[CreateVoiceRoom] Dissolve room error: $e');
    }
  }

  Future<void> _openSubscribeAdvanced() async {
    HapticFeedback.selectionClick();
    final pin = _enablePassword ? _pinController.text.trim() : null;
    if (_enablePassword && (pin == null || !RegExp(r'^\d{4}$').hasMatch(pin))) {
      _showSnack('Please enter a 4-digit room password or toggle Room Password off.');
      return;
    }

    final createdRoom = await Navigator.of(context).push<VoiceRoom>(
      MaterialPageRoute(
        builder: (_) => SubscribeAdvancedVoiceRoomScreen(
          currentUser: widget.currentUser,
          initialTitle: _titleController.text.trim(),
          initialCategory: _category,
          initialRoomMode: _roomMode,
          initialRoomPin: pin,
          existingPermanentRoom: _userActivePermRoom,
        ),
      ),
    );

    if (createdRoom != null && mounted) {
      Navigator.of(context).pop(true);
      VoiceRoomScreen.open(context, createdRoom, widget.currentUser);
    }
  }

  Future<void> _handleConfirmCreate() async {
    final title = _titleController.text.trim();
    if (title.isEmpty) {
      _showSnack('Please enter a room title.');
      _titleFocusNode.requestFocus();
      return;
    }

    String? roomPin;
    if (_enablePassword) {
      final rawPin = _pinController.text.trim();
      if (!RegExp(r'^\d{4}$').hasMatch(rawPin)) {
        _showSnack('Room password must be exactly 4 digits.');
        return;
      }
      roomPin = rawPin;
    }

    if (_userActiveTempRoom != null) {
      _showSnack('Please dissolve your active temporary room before creating a new one.');
      return;
    }

    setState(() => _isSubmitting = true);

    try {
      final token = await AuthService().getToken();
      final body = <String, dynamic>{
        'title': title,
        'category': _category,
        'roomMode': _roomMode,
        'theme': 'cosmic_night',
        'roomType': 'temporary',
      };
      if (roomPin != null) {
        body['roomPin'] = roomPin;
      }

      final response = await http.post(
        ApiConfig.uri('/api/voice-rooms'),
        headers: {
          'Content-Type': 'application/json',
          if (token != null) 'Authorization': 'Bearer $token',
        },
        body: jsonEncode(body),
      );

      if (!mounted) return;

      if (response.statusCode == 200 || response.statusCode == 201) {
        final data = jsonDecode(response.body);
        if (data['ok'] == true && data['room'] != null) {
          final room = VoiceRoom.fromJson(Map<String, dynamic>.from(data['room']));
          Navigator.of(context).pop(true);
          VoiceRoomScreen.open(context, room, widget.currentUser);
          return;
        }
      } else {
        try {
          final data = jsonDecode(response.body);
          if (data['error'] != null) {
            setState(() => _isSubmitting = false);
            _showSnack(data['error'].toString());
            return;
          }
        } catch (_) {}
      }
    } catch (e) {
      debugPrint('[CreateVoiceRoom] Create room error: $e');
    }

    if (mounted) {
      setState(() => _isSubmitting = false);
      _showSnack('Failed to create room. Please try again.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomSafe = MediaQuery.of(context).padding.bottom;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.dark,
      child: Scaffold(
        backgroundColor: Colors.white,
        body: SafeArea(
          bottom: false,
          child: Column(
            children: [
              // Top Bar: Left 'X', Centered Bold 'Create Voice Room'
              SizedBox(
                height: 48.h,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    Positioned(
                      left: 6.w,
                      child: IconButton(
                        icon: Icon(
                          Icons.close_rounded,
                          color: _darkText,
                          size: 22.r,
                        ),
                        onPressed: () => Navigator.of(context).pop(),
                      ),
                    ),
                    Text(
                      'Create Voice Room',
                      style: TextStyle(
                        fontFamily: 'SF Pro Rounded',
                        color: _darkText,
                        fontSize: 16.5.sp,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),

              Expanded(
                child: SingleChildScrollView(
                  physics: const BouncingScrollPhysics(),
                  padding: EdgeInsets.fromLTRB(16.w, 10.h, 16.w, 20.h),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // 1. Room Title Input Pill
                      Container(
                        height: 46.h,
                        decoration: BoxDecoration(
                          color: const Color(0xFFF5F6F8),
                          borderRadius: BorderRadius.circular(10.r),
                        ),
                        padding: EdgeInsets.symmetric(horizontal: 14.w),
                        child: Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: _titleController,
                                focusNode: _titleFocusNode,
                                maxLength: 40,
                                onChanged: (_) => setState(() {}),
                                style: TextStyle(
                                  fontFamily: 'SF Pro Rounded',
                                  color: _darkText,
                                  fontSize: 14.sp,
                                  fontWeight: FontWeight.w500,
                                ),
                                decoration: InputDecoration(
                                  hintText: 'Enter room title',
                                  hintStyle: TextStyle(
                                    fontFamily: 'SF Pro Rounded',
                                    color: const Color(0xFFB5BAC4),
                                    fontSize: 14.sp,
                                  ),
                                  counterText: '',
                                  border: InputBorder.none,
                                  isDense: true,
                                  contentPadding: EdgeInsets.zero,
                                ),
                              ),
                            ),
                            if (_titleController.text.isNotEmpty)
                              GestureDetector(
                                onTap: () {
                                  _titleController.clear();
                                  setState(() {});
                                },
                                child: Container(
                                  width: 18.r,
                                  height: 18.r,
                                  decoration: const BoxDecoration(
                                    color: Color(0xFFCDD1D8),
                                    shape: BoxShape.circle,
                                  ),
                                  alignment: Alignment.center,
                                  child: Icon(
                                    Icons.close_rounded,
                                    color: Colors.white,
                                    size: 12.r,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),

                      SizedBox(height: 16.h),

                      // 2. Room Password Toggle Row
                      Row(
                        children: [
                          Text(
                            'Room Password',
                            style: TextStyle(
                              fontFamily: 'SF Pro Rounded',
                              color: _darkText,
                              fontSize: 14.sp,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                          const Spacer(),
                          Transform.scale(
                            scale: 0.88,
                            child: Switch.adaptive(
                              value: _enablePassword,
                              activeTrackColor: _cyan,
                              activeThumbColor: Colors.white,
                              inactiveTrackColor: const Color(0xFFE3E6EC),
                              inactiveThumbColor: Colors.white,
                              onChanged: (val) {
                                HapticFeedback.selectionClick();
                                setState(() {
                                  _enablePassword = val;
                                  if (!val) _pinController.clear();
                                });
                              },
                            ),
                          ),
                        ],
                      ),

                      if (_enablePassword) ...[
                        SizedBox(height: 8.h),
                        Container(
                          height: 44.h,
                          decoration: BoxDecoration(
                            color: const Color(0xFFF5F6F8),
                            borderRadius: BorderRadius.circular(10.r),
                          ),
                          padding: EdgeInsets.symmetric(horizontal: 14.w),
                          alignment: Alignment.centerLeft,
                          child: TextField(
                            controller: _pinController,
                            keyboardType: TextInputType.number,
                            maxLength: 4,
                            inputFormatters: [
                              FilteringTextInputFormatter.digitsOnly,
                            ],
                            style: TextStyle(
                              fontFamily: 'SF Pro Rounded',
                              color: _darkText,
                              fontSize: 14.sp,
                              fontWeight: FontWeight.w600,
                              letterSpacing: 4,
                            ),
                            decoration: InputDecoration(
                              hintText: 'Enter 4-digit PIN',
                              hintStyle: TextStyle(
                                fontFamily: 'SF Pro Rounded',
                                color: const Color(0xFFB5BAC4),
                                fontSize: 13.5.sp,
                                letterSpacing: 0,
                              ),
                              counterText: '',
                              border: InputBorder.none,
                              isDense: true,
                              contentPadding: EdgeInsets.zero,
                            ),
                          ),
                        ),
                      ],

                      SizedBox(height: 18.h),

                      // 3. Room Mode 3x2 Grid
                      Text(
                        'Room Mode',
                        style: TextStyle(
                          fontFamily: 'SF Pro Rounded',
                          color: _mutedGray,
                          fontSize: 12.sp,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      SizedBox(height: 10.h),
                      GridView.builder(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        itemCount: _modeOptions.length,
                        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 3,
                          crossAxisSpacing: 8.w,
                          mainAxisSpacing: 8.h,
                          childAspectRatio: 1.62,
                        ),
                        itemBuilder: (context, index) {
                          final mode = _modeOptions[index];
                          final isSelected = _roomMode == mode.label;
                          return _buildModeTile(mode, isSelected);
                        },
                      ),

                      SizedBox(height: 22.h),

                      // 4. Select Room Tag (KatsKlub Categories)
                      Text(
                        'Select Room Tag',
                        style: TextStyle(
                          fontFamily: 'SF Pro Rounded',
                          color: _mutedGray,
                          fontSize: 12.sp,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      SizedBox(height: 10.h),
                      Wrap(
                        spacing: 10.w,
                        runSpacing: 8.h,
                        children: _categories.map((cat) {
                          final isSelected = _category == cat;
                          return GestureDetector(
                            onTap: () {
                              HapticFeedback.selectionClick();
                              setState(() => _category = cat);
                            },
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 150),
                              padding: EdgeInsets.symmetric(
                                horizontal: 16.w,
                                vertical: 8.h,
                              ),
                              decoration: BoxDecoration(
                                color: isSelected
                                    ? const Color(0xFFEAF9FF)
                                    : const Color(0xFFF7F8FA),
                                borderRadius: BorderRadius.circular(999),
                                border: Border.all(
                                  color: isSelected
                                      ? const Color(0xFF42C4FA)
                                      : Colors.transparent,
                                  width: 1.1,
                                ),
                              ),
                              child: Text(
                                cat,
                                style: TextStyle(
                                  fontFamily: 'SF Pro Rounded',
                                  color: isSelected
                                      ? const Color(0xFF19B5EC)
                                      : const Color(0xFF4B5563),
                                  fontSize: 12.5.sp,
                                  fontWeight: isSelected
                                      ? FontWeight.w700
                                      : FontWeight.w500,
                                ),
                              ),
                            ),
                          );
                        }).toList(),
                      ),

                      SizedBox(height: 24.h),

                      // 5. Subscribe Advanced Voice Room Link (999 KC)
                      Center(
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: _openSubscribeAdvanced,
                          child: Padding(
                            padding: EdgeInsets.symmetric(
                              horizontal: 10.w,
                              vertical: 6.h,
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  _userActivePermRoom != null
                                      ? 'Advanced Voice Room Active'
                                      : 'Subscribe Advanced Voice Room',
                                  style: TextStyle(
                                    fontFamily: 'SF Pro Rounded',
                                    color: const Color(0xFFD99B38),
                                    fontSize: 13.sp,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                SizedBox(width: 2.w),
                                Icon(
                                  Icons.chevron_right_rounded,
                                  color: const Color(0xFFD99B38),
                                  size: 16.r,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),

                      // Active Temporary Room Notice (if user already has a 24h room)
                      if (_userActiveTempRoom != null) ...[
                        SizedBox(height: 16.h),
                        Container(
                          padding: EdgeInsets.all(12.w),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFFFBF2),
                            borderRadius: BorderRadius.circular(12.r),
                            border: Border.all(
                              color: const Color(0xFFFFE4B5),
                            ),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                Icons.info_outline_rounded,
                                color: const Color(0xFFD99B38),
                                size: 18.r,
                              ),
                              SizedBox(width: 8.w),
                              Expanded(
                                child: Text(
                                  'Active 24h room: "${_userActiveTempRoom!.title}"',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontFamily: 'SF Pro Rounded',
                                    color: _darkText,
                                    fontSize: 12.sp,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              SizedBox(width: 8.w),
                              GestureDetector(
                                onTap: _confirmDissolveActiveRoom,
                                child: Container(
                                  padding: EdgeInsets.symmetric(
                                    horizontal: 10.w,
                                    vertical: 5.h,
                                  ),
                                  decoration: BoxDecoration(
                                    color: Colors.redAccent.withValues(alpha: 0.1),
                                    borderRadius: BorderRadius.circular(8.r),
                                  ),
                                  child: Text(
                                    'Dissolve',
                                    style: TextStyle(
                                      fontFamily: 'SF Pro Rounded',
                                      color: Colors.redAccent,
                                      fontSize: 11.sp,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),

              // Bottom Full-Width Cyan Confirm Button
              Padding(
                padding: EdgeInsets.fromLTRB(
                  16.w,
                  8.h,
                  16.w,
                  bottomSafe > 0 ? bottomSafe + 14.h : 18.h,
                ),
                child: SizedBox(
                  width: double.infinity,
                  height: 48.h,
                  child: ElevatedButton(
                    onPressed: _isSubmitting ? null : _handleConfirmCreate,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: _cyan,
                      disabledBackgroundColor: const Color(0xFFD5DCE4),
                      foregroundColor: Colors.white,
                      elevation: 0,
                      shape: const StadiumBorder(),
                    ),
                    child: _isSubmitting
                        ? SizedBox(
                            width: 20.r,
                            height: 20.r,
                            child: const CircularProgressIndicator(
                              strokeWidth: 2.2,
                              color: Colors.white,
                            ),
                          )
                        : Text(
                            'Confirm',
                            style: TextStyle(
                              fontFamily: 'SF Pro Rounded',
                              fontSize: 15.5.sp,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildModeTile(_RoomModeOption mode, bool isSelected) {
    return GestureDetector(
      onTap: () {
        HapticFeedback.selectionClick();
        setState(() => _roomMode = mode.label);
      },
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            width: double.infinity,
            height: double.infinity,
            padding: EdgeInsets.fromLTRB(10.w, 8.h, 6.w, 6.h),
            decoration: BoxDecoration(
              color: isSelected ? const Color(0xFFEEF9FF) : Colors.white,
              borderRadius: BorderRadius.circular(11.r),
              border: Border.all(
                color: isSelected
                    ? const Color(0xFF4FC4FA)
                    : const Color(0xFFF0F2F5),
                width: isSelected ? 1.2 : 1.0,
              ),
              boxShadow: isSelected
                  ? null
                  : [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.025),
                        blurRadius: 6,
                        offset: const Offset(0, 2),
                      ),
                    ],
            ),
            child: Stack(
              children: [
                Align(
                  alignment: Alignment.topLeft,
                  child: Text(
                    mode.label,
                    style: TextStyle(
                      fontFamily: 'SF Pro Rounded',
                      color: isSelected ? const Color(0xFF1D8BF1) : _darkText,
                      fontSize: 12.5.sp,
                      fontWeight:
                          isSelected ? FontWeight.w700 : FontWeight.w500,
                    ),
                  ),
                ),
                Align(
                  alignment: Alignment.bottomRight,
                  child: mode.iconUrl != null
                      ? CachedNetworkImage(
                          imageUrl: mode.iconUrl!,
                          width: 30.r,
                          height: 30.r,
                          memCacheWidth: 96,
                          memCacheHeight: 96,
                          fadeInDuration: Duration.zero,
                          errorWidget: (_, __, ___) => _buildFallbackModeIcon(mode),
                        )
                      : _buildFallbackModeIcon(mode),
                ),
              ],
            ),
          ),
          if (mode.isNew)
            Positioned(
              right: 2.w,
              top: -5.h,
              child: Container(
                padding: EdgeInsets.symmetric(horizontal: 5.5.w, vertical: 1.5.h),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [Color(0xFFFF4D8D), Color(0xFFFF2A6D)],
                  ),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  'NEW',
                  style: TextStyle(
                    fontFamily: 'SF Pro Rounded',
                    color: Colors.white,
                    fontSize: 8.sp,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.3,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildFallbackModeIcon(_RoomModeOption mode) {
    return Container(
      width: 28.r,
      height: 28.r,
      decoration: BoxDecoration(
        color: mode.fallbackColor.withValues(alpha: 0.16),
        shape: BoxShape.circle,
      ),
      alignment: Alignment.center,
      child: Icon(
        mode.fallbackIcon,
        color: mode.fallbackColor,
        size: 16.r,
      ),
    );
  }
}
