import 'dart:async';
import 'dart:convert';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../config/api_config.dart';
import 'auth_service.dart';

@immutable
class DynamicBubbleSkin {
  const DynamicBubbleSkin({
    required this.id,
    required this.key,
    required this.name,
    this.description = '',
    this.badgeText = 'NEW SKIN',
    this.skinType = 'gradient',
    this.bubbleColor = const Color(0xFF8B5CF6),
    this.gradientColors = const <Color>[],
    this.textColor = Colors.white,
    this.timestampColor,
    this.bubbleImageUrl = '',
    this.centerSlice = const Rect.fromLTRB(35, 25, 225, 55),
    this.topLeftUrl = '',
    this.topRightUrl = '',
    this.bottomLeftUrl = '',
    this.bottomRightUrl = '',
    this.previewBgColor = const Color(0xFFF5F3FF),
    this.previewHeaderColor = Colors.white,
    this.previewOtherBubbleColor = Colors.white,
    this.previewOtherTextColor = const Color(0xFF111827),
    this.price = 0.0,
    this.isVip = false,
    this.isActive = true,
    this.sortOrder = 0,
  });

  final int id;
  final String key;
  final String name;
  final String description;
  final String badgeText;
  final String skinType;
  final Color bubbleColor;
  final List<Color> gradientColors;
  final Color textColor;
  final Color? timestampColor;
  final String bubbleImageUrl;
  final Rect centerSlice;
  final String topLeftUrl;
  final String topRightUrl;
  final String bottomLeftUrl;
  final String bottomRightUrl;
  final Color previewBgColor;
  final Color previewHeaderColor;
  final Color previewOtherBubbleColor;
  final Color previewOtherTextColor;
  final double price;
  final bool isVip;
  final bool isActive;
  final int sortOrder;

  bool get isImageSkin => skinType == 'image' && bubbleImageUrl.isNotEmpty;
  bool get hasOrnaments =>
      topLeftUrl.isNotEmpty ||
      topRightUrl.isNotEmpty ||
      bottomLeftUrl.isNotEmpty ||
      bottomRightUrl.isNotEmpty;

  static Color parseHexColor(dynamic raw, Color fallback) {
    final s = (raw ?? '').toString().trim();
    if (s.isEmpty) return fallback;
    var hex = s.replaceFirst('#', '').replaceFirst('0x', '').replaceFirst('0X', '');
    if (hex.length == 6) {
      hex = 'FF$hex';
    }
    if (hex.length != 8) return fallback;
    final parsed = int.tryParse(hex, radix: 16);
    return parsed != null ? Color(parsed) : fallback;
  }

  static Color? parseOptionalHexColor(dynamic raw) {
    final s = (raw ?? '').toString().trim();
    if (s.isEmpty) return null;
    var hex = s.replaceFirst('#', '').replaceFirst('0x', '').replaceFirst('0X', '');
    if (hex.length == 6) {
      hex = 'FF$hex';
    }
    if (hex.length != 8) return null;
    final parsed = int.tryParse(hex, radix: 16);
    return parsed != null ? Color(parsed) : null;
  }

  static String colorToHex(Color c) {
    return '#${c.toARGB32().toRadixString(16).padLeft(8, '0').toUpperCase()}';
  }

