import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:image_picker/image_picker.dart';

import '../../config/api_config.dart';
import '../../models/user.dart';
import '../../services/auth_service.dart';
import '../../services/conversation_theme.dart';
import '../../services/dynamic_bubble_skin_store.dart';
import '../../services/feed_service.dart';
import '../../widgets/smooth_bottom_sheet.dart';

class ChatWallpaperView extends StatelessWidget {
  const ChatWallpaperView({super.key, required this.path});

  final String path;

  static final Map<String, Uint8List> _base64Cache = <String, Uint8List>{};

  static Uint8List? _decodeCachedBase64(String dataUrl) {
    final existing = _base64Cache[dataUrl];
    if (existing != null) return existing;
    try {
      final commaIdx = dataUrl.indexOf(',');
      final base64Str = commaIdx != -1 ? dataUrl.substring(commaIdx + 1) : dataUrl;
      final bytes = base64Decode(base64Str);
      if (_base64Cache.length >= 4) {
        _base64Cache.remove(_base64Cache.keys.first);
      }
      _base64Cache[dataUrl] = bytes;
      return bytes;
    } catch (_) {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    if (path.isEmpty || path == 'none') {
      return const SizedBox.shrink();
    }

    if (path.startsWith('preset:')) {
      final presetKey = path.replaceFirst('preset:', '');
      switch (presetKey) {
        case 'dark_mesh':
          return const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFF0F172A), Color(0xFF1E1B4B), Color(0xFF020617)],
              ),
            ),
          );
        case 'neon_cyber':
          return const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Color(0xFF180828), Color(0xFF0C1033), Color(0xFF050515)],
              ),
            ),
          );
        case 'warm_dusk':
          return const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topRight,
                end: Alignment.bottomLeft,
                colors: [Color(0xFF2E1065), Color(0xFF3B0764), Color(0xFF111827)],
              ),
            ),
          );
        case 'emerald_night':
          return const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFF064E3B), Color(0xFF022C22), Color(0xFF030712)],
              ),
            ),
          );
        case 'minimal_doodle':
        default:
          return const SizedBox.shrink();
      }
    }

    if (path.startsWith('data:')) {
      final bytes = _decodeCachedBase64(path);
      if (bytes == null || bytes.isEmpty) return const SizedBox.shrink();
      return Image.memory(
        bytes,
        fit: BoxFit.cover,
        cacheWidth: 1080,
        gaplessPlayback: true,
        errorBuilder: (_, __, ___) => const SizedBox.shrink(),
      );
    }

    if (path.startsWith('http://') ||
        path.startsWith('https://') ||
        path.startsWith('/')) {
      final fullUrl = ApiConfig.assetUrl(path);
      return CachedNetworkImage(
        imageUrl: fullUrl,
        fit: BoxFit.cover,
        memCacheWidth: 1080,
        maxWidthDiskCache: 1440,
        errorWidget: (_, __, ___) => const SizedBox.shrink(),
      );
    }

    if (!kIsWeb) {
      try {
        return Image.file(
          File(path),
          fit: BoxFit.cover,
          cacheWidth: 1080,
          gaplessPlayback: true,
          errorBuilder: (_, __, ___) => const SizedBox.shrink(),
        );
      } catch (_) {}
    }

    return const SizedBox.shrink();
  }
}

typedef SaveWallpaperCallback = Future<void> Function(
  String? path,
  double dim, {
  String? dataUrl,
  String? mime,
});

