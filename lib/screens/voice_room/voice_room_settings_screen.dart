import 'dart:convert';
import 'dart:typed_data';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import '../../config/api_config.dart';
import '../../config/voice_room_backgrounds.dart';
import '../../models/voice_room.dart';
import '../../services/auth_service.dart';
import '../../services/voice_room_controller.dart';
import 'voice_room_admins_screen.dart';
import 'voice_room_block_list_screen.dart';

class VoiceRoomSettingsScreen extends StatefulWidget {
  const VoiceRoomSettingsScreen({
    super.key,
    required this.room,
    required this.controller,
  });

  final VoiceRoom room;
  final VoiceRoomController controller;

  static Future<void> open(
    BuildContext context,
    VoiceRoom room,
    VoiceRoomController controller,
  ) {
    return Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => VoiceRoomSettingsScreen(
          room: room,
          controller: controller,
        ),
      ),
    );
  }

  @override
  State<VoiceRoomSettingsScreen> createState() =>
      _VoiceRoomSettingsScreenState();
}

class _VoiceRoomSettingsScreenState extends State<VoiceRoomSettingsScreen> {
  static const Color _textPrimary = Color(0xFF1F2329);
  static const Color _textSecondary = Color(0xFF8C919B);
  static const Color _chevronColor = Color(0xFFC0C4CC);
  static const Color _hairline = Color(0xFFF2F3F5);
  static const Color _sectionGap = Color(0xFFF5F6F8);
  static const Color _toggleActive = Color(0xFF2CC5F8);

  static const List<(String, String, IconData)> _modeOptions = [
    (
      'Normal',
      'https://pub-fd1ebd25ee774b489fc5e915acd642a5.r2.dev/room-modes/normal.webp',
      Icons.home_rounded,
    ),
    (
      'Match',
      'https://pub-fd1ebd25ee774b489fc5e915acd642a5.r2.dev/room-modes/match.webp',
      Icons.favorite_rounded,
    ),
    (
      'Auction',
      'https://pub-fd1ebd25ee774b489fc5e915acd642a5.r2.dev/room-modes/auction.webp',
      Icons.gavel_rounded,
    ),
    (
      'Video',
      'https://pub-fd1ebd25ee774b489fc5e915acd642a5.r2.dev/room-modes/video.webp',
      Icons.videocam_rounded,
    ),
    (
      'Game',
      'https://pub-fd1ebd25ee774b489fc5e915acd642a5.r2.dev/room-modes/game.webp',
      Icons.sports_esports_rounded,
    ),
  ];

  static const List<String> _categoryOptions = [
    'Ent',
    'Link up',
    'Singing',
    'Music',
    'Chat',
    'Chill',
    'Gaming',
    'KTV',
  ];

  bool _uploadingCover = false;
  bool _savingToggle = false;

  VoiceRoom get _liveRoom {
    final cur = widget.controller.currentRoom;
    if (cur != null && cur.id == widget.room.id) return cur;
    return widget.room;
  }

  void _showSnack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        duration: const Duration(seconds: 2),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  String _partnerSeatLabel(String mode) {
    switch (mode) {
      case 'host_only':
        return 'Host Only';
      case 'off':
        return 'Off';
      case 'enable_all':
      default:
        return 'Enable All';
    }
  }

  String _displayRoomCode(VoiceRoom room) {
    if (room.roomCode.trim().isNotEmpty) return room.roomCode.trim();
    return 'P${10000 + room.id}';
  }

