import 'dart:math' as math;
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import '../config/api_config.dart';
import '../models/user.dart';
import '../models/voice_room.dart';
import '../screens/user_profile_screen.dart';
import '../services/auth_service.dart';
import '../services/feed_service.dart';
import 'user_avatar_with_frame.dart';

const String _kFlirtIconUrl =
    'https://pub-fd1ebd25ee774b489fc5e915acd642a5.r2.dev/icons/flirt.webp';
const String _kGiftIconUrl =
    'https://pub-fd1ebd25ee774b489fc5e915acd642a5.r2.dev/icons/gift.webp';
const String _kFollowIconUrl =
    'https://pub-fd1ebd25ee774b489fc5e915acd642a5.r2.dev/icons/add-friend.webp';

/// Centered Profile Card modal shown when tapping an occupied seat in a Voice Room.
class VoiceRoomProfileCard extends StatefulWidget {
  const VoiceRoomProfileCard({
    super.key,
    required this.user,
    required this.isRoomOwner,
    required this.isRoomAdmin,
    required this.isMe,
    this.isMuted = false,
    this.canModerate = false,
    this.onFlirt,
    this.onSendGift,
    this.onToggleMute,
    this.onLeaveSeat,
    this.onHostStageOptions,
    this.onMoreOptions,
    this.onModerateMute,
    this.onModerateLiftUp,
    this.onModerateKick,
  });

  final VoiceRoomUser user;
  final bool isRoomOwner;
  final bool isRoomAdmin;
  final bool isMe;
  final bool isMuted;
  final bool canModerate;
  final VoidCallback? onFlirt;
  final VoidCallback? onSendGift;
  final VoidCallback? onToggleMute;
  final VoidCallback? onLeaveSeat;
  final VoidCallback? onHostStageOptions;
  final VoidCallback? onMoreOptions;
  final VoidCallback? onModerateMute;
  final VoidCallback? onModerateLiftUp;
  final VoidCallback? onModerateKick;

  static Future<void> show(
    BuildContext context, {
    required VoiceRoomUser user,
    required bool isRoomOwner,
    required bool isRoomAdmin,
    required bool isMe,
    bool isMuted = false,
    bool canModerate = false,
    VoidCallback? onFlirt,
    VoidCallback? onSendGift,
    VoidCallback? onToggleMute,
    VoidCallback? onLeaveSeat,
    VoidCallback? onHostStageOptions,
    VoidCallback? onMoreOptions,
    VoidCallback? onModerateMute,
    VoidCallback? onModerateLiftUp,
    VoidCallback? onModerateKick,
  }) {
    return showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'VoiceRoomProfileCard',
      barrierColor: Colors.black.withValues(alpha: 0.65),
      transitionDuration: const Duration(milliseconds: 240),
      pageBuilder: (dialogContext, animation, secondaryAnimation) {
        return Center(
          child: Material(
            color: Colors.transparent,
            child: VoiceRoomProfileCard(
              user: user,
              isRoomOwner: isRoomOwner,
              isRoomAdmin: isRoomAdmin,
              isMe: isMe,
              isMuted: isMuted,
              canModerate: canModerate,
              onFlirt: onFlirt,
              onSendGift: onSendGift,
              onToggleMute: onToggleMute,
              onLeaveSeat: onLeaveSeat,
              onHostStageOptions: onHostStageOptions,
              onMoreOptions: onMoreOptions,
              onModerateMute: onModerateMute,
              onModerateLiftUp: onModerateLiftUp,
              onModerateKick: onModerateKick,
            ),
          ),
        );
      },
      transitionBuilder: (context, animation, secondaryAnimation, child) {
        final curved = CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutBack,
          reverseCurve: Curves.easeInCubic,
        );
        return FadeTransition(
          opacity: CurvedAnimation(parent: animation, curve: Curves.easeOut),
          child: ScaleTransition(
            scale: Tween<double>(begin: 0.88, end: 1.0).animate(curved),
            child: child,
          ),
        );
      },
    );
  }

  @override
  State<VoiceRoomProfileCard> createState() => _VoiceRoomProfileCardState();
}

