import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'auth_service.dart';
import 'dynamic_bubble_skin_store.dart';

@immutable
class ConversationTheme {
  const ConversationTheme({
    required this.id,
    required this.label,
    required this.background,
    required this.ownBubble,
    required this.ownBubbleText,
    required this.otherBubble,
    required this.otherBubbleText,
    required this.accent,
    this.ownBubbleGradient,
    this.isCustomAsset = false,
  });

  final String id;
  final String label;
  final Color background;
  final Color ownBubble;
  final Color ownBubbleText;
  final Color otherBubble;
  final Color otherBubbleText;
  final Color accent;
  final List<Color>? ownBubbleGradient;
  final bool isCustomAsset;

  static const ConversationTheme classic = ConversationTheme(
    id: 'classic',
    label: 'Classic',
    background: Color(0xFFF7F8FA),
    ownBubble: Color(0xFF111827),
    ownBubbleText: Colors.white,
    otherBubble: Color(0xFFE4E6EB),
    otherBubbleText: Color(0xFF1C1E21),
    accent: Color(0xFFFF7A59),
  );

  static const ConversationTheme ocean = ConversationTheme(
    id: 'ocean',
    label: 'Ocean',
    background: Color(0xFFF7F8FA),
    ownBubble: Color(0xFF2563EB),
    ownBubbleText: Colors.white,
    otherBubble: Color(0xFFE4E6EB),
    otherBubbleText: Color(0xFF1C1E21),
    accent: Color(0xFFFF7A59),
  );

  static const ConversationTheme sunset = ConversationTheme(
    id: 'sunset',
    label: 'Sunset',
    background: Color(0xFFF7F8FA),
    ownBubble: Color(0xFFF97316),
    ownBubbleText: Colors.white,
    otherBubble: Color(0xFFE4E6EB),
    otherBubbleText: Color(0xFF1C1E21),
    accent: Color(0xFFFF7A59),
    ownBubbleGradient: [Color(0xFFFB7185), Color(0xFFF97316)],
  );

  static const ConversationTheme bubbleDream = ConversationTheme(
    id: 'bubble_dream',
    label: 'Bubble Dream',
    background: Color(0xFFF7F8FA),
    ownBubble: Color(0xFF8B5CF6),
    ownBubbleText: Colors.white,
    otherBubble: Color(0xFFE4E6EB),
    otherBubbleText: Color(0xFF1C1E21),
    accent: Color(0xFFFF7A59),
    ownBubbleGradient: [Color(0xFFEC4899), Color(0xFF8B5CF6)],
  );

  static const ConversationTheme sagittarius = ConversationTheme(
    id: 'sagittarius',
    label: 'Sagittarius Celestial',
    background: Color(0xFFF7F8FA),
    ownBubble: Color(0xFFFBBF24),
    ownBubbleText: Color(0xFF381E00),
    otherBubble: Color(0xFFE4E6EB),
    otherBubbleText: Color(0xFF1C1E21),
    accent: Color(0xFFFF7A59),
    ownBubbleGradient: [Color(0xFFFDE047), Color(0xFFF59E0B)],
    isCustomAsset: true,
  );

  static const ConversationTheme boba = ConversationTheme(
    id: 'boba',
    label: 'Boba Milk Tea',
    background: Color(0xFFF7F8FA),
    ownBubble: Color(0xFFF3C6D3),
    ownBubbleText: Color(0xFF5B3A29),
    otherBubble: Color(0xFFE4E6EB),
    otherBubbleText: Color(0xFF1C1E21),
    accent: Color(0xFFEC4899),
    ownBubbleGradient: [Color(0xFFFBCFE8), Color(0xFFFED7AA)],
    isCustomAsset: true,
  );