void showChatWallpaperPickerSheet({
  required BuildContext context,
  required ConversationTheme theme,
  required String? currentPath,
  required double currentDim,
  required SaveWallpaperCallback onSave,
}) {
  final isDark = Theme.of(context).brightness == Brightness.dark;
  final sheetText = isDark ? Colors.white : const Color(0xFF111827);

  String? tempPath =
      (currentPath == 'none' || currentPath?.isEmpty == true) ? null : currentPath;
  double tempDim = currentDim;
  String? tempDataUrl;
  String? tempMime;

  const presets = [
    {'key': 'preset:dark_mesh', 'name': 'Dark Mesh', 'color1': 0xFF0F172A, 'color2': 0xFF1E1B4B},
    {'key': 'preset:neon_cyber', 'name': 'Neon Cyber', 'color1': 0xFF180828, 'color2': 0xFF0C1033},
    {'key': 'preset:warm_dusk', 'name': 'Warm Dusk', 'color1': 0xFF2E1065, 'color2': 0xFF3B0764},
    {'key': 'preset:emerald_night', 'name': 'Emerald Night', 'color1': 0xFF064E3B, 'color2': 0xFF022C22},
  ];

  KatsBottomSheet.showCustom<void>(
    context,
    maxHeightFraction: 0.90,
    child: StatefulBuilder(
      builder: (sheetContext, setSheetState) {
        final hasActiveWallpaper =
            tempPath != null && tempPath!.isNotEmpty && tempPath != 'none';

        return SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.wallpaper_rounded, color: theme.accent, size: 22),
                  const SizedBox(width: 8),
                  Text(
                    'Chat Wallpaper',
                    style: TextStyle(
                      fontFamily: 'SF Pro Rounded',
                      fontSize: 16.sp,
                      fontWeight: FontWeight.w800,
                      color: sheetText,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: Container(
                  height: 105,
                  width: double.infinity,
                  decoration: BoxDecoration(
                    color: isDark ? const Color(0xFF0F0F10) : theme.background,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: isDark ? Colors.white12 : Colors.black12,
                    ),
                  ),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      if (hasActiveWallpaper) ...[
                        Positioned.fill(
                          child: ChatWallpaperView(path: tempPath!),
                        ),
                        Positioned.fill(
                          child: Container(
                            color: Colors.black.withValues(alpha: tempDim),
                          ),
                        ),
                      ] else
                        Positioned.fill(
                          child: Container(
                            color: isDark ? const Color(0xFF0F0F10) : theme.background,
                          ),
                        ),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                          children: [
                            Align(
                              alignment: Alignment.centerLeft,
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                                decoration: BoxDecoration(
                                  color: theme.otherBubble,
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Text(
                                  'Hey there! 👋',
                                  style: TextStyle(
                                    fontFamily: 'SF Pro Rounded',
                                    fontSize: 11.sp,
                                    fontWeight: FontWeight.w600,
                                    color: theme.otherBubbleText,
                                  ),
                                ),
                              ),
                            ),
                            Align(
                              alignment: Alignment.centerRight,
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                                decoration: BoxDecoration(
                                  color: theme.ownBubbleGradient != null ? null : theme.ownBubble,
                                  gradient: theme.ownBubbleGradient != null
                                      ? LinearGradient(
                                          colors: theme.ownBubbleGradient!,
                                          begin: Alignment.topLeft,
                                          end: Alignment.bottomRight,
                                        )
                                      : null,
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Text(
                                  'Live preview looks great! ✨',
                                  style: TextStyle(
                                    fontFamily: 'SF Pro Rounded',
                                    fontSize: 11.sp,
                                    fontWeight: FontWeight.w600,
                                    color: theme.ownBubbleText,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),
              InkWell(
                onTap: () async {
                  final picked = await ImagePicker().pickImage(source: ImageSource.gallery);
                  if (picked != null) {
                    try {
                      final bytes = await picked.readAsBytes();
                      final ext = picked.path.split('.').last.toLowerCase();
                      final mime = ext == 'png' ? 'image/png' : 'image/jpeg';
                      final dataUrl = 'data:$mime;base64,${base64Encode(bytes)}';
                      setSheetState(() {
                        tempPath = dataUrl;
                        tempDataUrl = dataUrl;
                        tempMime = mime;
                      });
                    } catch (_) {
                      setSheetState(() => tempPath = picked.path);
                    }
                  }
                },
                borderRadius: BorderRadius.circular(14),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                  decoration: BoxDecoration(
                    color: isDark ? const Color(0xFF2A2B2E) : const Color(0xFFF3F4F6),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: isDark ? Colors.white12 : Colors.black12,
                    ),
                  ),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(7),
                        decoration: BoxDecoration(
                          color: theme.accent,
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          Icons.add_photo_alternate_rounded,
                          color: Colors.white,
                          size: 18,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Choose from Phone Gallery',
                              style: TextStyle(
                                fontFamily: 'SF Pro Rounded',
                                fontSize: 12.5.sp,
                                fontWeight: FontWeight.bold,
                                color: sheetText,
                              ),
                            ),
                            Text(
                              'Upload your own custom background photo',
                              style: TextStyle(
                                fontFamily: 'SF Pro Rounded',
                                fontSize: 11.sp,
                                color: isDark ? Colors.grey[400] : Colors.grey[600],
                              ),
                            ),
                          ],
                        ),
                      ),
                      const Icon(Icons.chevron_right_rounded, color: Colors.grey, size: 18),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Text(
                'Preset Wallpapers',
                style: TextStyle(
                  fontFamily: 'SF Pro Rounded',
                  fontSize: 12.5.sp,
                  fontWeight: FontWeight.w700,
                  color: sheetText,
                ),
              ),
              const SizedBox(height: 8),
              SizedBox(
                height: 72,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: presets.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 10),
                  itemBuilder: (context, idx) {
                    final item = presets[idx];
                    final key = item['key'] as String;
                    final isSelected = tempPath == key;

                    return GestureDetector(
                      onTap: () => setSheetState(() {
                        tempPath = key;
                        tempDataUrl = null;
                        tempMime = null;
                      }),
                      child: Container(
                        width: 76,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(12),
                          gradient: LinearGradient(
                            colors: [
                              Color(item['color1'] as int),
                              Color(item['color2'] as int),
                            ],
                          ),
                          border: Border.all(
                            color: isSelected ? theme.accent : Colors.transparent,
                            width: isSelected ? 2.5 : 1,
                          ),
                        ),
                        child: Center(
                          child: Text(
                            item['name'] as String,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontFamily: 'SF Pro Rounded',
                              color: Colors.white,
                              fontSize: 10.5.sp,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(height: 14),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Background Dimming',
                    style: TextStyle(
                      fontFamily: 'SF Pro Rounded',
                      fontSize: 12.5.sp,
                      fontWeight: FontWeight.w700,
                      color: sheetText,
                    ),
                  ),
                  Text(
                    '${(tempDim * 100).toInt()}%',
                    style: TextStyle(
                      fontFamily: 'SF Pro Rounded',
                      fontSize: 12.5.sp,
                      fontWeight: FontWeight.bold,
                      color: theme.accent,
                    ),
                  ),
                ],
              ),
              SliderTheme(
                data: SliderTheme.of(context).copyWith(
                  trackHeight: 4,
                  thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
                  overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
                ),
                child: Slider(
                  value: tempDim,
                  min: 0.0,
                  max: 0.8,
                  divisions: 16,
                  activeColor: theme.accent,
                  inactiveColor: isDark ? Colors.white12 : Colors.black12,
                  onChanged: (val) => setSheetState(() => tempDim = val),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  if (tempPath != null) ...[
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () {
                          setSheetState(() {
                            tempPath = null;
                            tempDim = 0.35;
                            tempDataUrl = null;
                            tempMime = null;
                          });
                          onSave(null, 0.35);
                          Navigator.of(sheetContext).pop();
                        },
                        style: OutlinedButton.styleFrom(
                          side: const BorderSide(color: Colors.redAccent),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                          padding: const EdgeInsets.symmetric(vertical: 11),
                        ),
                        child: const Text(
                          'Reset',
                          style: TextStyle(
                            fontFamily: 'SF Pro Rounded',
                            color: Colors.redAccent,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                  ],
                  Expanded(
                    flex: 2,
                    child: ElevatedButton(
                      onPressed: () {
                        onSave(
                          tempPath,
                          tempDim,
                          dataUrl: tempDataUrl,
                          mime: tempMime,
                        );
                        Navigator.of(sheetContext).pop();
                      },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: theme.accent,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        padding: const EdgeInsets.symmetric(vertical: 11),
                      ),
                      child: const Text(
                        'Apply Wallpaper',
                        style: TextStyle(
                          fontFamily: 'SF Pro Rounded',
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
            ],
          ),
        );
      },
    ),
  );
}

void showChatThemePickerSheet({
  required BuildContext context,
  required MessageThread thread,
  required User? currentUser,
  required FeedService feedService,
  required ValueChanged<String> onThemeApplied,
}) {
  unawaited(DynamicBubbleSkinStore.ensureInitialized());
  if (DynamicBubbleSkinStore.skins.isEmpty) {
    unawaited(DynamicBubbleSkinStore.refresh(force: true));
  }

  final isDark = Theme.of(context).brightness == Brightness.dark;
  final textColor = isDark ? Colors.white : const Color(0xFF111827);

  final isJayrielOrAdmin = currentUser?.username == 'jayriel' ||
      currentUser?.id == '2' ||
      (currentUser?.isAdmin ?? false);

  const shopLegacyKeys = <String>{
    'bubble_dream',
    'sagittarius',
    'boba',
    'cyberpunk',
  };

  KatsBottomSheet.showCustom<void>(
    context,
    child: ValueListenableBuilder<List<DynamicBubbleSkin>>(
      valueListenable: DynamicBubbleSkinStore.skinsNotifier,
      builder: (sheetContext, dynamicSkins, _) {
        final current = ConversationThemeStore.themeFor(thread.id);
        final perThreadSkin =
            ConversationThemeStore.perThreadSelection(thread.id).trim().toLowerCase();
        final activeKatShopKey =
            ConversationThemeStore.activeBubbleThemeId.trim().toLowerCase();
        final ownedKeys = DynamicBubbleSkinStore.ownedKeys;

        final presetIds = <String>{
          for (final p in ConversationTheme.presets) p.id,
        };
        final extraDynamicSkins = dynamicSkins
            .where((s) => s.key.isNotEmpty && !presetIds.contains(s.key))
            .toList(growable: false);

        final items = <({
          ConversationTheme theme,
          DynamicBubbleSkin? dynamicSkin,
          bool isLocked,
          bool isKatShopActive,
        })>[
          for (final preset in ConversationTheme.presets)
            (
              theme: preset,
              dynamicSkin: null,
              isLocked: !isJayrielOrAdmin &&
                  shopLegacyKeys.contains(preset.id) &&
                  !ownedKeys.contains(preset.id) &&
                  activeKatShopKey != preset.id,
              isKatShopActive: activeKatShopKey == preset.id,
            ),
          for (final skin in extraDynamicSkins)
            (
              theme: ConversationTheme.byId(skin.key),
              dynamicSkin: skin,
              isLocked: !isJayrielOrAdmin &&
                  skin.price > 0 &&
                  !ownedKeys.contains(skin.key) &&
                  activeKatShopKey != skin.key,
              isKatShopActive: activeKatShopKey == skin.key,
            ),
        ];

        final canResetToKatShop = perThreadSkin.isNotEmpty &&
            activeKatShopKey.isNotEmpty &&
            perThreadSkin != activeKatShopKey;

        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Chat Bubble Skin',
                          style: TextStyle(
                            fontFamily: 'SF Pro Rounded',
                            color: textColor,
                            fontSize: 14.sp,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Choose the bubble skin for this conversation',
                          style: TextStyle(
                            fontFamily: 'SF Pro Rounded',
                            color: isDark
                                ? const Color(0xFF9CA3AF)
                                : const Color(0xFF6B7280),
                            fontSize: 11.5.sp,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (canResetToKatShop)
                    TextButton(
                      onPressed: () async {
                        final myId =
                            currentUser?.id ?? AuthService.currentUserIdSync;
                        await ConversationThemeStore.clearTheme(
                          thread.id,
                          currentUserId: myId.isNotEmpty ? myId : null,
                        );
                        onThemeApplied('');
                        try {
                          await feedService.updateThreadTheme(thread.id, '');
                        } catch (_) {}
                        if (sheetContext.mounted) {
                          Navigator.of(sheetContext).pop();
                        }
                      },
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      child: Text(
                        'Use KatShop',
                        style: TextStyle(
                          fontFamily: 'SF Pro Rounded',
                          fontSize: 11.5.sp,
                          fontWeight: FontWeight.w700,
                          color: const Color(0xFFFF7A59),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            SizedBox(
              height: 122,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: items.length,
                separatorBuilder: (_, __) => const SizedBox(width: 10),
                itemBuilder: (itemContext, index) {
                  final item = items[index];
                  return SizedBox(
                    width: 100,
                    child: ThemePreviewCard(
                      theme: item.theme,
                      dynamicSkin: item.dynamicSkin,
                      selected: item.theme.id == current.id,
                      isLocked: item.isLocked,
                      isKatShopActive: item.isKatShopActive,
                      onTap: () async {
                        if (item.isLocked) {
                          Navigator.of(sheetContext).pop();
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text(
                                'This chat bubble skin is locked. Unlock it in KatShop!',
                              ),
                              behavior: SnackBarBehavior.floating,
                              duration: Duration(seconds: 2),
                            ),
                          );
                          return;
                        }
                        final myId =
                            currentUser?.id ?? AuthService.currentUserIdSync;
                        await ConversationThemeStore.setTheme(
                          thread.id,
                          item.theme.id,
                          currentUserId: myId.isNotEmpty ? myId : null,
                        );
                        onThemeApplied(item.theme.id);
                        try {
                          await feedService.updateThreadTheme(
                            thread.id,
                            item.theme.id,
                          );
                        } catch (_) {}
                        if (sheetContext.mounted) {
                          Navigator.of(sheetContext).pop();
                        }
                      },
                    ),
                  );
                },
              ),
            ),
          ],
        );
      },
    ),
  );
}

class ThemePreviewCard extends StatelessWidget {
  const ThemePreviewCard({
    required this.theme,
    required this.selected,
    required this.onTap,
    this.dynamicSkin,
    this.isLocked = false,
    this.isKatShopActive = false,
  });

  final ConversationTheme theme;
  final DynamicBubbleSkin? dynamicSkin;
  final bool selected;
  final VoidCallback onTap;
  final bool isLocked;
  final bool isKatShopActive;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final displayTheme = theme.resolveForBrightness(Theme.of(context).brightness);
    final useGradient = displayTheme.ownBubbleGradient != null;
    final useDynamicImage = dynamicSkin != null && dynamicSkin!.isImageSkin;
    final isBoba = displayTheme.id == 'boba';
    final isSagittarius = displayTheme.id == 'sagittarius';

    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: selected
                ? displayTheme.accent
                : (isDark ? const Color(0xFF2D2E30) : const Color(0xFFE5E7EB)),
            width: selected ? 2 : 1,
          ),
        ),
        child: Column(
          children: [
            Stack(
              clipBehavior: Clip.none,
              children: [
                Container(
                  height: 72,
                  decoration: BoxDecoration(
                    color: isDark
                        ? displayTheme.background
                        : (dynamicSkin?.previewBgColor ?? displayTheme.background),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  padding: const EdgeInsets.all(8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Align(
                        alignment: Alignment.centerLeft,
                        child: Container(
                          width: 46,
                          height: 12,
                          decoration: BoxDecoration(
                            color: displayTheme.otherBubble,
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                      ),
                      Align(
                        alignment: Alignment.centerRight,
                        child: Stack(
                          clipBehavior: Clip.none,
                          children: [
                            Container(
                              width: 62,
                              height: 18,
                              decoration: BoxDecoration(
                                color: (useDynamicImage ||
                                        isBoba ||
                                        isSagittarius ||
                                        useGradient)
                                    ? null
                                    : displayTheme.ownBubble,
                                gradient: (!useDynamicImage &&
                                        !isBoba &&
                                        !isSagittarius &&
                                        useGradient)
                                    ? LinearGradient(
                                        colors: displayTheme.ownBubbleGradient!,
                                        begin: Alignment.topLeft,
                                        end: Alignment.bottomRight,
                                      )
                                    : null,
                                image: useDynamicImage
                                    ? DecorationImage(
                                        image: DynamicBubbleSkinStore.providerFor(
                                          dynamicSkin!.bubbleImageUrl,
                                        ),
                                        fit: BoxFit.fill,
                                        filterQuality: FilterQuality.low,
                                      )
                                    : ((isBoba || isSagittarius)
                                        ? DecorationImage(
                                            image: isBoba
                                                ? const AssetImage(
                                                    'assets/chatbubble/boba_bubble.png',
                                                  )
                                                : const AssetImage(
                                                    'assets/chatbubble/sagittarius_bubble.png',
                                                  ),
                                            fit: BoxFit.fill,
                                            filterQuality: FilterQuality.low,
                                          )
                                        : null),
                                borderRadius: (useDynamicImage ||
                                        isBoba ||
                                        isSagittarius)
                                    ? BorderRadius.circular(6)
                                    : BorderRadius.circular(10),
                              ),
                            ),
                            if (dynamicSkin != null &&
                                dynamicSkin!.topRightUrl.isNotEmpty)
                              Positioned(
                                top: -6,
                                right: -5,
                                child: RepaintBoundary(
                                  child: Image(
                                    image: DynamicBubbleSkinStore.providerFor(
                                      dynamicSkin!.topRightUrl,
                                    ),
                                    width: 16,
                                    height: 16,
                                    fit: BoxFit.contain,
                                    gaplessPlayback: true,
                                    filterQuality: FilterQuality.low,
                                    errorBuilder: (_, __, ___) =>
                                        const SizedBox.shrink(),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                if (isLocked)
                  Positioned(
                    top: 6,
                    right: 6,
                    child: Container(
                      padding: const EdgeInsets.all(3.5),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.65),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.lock_rounded,
                        size: 11,
                        color: Color(0xFFFBBF24),
                      ),
                    ),
                  )
                else if (selected)
                  Positioned(
                    top: 6,
                    right: 6,
                    child: Container(
                      padding: const EdgeInsets.all(3),
                      decoration: BoxDecoration(
                        color: displayTheme.accent,
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.check_rounded,
                        size: 10,
                        color: Colors.white,
                      ),
                    ),
                  )
                else if (isKatShopActive)
                  Positioned(
                    top: 5,
                    right: 5,
                    child: Container(
                      padding: const EdgeInsets.all(3),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.6),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.storefront_rounded,
                        size: 10,
                        color: Color(0xFFFBBF24),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              displayTheme.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontFamily: 'SF Pro Rounded',
                color: selected
                    ? displayTheme.accent
                    : (isDark ? Colors.white : const Color(0xFF111827)),
                fontSize: 11.5.sp,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
