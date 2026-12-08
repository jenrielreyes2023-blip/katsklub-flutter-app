import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import '../models/voice_room.dart';
import '../services/voice_room_controller.dart';
import '../services/wallet_service.dart';
import 'custom_icons.dart';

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

/// Ultra-compact WePlay-style Virtual Gift Tray Drawer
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
  static const List<String> _giftTabs = [
    'Bag',
    'Gift',
    'Special',
    'Noble Club',
    'VIP',
  ];

  late final List<_SeatRecipient> _recipients;
  late VoiceRoomUser _selectedReceiver;
  _RecipientSelectMode _selectMode = _RecipientSelectMode.single;
  int _selectedTabIndex = 1; // Default to "Gift" tab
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
        final speakers =
            _recipients.where((r) => !r.isOwner).map((r) => r.user).toList();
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
        left: 10.w,
        right: 10.w,
        top: 4.h,
        bottom: MediaQuery.of(context).viewInsets.bottom + 10.h,
      ),
      decoration: BoxDecoration(
        color: const Color(0xFF121216),
        borderRadius: BorderRadius.vertical(top: Radius.circular(16.r)),
        border: Border(
          top: BorderSide(
            color: Colors.white.withValues(alpha: 0.08),
            width: 0.7,
          ),
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Top Row: Small crisp circular avatars (no frame) tucked near top edge | Gray pills on right
          SizedBox(
            height: 32.h,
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
                      final avatarSize = 28.r;

                      return GestureDetector(
                        onTap: () {
                          setState(() {
                            _selectMode = _RecipientSelectMode.single;
                            _selectedReceiver = item.user;
                          });
                        },
                        child: SizedBox(
                          width: item.isOwner ? 34.w : 30.w,
                          height: 31.h,
                          child: Stack(
                            alignment: Alignment.topCenter,
                            clipBehavior: Clip.none,
                            children: [
                              Container(
                                width: avatarSize,
                                height: avatarSize,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: isSelected
                                        ? const Color(0xFFFF7A45)
                                        : Colors.white.withValues(alpha: 0.18),
                                    width: isSelected ? 1.4 : 0.8,
                                  ),
                                ),
                                child: ClipOval(
                                  child: item.user.avatarUrl.trim().isNotEmpty
                                      ? CachedNetworkImage(
                                          imageUrl: item.user.avatarUrl.trim(),
                                          width: avatarSize,
                                          height: avatarSize,
                                          fit: BoxFit.cover,
                                          placeholder: (_, __) => Container(
                                            color: const Color(0xFF222228),
                                          ),
                                          errorWidget: (_, __, ___) =>
                                              _buildFallbackInitial(item.user),
                                        )
                                      : _buildFallbackInitial(item.user),
                                ),
                              ),
                              // Label pill overlapping the bottom of the avatar circle
                              Positioned(
                                bottom: 0,
                                child: Container(
                                  padding: EdgeInsets.symmetric(
                                    horizontal: item.isOwner ? 4.w : 4.5.w,
                                    vertical: 0.7.h,
                                  ),
                                  decoration: BoxDecoration(
                                    color: isSelected
                                        ? const Color(0xFFFF7A45)
                                        : (item.isOwner
                                            ? const Color(0xFFFFB800)
                                            : const Color(0xFF2B2B32)),
                                    borderRadius: BorderRadius.circular(7.r),
                                    border: Border.all(
                                      color: const Color(0xFF121216),
                                      width: 0.8,
                                    ),
                                  ),
                                  child: Text(
                                    item.label,
                                    textAlign: TextAlign.center,
                                    maxLines: 1,
                                    style: TextStyle(
                                      fontFamily: 'SF Pro Rounded',
                                      color: (!isSelected && item.isOwner)
                                          ? const Color(0xFF1F1200)
                                          : Colors.white,
                                      fontSize: item.isOwner ? 6.8.sp : 7.2.sp,
                                      fontWeight: FontWeight.w500,
                                      height: 1.0,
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
                SizedBox(width: 6.w),
                _buildGrayPill(
                  label: 'All speakers',
                  isSelected: _selectMode == _RecipientSelectMode.allSpeakers,
                  onTap: () {
                    setState(() {
                      _selectMode =
                          _selectMode == _RecipientSelectMode.allSpeakers
                              ? _RecipientSelectMode.single
                              : _RecipientSelectMode.allSpeakers;
                    });
                  },
                ),
                SizedBox(width: 4.w),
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

          SizedBox(height: 2.h),

          Divider(
            height: 1,
            thickness: 0.5,
            color: Colors.white.withValues(alpha: 0.08),
          ),

          SizedBox(height: 4.h),

          // Category Tabs directly below divider: Bag | Gift | Special | Noble Club | VIP
          SizedBox(
            height: 25.h,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: _giftTabs.length,
              separatorBuilder: (_, __) => SizedBox(width: 14.w),
              itemBuilder: (context, index) {
                final label = _giftTabs[index];
                final isActive = _selectedTabIndex == index;
                return GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () {
                    setState(() {
                      _selectedTabIndex = index;
                    });
                  },
                  child: Padding(
                    padding: EdgeInsets.symmetric(horizontal: 3.w, vertical: 2.h),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          label,
                          style: TextStyle(
                            fontFamily: 'SF Pro Rounded',
                            color: isActive
                                ? Colors.white
                                : Colors.white.withValues(alpha: 0.52),
                            fontSize: 11.sp,
                            fontWeight:
                                isActive ? FontWeight.w500 : FontWeight.w400,
                          ),
                        ),
                        SizedBox(height: 2.h),
                        AnimatedContainer(
                          duration: const Duration(milliseconds: 160),
                          width: isActive ? 14.w : 0,
                          height: 1.6.h,
                          decoration: BoxDecoration(
                            color: const Color(0xFFFF7A45),
                            borderRadius: BorderRadius.circular(2.r),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),

          // Selected Gift Charm / Gold Bonus Hint (below category tabs)
          if (_selectedTabIndex == 1)
            Padding(
              padding: EdgeInsets.only(top: 2.h, bottom: 4.h),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Builder(
                  builder: (_) {
                    final charm = (_selectedGift.coins / 5).floor().clamp(1, 999999);
                    final hasRandomGold = _selectedGift.coins >= 100;
                    return RichText(
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      text: TextSpan(
                        style: TextStyle(
                          fontFamily: 'SF Pro Rounded',
                          fontSize: 9.5.sp,
                          fontWeight: FontWeight.w400,
                        ),
                        children: [
                          TextSpan(
                            text: 'Receiver ',
                            style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.65),
                            ),
                          ),
                          TextSpan(
                            text: 'Charm +$charm',
                            style: const TextStyle(
                              color: Color(0xFFFFD166),
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                          if (hasRandomGold)
                            TextSpan(
                              text: ', get a random amount of gold',
                              style: TextStyle(
                                color: Colors.white.withValues(alpha: 0.72),
                              ),
                            ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            )
          else
            SizedBox(height: 5.h),

          // Ultra-compact Gift Grid (under "Gift" tab) or compact placeholder for other tabs
          SizedBox(
            height: 138.h,
            child: _selectedTabIndex == 1
                ? GridView.builder(
                    physics: const BouncingScrollPhysics(),
                    itemCount: VoiceRoomGift.availableGifts.length,
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 4,
                      childAspectRatio: 1.08,
                      crossAxisSpacing: 5.w,
                      mainAxisSpacing: 5.h,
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
                          duration: const Duration(milliseconds: 150),
                          padding: EdgeInsets.symmetric(
                              horizontal: 3.w, vertical: 3.h),
                          decoration: BoxDecoration(
                            color: isSelected
                                ? const Color(0xFFFF7A45)
                                    .withValues(alpha: 0.15)
                                : const Color(0xFF1A1A20),
                            borderRadius: BorderRadius.circular(10.r),
                            border: Border.all(
                              color: isSelected
                                  ? const Color(0xFFFF7A45)
                                  : Colors.white.withValues(alpha: 0.06),
                              width: isSelected ? 1.2 : 0.6,
                            ),
                          ),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              SizedBox(
                                width: 26.r,
                                height: 26.r,
                                child: Center(
                                  child: gift.id == 'gift_rose'
                                      ? CachedNetworkImage(
                                          imageUrl: _kRedRose3dGiftUrl,
                                          width: 24.r,
                                          height: 24.r,
                                          fit: BoxFit.contain,
                                          errorWidget: (_, __, ___) => Text(
                                            gift.emoji,
                                            style: TextStyle(fontSize: 18.sp),
                                          ),
                                        )
                                      : Text(
                                          gift.emoji,
                                          style: TextStyle(fontSize: 18.sp),
                                        ),
                                ),
                              ),
                              SizedBox(height: 2.h),
                              Text(
                                gift.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontFamily: 'SF Pro Rounded',
                                  color: isSelected
                                      ? Colors.white
                                      : Colors.white70,
                                  fontSize: 8.5.sp,
                                  fontWeight: FontWeight.w400,
                                ),
                              ),
                              SizedBox(height: 1.h),
                              Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  CustomIcons.coinToken(
                                      color: const Color(0xFFFFB800), size: 8),
                                  SizedBox(width: 2.w),
                                  Text(
                                    gift.coins.toStringAsFixed(0),
                                    style: TextStyle(
                                      color: const Color(0xFFFFB800),
                                      fontSize: 8.5.sp,
                                      fontWeight: FontWeight.w400,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  )
                : Center(
                    child: Text(
                      _selectedTabIndex == 0
                          ? 'Your Bag is empty'
                          : '${_giftTabs[_selectedTabIndex]} gifts coming soon',
                      style: TextStyle(
                        fontFamily: 'SF Pro Rounded',
                        color: Colors.white.withValues(alpha: 0.45),
                        fontSize: 10.5.sp,
                        fontWeight: FontWeight.w400,
                      ),
                    ),
                  ),
          ),

          SizedBox(height: 8.h),

          // Compact Footer Row: Coin Balance on Left | Send Pill Button on Right
          Row(
            children: [
              Container(
                padding: EdgeInsets.symmetric(horizontal: 8.w, vertical: 4.h),
                decoration: BoxDecoration(
                  color: const Color(0xFFFFB800).withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(12.r),
                  border: Border.all(
                    color: const Color(0xFFFFB800).withValues(alpha: 0.22),
                    width: 0.7,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    CustomIcons.coinToken(
                        color: const Color(0xFFFFB800), size: 10),
                    SizedBox(width: 4.w),
                    Text(
                      _isLoadingWallet
                          ? '...'
                          : '${_myCoins.toStringAsFixed(1)} KC',
                      style: TextStyle(
                        fontFamily: 'SF Pro Rounded',
                        color: const Color(0xFFFFB800),
                        fontSize: 10.sp,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
              const Spacer(),
              GestureDetector(
                onTap: _sendGift,
                child: Container(
                  height: 30.h,
                  padding: EdgeInsets.symmetric(horizontal: 15.w),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [Color(0xFFFF7A59), Color(0xFFFF4D6D)],
                    ),
                    borderRadius: BorderRadius.circular(15.r),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      CustomIcons.giftBox(color: Colors.white, size: 11.5),
                      SizedBox(width: 4.w),
                      Text(
                        'Send (${totalCost.toStringAsFixed(0)} KC)',
                        style: TextStyle(
                          fontFamily: 'SF Pro Rounded',
                          color: Colors.white,
                          fontSize: 10.5.sp,
                          fontWeight: FontWeight.w500,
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

  Widget _buildFallbackInitial(VoiceRoomUser user) {
    final letter = user.fullName.isNotEmpty
        ? user.fullName[0].toUpperCase()
        : (user.username.isNotEmpty ? user.username[0].toUpperCase() : '?');
    return Container(
      color: const Color(0xFF2B2B34),
      alignment: Alignment.center,
      child: Text(
        letter,
        style: TextStyle(
          color: Colors.white70,
          fontSize: 11.sp,
          fontWeight: FontWeight.w400,
        ),
      ),
    );
  }

  Widget _buildGrayPill({
    required String label,
    required bool isSelected,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: 9.w, vertical: 5.h),
        decoration: BoxDecoration(
          color: isSelected ? const Color(0xFF44444E) : const Color(0xFF26262C),
          borderRadius: BorderRadius.circular(13.r),
          border: Border.all(
            color: isSelected
                ? const Color(0xFFFF7A45).withValues(alpha: 0.80)
                : Colors.white.withValues(alpha: 0.10),
            width: isSelected ? 1.0 : 0.6,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontFamily: 'SF Pro Rounded',
            color:
                isSelected ? Colors.white : Colors.white.withValues(alpha: 0.78),
            fontSize: 10.5.sp,
            fontWeight: FontWeight.w400,
          ),
        ),
      ),
    );
  }
}