  factory DynamicBubbleSkin.fromJson(Map<String, dynamic> json) {
    final rawGradients = json['gradientColors'];
    final gradients = <Color>[];
    if (rawGradients is List) {
      for (final g in rawGradients) {
        final c = parseOptionalHexColor(g);
        if (c != null) gradients.add(c);
      }
    }

    final cs = json['centerSlice'];
    double left = 35, top = 25, right = 225, bottom = 55;
    if (cs is Map) {
      left = (cs['left'] as num?)?.toDouble() ?? 35;
      top = (cs['top'] as num?)?.toDouble() ?? 25;
      right = (cs['right'] as num?)?.toDouble() ?? 225;
      bottom = (cs['bottom'] as num?)?.toDouble() ?? 55;
    }

    return DynamicBubbleSkin(
      id: (json['id'] as num?)?.toInt() ?? 0,
      key: (json['key'] ?? '').toString().trim().toLowerCase(),
      name: (json['name'] ?? '').toString().trim(),
      description: (json['description'] ?? '').toString(),
      badgeText: (json['badgeText'] ?? 'NEW SKIN').toString(),
      skinType: (json['skinType'] ?? 'gradient').toString().trim().toLowerCase(),
      bubbleColor: parseHexColor(json['bubbleColor'], const Color(0xFF8B5CF6)),
      gradientColors: gradients,
      textColor: parseHexColor(json['textColor'], Colors.white),
      timestampColor: parseOptionalHexColor(json['timestampColor']),
      bubbleImageUrl: (json['bubbleImageUrl'] ?? '').toString().trim(),
      centerSlice: Rect.fromLTRB(left, top, right, bottom),
      topLeftUrl: (json['topLeftUrl'] ?? '').toString().trim(),
      topRightUrl: (json['topRightUrl'] ?? '').toString().trim(),
      bottomLeftUrl: (json['bottomLeftUrl'] ?? '').toString().trim(),
      bottomRightUrl: (json['bottomRightUrl'] ?? '').toString().trim(),
      previewBgColor:
          parseHexColor(json['previewBgColor'], const Color(0xFFF5F3FF)),
      previewHeaderColor:
          parseHexColor(json['previewHeaderColor'], Colors.white),
      previewOtherBubbleColor:
          parseHexColor(json['previewOtherBubbleColor'], Colors.white),
      previewOtherTextColor:
          parseHexColor(json['previewOtherTextColor'], const Color(0xFF111827)),
      price: (json['price'] as num?)?.toDouble() ??
          double.tryParse((json['price'] ?? '0').toString()) ??
          0.0,
      isVip: json['isVip'] == true,
      isActive: json['isActive'] != false,
      sortOrder: (json['sortOrder'] as num?)?.toInt() ?? 0,
    );
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'id': id,
      'key': key,
      'name': name,
      'description': description,
      'badgeText': badgeText,
      'skinType': skinType,
      'bubbleColor': colorToHex(bubbleColor),
      'gradientColors': gradientColors.map(colorToHex).toList(),
      'textColor': colorToHex(textColor),
      'timestampColor':
          timestampColor != null ? colorToHex(timestampColor!) : '',
      'bubbleImageUrl': bubbleImageUrl,
      'centerSlice': <String, double>{
        'left': centerSlice.left,
        'top': centerSlice.top,
        'right': centerSlice.right,
        'bottom': centerSlice.bottom,
      },
      'topLeftUrl': topLeftUrl,
      'topRightUrl': topRightUrl,
      'bottomLeftUrl': bottomLeftUrl,
      'bottomRightUrl': bottomRightUrl,
      'previewBgColor': colorToHex(previewBgColor),
      'previewHeaderColor': colorToHex(previewHeaderColor),
      'previewOtherBubbleColor': colorToHex(previewOtherBubbleColor),
      'previewOtherTextColor': colorToHex(previewOtherTextColor),
      'price': price,
      'isVip': isVip,
      'isActive': isActive,
      'sortOrder': sortOrder,
    };
  }
}

class DynamicBubbleSkinStore {
  DynamicBubbleSkinStore._();

  static const String _cacheKey = 'dynamic_bubble_skins_cache_v1';
  static const String _recentKey = 'dynamic_bubble_skins_recent_v1';
  static const int _maxRecent = 12;
  static const Set<String> _builtInKeys = <String>{
    '',
    'classic',
    'ocean',
    'sunset',
    'bubble_dream',
    'sagittarius',
    'boba',
    'emerald',
    'crimson',
    'cyberpunk',
    'cyberpunk_bubble',
    'midnight',
  };

  static final ValueNotifier<List<DynamicBubbleSkin>> skinsNotifier =
      ValueNotifier<List<DynamicBubbleSkin>>(const <DynamicBubbleSkin>[]);
  static final ValueNotifier<Set<String>> ownedKeysNotifier =
      ValueNotifier<Set<String>>(const <String>{});

  static final Map<String, DynamicBubbleSkin> _byKey =
      <String, DynamicBubbleSkin>{};
  static final Map<String, CachedNetworkImageProvider> _providerCache =
      <String, CachedNetworkImageProvider>{};

  /// Skin files live in their own store. The default one keeps only 200 files
  /// for the whole app, so feed photos used to push equipped skins out of it.
  static BaseCacheManager imageStore = CacheManager(
    Config(
      'katsklub_bubble_skins',
      stalePeriod: const Duration(days: 180),
      maxNrOfCacheObjects: 400,
    ),
  );

  /// Skins seen in this user's chats, newest first. Loaded at the next start.
  static List<String>? _recentKeys;
  static final Set<String> _warmedUrls = <String>{};
  static bool _initialized = false;
  static Future<void>? _inflightRefresh;
  static DateTime? _lastFetchedAt;