  static const ConversationTheme emerald = ConversationTheme(
    id: 'emerald',
    label: 'Emerald',
    background: Color(0xFFF7F8FA),
    ownBubble: Color(0xFF10B981),
    ownBubbleText: Colors.white,
    otherBubble: Color(0xFFE4E6EB),
    otherBubbleText: Color(0xFF1C1E21),
    accent: Color(0xFFFF7A59),
    ownBubbleGradient: [Color(0xFF34D399), Color(0xFF059669)],
  );

  static const ConversationTheme crimson = ConversationTheme(
    id: 'crimson',
    label: 'Crimson',
    background: Color(0xFFF7F8FA),
    ownBubble: Color(0xFFE11D48),
    ownBubbleText: Colors.white,
    otherBubble: Color(0xFFE4E6EB),
    otherBubbleText: Color(0xFF1C1E21),
    accent: Color(0xFFFF7A59),
    ownBubbleGradient: [Color(0xFFFB7185), Color(0xFFE11D48)],
  );

  static const ConversationTheme cyberpunk = ConversationTheme(
    id: 'cyberpunk',
    label: 'Cyberpunk',
    background: Color(0xFFF7F8FA),
    ownBubble: Color(0xFF00F0FF),
    ownBubbleText: Color(0xFF0D0221),
    otherBubble: Color(0xFFE4E6EB),
    otherBubbleText: Color(0xFF1C1E21),
    accent: Color(0xFFFF7A59),
    ownBubbleGradient: [Color(0xFF00F0FF), Color(0xFFFF007F)],
  );

  static const ConversationTheme midnight = ConversationTheme(
    id: 'midnight',
    label: 'Midnight',
    background: Color(0xFFF7F8FA),
    ownBubble: Color(0xFF6366F1),
    ownBubbleText: Colors.white,
    otherBubble: Color(0xFFE4E6EB),
    otherBubbleText: Color(0xFF1C1E21),
    accent: Color(0xFFFF7A59),
    ownBubbleGradient: [Color(0xFF818CF8), Color(0xFF4F46E5)],
  );