  Future<String?> _uploadImageToR2(Uint8List bytes, String filename) async {
    try {
      final token = await AuthService().getToken();
      final uri = ApiConfig.uri('/api/upload/image');
      final request = http.MultipartRequest('POST', uri);

      if (token != null) {
        request.headers['Authorization'] = 'Bearer $token';
      }

      request.files.add(
        http.MultipartFile.fromBytes(
          'file',
          bytes,
          filename: filename.isNotEmpty
              ? filename
              : 'room_cover_${DateTime.now().millisecondsSinceEpoch}.jpg',
        ),
      );

      final streamedResponse = await request.send();
      final response = await http.Response.fromStream(streamedResponse);

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        if (data['ok'] == true) {
          return (data['url'] ?? data['fileUrl'])?.toString();
        }
      }
    } catch (e) {
      debugPrint('[VoiceRoomSettings] Cover upload failed: $e');
    }
    return null;
  }

  Future<void> _editName() async {
    final textCtrl = TextEditingController(text: _liveRoom.title);
    final result = await showDialog<String>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14.r),
        ),
        title: Text(
          'Room Name',
          style: TextStyle(
            color: _textPrimary,
            fontSize: 15.sp,
            fontWeight: FontWeight.w500,
          ),
        ),
        content: TextField(
          controller: textCtrl,
          autofocus: true,
          maxLength: 50,
          style: TextStyle(color: _textPrimary, fontSize: 13.5.sp),
          decoration: InputDecoration(
            hintText: 'Enter room name',
            hintStyle: TextStyle(color: _textSecondary, fontSize: 13.sp),
            filled: true,
            fillColor: const Color(0xFFF5F6F8),
            contentPadding:
                EdgeInsets.symmetric(horizontal: 12.w, vertical: 10.h),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10.r),
              borderSide: BorderSide.none,
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop(),
            child: const Text('Cancel', style: TextStyle(color: _textSecondary)),
          ),
          TextButton(
            onPressed: () {
              final val = textCtrl.text.trim();
              if (val.isNotEmpty) Navigator.of(dialogCtx).pop(val);
            },
            child: const Text('Save', style: TextStyle(color: _toggleActive)),
          ),
        ],
      ),
    );
    textCtrl.dispose();

    if (result != null && result.isNotEmpty && result != _liveRoom.title) {
      final ok = await widget.controller.updateRoomInfo(title: result);
      if (!ok) _showSnack('Failed to update room name');
    }
  }

  Future<void> _pickAndUploadCover() async {
    if (_uploadingCover) return;
    try {
      final picked = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        imageQuality: 85,
        maxWidth: 1080,
      );
      if (picked == null) return;

      setState(() => _uploadingCover = true);
      final bytes = await picked.readAsBytes();
      final url = await _uploadImageToR2(bytes, picked.name);
      if (url != null && url.isNotEmpty) {
        final ok = await widget.controller.updateRoomInfo(coverUrl: url);
        if (!ok) _showSnack('Failed to save room cover');
      } else {
        _showSnack('Failed to upload image');
      }
    } catch (e) {
      _showSnack('Failed to pick image');
    } finally {
      if (mounted) setState(() => _uploadingCover = false);
    }
  }

  Future<void> _editAnnouncement() async {
    final textCtrl = TextEditingController(text: _liveRoom.announcement);
    final result = await showDialog<String>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14.r),
        ),
        title: Text(
          'Announcement',
          style: TextStyle(
            color: _textPrimary,
            fontSize: 15.sp,
            fontWeight: FontWeight.w500,
          ),
        ),
        content: TextField(
          controller: textCtrl,
          autofocus: true,
          maxLines: 5,
          minLines: 3,
          maxLength: 300,
          style: TextStyle(color: _textPrimary, fontSize: 13.sp),
          decoration: InputDecoration(
            hintText: 'Write a room announcement / notice...',
            hintStyle: TextStyle(color: _textSecondary, fontSize: 12.5.sp),
            filled: true,
            fillColor: const Color(0xFFF5F6F8),
            contentPadding:
                EdgeInsets.symmetric(horizontal: 12.w, vertical: 10.h),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10.r),
              borderSide: BorderSide.none,
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop(),
            child: const Text('Cancel', style: TextStyle(color: _textSecondary)),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop(textCtrl.text.trim()),
            child: const Text('Save', style: TextStyle(color: _toggleActive)),
          ),
        ],
      ),
    );
    textCtrl.dispose();

    if (result != null && result != _liveRoom.announcement) {
      final ok = await widget.controller.updateRoomInfo(announcement: result);
      if (!ok) _showSnack('Failed to update announcement');
    }
  }

  Future<void> _pickModeAndTags() async {
    String selectedMode = _liveRoom.roomMode.isNotEmpty
        ? _liveRoom.roomMode
        : 'Normal';
    String selectedCategory = _liveRoom.category.isNotEmpty
        ? _liveRoom.category
        : 'Singing';

    final saved = await showModalBottomSheet<bool>(
      context: context,
      backgroundColor: Colors.white,
      isScrollControlled: true,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16.r)),
      ),
      builder: (sheetCtx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            return SafeArea(
              top: false,
              child: Padding(
                padding: EdgeInsets.fromLTRB(16.w, 14.h, 16.w, 16.h),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          'Mode & Tags',
                          style: TextStyle(
                            color: _textPrimary,
                            fontSize: 14.5.sp,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        const Spacer(),
                        TextButton(
                          onPressed: () => Navigator.of(sheetCtx).pop(true),
                          child: const Text(
                            'Save',
                            style: TextStyle(color: _toggleActive),
                          ),
                        ),
                      ],
                    ),
                    SizedBox(height: 8.h),
                    Text(
                      'Room Mode',
                      style: TextStyle(
                        color: _textSecondary,
                        fontSize: 11.5.sp,
                      ),
                    ),
                    SizedBox(height: 8.h),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: _modeOptions.map((entry) {
                          final modeName = entry.$1;
                          final imageUrl = entry.$2;
                          final fallbackIcon = entry.$3;
                          final isSelected = selectedMode == modeName;
                          return Padding(
                            padding: EdgeInsets.only(right: 8.w),
                            child: GestureDetector(
                              onTap: () {
                                HapticFeedback.selectionClick();
                                setSheetState(() => selectedMode = modeName);
                              },
                              child: Container(
                                width: 62.w,
                                height: 58.h,
                                decoration: BoxDecoration(
                                  color: isSelected
                                      ? _toggleActive.withValues(alpha: 0.12)
                                      : const Color(0xFFF5F6F8),
                                  borderRadius: BorderRadius.circular(10.r),
                                  border: Border.all(
                                    color: isSelected
                                        ? _toggleActive
                                        : Colors.transparent,
                                    width: 1.2,
                                  ),
                                ),
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    CachedNetworkImage(
                                      imageUrl: imageUrl,
                                      width: 24.r,
                                      height: 24.r,
                                      fit: BoxFit.contain,
                                      errorWidget: (_, __, ___) => Icon(
                                        fallbackIcon,
                                        color: isSelected
                                            ? _toggleActive
                                            : _textSecondary,
                                        size: 20.r,
                                      ),
                                    ),
                                    SizedBox(height: 4.h),
                                    Text(
                                      modeName,
                                      style: TextStyle(
                                        color: isSelected
                                            ? _textPrimary
                                            : _textSecondary,
                                        fontSize: 10.sp,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          );
                        }).toList(),
                      ),
                    ),
                    SizedBox(height: 14.h),
                    Text(
                      'Tag / Category',
                      style: TextStyle(
                        color: _textSecondary,
                        fontSize: 11.5.sp,
                      ),
                    ),
                    SizedBox(height: 8.h),
                    Wrap(
                      spacing: 8.w,
                      runSpacing: 8.h,
                      children: _categoryOptions.map((cat) {
                        final isSelected = selectedCategory == cat;
                        return GestureDetector(
                          onTap: () {
                            HapticFeedback.selectionClick();
                            setSheetState(() => selectedCategory = cat);
                          },
                          child: Container(
                            padding: EdgeInsets.symmetric(
                              horizontal: 12.w,
                              vertical: 6.h,
                            ),
                            decoration: BoxDecoration(
                              color: isSelected
                                  ? _toggleActive.withValues(alpha: 0.12)
                                  : const Color(0xFFF5F6F8),
                              borderRadius: BorderRadius.circular(16.r),
                              border: Border.all(
                                color: isSelected
                                    ? _toggleActive
                                    : Colors.transparent,
                                width: 1,
                              ),
                            ),
                            child: Text(
                              cat,
                              style: TextStyle(
                                color:
                                    isSelected ? _toggleActive : _textPrimary,
                                fontSize: 12.sp,
                              ),
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );

    if (saved == true) {
      final ok = await widget.controller.updateRoomInfo(
        roomMode: selectedMode,
        category: selectedCategory,
      );
      if (!ok) _showSnack('Failed to update Mode & Tags');
    }
  }

  Future<void> _pickRoomBackground() async {
    final currentKey = VoiceRoomBackgrounds.byKey(_liveRoom.theme).key;
    final pickedKey = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colors.white,
      isScrollControlled: true,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16.r)),
      ),
      builder: (sheetCtx) {
        return SafeArea(
          top: false,
          child: Padding(
            padding: EdgeInsets.fromLTRB(16.w, 14.h, 16.w, 16.h),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Room Background',
                  style: TextStyle(
                    color: _textPrimary,
                    fontSize: 14.5.sp,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                SizedBox(height: 12.h),
                GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 4,
                    crossAxisSpacing: 10.w,
                    mainAxisSpacing: 10.h,
                    childAspectRatio: 0.78,
                  ),
                  itemCount: VoiceRoomBackgrounds.presets.length,
                  itemBuilder: (_, idx) {
                    final preset = VoiceRoomBackgrounds.presets[idx];
                    final isSelected = preset.key == currentKey;
                    return GestureDetector(
                      onTap: () {
                        HapticFeedback.selectionClick();
                        Navigator.of(sheetCtx).pop(preset.key);
                      },
                      child: Column(
                        children: [
                          Expanded(
                            child: Container(
                              decoration: preset.toDecoration().copyWith(
                                    borderRadius: BorderRadius.circular(10.r),
                                    border: Border.all(
                                      color: isSelected
                                          ? _toggleActive
                                          : const Color(0xFFE5E7EB),
                                      width: isSelected ? 2 : 1,
                                    ),
                                  ),
                              alignment: Alignment.topRight,
                              padding: EdgeInsets.all(4.r),
                              child: isSelected
                                  ? Container(
                                      width: 16.r,
                                      height: 16.r,
                                      decoration: const BoxDecoration(
                                        color: _toggleActive,
                                        shape: BoxShape.circle,
                                      ),
                                      child: Icon(
                                        Icons.check_rounded,
                                        color: Colors.white,
                                        size: 11.r,
                                      ),
                                    )
                                  : null,
                            ),
                          ),
                          SizedBox(height: 4.h),
                          Text(
                            preset.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: isSelected ? _toggleActive : _textPrimary,
                              fontSize: 10.5.sp,
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ],
            ),
          ),
        );
      },
    );

    if (pickedKey != null && pickedKey != currentKey) {
      final ok = await widget.controller.updateRoomInfo(theme: pickedKey);
      if (!ok) _showSnack('Failed to update background');
    }
  }

  Future<void> _pickPartnerSeatMode() async {
    final current = _liveRoom.partnerSeatMode;
    const options = <(String, String)>[
      ('enable_all', 'Enable All'),
      ('host_only', 'Host Only'),
      ('off', 'Off'),
    ];

    final picked = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16.r)),
      ),
      builder: (sheetCtx) {
        return SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: EdgeInsets.symmetric(vertical: 12.h),
                child: Text(
                  'Partner Seat',
                  style: TextStyle(
                    color: _textSecondary,
                    fontSize: 12.sp,
                  ),
                ),
              ),
              const Divider(height: 1, thickness: 1, color: _hairline),
              ...options.map((opt) {
                final isSelected = opt.$1 == current;
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    InkWell(
                      onTap: () {
                        HapticFeedback.selectionClick();
                        Navigator.of(sheetCtx).pop(opt.$1);
                      },
                      child: Container(
                        width: double.infinity,
                        height: 44.h,
                        alignment: Alignment.center,
                        child: Text(
                          opt.$2,
                          style: TextStyle(
                            color: isSelected ? _toggleActive : _textPrimary,
                            fontSize: 13.5.sp,
                          ),
                        ),
                      ),
                    ),
                    const Divider(height: 1, thickness: 1, color: _hairline),
                  ],
                );
              }),
              InkWell(
                onTap: () => Navigator.of(sheetCtx).pop(),
                child: Container(
                  width: double.infinity,
                  height: 44.h,
                  alignment: Alignment.center,
                  child: Text(
                    'Cancel',
                    style: TextStyle(color: _textSecondary, fontSize: 13.sp),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );

    if (picked != null && picked != current) {
      final ok = await widget.controller.updateRoomInfo(partnerSeatMode: picked);
      if (!ok) _showSnack('Failed to update Partner Seat setting');
    }
  }

  Future<String?> _promptPinDialog({required bool isChange}) async {
    final pinCtrl = TextEditingController();
    String? errorText;

    final pin = await showDialog<String>(
      context: context,
      builder: (dialogCtx) {
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            return AlertDialog(
              backgroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14.r),
              ),
              title: Text(
                isChange ? 'Change Room Password' : 'Set Room Password',
                style: TextStyle(
                  color: _textPrimary,
                  fontSize: 15.sp,
                  fontWeight: FontWeight.w500,
                ),
              ),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Enter a 4-digit numeric PIN to lock this room.',
                    style: TextStyle(color: _textSecondary, fontSize: 12.sp),
                  ),
                  SizedBox(height: 10.h),
                  TextField(
                    controller: pinCtrl,
                    autofocus: true,
                    keyboardType: TextInputType.number,
                    maxLength: 4,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: _textPrimary,
                      fontSize: 20.sp,
                      letterSpacing: 10,
                    ),
                    decoration: InputDecoration(
                      counterText: '',
                      hintText: '••••',
                      errorText: errorText,
                      filled: true,
                      fillColor: const Color(0xFFF5F6F8),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10.r),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(dialogCtx).pop(),
                  child: const Text('Cancel',
                      style: TextStyle(color: _textSecondary)),
                ),
                TextButton(
                  onPressed: () {
                    final v = pinCtrl.text.trim();
                    if (v.length != 4) {
                      setDialogState(
                        () => errorText = 'Please enter a 4-digit PIN',
                      );
                      return;
                    }
                    Navigator.of(dialogCtx).pop(v);
                  },
                  child: const Text('Confirm',
                      style: TextStyle(color: _toggleActive)),
                ),
              ],
            );
          },
        );
      },
    );
    pinCtrl.dispose();
    return pin;
  }

  Future<void> _toggleRoomPassword(bool enable) async {
    if (_savingToggle) return;
    if (enable) {
      final pin = await _promptPinDialog(isChange: false);
      if (pin == null) return;
      setState(() => _savingToggle = true);
      final ok = await widget.controller.updateRoomInfo(
        isLocked: true,
        pin: pin,
      );
      if (mounted) setState(() => _savingToggle = false);
      if (!ok) _showSnack('Failed to set room password');
    } else {
      setState(() => _savingToggle = true);
      final ok = await widget.controller.updateRoomInfo(isLocked: false);
      if (mounted) setState(() => _savingToggle = false);
      if (!ok) _showSnack('Failed to disable room password');
    }
  }

  Future<void> _handlePasswordRowTap() async {
    final hasPin = _liveRoom.hasPin && _liveRoom.isLocked;
    final pin = await _promptPinDialog(isChange: hasPin);
    if (pin == null) return;
    setState(() => _savingToggle = true);
    final ok = await widget.controller.updateRoomInfo(
      isLocked: true,
      pin: pin,
    );
    if (mounted) setState(() => _savingToggle = false);
    if (ok) {
      _showSnack(hasPin ? 'Room password updated' : 'Room password set');
    } else {
      _showSnack('Failed to save password');
    }
  }

  Future<void> _updateBoolToggle({
    bool? highQualityMode,
    bool? banTextChat,
    bool? noImages,
  }) async {
    if (_savingToggle) return;
    HapticFeedback.selectionClick();
    setState(() => _savingToggle = true);
    final ok = await widget.controller.updateRoomInfo(
      highQualityMode: highQualityMode,
      banTextChat: banTextChat,
      noImages: noImages,
    );
    if (mounted) setState(() => _savingToggle = false);
    if (!ok) _showSnack('Failed to save setting');
  }

  Widget _buildChevronRow({
    required String label,
    String? trailingText,
    Widget? trailingWidget,
    VoidCallback? onTap,
    bool showChevron = true,
  }) {
    return InkWell(
      onTap: onTap,
      child: Container(
        color: Colors.white,
        padding: EdgeInsets.symmetric(horizontal: 16.w, vertical: 14.h),
        child: Row(
          children: [
            Text(
              label,
              style: TextStyle(
                color: _textPrimary,
                fontSize: 13.5.sp,
                fontWeight: FontWeight.w400,
              ),
            ),
            SizedBox(width: 12.w),
            Expanded(
              child: Align(
                alignment: Alignment.centerRight,
                child: trailingWidget ??
                    (trailingText != null
                        ? Text(
                            trailingText,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.right,
                            style: TextStyle(
                              color: _textSecondary,
                              fontSize: 13.sp,
                              fontWeight: FontWeight.w400,
                            ),
                          )
                        : const SizedBox.shrink()),
              ),
            ),
            if (showChevron) ...[
              SizedBox(width: 4.w),
              Icon(
                Icons.chevron_right_rounded,
                color: _chevronColor,
                size: 18.sp,
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildToggleRow({
    required String label,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    return Container(
      color: Colors.white,
      padding: EdgeInsets.symmetric(horizontal: 16.w, vertical: 9.h),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                color: _textPrimary,
                fontSize: 13.5.sp,
                fontWeight: FontWeight.w400,
              ),
            ),
          ),
          Transform.scale(
            scale: 0.85,
            alignment: Alignment.centerRight,
            child: CupertinoSwitch(
              value: value,
              activeTrackColor: _toggleActive,
              inactiveTrackColor: const Color(0xFFE5E7EB),
              onChanged: onChanged,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRowDivider() {
    return Padding(
      padding: EdgeInsets.only(left: 16.w),
      child: const Divider(height: 0.8, thickness: 0.8, color: _hairline),
    );
  }

  Widget _buildSectionGap() {
    return Container(
      height: 8.h,
      color: _sectionGap,
    );
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.controller,
      builder: (context, _) {
        final room = _liveRoom;
        final announcementText = room.announcement.trim().isNotEmpty
            ? room.announcement.trim()
            : '-';
        final modeTagText =
            '${room.roomMode.trim().isNotEmpty ? room.roomMode.trim() : 'Normal'}·${room.category.trim().isNotEmpty ? room.category.trim() : 'Chat'}';
        final bgName = VoiceRoomBackgrounds.byKey(room.theme).name;
        final isPasswordEnabled = room.isLocked && room.hasPin;
        final roomCode = _displayRoomCode(room);

        return Scaffold(
          backgroundColor: _sectionGap,
          appBar: AppBar(
            backgroundColor: Colors.white,
            elevation: 0,
            scrolledUnderElevation: 0,
            toolbarHeight: 46.h,
            centerTitle: true,
            leading: IconButton(
              icon: Icon(
                Icons.arrow_back_ios_new_rounded,
                color: _textPrimary,
                size: 16.sp,
              ),
              onPressed: () {
                HapticFeedback.lightImpact();
                Navigator.of(context).pop();
              },
            ),
            title: Text(
              'Settings',
              style: TextStyle(
                color: _textPrimary,
                fontSize: 15.sp,
                fontWeight: FontWeight.w500,
              ),
            ),
            bottom: PreferredSize(
              preferredSize: const Size.fromHeight(0.8),
              child: Container(height: 0.8, color: _hairline),
            ),
          ),
          body: ListView(
            physics: const BouncingScrollPhysics(),
            children: [
              // Section 1: Name, Cover, Announcement, Mode & Tags, Room Background
              Container(
                color: Colors.white,
                child: Column(
                  children: [
                    _buildChevronRow(
                      label: 'Name',
                      trailingText: room.title,
                      onTap: _editName,
                    ),
                    _buildRowDivider(),
                    _buildChevronRow(
                      label: 'Cover',
                      trailingWidget: _uploadingCover
                          ? SizedBox(
                              width: 24.w,
                              height: 24.w,
                              child: const CircularProgressIndicator(
                                strokeWidth: 2,
                                color: _toggleActive,
                              ),
                            )
                          : ClipOval(
                              child: SizedBox(
                                width: 34.w,
                                height: 34.w,
                                child: room.coverUrl.trim().isNotEmpty
                                    ? CachedNetworkImage(
                                        imageUrl: room.coverUrl.trim(),
                                        fit: BoxFit.cover,
                                        placeholder: (_, __) => Container(
                                          color: const Color(0xFFE5E7EB),
                                        ),
                                        errorWidget: (_, __, ___) => Container(
                                          color: const Color(0xFFE5E7EB),
                                          child: Icon(
                                            Icons.image_outlined,
                                            size: 16.sp,
                                            color: _textSecondary,
                                          ),
                                        ),
                                      )
                                    : Container(
                                        color: const Color(0xFFE5E7EB),
                                        alignment: Alignment.center,
                                        child: Text(
                                          room.title.trim().isNotEmpty
                                              ? room.title
                                                  .trim()
                                                  .characters
                                                  .first
                                                  .toUpperCase()
                                              : 'R',
                                          style: TextStyle(
                                            color: _textSecondary,
                                            fontSize: 13.sp,
                                          ),
                                        ),
                                      ),
                              ),
                            ),
                      onTap: _pickAndUploadCover,
                    ),
                    _buildRowDivider(),
                    // Announcement row (label on top, text underneath + chevron)
                    InkWell(
                      onTap: _editAnnouncement,
                      child: Container(
                        color: Colors.white,
                        padding: EdgeInsets.symmetric(
                          horizontal: 16.w,
                          vertical: 12.h,
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Announcement',
                                    style: TextStyle(
                                      color: _textPrimary,
                                      fontSize: 13.5.sp,
                                      fontWeight: FontWeight.w400,
                                    ),
                                  ),
                                  SizedBox(height: 4.h),
                                  Text(
                                    announcementText,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: _textSecondary,
                                      fontSize: 12.sp,
                                      fontWeight: FontWeight.w400,
                                      height: 1.3,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            SizedBox(width: 8.w),
                            Icon(
                              Icons.chevron_right_rounded,
                              color: _chevronColor,
                              size: 18.sp,
                            ),
                          ],
                        ),
                      ),
                    ),
                    _buildRowDivider(),
                    _buildChevronRow(
                      label: 'Mode & Tags',
                      trailingText: modeTagText,
                      onTap: _pickModeAndTags,
                    ),
                    _buildRowDivider(),
                    _buildChevronRow(
                      label: 'Room Background',
                      trailingText: bgName,
                      onTap: _pickRoomBackground,
                    ),
                  ],
                ),
              ),

              _buildSectionGap(),

              // Section 2: Partner Seat, High Quality Mode, Ban Text Chatting, No Images
              Container(
                color: Colors.white,
                child: Column(
                  children: [
                    _buildChevronRow(
                      label: 'Partner Seat',
                      trailingText: _partnerSeatLabel(room.partnerSeatMode),
                      onTap: _pickPartnerSeatMode,
                    ),
                    _buildRowDivider(),
                    _buildToggleRow(
                      label: 'High Quality Mode',
                      value: room.highQualityMode,
                      onChanged: (val) =>
                          _updateBoolToggle(highQualityMode: val),
                    ),
                    _buildRowDivider(),
                    _buildToggleRow(
                      label: 'Ban Text Chatting',
                      value: room.banTextChat,
                      onChanged: (val) => _updateBoolToggle(banTextChat: val),
                    ),
                    _buildRowDivider(),
                    _buildToggleRow(
                      label: 'No Images',
                      value: room.noImages,
                      onChanged: (val) => _updateBoolToggle(noImages: val),
                    ),
                  ],
                ),
              ),

              _buildSectionGap(),

              // Section 3: Room Password toggle + Password row
              Container(
                color: Colors.white,
                child: Column(
                  children: [
                    _buildToggleRow(
                      label: 'Room Password',
                      value: isPasswordEnabled,
                      onChanged: _toggleRoomPassword,
                    ),
                    _buildRowDivider(),
                    _buildChevronRow(
                      label: 'Password',
                      trailingText: isPasswordEnabled ? '••••' : 'Not set',
                      onTap: _handlePasswordRowTap,
                    ),
                  ],
                ),
              ),

              _buildSectionGap(),

              // Section 4: Admin + Block List
              Container(
                color: Colors.white,
                child: Column(
                  children: [
                    _buildChevronRow(
                      label: 'Admin',
                      onTap: () {
                        HapticFeedback.lightImpact();
                        Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => VoiceRoomAdminsScreen(
                              room: room,
                              controller: widget.controller,
                            ),
                          ),
                        );
                      },
                    ),
                    _buildRowDivider(),
                    _buildChevronRow(
                      label: 'Block List',
                      onTap: () {
                        HapticFeedback.lightImpact();
                        Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => VoiceRoomBlockListScreen(
                              room: room,
                              controller: widget.controller,
                            ),
                          ),
                        );
                      },
                    ),
                  ],
                ),
              ),

              _buildSectionGap(),

              // Section 5: Room ID (plain text, NO chevron, tap copies)
              Container(
                color: Colors.white,
                child: _buildChevronRow(
                  label: 'Room ID',
                  trailingText: roomCode,
                  showChevron: false,
                  onTap: () {
                    HapticFeedback.lightImpact();
                    Clipboard.setData(ClipboardData(text: roomCode));
                    _showSnack('Room ID $roomCode copied!');
                  },
                ),
              ),

              SizedBox(height: 28.h),
            ],
          ),
        );
      },
    );
  }
}