  static List<DynamicBubbleSkin> get skins => skinsNotifier.value;
  static Set<String> get ownedKeys => ownedKeysNotifier.value;

  /// Returns a cached [CachedNetworkImageProvider] instance for [url] so
  /// dozens of chat bubbles sharing the same skin reuse the exact same
  /// provider object with zero per-build allocations.
  static CachedNetworkImageProvider providerFor(String url) {
    return _providerCache.putIfAbsent(
      url,
      () => CachedNetworkImageProvider(url, cacheManager: imageStore),
    );
  }

  static DynamicBubbleSkin? byKey(String? key) {
    final normalized = (key ?? '').trim().toLowerCase();
    if (normalized.isEmpty) return null;
    return _byKey[normalized];
  }

  static Future<void> ensureInitialized() async {
    if (_initialized) {
      if (_lastFetchedAt == null ||
          DateTime.now().difference(_lastFetchedAt!) >
              const Duration(minutes: 2)) {
        unawaited(refresh());
      }
      return;
    }
    _initialized = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final cached = prefs.getString(_cacheKey);
      if (cached != null && cached.isNotEmpty) {
        final decoded = jsonDecode(cached);
        if (decoded is List) {
          _applySkinsList(
            decoded
                .whereType<Map>()
                .map(
                  (m) => DynamicBubbleSkin.fromJson(
                    m.map((k, v) => MapEntry(k.toString(), v)),
                  ),
                )
                .toList(growable: false),
          );
        }
      }
      _recentKeys ??= prefs.getStringList(_recentKey) ?? const <String>[];
      _warmRecent();
    } catch (_) {}
    unawaited(refresh());
  }

  /// Saves every image of the skin [key] on the phone, loads them now, and
  /// remembers the skin so the next app start has it ready before a chat opens.
  static Future<void> keepReady(String? key) async {
    final normalized = (key ?? '').trim().toLowerCase();
    if (normalized.isEmpty || _builtInKeys.contains(normalized)) return;
    await ensureKeyLoaded(normalized);
    final skin = _byKey[normalized];
    if (skin == null) return;
    _warm(skin);
    try {
      final prefs = await SharedPreferences.getInstance();
      final recent =
          _recentKeys ?? prefs.getStringList(_recentKey) ?? const <String>[];
      if (recent.isNotEmpty && recent.first == normalized) return;
      _recentKeys = <String>[
        normalized,
        ...recent.where((k) => k != normalized),
      ].take(_maxRecent).toList(growable: false);
      await prefs.setStringList(_recentKey, _recentKeys!);
    } catch (_) {}
  }

  static void _warmRecent() {
    for (final key in _recentKeys ?? const <String>[]) {
      final skin = _byKey[key];
      if (skin != null) _warm(skin);
    }
  }

  static void _warm(DynamicBubbleSkin skin) {
    for (final url in <String>[
      skin.bubbleImageUrl,
      skin.topLeftUrl,
      skin.topRightUrl,
      skin.bottomLeftUrl,
      skin.bottomRightUrl,
    ]) {
      if (url.isEmpty || !_warmedUrls.add(url)) continue;
      final stream = providerFor(url).resolve(ImageConfiguration.empty);
      late final ImageStreamListener listener;
      listener = ImageStreamListener(
        (image, _) {
          image.dispose();
          stream.removeListener(listener);
        },
        onError: (_, __) {
          // Offline or a failed download: try again on the next use.
          _warmedUrls.remove(url);
          stream.removeListener(listener);
        },
      );
      stream.addListener(listener);
    }
  }

  @visibleForTesting
  static void resetForTest() {
    _byKey.clear();
    _providerCache.clear();
    _warmedUrls.clear();
    _recentKeys = null;
    _initialized = false;
    _lastFetchedAt = null;
    skinsNotifier.value = const <DynamicBubbleSkin>[];
  }

  static void _applySkinsList(List<DynamicBubbleSkin> list) {
    _byKey
      ..clear()
      ..addEntries(
        list.where((s) => s.key.isNotEmpty).map((s) => MapEntry(s.key, s)),
      );
    skinsNotifier.value = List<DynamicBubbleSkin>.unmodifiable(list);
  }

  static Future<void> ensureKeyLoaded(String? key) async {
    final normalized = (key ?? '').trim().toLowerCase();
    if (normalized.isEmpty || _builtInKeys.contains(normalized)) return;
    if (_byKey.containsKey(normalized)) return;
    await refresh(force: true);
  }

  static Future<void> refresh({String? authToken, bool force = false}) {
    if (_inflightRefresh != null) return _inflightRefresh!;
    if (!force &&
        _lastFetchedAt != null &&
        DateTime.now().difference(_lastFetchedAt!) <
            const Duration(seconds: 15)) {
      return Future<void>.value();
    }

    final future = _performRefresh(authToken: authToken);
    _inflightRefresh = future.whenComplete(() {
      _inflightRefresh = null;
    });
    return _inflightRefresh!;
  }

  static Future<void> _performRefresh({String? authToken}) async {
    try {
      final token = authToken ?? await AuthService().getToken();
      final headers = <String, String>{'Accept': 'application/json'};
      if (token != null && token.isNotEmpty) {
        headers['Authorization'] = 'Bearer $token';
      }

      final res = await http
          .get(
            Uri.parse('${ApiConfig.apiBaseUrl}${ApiConfig.bubbleSkinsPath}'),
            headers: headers,
          )
          .timeout(const Duration(seconds: 8));

      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        if (data is Map && data['ok'] == true) {
          final rawSkins = data['skins'];
          final parsed = <DynamicBubbleSkin>[];
          if (rawSkins is List) {
            for (final item in rawSkins) {
              if (item is Map) {
                parsed.add(
                  DynamicBubbleSkin.fromJson(
                    item.map((k, v) => MapEntry(k.toString(), v)),
                  ),
                );
              }
            }
          }
          _applySkinsList(parsed);
          _warmRecent();

          final rawOwned = data['ownedKeys'];
          if (rawOwned is List) {
            ownedKeysNotifier.value = Set<String>.unmodifiable(
              rawOwned.map((e) => e.toString().trim().toLowerCase()),
            );
          }

          _lastFetchedAt = DateTime.now();

          try {
            final prefs = await SharedPreferences.getInstance();
            await prefs.setString(
              _cacheKey,
              jsonEncode(parsed.map((s) => s.toJson()).toList()),
            );
          } catch (_) {}
        }
      }
    } catch (_) {}
  }

  static void markOwnedLocally(String key) {
    final normalized = key.trim().toLowerCase();
    if (normalized.isEmpty) return;
    final next = Set<String>.from(ownedKeysNotifier.value)..add(normalized);
    ownedKeysNotifier.value = Set<String>.unmodifiable(next);
  }
}