class _VoiceRoomProfileCardState extends State<VoiceRoomProfileCard> {
  User? _hydratedProfile;
  bool _isFollowing = false;
  bool _isFollowingRequest = false;

  @override
  void initState() {
    super.initState();
    final uname = widget.user.username.trim();
    if (!widget.isMe && uname.isNotEmpty) {
      // Synchronously read preloaded following cache so all 3 icons appear on frame 1 with zero shift
      _isFollowing = FeedService.isUserFollowed(uname);
    }
    _hydrateProfile();
  }

  Future<void> _hydrateProfile() async {
    final username = widget.user.username.trim();
    if (username.isEmpty) return;
    try {
      final profile = await FeedService().loadUserProfile(username);
      if (mounted && profile != null) {
        setState(() {
          _hydratedProfile = profile;
          if (!_isFollowingRequest) {
            _isFollowing = profile.isFollowing;
          }
        });
      }
    } catch (_) {
      // Keep initial VoiceRoomUser data silently if network fetch fails
    }
  }

  Future<void> _handleFollowUser() async {
    if (_isFollowingRequest || _isFollowing || widget.isMe) return;
    final username = widget.user.username.trim();
    if (username.isEmpty) return;
    setState(() {
      _isFollowingRequest = true;
      _isFollowing = true; // optimistic hide
    });
    try {
      final updated = await FeedService().followUser(username);
      if (!mounted) return;
      setState(() {
        if (updated != null) {
          _hydratedProfile = updated;
          _isFollowing = updated.isFollowing;
        }
        _isFollowingRequest = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Followed ${_resolveFullName()}'),
          duration: const Duration(seconds: 1),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } catch (_) {
      if (mounted) {
        setState(() {
          _isFollowing = false;
          _isFollowingRequest = false;
        });
      }
    }
  }

  String _resolveCoverUrl() {
    final hydrated = _hydratedProfile?.coverUrl?.trim();
    if (hydrated != null && hydrated.isNotEmpty) return hydrated;
    final fromSeat = widget.user.coverUrl?.trim();
    if (fromSeat != null && fromSeat.isNotEmpty) return fromSeat;
    if (widget.isMe) {
      final meCover = AuthService().currentUser?.coverUrl?.trim();
      if (meCover != null && meCover.isNotEmpty) return meCover;
    }
    return '';
  }

  String _resolveAvatarUrl() {
    final hydrated = _hydratedProfile?.avatarUrl?.trim();
    if (hydrated != null && hydrated.isNotEmpty) return hydrated;
    return widget.user.avatarUrl;
  }

  String? _resolveAvatarFrame() {
    final hydrated = _hydratedProfile?.avatarFrame?.trim();
    if (hydrated != null && hydrated.isNotEmpty) return hydrated;
    if (widget.user.avatarFrame != null && widget.user.avatarFrame!.isNotEmpty) {
      return widget.user.avatarFrame;
    }
    if (widget.isMe) {
      return AuthService().currentUser?.avatarFrame;
    }
    return null;
  }

  String _resolveLocation() {
    final hydrated = _hydratedProfile?.location?.trim();
    if (hydrated != null && hydrated.isNotEmpty) return hydrated;
    final fromSeat = widget.user.location?.trim();
    if (fromSeat != null && fromSeat.isNotEmpty) return fromSeat;
    if (widget.isMe) {
      final meLoc = AuthService().currentUser?.location?.trim();
      if (meLoc != null && meLoc.isNotEmpty) return meLoc;
    }
    return '';
  }

  String _resolveFullName() {
    final hydrated = _hydratedProfile?.fullName?.trim();
    if (hydrated != null && hydrated.isNotEmpty) return hydrated;
    if (widget.user.fullName.trim().isNotEmpty) return widget.user.fullName.trim();
    return widget.user.username;
  }

  void _openFullProfile() {
    final username = widget.user.username.trim();
    if (username.isEmpty) return;
    final navigator = Navigator.of(context);
    navigator.pop();
    navigator.push(
      MaterialPageRoute(
        builder: (_) => UserProfileScreen(username: username),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final screenWidth = MediaQuery.of(context).size.width;
    final cardWidth = math.min(252.w, screenWidth - 68.w);
    final coverUrl = _resolveCoverUrl();
    final avatarUrl = _resolveAvatarUrl();
    final avatarFrame = _resolveAvatarFrame();
    final location = _resolveLocation();
    final fullName = _resolveFullName();
    final gender = (_hydratedProfile?.gender?.trim().isNotEmpty == true)
        ? _hydratedProfile!.gender
        : widget.user.gender;

    final coverHeight = 82.h;
    final avatarRadius = 26.r;

    return Container(
      width: cardWidth,
      decoration: BoxDecoration(
        color: const Color(0xFF141620),
        borderRadius: BorderRadius.circular(18.r),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.58),
            blurRadius: 22,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      foregroundDecoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18.r),
        border: Border.all(
          color: widget.isRoomOwner
              ? const Color(0xFFFFB800).withValues(alpha: 0.42)
              : Colors.white.withValues(alpha: 0.16),
          width: 1.0,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Top Cover Photo + Overlapping Avatar
          Stack(
            clipBehavior: Clip.none,
            alignment: Alignment.topCenter,
            children: [
              // Cover Photo Area
              SizedBox(
                width: double.infinity,
                height: coverHeight,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (coverUrl.isNotEmpty)
                      CachedNetworkImage(
                        imageUrl: ApiConfig.assetUrl(coverUrl),
                        fit: BoxFit.cover,
                        placeholder: (_, __) => _buildDefaultCoverGradient(),
                        errorWidget: (_, __, ___) => _buildDefaultCoverGradient(),
                      )
                    else
                      _buildDefaultCoverGradient(),
                    // Smooth dark gradient blend into card body
                    DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            Colors.black.withValues(alpha: 0.25),
                            Colors.black.withValues(alpha: 0.10),
                            const Color(0xFF141620).withValues(alpha: 0.85),
                            const Color(0xFF141620),
                          ],
                          stops: const [0.0, 0.45, 0.85, 1.0],
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              // Top-right Manage (optional) & Close buttons
              Positioned(
                top: 8.h,
                right: 8.w,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (widget.onMoreOptions != null) ...[
                      _buildCoverIconButton(
                        icon: Icons.more_horiz_rounded,
                        onTap: () {
                          Navigator.of(context).pop();
                          widget.onMoreOptions?.call();
                        },
                      ),
                      SizedBox(width: 5.w),
                    ],
                    _buildCoverIconButton(
                      icon: Icons.close_rounded,
                      onTap: () => Navigator.of(context).pop(),
                    ),
                  ],
                ),
              ),
            ],
          ),

          // Left-aligned Avatar + Right Info Column (Name + Gender + Owner/Admin tag -> Charm Level -> Place)
          Transform.translate(
            offset: Offset(0, -18.h),
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: 12.w),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  GestureDetector(
                    onTap: _openFullProfile,
                    child: Container(
                      padding: EdgeInsets.all(2.2.r),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: const Color(0xFF141620),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.45),
                            blurRadius: 10,
                            offset: const Offset(0, 3),
                          ),
                        ],
                      ),
                      child: UserAvatarWithFrame(
                        avatarUrl: avatarUrl,
                        avatarFrame: avatarFrame,
                        radius: avatarRadius,
                        preserveLayoutFootprint: true,
                        border: Border.all(
                          color: widget.isRoomOwner
                              ? const Color(0xFFFFB800)
                              : Colors.white.withValues(alpha: 0.25),
                          width: widget.isRoomOwner ? 1.6 : 1.2,
                        ),
                        initials: fullName.isNotEmpty ? fullName[0].toUpperCase() : '?',
                      ),
                    ),
                  ),
                  SizedBox(width: 10.w),
                  Expanded(
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: _openFullProfile,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          // Row 1: Name + Gender + Owner/Admin pill (same style as chat bubble)
                          Row(
                            children: [
                              Flexible(
                                child: Text(
                                  fullName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontFamily: 'SF Pro Rounded',
                                    color: Colors.white,
                                    fontSize: 11.5.sp,
                                    fontWeight: FontWeight.w400,
                                    letterSpacing: -0.1,
                                  ),
                                ),
                              ),
                              _buildGenderBadge(gender),
                              if (widget.isRoomOwner) ...[
                                SizedBox(width: 4.w),
                                _buildRolePill('Owner', const Color(0xFFEAB308)),
                              ] else if (widget.isRoomAdmin) ...[
                                SizedBox(width: 4.w),
                                _buildRolePill('Admin', const Color(0xFF38BDF8)),
                              ],
                            ],
                          ),

