import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import '../models/voice_room.dart';
import '../screens/wallet_screen.dart';
import '../services/auth_service.dart';
import '../services/voice_room_controller.dart';
import '../services/wallet_service.dart';

enum _RecipientSelectMode { single, allSpeakers, all }

class _SeatRecipient {
  const _SeatRecipient({
    required this.user,
    required this.label,
    required this.isOwner,
    this.isAway = false,
  });

  final VoiceRoomUser user;
  final String label;
  final bool isOwner;
  final bool isAway;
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

  /// Keeps the gift sheet's instant coin display in sync after combo taps or wallet updates.
  static void syncCachedCoins(double coins) {
    final clamped = coins.clamp(0.0, double.infinity);
    _VoiceRoomGiftSheetState._cachedCoins = clamped;
    _VoiceRoomGiftSheetState._cachedCoinsNotifier.value = clamped;
  }

  static Future<void> show(
    BuildContext context, {
    required VoiceRoom room,
    VoiceRoomUser? initialReceiver,
  }) {
    return showGeneralDialog<void>(
      context: context,
      useRootNavigator: false,
      barrierDismissible: true,
      barrierLabel: 'VoiceRoomGiftSheet',
      barrierColor: Colors.transparent,
      transitionDuration: Duration.zero,
      pageBuilder: (_, __, ___) => Align(
        alignment: Alignment.bottomCenter,
        child: Material(
          color: Colors.transparent,
          child: VoiceRoomGiftSheet(
            room: room,
            initialReceiver: initialReceiver,
          ),
        ),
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
  static const List<int> _quantityOptions = [1, 3, 10, 66, 99];

  static double? _cachedCoins;
  static final ValueNotifier<double?> _cachedCoinsNotifier =
      ValueNotifier<double?>(null);

  final PageController _giftPageController = PageController();
  int _currentGiftPage = 0;
  late final List<_SeatRecipient> _recipients;
  VoiceRoomUser? _selectedReceiver;
  _RecipientSelectMode _selectMode = _RecipientSelectMode.single;
  int _selectedTabIndex = 1; // Default to "Gift" tab
  VoiceRoomGift _selectedGift = VoiceRoomGift.availableGifts.first;
  int _selectedGiftBounceToken = 0;
  int _quantity = 1;
  bool _isPrivate = false;
  bool _showQtyPicker = false;
  double _myCoins = _cachedCoins ?? 0.0;
  bool _isLoadingWallet = _cachedCoins == null;
  bool _isSending = false;

  bool get _isOwnerAway {
    final controller = VoiceRoomController();
    if (controller.currentRoom?.id == widget.room.id) {
      return controller.isHostInRoom != true;
    }
    return !widget.room.isHostInRoom;
  }

  @override
  void initState() {
    super.initState();
    _recipients = _buildSeatRecipients();
    final preferred = widget.initialReceiver;
    final preferredAway = preferred != null &&
        preferred.id == widget.room.host.id &&
        _isOwnerAway;
    if (preferred != null && !preferredAway) {
      _selectedReceiver = preferred;
    } else {
      final firstAvailable = _recipients.where((r) => !r.isAway).firstOrNull;
      _selectedReceiver = firstAvailable?.user;
    }
    _cachedCoinsNotifier.addListener(_onCachedCoinsChanged);
    _fetchWalletBalance();
  }

  void _onCachedCoinsChanged() {
    final updated = _cachedCoinsNotifier.value;
    if (updated != null && mounted) {
      setState(() {
        _myCoins = updated;
        _isLoadingWallet = false;
      });
    }
  }

  @override
  void dispose() {
    _cachedCoinsNotifier.removeListener(_onCachedCoinsChanged);
    _giftPageController.dispose();
    super.dispose();
  }

  List<_SeatRecipient> _buildSeatRecipients() {
    final list = <_SeatRecipient>[
      _SeatRecipient(
        user: widget.room.host,
        label: 'Owner',
        isOwner: true,
        isAway: _isOwnerAway,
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
      final coins = balance.balanceCents / 100.0;
      _cachedCoins = coins;
      if (mounted) {
        setState(() {
          _myCoins = coins;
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
        final sel = _selectedReceiver;
        if (sel == null) return const [];
        if (sel.id == widget.room.host.id && _isOwnerAway) return const [];
        return [sel];
      case _RecipientSelectMode.allSpeakers:
        final speakers = _recipients
            .where((r) => !r.isOwner && !r.isAway)
            .map((r) => r.user)
            .toList();
        if (speakers.isNotEmpty) return speakers;
        return _isOwnerAway ? const [] : [widget.room.host];
      case _RecipientSelectMode.all:
        return _recipients
            .where((r) => !r.isAway)
            .map((r) => r.user)
            .toList();
    }
  }

  bool _isRecipientHighlighted(_SeatRecipient item) {
    if (item.isAway) return false;
    switch (_selectMode) {
      case _RecipientSelectMode.single:
        return _selectedReceiver != null && item.user.id == _selectedReceiver!.id;
      case _RecipientSelectMode.allSpeakers:
        return !item.isOwner;
      case _RecipientSelectMode.all:
        return true;
    }
  }

  void _openRechargePage() {
    final currentUser = AuthService().currentUser;
    if (currentUser == null) return;
    final navigator = Navigator.of(context);
    navigator.pop();
    navigator.push(
      MaterialPageRoute(
        builder: (_) => WalletScreen(user: currentUser),
      ),
    );
  }

  Future<void> _sendGift() async {
    if (_isSending) return;
    final targets = _getTargetUsers();
    if (targets.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            _isOwnerAway
                ? 'Room owner is currently out of the room'
                : 'Please select a recipient first',
          ),
          backgroundColor: const Color(0xFFEF4444),
        ),
      );
      return;
    }
    final perTargetCost = _selectedGift.coins * _quantity;
    final totalCost = perTargetCost * targets.length;

    if (_myCoins < totalCost) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Insufficient Kats Coins. Tap + to recharge!'),
          backgroundColor: Color(0xFFEF4444),
        ),
      );
      return;
    }

    _isSending = true;
    try {
      double remaining = _myCoins;
      for (final receiver in targets) {
        await VoiceRoomController().sendGift(
          _selectedGift,
          receiver,
          knownBalanceCoins: remaining,
          quantity: _quantity,
          isPrivate: _isPrivate,
        );
        remaining = (remaining - perTargetCost).clamp(0.0, double.infinity);
      }
      _cachedCoins = remaining;

      if (mounted) {
        Navigator.of(context).pop();
      }
    } finally {
      _isSending = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final formattedCoins = _isLoadingWallet
        ? '...'
        : (_myCoins == _myCoins.roundToDouble()
            ? _myCoins.toInt().toString()
            : _myCoins.toStringAsFixed(1));

    return Stack(
      clipBehavior: Clip.none,
      children: [
        Container(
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
                        padding: EdgeInsets.zero,
                        scrollDirection: Axis.horizontal,
                        itemCount: _recipients.length,
                        separatorBuilder: (_, __) => SizedBox(width: 8.w),
                        itemBuilder: (context, index) {
                          final item = _recipients[index];
                          final isSelected = _isRecipientHighlighted(item);
                          final avatarSize = 28.r;

                          return GestureDetector(
                            onTap: () {
                              if (item.isAway) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: Text('Room owner is currently out of the room'),
                                    duration: Duration(seconds: 1),
                                    behavior: SnackBarBehavior.floating,
                                  ),
                                );
                                return;
                              }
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
                                      child: Stack(
                                        fit: StackFit.expand,
                                        children: [
                                          item.user.avatarUrl.trim().isNotEmpty
                                              ? CachedNetworkImage(
                                                  imageUrl: item.user.avatarUrl.trim(),
                                                  width: avatarSize,
                                                  height: avatarSize,
                                                  memCacheWidth: 96,
                                                  memCacheHeight: 96,
                                                  fadeInDuration: Duration.zero,
                                                  fadeOutDuration: Duration.zero,
                                                  fit: BoxFit.cover,
                                                  placeholder: (_, __) => Container(
                                                    color: const Color(0xFF222228),
                                                  ),
                                                  errorWidget: (_, __, ___) =>
                                                      _buildFallbackInitial(item.user),
                                                )
                                              : _buildFallbackInitial(item.user),
                                          if (item.isAway)
                                            Container(
                                              color: Colors.black.withValues(alpha: 0.58),
                                              alignment: Alignment.center,
                                              child: Text(
                                                'Out',
                                                style: TextStyle(
                                                  fontFamily: 'SF Pro Rounded',
                                                  color: Colors.white,
                                                  fontSize: 7.5.sp,
                                                  fontWeight: FontWeight.w700,
                                                  height: 1.0,
                                                ),
                                              ),
                                            ),
                                        ],
                                      ),
                                    ),
                                  ),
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
                  padding: EdgeInsets.zero,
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
                          _showQtyPicker = false;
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

              // Fixed-height hint row so bottomsheet height never shifts when switching tabs
              SizedBox(
                height: 16.h,
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: _selectedTabIndex == 1
                      ? Builder(
                          builder: (_) {
                            final charm =
                                (_selectedGift.coins / 5).floor().clamp(1, 999999);
                            final hasRandomGold = _selectedGift.coins >= 100;
                            final text = hasRandomGold
                                ? "Receiver's charm +$charm, get a random amount of gold"
                                : "Receiver's charm +$charm";
                            return Text(
                              text,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontFamily: 'SF Pro Rounded',
                                color: Colors.white.withValues(alpha: 0.62),
                                fontSize: 8.5.sp,
                                fontWeight: FontWeight.w400,
                              ),
                            );
                          },
                        )
                      : const SizedBox.shrink(),
                ),
              ),

              // Horizontal Paged Gift Grid (4 cols x 2 rows = 8 gifts per page, sideways swipeable, NO vertical scroll)
              SizedBox(
                height: 170.h,
                child: _selectedTabIndex == 1
                    ? Builder(
                        builder: (_) {
                          const perPage = 8;
                          final allGifts = VoiceRoomGift.availableGifts;
                          final pageCount = (allGifts.length / perPage).ceil().clamp(1, 99);

                          return Column(
                            children: [
                              Expanded(
                                child: PageView.builder(
                                  controller: _giftPageController,
                                  scrollDirection: Axis.horizontal,
                                  physics: const BouncingScrollPhysics(),
                                  itemCount: pageCount,
                                  onPageChanged: (page) {
                                    setState(() {
                                      _currentGiftPage = page;
                                    });
                                  },
                                  itemBuilder: (context, pageIndex) {
                                    final start = pageIndex * perPage;
                                    final end = (start + perPage).clamp(0, allGifts.length);
                                    final pageGifts = allGifts.sublist(start, end);

                                    return GridView.builder(
                                      padding: EdgeInsets.zero,
                                      physics: const NeverScrollableScrollPhysics(),
                                      itemCount: pageGifts.length,
                                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                                        crossAxisCount: 4,
                                        mainAxisExtent: 78.h,
                                        crossAxisSpacing: 5.w,
                                        mainAxisSpacing: 4.h,
                                      ),
                                      itemBuilder: (context, index) {
                                        final gift = pageGifts[index];
                                        final isSelected = gift.id == _selectedGift.id;

                                        return GestureDetector(
                                          behavior: HitTestBehavior.opaque,
                                          onTap: () {
                                            setState(() {
                                              _selectedGift = gift;
                                              _selectedGiftBounceToken++;
                                              _showQtyPicker = false;
                                            });
                                          },
                                          child: AnimatedContainer(
                                            duration: const Duration(milliseconds: 140),
                                            padding: EdgeInsets.symmetric(
                                                horizontal: 3.w, vertical: 3.h),
                                            decoration: BoxDecoration(
                                              color: isSelected
                                                  ? Colors.white.withValues(alpha: 0.12)
                                                  : Colors.transparent,
                                              borderRadius: BorderRadius.circular(10.r),
                                              border: isSelected
                                                  ? Border.all(
                                                      color: Colors.white.withValues(alpha: 0.22),
                                                      width: 0.8,
                                                    )
                                                  : null,
                                            ),
                                            child: Column(
                                              mainAxisAlignment: MainAxisAlignment.center,
                                              children: [
                                                _GiftIconZoomPulse(
                                                  triggerKey: isSelected
                                                      ? '${gift.id}_$_selectedGiftBounceToken'
                                                      : gift.id,
                                                  active: isSelected,
                                                  child: SizedBox(
                                                    width: 42.r,
                                                    height: 42.r,
                                                    child: Center(
                                                      child: gift.imageUrl.isNotEmpty
                                                          ? CachedNetworkImage(
                                                              imageUrl: gift.imageUrl,
                                                              width: 42.r,
                                                              height: 42.r,
                                                              memCacheWidth: 144,
                                                              memCacheHeight: 144,
                                                              fadeInDuration: Duration.zero,
                                                              fadeOutDuration: Duration.zero,
                                                              fit: BoxFit.contain,
                                                              errorWidget: (_, __, ___) => Text(
                                                                gift.emoji,
                                                                style: TextStyle(fontSize: 24.sp),
                                                              ),
                                                            )
                                                          : Text(
                                                              gift.emoji,
                                                              style: TextStyle(fontSize: 24.sp),
                                                            ),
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
                                                SizedBox(height: 1.5.h),
                                                Row(
                                                  mainAxisAlignment: MainAxisAlignment.center,
                                                  children: [
                                                    _GoldCoinIcon(size: 9.5.r),
                                                    SizedBox(width: 2.5.w),
                                                    Text(
                                                      gift.coins.toStringAsFixed(0),
                                                      style: TextStyle(
                                                        fontFamily: 'SF Pro Rounded',
                                                        color: const Color(0xFFFFD166),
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
                                    );
                                  },
                                ),
                              ),
                              if (pageCount > 1)
                                Padding(
                                  padding: EdgeInsets.only(top: 3.h),
                                  child: Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: List.generate(pageCount, (i) {
                                      final active = i == _currentGiftPage;
                                      return AnimatedContainer(
                                        duration: const Duration(milliseconds: 160),
                                        margin: EdgeInsets.symmetric(horizontal: 2.5.w),
                                        width: active ? 10.w : 4.w,
                                        height: 3.5.h,
                                        decoration: BoxDecoration(
                                          color: active
                                              ? const Color(0xFFFF7A45)
                                              : Colors.white.withValues(alpha: 0.25),
                                          borderRadius: BorderRadius.circular(2.r),
                                        ),
                                      );
                                    }),
                                  ),
                                ),
                            ],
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

              // Bottom Row: [Coin + Total + Yellow '+' Recharge] on Left | [Private toggle + Sleek Split Orange Send (Black Qty | Send)] on Right
              Row(
                children: [
                  // Bottom-left: Small coin icon + white total coins + plain yellow '+' recharge icon (no circle)
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: _openRechargePage,
                    child: Padding(
                      padding: EdgeInsets.symmetric(vertical: 2.h),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _GoldCoinIcon(size: 12.r),
                          SizedBox(width: 4.w),
                          Text(
                            formattedCoins,
                            style: TextStyle(
                              fontFamily: 'SF Pro Rounded',
                              color: Colors.white,
                              fontSize: 11.sp,
                              fontWeight: FontWeight.w400,
                            ),
                          ),
                          SizedBox(width: 3.w),
                          Icon(
                            Icons.add_rounded,
                            color: const Color(0xFFFFC107),
                            size: 14.r,
                          ),
                        ],
                      ),
                    ),
                  ),

                  const Spacer(),

                  // Bottom-right: Private toggle
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () {
                      setState(() {
                        _isPrivate = !_isPrivate;
                        _showQtyPicker = false;
                      });
                    },
                    child: Padding(
                      padding: EdgeInsets.symmetric(horizontal: 6.w, vertical: 4.h),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 12.r,
                            height: 12.r,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: _isPrivate
                                  ? const Color(0xFFFF7A45)
                                  : Colors.transparent,
                              border: Border.all(
                                color: _isPrivate
                                    ? const Color(0xFFFF7A45)
                                    : Colors.white.withValues(alpha: 0.40),
                                width: 0.9,
                              ),
                            ),
                            child: _isPrivate
                                ? Icon(
                                    Icons.check_rounded,
                                    color: Colors.white,
                                    size: 8.5.r,
                                  )
                                : null,
                          ),
                          SizedBox(width: 4.w),
                          Text(
                            'Private',
                            style: TextStyle(
                              fontFamily: 'SF Pro Rounded',
                              color: _isPrivate
                                  ? Colors.white
                                  : Colors.white.withValues(alpha: 0.65),
                              fontSize: 10.sp,
                              fontWeight: FontWeight.w400,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),

                  SizedBox(width: 4.w),

                  // Sleek Slim Split Orange Send Button: [Black Qty (1 ⌃) | Send]
                  Container(
                    height: 23.h,
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [Color(0xFFFF8C42), Color(0xFFFF5E3A)],
                      ),
                      borderRadius: BorderRadius.circular(11.5.r),
                    ),
                    padding: EdgeInsets.all(1.2.r),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        // Black inner quantity selector capsule
                        GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () {
                            setState(() {
                              _showQtyPicker = !_showQtyPicker;
                            });
                          },
                          child: Container(
                            height: double.infinity,
                            padding: EdgeInsets.symmetric(horizontal: 6.w),
                            decoration: BoxDecoration(
                              color: const Color(0xFF141418),
                              borderRadius: BorderRadius.horizontal(
                                left: Radius.circular(10.5.r),
                                right: Radius.circular(3.r),
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  '$_quantity',
                                  style: TextStyle(
                                    fontFamily: 'SF Pro Rounded',
                                    color: Colors.white,
                                    fontSize: 10.sp,
                                    fontWeight: FontWeight.w400,
                                  ),
                                ),
                                SizedBox(width: 1.5.w),
                                Icon(
                                  _showQtyPicker
                                      ? Icons.keyboard_arrow_down_rounded
                                      : Icons.keyboard_arrow_up_rounded,
                                  color: Colors.white.withValues(alpha: 0.78),
                                  size: 11.5.r,
                                ),
                              ],
                            ),
                          ),
                        ),
                        // Orange Send tap area
                        GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: _sendGift,
                          child: Container(
                            height: double.infinity,
                            padding: EdgeInsets.symmetric(horizontal: 10.w),
                            alignment: Alignment.center,
                            child: Text(
                              'Send',
                              style: TextStyle(
                                fontFamily: 'SF Pro Rounded',
                                color: Colors.white,
                                fontSize: 10.sp,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),

        // Floating Quantity Picker Popup (1, 3, 10, 66, 99) right above the black quantity button
        if (_showQtyPicker)
          Positioned(
            right: 54.w,
            bottom: MediaQuery.of(context).viewInsets.bottom + 44.h,
            child: Container(
              width: 58.w,
              padding: EdgeInsets.symmetric(vertical: 4.h),
              decoration: BoxDecoration(
                color: const Color(0xFF1C1C22),
                borderRadius: BorderRadius.circular(10.r),
                border: Border.all(
                  color: Colors.white.withValues(alpha: 0.14),
                  width: 0.8,
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.55),
                    blurRadius: 12,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: _quantityOptions.reversed.map((qty) {
                  final isCurrent = _quantity == qty;
                  return GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () {
                      setState(() {
                        _quantity = qty;
                        _showQtyPicker = false;
                      });
                    },
                    child: Container(
                      width: double.infinity,
                      padding: EdgeInsets.symmetric(vertical: 5.h),
                      color: isCurrent
                          ? const Color(0xFFFF7A45).withValues(alpha: 0.18)
                          : Colors.transparent,
                      alignment: Alignment.center,
                      child: Text(
                        '$qty',
                        style: TextStyle(
                          fontFamily: 'SF Pro Rounded',
                          color: isCurrent
                              ? const Color(0xFFFF8C42)
                              : Colors.white.withValues(alpha: 0.85),
                          fontSize: 10.5.sp,
                          fontWeight:
                              isCurrent ? FontWeight.w500 : FontWeight.w400,
                        ),
                      ),
                    ),
                  );
                }).toList(),
              ),
            ),
          ),
      ],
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

/// Glossy yellow/gold coin icon with a clean white inner mark in the center.
class _GoldCoinIcon extends StatelessWidget {
  const _GoldCoinIcon({required this.size});
  final double size;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _GoldCoinPainter(),
      ),
    );
  }
}

class _GoldCoinPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.width / 2;

    // Outer glossy yellow-gold coin body
    final outerPaint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFFFFE066), Color(0xFFFFB800), Color(0xFFE69100)],
      ).createShader(Rect.fromCircle(center: center, radius: radius));
    canvas.drawCircle(center, radius, outerPaint);

    // Subtle inner rim
    final rimPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.45)
      ..style = PaintingStyle.stroke
      ..strokeWidth = (size.width * 0.08).clamp(0.7, 1.5);
    canvas.drawCircle(center, radius * 0.78, rimPaint);

    // Crisp white diamond/star center emblem
    final whitePaint = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.fill;
    final r = radius * 0.36;
    final diamond = Path()
      ..moveTo(center.dx, center.dy - r)
      ..lineTo(center.dx + r * 0.78, center.dy)
      ..lineTo(center.dx, center.dy + r)
      ..lineTo(center.dx - r * 0.78, center.dy)
      ..close();
    canvas.drawPath(diamond, whitePaint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Plays a quick zoom-in -> zoom-out bounce whenever a gift is selected.
class _GiftIconZoomPulse extends StatefulWidget {
  const _GiftIconZoomPulse({
    required this.triggerKey,
    required this.active,
    required this.child,
  });

  final String triggerKey;
  final bool active;
  final Widget child;

  @override
  State<_GiftIconZoomPulse> createState() => _GiftIconZoomPulseState();
}

class _GiftIconZoomPulseState extends State<_GiftIconZoomPulse>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _scale;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 240),
    );
    _scale = TweenSequence<double>([
      TweenSequenceItem(
        tween: Tween<double>(begin: 1.0, end: 1.22)
            .chain(CurveTween(curve: Curves.easeOut)),
        weight: 45,
      ),
      TweenSequenceItem(
        tween: Tween<double>(begin: 1.22, end: 1.0)
            .chain(CurveTween(curve: Curves.easeInOut)),
        weight: 55,
      ),
    ]).animate(_controller);
  }

  @override
  void didUpdateWidget(covariant _GiftIconZoomPulse oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active && widget.triggerKey != oldWidget.triggerKey) {
      _controller.forward(from: 0.0);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ScaleTransition(
      scale: _scale,
      child: widget.child,
    );
  }
}