/// Renders a dynamic bubble skin's optional corner ornament images around [child].
/// Isolates [child] and each animated WebP ornament in separate [RepaintBoundary]
/// layers so animated corner frames never repaint the bubble background or text.
class DynamicBubbleOrnamentStack extends StatelessWidget {
  const DynamicBubbleOrnamentStack({
    super.key,
    required this.skin,
    required this.sentByMe,
    required this.child,
  });

  final DynamicBubbleSkin skin;
  final bool sentByMe;
  final Widget child;

  Widget _ornament(String url, double size) {
    return RepaintBoundary(
      child: IgnorePointer(
        child: Image(
          image: DynamicBubbleSkinStore.providerFor(url),
          width: size,
          height: size,
          fit: BoxFit.contain,
          gaplessPlayback: true,
          filterQuality: FilterQuality.low,
          errorBuilder: (_, __, ___) => const SizedBox.shrink(),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!skin.hasOrnaments) return child;

    final primaryTop = sentByMe
        ? (skin.topRightUrl.isNotEmpty ? skin.topRightUrl : skin.topLeftUrl)
        : (skin.topLeftUrl.isNotEmpty ? skin.topLeftUrl : skin.topRightUrl);
    final primaryBottom = sentByMe
        ? (skin.bottomLeftUrl.isNotEmpty
            ? skin.bottomLeftUrl
            : skin.bottomRightUrl)
        : (skin.bottomRightUrl.isNotEmpty
            ? skin.bottomRightUrl
            : skin.bottomLeftUrl);

    return Stack(
      clipBehavior: Clip.none,
      children: [
        RepaintBoundary(child: child),
        if (sentByMe) ...[
          if (primaryTop.isNotEmpty)
            Positioned(top: -14, right: -12, child: _ornament(primaryTop, 38)),
          if (primaryBottom.isNotEmpty)
            Positioned(
                bottom: -10, left: -10, child: _ornament(primaryBottom, 30)),
        ] else ...[
          if (primaryTop.isNotEmpty)
            Positioned(top: -14, left: -12, child: _ornament(primaryTop, 38)),
          if (primaryBottom.isNotEmpty)
            Positioned(
                bottom: -10, right: -10, child: _ornament(primaryBottom, 30)),
        ],
      ],
    );
  }
}
