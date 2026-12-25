import 'package:flutter/material.dart';

class RemoteThemeConfig {
  const RemoteThemeConfig({
    required this.themeKey,
    required this.name,
    required this.emoji,
    required this.description,
    required this.primaryColor,
    required this.accentColor,
    required this.partyGradientStart,
    required this.partyGradientEnd,
    required this.headerBgLight,
    required this.headerBgDark,
    this.headerBgImageUrl,
    this.headerBgImageDarkUrl,
    required this.navSelectedColor,
    required this.ambientEffect,
    required this.icons,
    this.headerIconSize = 28.0,
    this.updatedAt,
  });

  final String themeKey;
  final String name;
  final String emoji;
  final String description;
  final Color primaryColor;
  final Color accentColor;
  final Color partyGradientStart;
  final Color partyGradientEnd;
  final Color headerBgLight;
  final Color headerBgDark;
  final String? headerBgImageUrl;

  /// Version of [headerBgImageUrl] that blends into the dark surface.
  final String? headerBgImageDarkUrl;
  final Color navSelectedColor;
  final String ambientEffect; // 'none' | 'snow' | 'hearts' | 'confetti'
  final Map<String, String> icons;
  final double headerIconSize;
  final String? updatedAt;

  static const RemoteThemeConfig defaultTheme = RemoteThemeConfig(
    themeKey: 'default',
    name: 'Default KatsKlub',
    emoji: '🐾',
    description: 'Classic KatsKlub coral-orange theme with default icons.',
    primaryColor: Color(0xFFFF7A59),
    accentColor: Color(0xFFFF7A45),
    partyGradientStart: Color(0xFFFF7A45),
    partyGradientEnd: Color(0xFFEC4899),
    headerBgLight: Color(0xFFFFFFFF),
    headerBgDark: Color(0xFF18191A),
    navSelectedColor: Color(0xFFFF7A45),
    ambientEffect: 'none',
    icons: <String, String>{},
    headerIconSize: 28.0,
  );

  bool get isDefault => themeKey == 'default';

  Color headerBackground(bool isDark) => isDark ? headerBgDark : headerBgLight;

  String? headerBackgroundImage(bool isDark) => isDark
      ? headerBgImageDarkUrl ?? headerBgImageUrl
      : headerBgImageUrl;

  String? iconUrl(String key) {
    final url = icons[key]?.trim();
    if (url == null || url.isEmpty) return null;
    return url;
  }

  static Color _parseHex(dynamic raw, Color fallback) {
    if (raw is! String) return fallback;
    final cleaned = raw.trim().replaceFirst('#', '');
    if (cleaned.length == 6) {
      final value = int.tryParse('FF$cleaned', radix: 16);
      if (value != null) return Color(value);
    } else if (cleaned.length == 8) {
      final value = int.tryParse(cleaned, radix: 16);
      if (value != null) return Color(value);
    }
    return fallback;
  }

  static String _colorToHex(Color color) {
    final rgb = color.toARGB32() & 0x00FFFFFF;
    return '#${rgb.toRadixString(16).padLeft(6, '0').toUpperCase()}';
  }

  factory RemoteThemeConfig.fromJson(Map<String, dynamic> json) {
    final rawIcons = json['icons'];
    final parsedIcons = <String, String>{};
    if (rawIcons is Map) {
      for (final entry in rawIcons.entries) {
        final k = entry.key.toString().trim();
        final v = entry.value?.toString().trim() ?? '';
        if (k.isNotEmpty && v.startsWith('http')) {
          parsedIcons[k] = v;
        }
      }
    }

    final effect = (json['ambientEffect'] ?? 'none').toString().trim();
    const validEffects = {'none', 'snow', 'hearts', 'confetti'};
    final rawIconSize = json['headerIconSize'];
    final parsedIconSize = rawIconSize is num
        ? rawIconSize.toDouble().clamp(18.0, 34.0)
        : (double.tryParse('${rawIconSize ?? ''}')?.clamp(18.0, 34.0) ?? 28.0);

    String? parseImageUrl(dynamic raw) {
      final url = raw?.toString().trim();
      return url != null && url.startsWith('http') ? url : null;
    }

    return RemoteThemeConfig(
      themeKey: (json['themeKey'] ?? 'default').toString().trim().isNotEmpty
          ? (json['themeKey'] ?? 'default').toString().trim()
          : 'default',
      name: (json['name'] ?? 'Default KatsKlub').toString().trim(),
      emoji: (json['emoji'] ?? '🐾').toString().trim(),
      description: (json['description'] ?? '').toString().trim(),
      primaryColor: _parseHex(json['primaryColor'], defaultTheme.primaryColor),
      accentColor: _parseHex(json['accentColor'], defaultTheme.accentColor),
      partyGradientStart:
          _parseHex(json['partyGradientStart'], defaultTheme.partyGradientStart),
      partyGradientEnd:
          _parseHex(json['partyGradientEnd'], defaultTheme.partyGradientEnd),
      headerBgLight:
          _parseHex(json['headerBgLight'], defaultTheme.headerBgLight),
      headerBgDark: _parseHex(json['headerBgDark'], defaultTheme.headerBgDark),
      headerBgImageUrl: parseImageUrl(json['headerBgImageUrl']),
      headerBgImageDarkUrl: parseImageUrl(json['headerBgImageDarkUrl']),
      navSelectedColor:
          _parseHex(json['navSelectedColor'], defaultTheme.navSelectedColor),
      ambientEffect: validEffects.contains(effect) ? effect : 'none',
      icons: parsedIcons,
      headerIconSize: parsedIconSize,
      updatedAt: json['updatedAt']?.toString(),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'themeKey': themeKey,
      'name': name,
      'emoji': emoji,
      'description': description,
      'primaryColor': _colorToHex(primaryColor),
      'accentColor': _colorToHex(accentColor),
      'partyGradientStart': _colorToHex(partyGradientStart),
      'partyGradientEnd': _colorToHex(partyGradientEnd),
      'headerBgLight': _colorToHex(headerBgLight),
      'headerBgDark': _colorToHex(headerBgDark),
      if (headerBgImageUrl != null) 'headerBgImageUrl': headerBgImageUrl,
      if (headerBgImageDarkUrl != null)
        'headerBgImageDarkUrl': headerBgImageDarkUrl,
      'navSelectedColor': _colorToHex(navSelectedColor),
      'ambientEffect': ambientEffect,
      'icons': icons,
      'headerIconSize': headerIconSize,
      if (updatedAt != null) 'updatedAt': updatedAt,
    };
  }
}
