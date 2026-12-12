import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show StringCharacters;
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

/// On-demand downloader, codepoint mapper, and disk cache for Telegram-style
/// full-screen animated WebP emoji effects hosted on Cloudflare R2.
class EmojiEffectService {
  EmojiEffectService._();

  static final EmojiEffectService instance = EmojiEffectService._();

  static const String baseUrl =
      'https://pub-fd1ebd25ee774b489fc5e915acd642a5.r2.dev/emoji-effects';

  static const Duration _downloadTimeout = Duration(seconds: 8);

  final Set<String> _missingKeys = <String>{};
  final Map<String, Future<File?>> _inFlight = <String, Future<File?>>{};
  Directory? _cachedDir;

  @visibleForTesting
  http.Client? httpClientOverride;

  @visibleForTesting
  Directory? cacheDirOverride;

  @visibleForTesting
  void resetForTest() {
    _missingKeys.clear();
    _inFlight.clear();
    _cachedDir = null;
    httpClientOverride = null;
    cacheDirOverride = null;
  }

  /// Returns the trimmed single emoji grapheme if [text] consists of exactly
  /// one emoji (ignoring leading/trailing whitespace), or `null` otherwise.
  static String? extractSingleEmoji(String text) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return null;

    final clusters = trimmed.characters;
    if (clusters.length != 1) return null;

    if (!_isEmojiCluster(trimmed)) return null;
    return trimmed;
  }

  /// Maps an emoji string to its R2 `<CODE>` segment:
  /// uppercase hex Unicode codepoints prefixed with `U+`, joined by `_`,
  /// with variation selector `U+FE0F` stripped.
  ///
  /// Examples:
  /// - `🎉` -> `U+1F389`
  /// - `❤️` (`U+2764 U+FE0F`) -> `U+2764`
  /// - `🔥` -> `U+1F525`
  /// - `1️⃣` (`U+31 U+FE0F U+20E3`) -> `U+31_U+20E3`
  static String emojiToCode(String emoji) {
    final parts = <String>[];
    for (final rune in emoji.runes) {
      if (rune == 0xFE0F) continue;
      parts.add('U+${rune.toRadixString(16).toUpperCase()}');
    }
    return parts.join('_');
  }

  /// Builds the R2 URL for the given `<CODE>` and variant [index].
  static String effectUrl(String code, {int index = 0}) {
    return '$baseUrl/$code/$index.webp';
  }

  static bool _isEmojiCluster(String cluster) {
    var hasEmojiRune = false;
    for (final rune in cluster.runes) {
      if (rune == 0x20E3) {
        // Keycap combining mark (e.g. 1️⃣, #️⃣, *️⃣)
        return true;
      }
      if (_isEmojiCodepoint(rune)) {
        hasEmojiRune = true;
      }
    }
    return hasEmojiRune;
  }

  static bool _isEmojiCodepoint(int r) {
    // Supplemental Symbols, Emoticons, Pictographs, Transport, Flags, etc.
    if (r >= 0x1F000 && r <= 0x1FAFF) return true;
    // Misc Symbols & Dingbats (hearts, stars, fire-adjacent, checkmarks, etc.)
    if (r >= 0x2600 && r <= 0x27BF) return true;
    // Misc Technical (watch, hourglass, media controls, etc.)
    if (r >= 0x2300 && r <= 0x23FF) return true;
    // Misc Symbols and Arrows
    if (r >= 0x2B00 && r <= 0x2BFF) return true;
    // Geometric shapes & arrows commonly used as emoji
    if (r >= 0x25AA && r <= 0x25FE) return true;
    if (r >= 0x2194 && r <= 0x21AA) return true;
    // Specific standalone emoji symbols
    switch (r) {
      case 0x00A9: // ©
      case 0x00AE: // ®
      case 0x203C: // ‼
      case 0x2049: // ⁉
      case 0x2122: // ™
      case 0x2139: // ℹ
      case 0x2934: // ⤴
      case 0x2935: // ⤵
      case 0x3030: // 〰
      case 0x303D: // 〽
      case 0x3297: // ㊗
      case 0x3299: // ㊙
        return true;
      default:
        return false;
    }
  }

  Future<Directory> _getCacheDirectory() async {
    if (cacheDirOverride != null) {
      if (!await cacheDirOverride!.exists()) {
        await cacheDirOverride!.create(recursive: true);
      }
      return cacheDirOverride!;
    }
    if (_cachedDir != null) return _cachedDir!;
    final tempDir = await getTemporaryDirectory();
    final dir = Directory('${tempDir.path}/emoji_effects');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    _cachedDir = dir;
    return dir;
  }

  /// Resolves the local cached animated WebP [File] for [rawText] on demand.
  ///
  /// - Returns `null` silently if [rawText] is not a single emoji, if the R2
  ///   asset returns 404, or on network failure.
  /// - Never preloads; caches downloaded files on disk for instant replay.
  Future<File?> resolveEffectFile(String rawText, {int index = 0}) async {
    final emoji = extractSingleEmoji(rawText);
    if (emoji == null) return null;

    final code = emojiToCode(emoji);
    if (code.isEmpty) return null;

    final cacheKey = '${code}_$index';
    if (_missingKeys.contains(cacheKey)) {
      return null;
    }

    final existingInFlight = _inFlight[cacheKey];
    if (existingInFlight != null) {
      return existingInFlight;
    }

    final future = _fetchOrReadCached(code, index, cacheKey);
    _inFlight[cacheKey] = future;
    try {
      return await future;
    } finally {
      if (identical(_inFlight[cacheKey], future)) {
        _inFlight.remove(cacheKey);
      }
    }
  }

  Future<File?> _fetchOrReadCached(
    String code,
    int index,
    String cacheKey,
  ) async {
    try {
      final dir = await _getCacheDirectory();
      final targetFile = File('${dir.path}/$cacheKey.webp');
      if (await targetFile.exists()) {
        final len = await targetFile.length();
        if (len > 0) {
          return targetFile;
        }
      }

      final uri = Uri.parse(effectUrl(code, index: index));
      final client = httpClientOverride ?? http.Client();
      final ownsClient = httpClientOverride == null;

      try {
        final response = await client.get(uri).timeout(_downloadTimeout);
        if (response.statusCode == 404) {
          _missingKeys.add(cacheKey);
          return null;
        }
        if (response.statusCode != 200 || response.bodyBytes.isEmpty) {
          return null;
        }

        final tmpFile = File('${targetFile.path}.tmp');
        await tmpFile.writeAsBytes(response.bodyBytes, flush: true);
        if (await targetFile.exists()) {
          await targetFile.delete();
        }
        await tmpFile.rename(targetFile.path);
        return targetFile;
      } finally {
        if (ownsClient) {
          client.close();
        }
      }
    } catch (_) {
      return null;
    }
  }
}
