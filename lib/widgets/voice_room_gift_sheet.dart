import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import '../models/voice_room.dart';
import '../services/voice_room_controller.dart';
import '../services/wallet_service.dart';
import 'custom_icons.dart';
import 'user_avatar_with_frame.dart';

const String _kRedRose3dGiftUrl =
    'https://pub-fd1ebd25ee774b489fc5e915acd642a5.r2.dev/gifts/red-rose-3d.png';

enum _RecipientSelectMode { single, allSpeakers, all }

class _SeatRecipient {
  const _SeatRecipient({
    required this.user,
    required this.label,
    required this.isOwner,
  });

  final VoiceRoomUser user;
  final String label;
  final bool isOwner;
}

/// Compact WePlay-style Virtual Gift Tray Drawer
class VoiceRoomGiftSheet extends StatefulWidget {
  const VoiceRoomGiftSheet({
    super.key,
    required this.room,
    this.initialReceiver,
  });

  final VoiceRoom room;
  final VoiceRoomUser? initialReceiver;

  static Future<void> show(
    BuildContext context, {
    required VoiceRoom room,
    VoiceRoomUser? initialReceiver,
  }) {
    return showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (_) => VoiceRoomGiftSheet(
        room: room,
        initialReceiver: initialReceiver,
      ),
    );
  }

  @override
  State<VoiceRoomGiftSheet> createState() => _VoiceRoomGiftSheetState();
}

class _VoiceRoomGiftSheetState extends State<VoiceRoomGiftSheet> {
  late final List<_SeatRecipient> _recipients;
  late VoiceRoomUser _selectedReceiver;
  _RecipientSelectMode _selectMode = _RecipientSelectMode.single;
  VoiceRoomGift _selectedGift = VoiceRoomGift.availableGifts.first;
  double _myCoins = 0.0;
  bool _isLoadingWallet = true;

  @override
  void initState() {
    super.initState();
    _recipients = _buildSeatRecipients();
    _selectedReceiver = widget.initialReceiver ?? widget.room.host;
    _fetchWalletBalance();
  }

  List<_SeatRecipient> _buildSeatRecipients() {
    final list = <_SeatRecipient>[
      _SeatRecipient(
        user: widget.room.host,
        label: 'Owner',
        isOwner: true,
      ),
    ];

    final sortedSeats = List<VoiceSeat>.from(widget.room.seats)
      ..sort((a, b) => a.seatIndex.compareTo(b.seatIndex));

    for (final seat in sortedSeats) {
      final u = seat.user;
      if (u != null && u.id != widget.room.host.id) {
        if (!list.any((item) => item.user.id == u.id)) {
          list.add(
            _SeatRecipient(
              user: u,
              label: '${seat.seatIndex + 1}',
              isOwner: false,
            ),
          );
        }
      }
    }
    return list;
  }