  ConversationTheme resolveForBrightness(Brightness brightness) {
    if (brightness != Brightness.dark) return this;
    switch (id) {
      case 'classic':
        return const ConversationTheme(
          id: 'classic',
          label: 'Classic',
          background: Color(0xFF18191A),
          ownBubble: Color(0xFFFF7A59),
          ownBubbleText: Colors.white,
          otherBubble: Color(0xFF242526),
          otherBubbleText: Colors.white,
          accent: Color(0xFFFF7A59),
        );
      case 'ocean':
        return const ConversationTheme(
          id: 'ocean',
          label: 'Ocean',
          background: Color(0xFF18191A),
          ownBubble: Color(0xFF3B82F6),
          ownBubbleText: Colors.white,
          otherBubble: Color(0xFF242526),
          otherBubbleText: Colors.white,
          accent: Color(0xFFFF7A59),
        );
      case 'sunset':
        return const ConversationTheme(
          id: 'sunset',
          label: 'Sunset',
          background: Color(0xFF18191A),
          ownBubble: Color(0xFFF97316),
          ownBubbleText: Colors.white,
          otherBubble: Color(0xFF242526),
          otherBubbleText: Colors.white,
          accent: Color(0xFFFF7A59),
          ownBubbleGradient: [Color(0xFFFB7185), Color(0xFFF97316)],
        );
      case 'bubble_dream':
        return const ConversationTheme(
          id: 'bubble_dream',
          label: 'Bubble Dream',
          background: Color(0xFF18191A),
          ownBubble: Color(0xFF8B5CF6),
          ownBubbleText: Colors.white,
          otherBubble: Color(0xFF242526),
          otherBubbleText: Colors.white,
          accent: Color(0xFFFF7A59),
          ownBubbleGradient: [Color(0xFFEC4899), Color(0xFF8B5CF6)],
        );
      case 'sagittarius':
        return const ConversationTheme(
          id: 'sagittarius',
          label: 'Sagittarius Celestial',
          background: Color(0xFF18191A),
          ownBubble: Color(0xFFFBBF24),
          ownBubbleText: Color(0xFF381E00),
          otherBubble: Color(0xFF242526),
          otherBubbleText: Colors.white,
          accent: Color(0xFFFF7A59),
          ownBubbleGradient: [Color(0xFFFDE047), Color(0xFFF59E0B)],
          isCustomAsset: true,
        );
      case 'boba':
        return const ConversationTheme(
          id: 'boba',
          label: 'Boba Milk Tea',
          background: Color(0xFF18191A),
          ownBubble: Color(0xFFF3C6D3),
          ownBubbleText: Color(0xFF5B3A29),
          otherBubble: Color(0xFF242526),
          otherBubbleText: Colors.white,
          accent: Color(0xFFEC4899),
          ownBubbleGradient: [Color(0xFFFBCFE8), Color(0xFFFED7AA)],
          isCustomAsset: true,
        );
      case 'emerald':
        return const ConversationTheme(
          id: 'emerald',
          label: 'Emerald',
          background: Color(0xFF18191A),
          ownBubble: Color(0xFF10B981),
          ownBubbleText: Colors.white,
          otherBubble: Color(0xFF242526),
          otherBubbleText: Colors.white,
          accent: Color(0xFFFF7A59),
          ownBubbleGradient: [Color(0xFF34D399), Color(0xFF059669)],
        );
      case 'crimson':
        return const ConversationTheme(
          id: 'crimson',
          label: 'Crimson',
          background: Color(0xFF18191A),
          ownBubble: Color(0xFFE11D48),
          ownBubbleText: Colors.white,
          otherBubble: Color(0xFF242526),
          otherBubbleText: Colors.white,
          accent: Color(0xFFFF7A59),
          ownBubbleGradient: [Color(0xFFFB7185), Color(0xFFE11D48)],
        );
      case 'cyberpunk':
        return const ConversationTheme(
          id: 'cyberpunk',
          label: 'Cyberpunk',
          background: Color(0xFF18191A),
          ownBubble: Color(0xFF00F0FF),
          ownBubbleText: Color(0xFF0D0221),
          otherBubble: Color(0xFF242526),
          otherBubbleText: Colors.white,
          accent: Color(0xFFFF7A59),
          ownBubbleGradient: [Color(0xFF00F0FF), Color(0xFFFF007F)],
        );
      case 'midnight':
        return const ConversationTheme(
          id: 'midnight',
          label: 'Midnight',
          background: Color(0xFF18191A),
          ownBubble: Color(0xFF6366F1),
          ownBubbleText: Colors.white,
          otherBubble: Color(0xFF242526),
          otherBubbleText: Colors.white,
          accent: Color(0xFFFF7A59),
          ownBubbleGradient: [Color(0xFF818CF8), Color(0xFF4F46E5)],
        );
      default:
        return ConversationTheme(
          id: id,
          label: label,
          background: const Color(0xFF18191A),
          ownBubble: ownBubble,
          ownBubbleText: ownBubbleText,
          otherBubble: const Color(0xFF242526),
          otherBubbleText: Colors.white,
          accent: accent,
          ownBubbleGradient: ownBubbleGradient,
          isCustomAsset: isCustomAsset,
        );
    }
  }

  static const List<ConversationTheme> presets = [
    classic,
    ocean,
    sunset,
    bubbleDream,
    sagittarius,
    boba,
    emerald,
    crimson,
    cyberpunk,
    midnight,
  ];