                          // Row 2: Charm Level badge directly below Name
                          SizedBox(height: 4.h),
                          Image.asset(
                            widget.user.charmBadgeAsset,
                            height: 13.h,
                            cacheHeight: 39,
                            fit: BoxFit.contain,
                            errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                          ),

                          // Row 3: Place / Location directly below Charm Level
                          SizedBox(height: 4.h),
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.location_on_rounded,
                                size: 11.r,
                                color: location.isNotEmpty
                                    ? const Color(0xFFFF6B9D)
                                    : Colors.white.withValues(alpha: 0.4),
                              ),
                              SizedBox(width: 2.5.w),
                              Flexible(
                                child: Text(
                                  location.isNotEmpty ? location : 'Region not set',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontFamily: 'SF Pro Rounded',
                                    color: location.isNotEmpty
                                        ? Colors.white.withValues(alpha: 0.80)
                                        : Colors.white.withValues(alpha: 0.42),
                                    fontSize: 10.sp,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),

          // Flirt + Send Gift WebP icon row (shown for other users AND for the room owner viewing their own card)
          if (!widget.isMe || widget.isRoomOwner) ...[
            Padding(
              padding: EdgeInsets.only(left: 16.w, right: 16.w, bottom: 10.h),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  _buildWebpActionIcon(
                    imageUrl: _kFlirtIconUrl,
                    label: 'Flirt',
                    fallbackIcon: Icons.favorite_rounded,
                    fallbackColor: const Color(0xFFFF4D8D),
                    onTap: () {
                      final rootCtx = Navigator.of(context).context;
                      Navigator.of(context).pop();
                      _showFlirtEmojiSheet(rootCtx);
                    },
                  ),
                  if (widget.onSendGift != null)
                    _buildWebpActionIcon(
                      imageUrl: _kGiftIconUrl,
                      label: 'Send Gift',
                      fallbackIcon: Icons.card_giftcard_rounded,
                      fallbackColor: const Color(0xFFFFB800),
                      onTap: () {
                        Navigator.of(context).pop();
                        widget.onSendGift?.call();
                      },
                    ),
                  if (!widget.isMe && !_isFollowing)
                    _buildWebpActionIcon(
                      imageUrl: _kFollowIconUrl,
                      label: 'Follow',
                      fallbackIcon: Icons.person_add_alt_1_rounded,
                      fallbackColor: const Color(0xFF38BDF8),
                      onTap: _handleFollowUser,
                    ),
                ],
              ),
            ),
          ],

          // Divider + Bottom Action Area (guest self-actions or owner/admin moderation bar)
          if (widget.isMe && !widget.isRoomOwner) ...[
            Divider(
              height: 1,
              thickness: 0.7,
              color: Colors.white.withValues(alpha: 0.08),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(12.w, 10.h, 12.w, 12.h),
              child: _buildSelfActions(),
            ),
          ] else if (!widget.isMe && widget.canModerate) ...[
            Divider(
              height: 1,
              thickness: 0.7,
              color: Colors.white.withValues(alpha: 0.08),
            ),
            _buildModerationBar(),
          ],
        ],
      ),
    );
  }

  Widget _buildWebpActionIcon({
    required String imageUrl,
    required String label,
    required IconData fallbackIcon,
    required Color fallbackColor,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: 10.w, vertical: 2.h),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 34.r,
              height: 34.r,
              child: CachedNetworkImage(
                imageUrl: imageUrl,
                width: 34.r,
                height: 34.r,
                fit: BoxFit.contain,
                fadeInDuration: Duration.zero,
                fadeOutDuration: Duration.zero,
                errorWidget: (_, __, ___) => Icon(
                  fallbackIcon,
                  color: fallbackColor,
                  size: 26.r,
                ),
              ),
            ),
            SizedBox(height: 3.h),
            Text(
              label,
              style: TextStyle(
                fontFamily: 'SF Pro Rounded',
                color: Colors.white.withValues(alpha: 0.88),
                fontSize: 9.5.sp,
                fontWeight: FontWeight.w400,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildModerationBar() {
    return SizedBox(
      height: 38.h,
      child: Row(
        children: [
          Expanded(
            child: _buildModerationTextButton(
              label: widget.isMuted ? 'Unmute' : 'Mute',
              onTap: () {
                Navigator.of(context).pop();
                widget.onModerateMute?.call();
              },
            ),
          ),
          Container(
            width: 0.7,
            height: 16.h,
            color: Colors.white.withValues(alpha: 0.12),
          ),
          Expanded(
            child: _buildModerationTextButton(
              label: 'Lift up',
              onTap: () {
                Navigator.of(context).pop();
                widget.onModerateLiftUp?.call();
              },
            ),
          ),
          Container(
            width: 0.7,
            height: 16.h,
            color: Colors.white.withValues(alpha: 0.12),
          ),
          Expanded(
            child: _buildModerationTextButton(
              label: 'Kick',
              color: const Color(0xFFFF6B6B),
              onTap: () {
                Navigator.of(context).pop();
                widget.onModerateKick?.call();
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildModerationTextButton({
    required String label,
    Color? color,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Center(
        child: Text(
          label,
          style: TextStyle(
            fontFamily: 'SF Pro Rounded',
            color: color ?? Colors.white.withValues(alpha: 0.88),
            fontSize: 11.sp,
            fontWeight: FontWeight.w400,
          ),
        ),
      ),
    );
  }

  /// Flirt Emojis bottom sheet (follows Gift BottomSheet template; placeholder empty state for now).
  static void _showFlirtEmojiSheet(BuildContext context) {
    showGeneralDialog<void>(
      context: context,
      useRootNavigator: false,
      barrierDismissible: true,
      barrierLabel: 'VoiceRoomFlirtSheet',
      barrierColor: Colors.transparent,
      transitionDuration: Duration.zero,
      pageBuilder: (sheetCtx, _, __) => Align(
        alignment: Alignment.bottomCenter,
        child: Material(
          color: Colors.transparent,
          child: Container(
            width: double.infinity,
            padding: EdgeInsets.only(
              left: 16.w,
              right: 16.w,
              top: 8.h,
              bottom: MediaQuery.of(sheetCtx).viewInsets.bottom + 14.h,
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
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  height: 24.h,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Flirt Emojis',
                        style: TextStyle(
                          fontFamily: 'SF Pro Rounded',
                          color: Colors.white,
                          fontSize: 11.sp,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      SizedBox(height: 2.h),
                      Container(
                        width: 14.w,
                        height: 1.6.h,
                        decoration: BoxDecoration(
                          color: const Color(0xFFFF7A45),
                          borderRadius: BorderRadius.circular(2.r),
                        ),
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
                SizedBox(
                  height: 140.h,
                  child: Center(
                    child: Text(
                      'Flirt emojis coming soon',
                      style: TextStyle(
                        fontFamily: 'SF Pro Rounded',
                        color: Colors.white.withValues(alpha: 0.45),
                        fontSize: 10.sp,
                        fontWeight: FontWeight.w400,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildDefaultCoverGradient() {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color(0xFF3B1D5E),
            Color(0xFF1F2242),
            Color(0xFF4C1D4B),
          ],
        ),
      ),
    );
  }

  Widget _buildCoverIconButton({
    required IconData icon,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 24.w,
        height: 24.w,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: Colors.black.withValues(alpha: 0.48),
          border: Border.all(
            color: Colors.white.withValues(alpha: 0.16),
            width: 0.7,
          ),
        ),
        child: Icon(
          icon,
          color: Colors.white.withValues(alpha: 0.92),
          size: 14.r,
        ),
      ),
    );
  }

  Widget _buildRolePill(String label, Color bgColor) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 5.5.w, vertical: 1.5.h),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(999.r),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontFamily: 'SF Pro Rounded',
          color: Colors.white,
          fontSize: 8.5.sp,
          fontWeight: FontWeight.w400,
          height: 1.0,
        ),
      ),
    );
  }

  Widget _buildGenderBadge(String? gender) {
    final g = (gender ?? '').trim().toLowerCase();
    final isMale = g == 'male' || g == 'm' || g == 'boy' || g == 'lalaki';
    final isFemale = g == 'female' || g == 'f' || g == 'girl' || g == 'babae';
    if (!isMale && !isFemale) return const SizedBox.shrink();

    final color = isMale ? const Color(0xFF60A5FA) : const Color(0xFFF472B6);
    return Container(
      margin: EdgeInsets.only(left: 4.w),
      padding: EdgeInsets.symmetric(horizontal: 3.w, vertical: 1.5.h),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(6.r),
      ),
      child: Icon(
        isMale ? Icons.male_rounded : Icons.female_rounded,
        color: color,
        size: 10.5.r,
      ),
    );
  }

  Widget _buildSelfActions() {
    return Row(
      children: [
        Expanded(
          child: _buildActionButton(
            label: widget.isMuted ? 'Unmute Mic' : 'Mute Mic',
            icon: widget.isMuted ? Icons.mic_off_rounded : Icons.mic_rounded,
            gradient: widget.isMuted
                ? const [Color(0xFFEF4444), Color(0xFFDC2626)]
                : const [Color(0xFF22C55E), Color(0xFF16A34A)],
            shadowColor: widget.isMuted
                ? const Color(0xFFEF4444)
                : const Color(0xFF22C55E),
            onTap: () {
              Navigator.of(context).pop();
              widget.onToggleMute?.call();
            },
          ),
        ),
        SizedBox(width: 8.w),
        if (widget.isRoomOwner)
          Expanded(
            child: _buildActionButton(
              label: 'Stage Options',
              icon: Icons.tune_rounded,
              gradient: const [Color(0xFF8B5CF6), Color(0xFF6366F1)],
              shadowColor: const Color(0xFF8B5CF6),
              onTap: () {
                Navigator.of(context).pop();
                widget.onHostStageOptions?.call();
              },
            ),
          )
        else
          Expanded(
            child: _buildActionButton(
              label: 'Leave Mic',
              icon: Icons.arrow_downward_rounded,
              gradient: const [Color(0xFF475569), Color(0xFF334155)],
              shadowColor: const Color(0xFF334155),
              onTap: () {
                Navigator.of(context).pop();
                widget.onLeaveSeat?.call();
              },
            ),
          ),
      ],
    );
  }

  Widget _buildActionButton({
    required String label,
    required IconData icon,
    required List<Color> gradient,
    required Color shadowColor,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        height: 33.h,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: gradient,
          ),
          borderRadius: BorderRadius.circular(11.r),
          boxShadow: [
            BoxShadow(
              color: shadowColor.withValues(alpha: 0.30),
              blurRadius: 8,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, color: Colors.white, size: 13.5.r),
            SizedBox(width: 4.5.w),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: 'SF Pro Rounded',
                  color: Colors.white,
                  fontSize: 11.sp,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