  Future<void> _fetchWalletBalance() async {
    try {
      final balance = await WalletService().fetchBalance();
      if (mounted) {
        setState(() {
          _myCoins = balance.balanceCents / 100.0;
          _isLoadingWallet = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() => _isLoadingWallet = false);
      }
    }
  }

  List<VoiceRoomUser> _getTargetUsers() {
    switch (_selectMode) {
      case _RecipientSelectMode.single:
        return [_selectedReceiver];
      case _RecipientSelectMode.allSpeakers:
        final speakers = _recipients.where((r) => !r.isOwner).map((r) => r.user).toList();
        return speakers.isNotEmpty ? speakers : [widget.room.host];
      case _RecipientSelectMode.all:
        return _recipients.map((r) => r.user).toList();
    }
  }

  bool _isRecipientHighlighted(_SeatRecipient item) {
    switch (_selectMode) {
      case _RecipientSelectMode.single:
        return item.user.id == _selectedReceiver.id;
      case _RecipientSelectMode.allSpeakers:
        return !item.isOwner;
      case _RecipientSelectMode.all:
        return true;
    }
  }

  Future<void> _sendGift() async {
    final targets = _getTargetUsers();
    final totalCost = _selectedGift.coins * targets.length;

    if (_myCoins < totalCost) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Insufficient Kats Coins. Top up in your profile!'),
          backgroundColor: Color(0xFFEF4444),
        ),
      );
      return;
    }

    double remaining = _myCoins;
    for (final receiver in targets) {
      await VoiceRoomController().sendGift(
        _selectedGift,
        receiver,
        knownBalanceCoins: remaining,
      );
      remaining = (remaining - _selectedGift.coins).clamp(0.0, double.infinity);
    }

    if (mounted) {
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final targets = _getTargetUsers();
    final totalCost = _selectedGift.coins * targets.length;

    return Container(
      padding: EdgeInsets.only(
        left: 12.w,
        right: 12.w,
        top: 10.h,
        bottom: MediaQuery.of(context).viewInsets.bottom + 12.h,
      ),
      decoration: BoxDecoration(
        color: const Color(0xFF121216),
        borderRadius: BorderRadius.vertical(top: Radius.circular(18.r)),
        border: Border(
          top: BorderSide(
            color: Colors.white.withValues(alpha: 0.08),
            width: 0.8,
          ),
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Top Row: Seated Avatars (Owner + 1, 2, 3...) on Left | "All speaker" & "All" gray pills on Right
          SizedBox(
            height: 44.h,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: _recipients.length,
                    separatorBuilder: (_, __) => SizedBox(width: 8.w),
                    itemBuilder: (context, index) {
                      final item = _recipients[index];
                      final isSelected = _isRecipientHighlighted(item);

                      return GestureDetector(
                        onTap: () {
                          setState(() {
                            _selectMode = _RecipientSelectMode.single;
                            _selectedReceiver = item.user;
                          });
                        },
                        child: SizedBox(
                          width: 36.w,
                          height: 42.h,
                          child: Stack(
                            alignment: Alignment.topCenter,
                            clipBehavior: Clip.none,
                            children: [
                              Container(
                                padding: EdgeInsets.all(1.5.r),
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: isSelected
                                        ? const Color(0xFFFF7A45)
                                        : Colors.white.withValues(alpha: 0.16),
                                    width: isSelected ? 1.6 : 0.9,
                                  ),
                                ),
                                child: UserAvatarWithFrame(
                                  avatarUrl: item.user.avatarUrl,
                                  avatarFrame: item.user.avatarFrame,
                                  radius: 14.r,
                                  preserveLayoutFootprint: true,
                                  initials: item.user.fullName.isNotEmpty
                                      ? item.user.fullName[0].toUpperCase()
                                      : '?',
                                ),
                              ),
                              Positioned(
                                bottom: 1.h,
                                child: Container(
                                  padding: EdgeInsets.symmetric(
                                    horizontal: item.isOwner ? 4.5.w : 5.w,
                                    vertical: 1.h,
                                  ),
                                  decoration: BoxDecoration(
                                    color: isSelected
                                        ? const Color(0xFFFF7A45)
                                        : (item.isOwner
                                            ? const Color(0xFFFFB800)
                                            : const Color(0xFF2B2B30)),
                                    borderRadius: BorderRadius.circular(8.r),
                                    border: Border.all(
                                      color: const Color(0xFF121216),
                                      width: 0.9,
                                    ),
                                  ),
                                  child: Text(
                                    item.label,
                                    style: TextStyle(
                                      fontFamily: 'SF Pro Rounded',
                                      color: (!isSelected && item.isOwner)
                                          ? const Color(0xFF231400)
                                          : Colors.white,
                                      fontSize: item.isOwner ? 7.5.sp : 8.sp,
                                      fontWeight: FontWeight.w800,
                                      height: 1.05,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
                SizedBox(width: 8.w),
                // Right side gray pills: "All speaker" & "All"
                _buildGrayPill(
                  label: 'All speaker',
                  isSelected: _selectMode == _RecipientSelectMode.allSpeakers,
                  onTap: () {
                    setState(() {
                      _selectMode = _selectMode == _RecipientSelectMode.allSpeakers
                          ? _RecipientSelectMode.single
                          : _RecipientSelectMode.allSpeakers;
                    });
                  },
                ),
                SizedBox(width: 5.w),
                _buildGrayPill(
                  label: 'All',
                  isSelected: _selectMode == _RecipientSelectMode.all,
                  onTap: () {
                    setState(() {
                      _selectMode = _selectMode == _RecipientSelectMode.all
                          ? _RecipientSelectMode.single
                          : _RecipientSelectMode.all;
                    });
                  },
                ),
              ],
            ),
          ),

          SizedBox(height: 8.h),

          Divider(
            height: 1,
            thickness: 0.6,
            color: Colors.white.withValues(alpha: 0.07),
          ),

          SizedBox(height: 8.h),

          // Compact Gift Grid (4 columns x 2 rows)
          ConstrainedBox(
            constraints: BoxConstraints(maxHeight: 162.h),
            child: GridView.builder(
              shrinkWrap: true,
              physics: const BouncingScrollPhysics(),
              itemCount: VoiceRoomGift.availableGifts.length,
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 4,
                childAspectRatio: 0.96,
                crossAxisSpacing: 6.w,
                mainAxisSpacing: 6.h,
              ),
              itemBuilder: (context, index) {
                final gift = VoiceRoomGift.availableGifts[index];
                final isSelected = gift.id == _selectedGift.id;

                return GestureDetector(
                  onTap: () {
                    setState(() {
                      _selectedGift = gift;
                    });
                  },
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 160),
                    padding: EdgeInsets.symmetric(horizontal: 3.w, vertical: 4.h),
                    decoration: BoxDecoration(
                      color: isSelected
                          ? const Color(0xFFFF7A45).withValues(alpha: 0.16)
                          : const Color(0xFF1A1A20),
                      borderRadius: BorderRadius.circular(12.r),
                      border: Border.all(
                        color: isSelected
                            ? const Color(0xFFFF7A45)
                            : Colors.white.withValues(alpha: 0.06),
                        width: isSelected ? 1.4 : 0.7,
                      ),
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        SizedBox(
                          width: 30.r,
                          height: 30.r,
                          child: Center(
                            child: gift.id == 'gift_rose'
                                ? CachedNetworkImage(
                                    imageUrl: _kRedRose3dGiftUrl,
                                    width: 28.r,
                                    height: 28.r,
                                    fit: BoxFit.contain,
                                    errorWidget: (_, __, ___) => Text(
                                      gift.emoji,
                                      style: TextStyle(fontSize: 20.sp),
                                    ),
                                  )
                                : Text(
                                    gift.emoji,
                                    style: TextStyle(fontSize: 20.sp),
                                  ),
                          ),
                        ),
                        SizedBox(height: 3.h),
                        Text(
                          gift.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontFamily: 'SF Pro Rounded',
                            color: isSelected ? Colors.white : Colors.white70,
                            fontSize: 9.sp,
                            fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                          ),
                        ),
                        SizedBox(height: 1.5.h),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            CustomIcons.coinToken(color: const Color(0xFFFFB800), size: 8.5),
                            SizedBox(width: 2.w),
                            Text(
                              gift.coins.toStringAsFixed(0),
                              style: TextStyle(
                                color: const Color(0xFFFFB800),
                                fontSize: 9.sp,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),

          SizedBox(height: 10.h),

          // Compact Footer Row: Coin Balance on Left | Send Pill Button on Right
          Row(
            children: [
              Container(
                padding: EdgeInsets.symmetric(horizontal: 9.w, vertical: 5.h),
                decoration: BoxDecoration(
                  color: const Color(0xFFFFB800).withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(14.r),
                  border: Border.all(
                    color: const Color(0xFFFFB800).withValues(alpha: 0.25),
                    width: 0.8,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    CustomIcons.coinToken(color: const Color(0xFFFFB800), size: 11),
                    SizedBox(width: 4.w),
                    Text(
                      _isLoadingWallet ? '...' : '${_myCoins.toStringAsFixed(1)} KC',
                      style: TextStyle(
                        fontFamily: 'SF Pro Rounded',
                        color: const Color(0xFFFFB800),
                        fontSize: 11.sp,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
              const Spacer(),
              GestureDetector(
                onTap: _sendGift,
                child: Container(
                  height: 34.h,
                  padding: EdgeInsets.symmetric(horizontal: 18.w),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [Color(0xFFFF7A59), Color(0xFFFF4D6D)],
                    ),
                    borderRadius: BorderRadius.circular(17.r),
                    boxShadow: [
                      BoxShadow(
                        color: const Color(0xFFFF5252).withValues(alpha: 0.35),
                        blurRadius: 10,
                        offset: const Offset(0, 3),
                      ),
                    ],
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      CustomIcons.giftBox(color: Colors.white, size: 13),
                      SizedBox(width: 5.w),
                      Text(
                        'Send (${totalCost.toStringAsFixed(0)} KC)',
                        style: TextStyle(
                          fontFamily: 'SF Pro Rounded',
                          color: Colors.white,
                          fontSize: 11.5.sp,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildGrayPill({
    required String label,
    required bool isSelected,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: 8.w, vertical: 5.h),
        decoration: BoxDecoration(
          color: isSelected
              ? const Color(0xFF484852)
              : const Color(0xFF26262C),
          borderRadius: BorderRadius.circular(14.r),
          border: Border.all(
            color: isSelected
                ? const Color(0xFFFF7A45).withValues(alpha: 0.85)
                : Colors.white.withValues(alpha: 0.10),
            width: isSelected ? 1.1 : 0.7,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontFamily: 'SF Pro Rounded',
            color: isSelected ? Colors.white : Colors.white.withValues(alpha: 0.75),
            fontSize: 9.5.sp,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }
}