  static ConversationTheme byId(String? id) {
    final normalized = (id ?? '').trim().toLowerCase();
    for (final t in presets) {
      if (t.id == normalized) return t;
    }
    final dynamicSkin = DynamicBubbleSkinStore.byKey(normalized);
    if (dynamicSkin != null) {
      return ConversationTheme(
        id: dynamicSkin.key,
        label: dynamicSkin.name,
        background: const Color(0xFFF7F8FA),
        ownBubble: dynamicSkin.bubbleColor,
        ownBubbleText: dynamicSkin.textColor,
        otherBubble: const Color(0xFFE4E6EB),
        otherBubbleText: const Color(0xFF1C1E21),
        accent: dynamicSkin.bubbleColor,
        ownBubbleGradient: dynamicSkin.gradientColors.length >= 2
            ? dynamicSkin.gradientColors
            : null,
        isCustomAsset: dynamicSkin.isImageSkin,
      );
    }
    return classic;
  }
}

class ConversationThemeStore {
  ConversationThemeStore._();

  static const String _prefsKey = 'conversation_themes_v1';
  static const String _globalBubbleThemeKey = 'global_bubble_theme_v1';

  static final ValueNotifier<Map<int, String>> _selections =
      ValueNotifier<Map<int, String>>(<int, String>{});
  static bool _initialized = false;

  static String _activeBubbleThemeId = '';
  static final ValueNotifier<String> activeBubbleTheme = ValueNotifier<String>('');

  /// Per-thread map of userId -> bubble skin key, synced from server so each
  /// participant sees the other participant's per-conversation bubble skin.
  static final Map<int, Map<String, String>> _threadUserThemes =
      <int, Map<String, String>>{};

  static ValueListenable<Map<int, String>> get selections => _selections;

  static String get activeBubbleThemeId => _activeBubbleThemeId;

  static Future<void>? _initFuture;

  static Future<void> ensureInitialized() async {
    if (_initialized) return;
    if (_initFuture != null) return _initFuture!;
    _initFuture = _performInit();
    return _initFuture!;
  }

  static Future<void> _performInit() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _activeBubbleThemeId = (prefs.getString(_globalBubbleThemeKey) ?? '').trim().toLowerCase();
      activeBubbleTheme.value = _activeBubbleThemeId;

      final raw = prefs.getStringList(_prefsKey) ?? const <String>[];
      final map = <int, String>{};
      for (final entry in raw) {
        final idx = entry.indexOf(':');
        if (idx <= 0) continue;
        final id = int.tryParse(entry.substring(0, idx));
        final themeId = entry.substring(idx + 1);
        if (id != null && id > 0 && themeId.isNotEmpty) {
          map[id] = themeId;
        }
      }
      _selections.value = map;

