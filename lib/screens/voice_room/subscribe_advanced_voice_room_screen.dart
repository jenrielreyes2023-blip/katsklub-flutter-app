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
import '../../services/wallet_service.dart';

class _BenefitInfo {
  final String tabLabel;
  final String title;
  final String description;

  const _BenefitInfo({
    required this.tabLabel,
    required this.title,
    required this.description,
  });
}

/// WePlay-inspired "Subscribe Advanced Voice Room" screen (Permanent Room = 999 KC).
class SubscribeAdvancedVoiceRoomScreen extends StatefulWidget {
  final User currentUser;
  final String initialTitle;
  final String initialCategory;
  final String initialRoomMode;
  final String? initialRoomPin;
  final VoiceRoom? existingPermanentRoom;

  const SubscribeAdvancedVoiceRoomScreen({
    super.key,
    required this.currentUser,
    required this.initialTitle,
    required this.initialCategory,
    required this.initialRoomMode,
    this.initialRoomPin,
    this.existingPermanentRoom,
  });

  @override
  State<SubscribeAdvancedVoiceRoomScreen> createState() =>
      _SubscribeAdvancedVoiceRoomScreenState();
}

class _SubscribeAdvancedVoiceRoomScreenState
    extends State<SubscribeAdvancedVoiceRoomScreen> {
  static const double _advancedRoomCost = 999.0;
  static const Color _cyan = Color(0xFF13C2F8);
  static const Color _darkText = Color(0xFF181C24);
  static const Color _bodyGray = Color(0xFF6B7280);
  static const Color _mutedGray = Color(0xFF9CA3AF);

  static const List<_BenefitInfo> _benefits = [
    _BenefitInfo(
      tabLabel: 'Room\nLevel',
      title: 'Room Level',
      description:
          'Stay in the advanced Voice Room or send gifts to gain experience and improve the room level. You will be able to unlock more features and bonus as your room levels up.',
    ),
    _BenefitInfo(
      tabLabel: 'Follow &\nRally',
      title: 'Follow & Rally',
      description:
          'Build your own room fanbase and rally followers straight into your live lounge whenever your party starts.',
    ),
    _BenefitInfo(
      tabLabel: 'Rec\nCard',
      title: 'Rec Card',
      description:
          'Stand out in the Party Rooms lobby with the exclusive Permanent star-shield badge and higher room visibility.',
    ),
    _BenefitInfo(
      tabLabel: 'Admin',
      title: 'Room Admin',
      description:
          'Appoint trusted Room Admins to manage seats, control the music queue, lock mics, and moderate chat even while you relax.',
    ),
    _BenefitInfo(
      tabLabel: 'Room\nGuard',
      title: 'Room Guard',
      description:
          'Unlock Daily, Weekly, and Total Room Guard leaderboards so your top supporters earn recognition inside your room.',
    ),
  ];

  int _selectedBenefitIndex = 0;
  double _myCoins = 0.0;
  bool _isLoadingCoins = true;
  bool _isSubmitting = false;

  @override
  void initState() {
    super.initState();
    _fetchWalletBalance();
  }

  Future<void> _fetchWalletBalance() async {
    try {
      final balance = await WalletService().fetchBalance();
      if (mounted) {
        setState(() {
          _myCoins = balance.balanceCents / 100.0;
          _isLoadingCoins = false;
        });
        return;
      }
    } catch (_) {}

    try {
      final token = await AuthService().getToken();
      if (token == null) {
        if (mounted) setState(() => _isLoadingCoins = false);
        return;
      }
      final res = await http.get(
        ApiConfig.uri('/api/wallet'),
        headers: {'Authorization': 'Bearer $token'},
      );
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        if (data is Map<String, dynamic> && data['ok'] == true) {
          num? raw;
          if (data['balanceCents'] is num) {
            raw = (data['balanceCents'] as num) / 100.0;
          } else if (data['coinsBalance'] is num) {
            raw = data['coinsBalance'] as num;
          } else if (data['balance'] is num) {
            raw = data['balance'] as num;
          } else if (data['wallet'] is Map) {
            final w = data['wallet'] as Map;
            if (w['balanceCents'] is num) {
              raw = (w['balanceCents'] as num) / 100.0;
            } else if (w['coinsBalance'] is num) {
              raw = w['coinsBalance'] as num;
            }
          }
          if (raw != null && mounted) {
            setState(() {
              _myCoins = raw!.toDouble();
              _isLoadingCoins = false;
            });
            return;
          }
        }
      }
    } catch (_) {}

    if (mounted) setState(() => _isLoadingCoins = false);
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

  Future<void> _handleSubscribeAndCreate() async {
    if (widget.existingPermanentRoom != null) {
      _showSnack(
        'You already own an active Advanced Voice Room ("${widget.existingPermanentRoom!.title}").',
      );
      return;
    }

    if (!_isLoadingCoins && _myCoins < _advancedRoomCost) {
      _showSnack(
        'Insufficient KatsCoins. 999 KC required (Wallet: ${_myCoins.toStringAsFixed(0)} KC).',
      );
      return;
    }

    final rawFull = widget.currentUser.fullName?.trim() ?? '';
    final rawUser = widget.currentUser.username?.trim() ?? '';
    final fallbackName = rawFull.isNotEmpty
        ? rawFull
        : (rawUser.isNotEmpty ? rawUser : 'My');
    final roomTitle = widget.initialTitle.trim().isNotEmpty
        ? widget.initialTitle.trim()
        : "$fallbackName's Room";

    setState(() => _isSubmitting = true);

    try {
      final token = await AuthService().getToken();
      final body = <String, dynamic>{
        'title': roomTitle,
        'category': widget.initialCategory,
        'roomMode': widget.initialRoomMode,
        'theme': 'cosmic_night',
        'roomType': 'permanent',
      };
      if (widget.initialRoomPin != null && widget.initialRoomPin!.length == 4) {
        body['roomPin'] = widget.initialRoomPin;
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
          // Pop both Subscribe screen and Create screen, then open the room
          Navigator.of(context).pop(room);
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
      debugPrint('[SubscribeAdvancedRoom] create error: $e');
    }

    if (mounted) {
      setState(() => _isSubmitting = false);
      _showSnack('Failed to open Advanced Voice Room. Please try again.');
    }
  }

  String _levelBadgeUrl(int lvl) {
    final padded = lvl.toString().padLeft(2, '0');
    return 'https://pub-fd1ebd25ee774b489fc5e915acd642a5.r2.dev/level-badges/level-$padded.png';
  }

  @override
  Widget build(BuildContext context) {
    final activeBenefit = _benefits[_selectedBenefitIndex];
    final hasExisting = widget.existingPermanentRoom != null;
    final bottomSafe = MediaQuery.of(context).padding.bottom;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.dark,
      child: Scaffold(
        backgroundColor: Colors.white,
        body: SafeArea(
          bottom: false,
          child: Column(
            children: [
              // Compact Top Bar
              Container(
                height: 40.h,
                padding: EdgeInsets.symmetric(horizontal: 4.w),
                decoration: const BoxDecoration(
                  color: Colors.white,
                  border: Border(
                    bottom: BorderSide(color: Color(0xFFF2F4F7), width: 0.8),
                  ),
                ),
                child: Row(
                  children: [
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => Navigator.of(context).pop(),
                      child: Padding(
                        padding: EdgeInsets.all(8.r),
                        child: Icon(
                          Icons.arrow_back_rounded,
                          color: _darkText,
                          size: 18.r,
                        ),
                      ),
                    ),
                    SizedBox(width: 2.w),
                    Text(
                      'Subscribe Advanced Voice Room',
                      style: TextStyle(
                        fontFamily: 'SF Pro Rounded',
                        color: _darkText,
                        fontSize: 13.5.sp,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),

              // Compact Main Content
              Expanded(
                child: SingleChildScrollView(
                  physics: const BouncingScrollPhysics(),
                  padding: EdgeInsets.fromLTRB(16.w, 12.h, 16.w, 16.h),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Intro paragraph
                      Text(
                        'Compared with regular voice rooms, premium voice rooms offer more features and privileges to help hosts manage their rooms.',
                        style: TextStyle(
                          fontFamily: 'SF Pro Rounded',
                          color: _bodyGray,
                          fontSize: 10.5.sp,
                          height: 1.38,
                        ),
                      ),

                      SizedBox(height: 14.h),

                      Text(
                        'Premium Voice Room Benefits',
                        style: TextStyle(
                          fontFamily: 'SF Pro Rounded',
                          color: _darkText,
                          fontSize: 12.5.sp,
                          fontWeight: FontWeight.w700,
                        ),
                      ),

                      SizedBox(height: 10.h),

                      // 5 Compact Benefit Tabs with pointer triangle on active tab
                      SizedBox(
                        height: 60.h,
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          physics: const BouncingScrollPhysics(),
                          itemCount: _benefits.length,
                          separatorBuilder: (_, __) => SizedBox(width: 7.w),
                          itemBuilder: (context, index) {
                            final b = _benefits[index];
                            final selected = index == _selectedBenefitIndex;
                            return GestureDetector(
                              onTap: () {
                                HapticFeedback.selectionClick();
                                setState(() => _selectedBenefitIndex = index);
                              },
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  AnimatedContainer(
                                    duration: const Duration(milliseconds: 160),
                                    width: 56.w,
                                    height: 48.h,
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(9.r),
                                      gradient: selected
                                          ? const LinearGradient(
                                              begin: Alignment.topCenter,
                                              end: Alignment.bottomCenter,
                                              colors: [
                                                Color(0xFF4ED9FF),
                                                Color(0xFF1BB7F5),
                                              ],
                                            )
                                          : null,
                                      color: selected ? null : Colors.white,
                                      border: selected
                                          ? null
                                          : Border.all(
                                              color: const Color(0xFFF0F2F5),
                                              width: 0.9,
                                            ),
                                      boxShadow: [
                                        BoxShadow(
                                          color: selected
                                              ? const Color(0x331BB7F5)
                                              : Colors.black.withValues(alpha: 0.035),
                                          blurRadius: 6,
                                          offset: const Offset(0, 2),
                                        ),
                                      ],
                                    ),
                                    alignment: Alignment.center,
                                    padding: EdgeInsets.symmetric(horizontal: 3.w),
                                    child: Text(
                                      b.tabLabel,
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        fontFamily: 'SF Pro Rounded',
                                        color: selected ? Colors.white : _darkText,
                                        fontSize: 9.5.sp,
                                        fontWeight:
                                            selected ? FontWeight.w700 : FontWeight.w500,
                                        height: 1.15,
                                      ),
                                    ),
                                  ),
                                  if (selected)
                                    CustomPaint(
                                      size: Size(9.w, 5.h),
                                      painter: const _DownTrianglePainter(
                                        color: Color(0xFF1BB7F5),
                                      ),
                                    )
                                  else
                                    SizedBox(height: 5.h),
                                ],
                              ),
                            );
                          },
                        ),
                      ),

                      SizedBox(height: 8.h),

                      // Benefit Visual Preview Card
                      Container(
                        width: double.infinity,
                        padding: EdgeInsets.all(11.w),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(12.r),
                          border: Border.all(
                            color: const Color(0xFFEDF0F5),
                            width: 0.9,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.02),
                              blurRadius: 8,
                              offset: const Offset(0, 1.5),
                            ),
                          ],
                        ),
                        child: _buildBenefitPreview(_selectedBenefitIndex),
                      ),

                      SizedBox(height: 14.h),

                      // Benefit Title & Description
                      Text(
                        activeBenefit.title,
                        style: TextStyle(
                          fontFamily: 'SF Pro Rounded',
                          color: _darkText,
                          fontSize: 12.sp,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      SizedBox(height: 4.h),
                      Text(
                        activeBenefit.description,
                        style: TextStyle(
                          fontFamily: 'SF Pro Rounded',
                          color: _bodyGray,
                          fontSize: 10.5.sp,
                          height: 1.4,
                        ),
                      ),
                    ],
                  ),
                ),
              ),

              // Bottom Pinned Compact CTA Area
              Padding(
                padding: EdgeInsets.fromLTRB(
                  20.w,
                  6.h,
                  20.w,
                  bottomSafe > 0 ? bottomSafe + 12.h : 16.h,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        'Advanced Voice Rooms stay active unless the owner is inactive for 90 days.',
                        style: TextStyle(
                          fontFamily: 'SF Pro Rounded',
                          color: _mutedGray,
                          fontSize: 9.5.sp,
                        ),
                      ),
                    ),
                    SizedBox(height: 8.h),
                    SizedBox(
                      width: double.infinity,
                      height: 38.h,
                      child: ElevatedButton(
                        onPressed:
                            (_isSubmitting || hasExisting) ? null : _handleSubscribeAndCreate,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: _cyan,
                          disabledBackgroundColor: const Color(0xFFD5DCE4),
                          foregroundColor: Colors.white,
                          elevation: 0,
                          padding: EdgeInsets.zero,
                          shape: const StadiumBorder(),
                        ),
                        child: _isSubmitting
                            ? SizedBox(
                                width: 16.r,
                                height: 16.r,
                                child: const CircularProgressIndicator(
                                  strokeWidth: 2.0,
                                  color: Colors.white,
                                ),
                              )
                            : hasExisting
                                ? Text(
                                    'Advanced Room Already Active',
                                    style: TextStyle(
                                      fontFamily: 'SF Pro Rounded',
                                      fontSize: 12.sp,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  )
                                : Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(
                                        'Open Now  999',
                                        style: TextStyle(
                                          fontFamily: 'SF Pro Rounded',
                                          fontSize: 12.5.sp,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                      SizedBox(width: 5.w),
                                      Container(
                                        width: 14.r,
                                        height: 14.r,
                                        decoration: BoxDecoration(
                                          shape: BoxShape.circle,
                                          gradient: const LinearGradient(
                                            begin: Alignment.topLeft,
                                            end: Alignment.bottomRight,
                                            colors: [
                                              Color(0xFFFFE066),
                                              Color(0xFFFFA800),
                                            ],
                                          ),
                                          border: Border.all(
                                            color: Colors.white,
                                            width: 1.0,
                                          ),
                                        ),
                                        alignment: Alignment.center,
                                        child: Container(
                                          width: 4.5.r,
                                          height: 4.5.r,
                                          decoration: BoxDecoration(
                                            color: Colors.white.withValues(alpha: 0.92),
                                            borderRadius: BorderRadius.circular(1),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                      ),
                    ),
                    SizedBox(height: 6.h),
                    Text(
                      hasExisting
                          ? 'Active room: "${widget.existingPermanentRoom!.title}" (1/1)'
                          : (_isLoadingCoins
                              ? 'Checking KatsCoins balance...'
                              : 'Charm must reach 1 to subscribe · Wallet: ${_myCoins.toStringAsFixed(0)} KC'),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontFamily: 'SF Pro Rounded',
                        color: _mutedGray,
                        fontSize: 9.5.sp,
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

  Widget _buildBenefitPreview(int index) {
    if (index == 0) {
      // Room Level preview showing real KatsKlub level badges 7..10
      const tiers = [
        (7, 'Lv.7 Elite Lounge', '800K EXP · Custom Badges & Effects'),
        (8, 'Lv.8 Royal Party', '2.0M EXP · Priority Lobby Ranking'),
        (9, 'Lv.9 Legend Stage', '4.8M EXP · Exclusive Crown Perks'),
        (10, 'Lv.10 Supreme Club', '11M+ EXP · Max Prestige & Bonuses'),
      ];
      return Column(
        children: tiers.map((tier) {
          return Padding(
            padding: EdgeInsets.symmetric(vertical: 4.5.h),
            child: Row(
              children: [
                CachedNetworkImage(
                  imageUrl: _levelBadgeUrl(tier.$1),
                  width: 26.r,
                  height: 26.r,
                  memCacheWidth: 80,
                  memCacheHeight: 80,
                  fadeInDuration: Duration.zero,
                  errorWidget: (_, __, ___) => Container(
                    width: 26.r,
                    height: 26.r,
                    decoration: const BoxDecoration(
                      color: Color(0xFFFFF4E5),
                      shape: BoxShape.circle,
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      '${tier.$1}',
                      style: TextStyle(
                        color: const Color(0xFFFF8C00),
                        fontSize: 10.5.sp,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ),
                SizedBox(width: 10.w),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        tier.$2,
                        style: TextStyle(
                          fontFamily: 'SF Pro Rounded',
                          color: _darkText,
                          fontSize: 10.5.sp,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      SizedBox(height: 1.5.h),
                      Text(
                        tier.$3,
                        style: TextStyle(
                          fontFamily: 'SF Pro Rounded',
                          color: _mutedGray,
                          fontSize: 9.5.sp,
                        ),
                      ),
                    ],
                  ),
                ),
                Container(
                  padding: EdgeInsets.symmetric(horizontal: 6.w, vertical: 2.h),
                  decoration: BoxDecoration(
                    color: const Color(0xFFE9F9FF),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    'LV.${tier.$1}',
                    style: TextStyle(
                      fontFamily: 'SF Pro Rounded',
                      color: const Color(0xFF12B5F0),
                      fontSize: 8.5.sp,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ],
            ),
          );
        }).toList(),
      );
    }

    final (IconData icon, Color accent, List<String> highlights) = switch (index) {
      1 => (
          Icons.campaign_rounded,
          const Color(0xFF1DBBFF),
          [
            'Grow a dedicated room fan club',
            'Invite friends & fans directly into your lounge',
            'Followers see when your room is active',
          ],
        ),
      2 => (
          Icons.workspace_premium_rounded,
          const Color(0xFFFF9A3E),
          [
            'Permanent star-shield badge in Party Rooms lobby',
            'Never expires after 24 hours',
            'Higher visibility in Popular room rankings',
          ],
        ),
      3 => (
          Icons.admin_panel_settings_rounded,
          const Color(0xFF8B5CF6),
          [
            'Assign trusted Room Admins anytime',
            'Admins manage seats, force-mute, and music queue',
            'Full room moderation & block-list controls',
          ],
        ),
      _ => (
          Icons.shield_rounded,
          const Color(0xFF10B981),
          [
            'Daily, Weekly, and Total Guard leaderboards',
            'Track top supporters and gift guard points',
            'Special recognition for loyal room members',
          ],
        ),
    };

    return Padding(
      padding: EdgeInsets.symmetric(vertical: 6.h, horizontal: 4.w),
      child: Column(
        children: [
          Container(
            width: 42.r,
            height: 42.r,
            decoration: BoxDecoration(
              color: accent.withValues(alpha: 0.12),
              shape: BoxShape.circle,
            ),
            alignment: Alignment.center,
            child: Icon(icon, color: accent, size: 22.r),
          ),
          SizedBox(height: 8.h),
          for (final line in highlights) ...[
            Padding(
              padding: EdgeInsets.symmetric(vertical: 3.h),
              child: Row(
                children: [
                  Icon(Icons.check_circle_rounded, color: accent, size: 13.5.r),
                  SizedBox(width: 6.w),
                  Expanded(
                    child: Text(
                      line,
                      style: TextStyle(
                        fontFamily: 'SF Pro Rounded',
                        color: _darkText,
                        fontSize: 10.5.sp,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _DownTrianglePainter extends CustomPainter {
  const _DownTrianglePainter({required this.color});
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color;
    final path = Path()
      ..moveTo(0, 0)
      ..lineTo(size.width, 0)
      ..lineTo(size.width / 2, size.height)
      ..close();
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _DownTrianglePainter oldDelegate) =>
      oldDelegate.color != color;
}
