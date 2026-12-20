import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import '../../config/api_config.dart';
import '../../models/user.dart';

class ProfileMenuSheet extends StatelessWidget {
  const ProfileMenuSheet({
    super.key,
    required this.user,
  });

  final User user;

  @override
  Widget build(BuildContext context) {
    final bottomPadding = MediaQuery.paddingOf(context).bottom;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return SafeArea(
      top: false,
      child: Container(
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF101012) : const Color(0xFFF2F2F7),
          borderRadius: BorderRadius.vertical(top: Radius.circular(24.r)),
        ),
        padding: EdgeInsets.fromLTRB(14.w, 8.h, 14.w, 14.h + bottomPadding),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 36.w,
              height: 3.5.h,
              margin: EdgeInsets.only(bottom: 10.h),
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF38383A) : const Color(0xFFD1D1D6),
                borderRadius: BorderRadius.circular(999.r),
              ),
            ),
            _MoreOptionsCard(
              children: [
                _MoreOptionsRow(
                  label: 'Copy profile link',
                  icon: Icons.link_rounded,
                  onTap: () => Navigator.pop(context, 'copy_link'),
                ),
              ],
            ),
            SizedBox(height: 7.h),
            _MoreOptionsCard(
              children: [
                _MoreOptionsRow(
                  label: 'About account',
                  icon: Icons.info_outline,
                  onTap: () => Navigator.pop(context, 'about'),
                ),
                const _MoreOptionsDivider(),
                _MoreOptionsRow(
                  label: 'Edit profile',
                  icon: Icons.edit_outlined,
                  onTap: () => Navigator.pop(context, 'edit_profile'),
                ),
                const _MoreOptionsDivider(),
                _MoreOptionsRow(
                  label: 'Account settings',
                  icon: Icons.tune_rounded,
                  onTap: () => Navigator.pop(context, 'settings'),
                ),
                const _MoreOptionsDivider(),
                _MoreOptionsRow(
                  label: 'Manage Featured Photos',
                  icon: Icons.star_border_rounded,
                  onTap: () => Navigator.pop(context, 'manage_featured_photos'),
                ),
                if (user.isAdmin) ...[
                  const _MoreOptionsDivider(),
                  _MoreOptionsRow(
                    label: 'Admin Dashboard',
                    icon: Icons.shield_outlined,
                    onTap: () => Navigator.pop(context, 'admin_dashboard'),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _MoreOptionsCard extends StatelessWidget {
  const _MoreOptionsCard({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return ClipRRect(
      borderRadius: BorderRadius.circular(14.r),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF1E1E20) : Colors.white,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: children,
        ),
      ),
    );
  }
}

class _MoreOptionsRow extends StatelessWidget {
  const _MoreOptionsRow({
    required this.label,
    required this.icon,
    required this.onTap,
    this.textColor,
    this.iconColor,
  });

  final String label;
  final IconData icon;
  final VoidCallback onTap;
  final Color? textColor;
  final Color? iconColor;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final rowBg = isDark ? const Color(0xFF1E1E20) : Colors.white;
    final defaultItemColor =
        isDark ? const Color(0xFFE4E6EB) : const Color(0xFF111827);
    final effectiveTextColor = textColor ?? defaultItemColor;
    final effectiveIconColor = iconColor ?? defaultItemColor;

    return Material(
      color: rowBg,
      child: InkWell(
        onTap: onTap,
        splashColor:
            isDark ? const Color(0xFF28282B) : const Color(0xFFE5E7EB),
        highlightColor:
            isDark ? const Color(0xFF242426) : const Color(0xFFF3F4F6),
        child: Container(
          constraints: BoxConstraints(minHeight: 42.h),
          padding: EdgeInsets.symmetric(horizontal: 14.w, vertical: 8.5.h),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    fontFamily: 'SF Pro Rounded',
                    color: effectiveTextColor,
                    fontSize: 13.5.sp,
                    fontWeight: FontWeight.w500,
                    letterSpacing: -0.1,
                  ),
                ),
              ),
              Icon(
                icon,
                color: effectiveIconColor,
                size: 18.5.r,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class CoverPhotoOptionsSheet extends StatelessWidget {
  const CoverPhotoOptionsSheet({
    super.key,
    required this.hasCover,
    this.canUploadLiveWallpaper = false,
    required this.onViewCover,
    this.onRepositionCover,
    required this.onPickGallery,
    required this.onTakePhoto,
    this.onPickLiveWallpaper,
    required this.onRemoveCover,
  });

  final bool hasCover;
  final bool canUploadLiveWallpaper;
  final VoidCallback onViewCover;
  final VoidCallback? onRepositionCover;
  final VoidCallback onPickGallery;
  final VoidCallback onTakePhoto;
  final VoidCallback? onPickLiveWallpaper;
  final VoidCallback onRemoveCover;

  @override
  Widget build(BuildContext context) {
    final bottomPadding = MediaQuery.paddingOf(context).bottom;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    const destructiveColor = Color(0xFFEF4444);

    return SafeArea(
      top: false,
      child: Container(
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF101012) : const Color(0xFFF2F2F7),
          borderRadius: BorderRadius.vertical(top: Radius.circular(24.r)),
        ),
        padding: EdgeInsets.fromLTRB(14.w, 8.h, 14.w, 14.h + bottomPadding),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 36.w,
              height: 3.5.h,
              margin: EdgeInsets.only(bottom: 10.h),
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF38383A) : const Color(0xFFD1D1D6),
                borderRadius: BorderRadius.circular(999.r),
              ),
            ),
            _MoreOptionsCard(
              children: [
                if (hasCover) ...[
                  _MoreOptionsRow(
                    label: 'View cover photo',
                    icon: Icons.fullscreen_rounded,
                    onTap: onViewCover,
                  ),
                  const _MoreOptionsDivider(),
                  if (onRepositionCover != null) ...[
                    _MoreOptionsRow(
                      label: 'Reposition cover photo',
                      icon: Icons.open_with_rounded,
                      onTap: onRepositionCover!,
                    ),
                    const _MoreOptionsDivider(),
                  ],
                ],
                _MoreOptionsRow(
                  label: 'Take photo',
                  icon: Icons.photo_camera_outlined,
                  onTap: onTakePhoto,
                ),
                const _MoreOptionsDivider(),
                _MoreOptionsRow(
                  label: canUploadLiveWallpaper
                      ? 'Choose photo or GIF'
                      : 'Choose from gallery',
                  icon: Icons.photo_library_outlined,
                  onTap: onPickGallery,
                ),
                if (canUploadLiveWallpaper && onPickLiveWallpaper != null) ...[
                  const _MoreOptionsDivider(),
                  _MoreOptionsRow(
                    label: 'Upload live wallpaper (Video)',
                    icon: Icons.motion_photos_on_rounded,
                    onTap: onPickLiveWallpaper!,
                  ),
                ],
              ],
            ),
            if (hasCover) ...[
              SizedBox(height: 7.h),
              _MoreOptionsCard(
                children: [
                  _MoreOptionsRow(
                    label: 'Remove cover photo',
                    icon: Icons.delete_outline_rounded,
                    textColor: destructiveColor,
                    iconColor: destructiveColor,
                    onTap: onRemoveCover,
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _MoreOptionsDivider extends StatelessWidget {
  const _MoreOptionsDivider();

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Divider(
      height: 0.5,
      thickness: 0.5,
      indent: 14.w,
      color: isDark ? const Color(0xFF2C2C2E) : const Color(0xFFE5E5EA),
    );
  }
}

Future<void> showProfileAboutSheet(
  BuildContext context, {
  required User user,
  bool showPrivateFields = false,
}) {
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black.withValues(alpha: 0.52),
    isScrollControlled: true,
    builder: (_) => _ProfileAboutAccountSheet(
      user: user,
      showPrivateFields: showPrivateFields,
    ),
  );
}

class _ProfileAboutAccountSheet extends StatelessWidget {
  const _ProfileAboutAccountSheet({
    required this.user,
    required this.showPrivateFields,
  });

  final User user;
  final bool showPrivateFields;

  @override
  Widget build(BuildContext context) {
    final bottomPadding = MediaQuery.paddingOf(context).bottom;
    final items = _buildItems();
    final avatarUrl = user.avatarUrl?.trim() ?? '';
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return SafeArea(
      top: false,
      child: Container(
        decoration: BoxDecoration(
          color: isDark ? Theme.of(context).colorScheme.surface : const Color(0xFFF9FAFB),
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        ),
        padding: EdgeInsets.fromLTRB(16, 10, 16, 18 + bottomPadding),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.82,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 44,
                    height: 5,
                    decoration: BoxDecoration(
                      color: isDark ? const Color(0xFF3E4042) : const Color(0xFFD1D5DB),
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'About account',
                        style: TextStyle(fontFamily: 'SF Pro Rounded',
                          color: Theme.of(context).colorScheme.onSurface,
                          fontSize: 18.sp,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.2,
                        ),
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.close_rounded),
                      color: Theme.of(context).colorScheme.onSurface,
                      visualDensity: VisualDensity.compact,
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.surface,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: Theme.of(context).brightness == Brightness.dark
                          ? const Color(0xFF2F3031)
                          : const Color(0xFFE5E7EB),
                    ),
                  ),
                  child: Row(
                    children: [
                      CircleAvatar(
                        radius: 28,
                        backgroundColor: Theme.of(context).brightness == Brightness.dark
                            ? const Color(0xFF1E3A8A)
                            : const Color(0xFFEFF6FF),
                        backgroundImage: avatarUrl.isEmpty
                            ? null
                            : CachedNetworkImageProvider(
                                ApiConfig.assetUrl(avatarUrl),
                              ),
                        child: avatarUrl.isEmpty
                            ? Text(
                                user.initials,
                                style: TextStyle(fontFamily: 'SF Pro Rounded',
                                  color: Theme.of(context).brightness == Brightness.dark
                                      ? const Color(0xFF93C5FD)
                                      : const Color(0xFF2563EB),
                                  fontSize: 18.sp,
                                  fontWeight: FontWeight.w800,
                                ),
                              )
                            : null,
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              user.displayName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontFamily: 'SF Pro Rounded',
                                color: Theme.of(context).colorScheme.onSurface,
                                fontSize: 16.sp,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            if (user.handle != null) ...[
                              const SizedBox(height: 2),
                              Text(
                                user.handle!,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontFamily: 'SF Pro Rounded',
                                  color: Color(0xFF65676B),
                                  fontSize: 13.sp,
                                  fontWeight: FontWeight.w400,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 18),
                _AboutSectionHeader(
                  icon: Icons.info_outline_rounded,
                  title: 'Profile information',
                ),
                const SizedBox(height: 8),
                ClipRRect(
                  borderRadius: BorderRadius.circular(16),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: Theme.of(context).colorScheme.surface,
                      border: Border.all(
                        color: Theme.of(context).brightness == Brightness.dark
                            ? const Color(0xFF2F3031)
                            : const Color(0xFFE5E7EB),
                      ),
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: items.isEmpty
                        ? Padding(
                            padding: EdgeInsets.all(16),
                            child: Text(
                              'No visible account information yet.',
                              style: TextStyle(fontFamily: 'SF Pro Rounded',
                                color: Color(0xFF65676B),
                                fontSize: 14.sp,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          )
                        : Column(
                            children: [
                              for (var i = 0; i < items.length; i++) ...[
                                if (i > 0)
                                  Divider(
                                    height: 1,
                                    color: Theme.of(context).brightness == Brightness.dark
                                        ? const Color(0xFF2F3031)
                                        : const Color(0xFFF3F4F6),
                                  ),
                                items[i],
                              ],
                            ],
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

  List<Widget> _buildItems() {
    final items = <Widget>[];

    void add({
      required IconData icon,
      required String label,
      required String? value,
    }) {
      final cleanValue = value?.trim();
      if (cleanValue == null || cleanValue.isEmpty) {
        return;
      }
      items.add(_AboutInfoRow(icon: icon, label: label, value: cleanValue));
    }

    add(icon: Icons.badge_outlined, label: 'Role', value: user.roleTitle);
    add(icon: Icons.notes_rounded, label: 'Bio', value: user.bio);
    add(
      icon: Icons.email_outlined,
      label: 'Email',
      value: showPrivateFields || user.profileShowEmail ? user.email : null,
    );
    add(
      icon: Icons.phone_outlined,
      label: 'Phone',
      value: showPrivateFields || user.profileShowPhone ? user.phone : null,
    );
    add(
      icon: Icons.person_outline_rounded,
      label: 'Gender',
      value: showPrivateFields || user.profileShowGender
          ? _formatGender(user.gender)
          : null,
    );
    add(
      icon: Icons.cake_outlined,
      label: 'Birthday',
      value: showPrivateFields || user.profileShowBirthday
          ? _formatFullDate(user.birthday)
          : null,
    );
    add(
      icon: Icons.location_on_outlined,
      label: 'Location',
      value:
          showPrivateFields || user.profileShowLocation ? user.location : null,
    );
    add(
      icon: Icons.calendar_today_outlined,
      label: 'Joined',
      value: _formatFullDate(user.createdAt),
    );

    return items;
  }

  String? _formatGender(String? rawGender) {
    final value = rawGender?.trim();
    if (value == null || value.isEmpty) {
      return null;
    }
    return value
        .split(RegExp(r'\s+'))
        .map((part) => part.isEmpty
            ? part
            : '${part[0].toUpperCase()}${part.substring(1).toLowerCase()}')
        .join(' ');
  }

  String? _formatFullDate(String? rawDate) {
    final value = rawDate?.trim();
    if (value == null || value.isEmpty) {
      return null;
    }

    final parsed = DateTime.tryParse(value);
    if (parsed == null) {
      return value;
    }

    const monthNames = <String>[
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    return '${monthNames[parsed.month - 1]} ${parsed.day}, ${parsed.year}';
  }
}

class _AboutSectionHeader extends StatelessWidget {
  const _AboutSectionHeader({
    required this.icon,
    required this.title,
  });

  final IconData icon;
  final String title;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, size: 18, color: const Color(0xFF65676B)),
        const SizedBox(width: 8),
        Text(
          title,
          style: TextStyle(fontFamily: 'SF Pro Rounded',
            color: Theme.of(context).colorScheme.onSurface,
            fontSize: 14.sp,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.2,
          ),
        ),
      ],
    );
  }
}

class _AboutInfoRow extends StatelessWidget {
  const _AboutInfoRow({
    required this.icon,
    required this.label,
    required this.value,
  });

  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF2D2E30) : const Color(0xFFF3F4F6),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, size: 18, color: const Color(0xFF65676B)),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(fontFamily: 'SF Pro Rounded',
                    color: Color(0xFF65676B),
                    fontSize: 12.sp,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  value,
                  style: TextStyle(fontFamily: 'SF Pro Rounded',
                    color: Theme.of(context).colorScheme.onSurface,
                    fontSize: 14.sp,
                    fontWeight: FontWeight.w700,
                    height: 1.25,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