      // Sync with cached user profile
      try {
        final user = await AuthService().getSavedUser();
        final serverThemeId = (user?.bubbleTheme ?? '').trim().toLowerCase();
        if (serverThemeId != _activeBubbleThemeId) {
          _activeBubbleThemeId = serverThemeId;
          activeBubbleTheme.value = serverThemeId;
          if (serverThemeId.isEmpty) {
            await prefs.remove(_globalBubbleThemeKey);
          } else {
            await prefs.setString(_globalBubbleThemeKey, serverThemeId);
          }
        }
      } catch (_) {}
      _initialized = true;
    } catch (_) {
      _initFuture = null;
      _selections.value = <int, String>{};
    }
  }

  /// Returns the raw per-thread skin selection for [threadId], or '' if none.
  /// Used by the bubble renderer so an explicit per-conversation choice
  /// takes precedence over the globally equipped Store skin.
  static String perThreadSelection(int threadId) {
    return _selections.value[threadId] ?? '';
  }

  /// Returns the per-thread bubble skin explicitly picked by [userId] in
  /// [threadId], or '' if that user is using their global KatShop skin.
  static String userSkinForThread(int threadId, String? userId) {
    if (threadId <= 0 || userId == null || userId.isEmpty) return '';
    return _threadUserThemes[threadId]?[userId] ?? '';
  }

  /// Stores the full server-synced per-user theme map for [threadId].
  /// If [currentUserId] is provided, also synchronizes the local per-thread
  /// selection for the current user without touching other participants.
  static Future<void> setThreadUserThemes(
    int threadId,
    Map<String, String> userThemes, {
    String? currentUserId,
  }) async {
    if (threadId <= 0) return;
    final normalized = <String, String>{};
    userThemes.forEach((uid, skin) {
      final k = uid.trim();
      final v = skin.trim().toLowerCase();
      if (k.isNotEmpty && v.isNotEmpty) {
        normalized[k] = v;
      }
    });
    _threadUserThemes[threadId] = normalized;

    if (currentUserId != null && currentUserId.isNotEmpty) {
      final mySkin = normalized[currentUserId] ?? '';
      await setTheme(threadId, mySkin, currentUserId: currentUserId);
      return;
    }

    // Trigger listeners so incoming bubbles repaint immediately.
    _selections.value = Map<int, String>.from(_selections.value);
  }

  /// Updates a single participant's per-thread bubble skin in [threadId].
  static void setUserSkinForThread(
    int threadId,
    String userId,
    String themeId,
  ) {
    if (threadId <= 0 || userId.isEmpty) return;
    final normalized = themeId.trim().toLowerCase();
    final map = Map<String, String>.from(
      _threadUserThemes[threadId] ?? const <String, String>{},
    );
    if (normalized.isEmpty) {
      map.remove(userId);
    } else {
      map[userId] = normalized;
    }
    _threadUserThemes[threadId] = map;
    _selections.value = Map<int, String>.from(_selections.value);
  }

  static ConversationTheme themeFor(int threadId) {
    final id = _selections.value[threadId];
    if (id != null && id.isNotEmpty) {
      return ConversationTheme.byId(id);
    }
    if (_activeBubbleThemeId.isNotEmpty) {
      return ConversationTheme.byId(_activeBubbleThemeId);
    }
    return ConversationTheme.classic;
  }

  static Future<void> setTheme(
    int threadId,
    String themeId, {
    String? currentUserId,
  }) async {
    if (threadId <= 0) return;
    final normalized = themeId.trim().toLowerCase();
    if (currentUserId != null && currentUserId.isNotEmpty) {
      final map = Map<String, String>.from(
        _threadUserThemes[threadId] ?? const <String, String>{},
      );
      if (normalized.isEmpty) {
        map.remove(currentUserId);
      } else {
        map[currentUserId] = normalized;
      }
      _threadUserThemes[threadId] = map;
    }
    final next = Map<int, String>.from(_selections.value);
    if (normalized.isEmpty) {
      next.remove(threadId);
    } else {
      next[threadId] = normalized;
    }
    _selections.value = next;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(
        _prefsKey,
        next.entries.map((e) => '${e.key}:${e.value}').toList(),
      );
    } catch (_) {
      // best-effort; in-memory selection still updated
    }
  }

  static Future<void> clearTheme(
    int threadId, {
    String? currentUserId,
  }) async {
    await setTheme(threadId, '', currentUserId: currentUserId);
  }

  static Future<void> setGlobalBubbleTheme(String themeId) async {
    final normalized = themeId.trim().toLowerCase();
    _activeBubbleThemeId = normalized;
    activeBubbleTheme.value = normalized;
    unawaited(DynamicBubbleSkinStore.keepReady(normalized));
    try {
      final prefs = await SharedPreferences.getInstance();
      if (normalized.isEmpty) {
        await prefs.remove(_globalBubbleThemeKey);
      } else {
        await prefs.setString(_globalBubbleThemeKey, normalized);
      }
    } catch (_) {}
    // Trigger notifier update to refresh DM screen
    final current = Map<int, String>.from(_selections.value);
    _selections.value = current;
  }

  static Future<void> clear() async {
    _initialized = false;
    _initFuture = null;
    _activeBubbleThemeId = '';
    activeBubbleTheme.value = '';
    _threadUserThemes.clear();
    _selections.value = <int, String>{};
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_globalBubbleThemeKey);
      await prefs.remove(_prefsKey);
    } catch (_) {}
  }
}
