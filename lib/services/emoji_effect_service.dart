import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show StringCharacters;
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

enum _EmojiAssetKind {
  effect(
    baseUrl:
        'https://pub-fd1ebd25ee774b489fc5e915acd642a5.r2.dev/emoji-effects',
    cacheSubdir: 'emoji_effects',
    keyPrefix: 'effect',
  ),
  animatedEmoji(
    baseUrl:
        'https://pub-fd1ebd25ee774b489fc5e915acd642a5.r2.dev/animated-emoji',
    cacheSubdir: 'animated_emoji',
    keyPrefix: 'animated',
  );

  const _EmojiAssetKind({
    required this.baseUrl,
    required this.cacheSubdir,
    required this.keyPrefix,
  });

  final String baseUrl;
  final String cacheSubdir;
  final String keyPrefix;
}

/// On-demand downloader, codepoint mapper, and disk cache for:
/// 1. Reaction pill animated WebP effects (`emoji-effects/<CODE>/<INDEX>.webp`)
/// 2. In-bubble animated WebP emojis (`animated-emoji/<CODE>/<INDEX>.webp`)
///
/// Both sets share identical Unicode codepoint mapping, single-emoji detection,
/// in-flight deduplication, 404 negative caching, and atomic disk caching.
class EmojiEffectService {
  EmojiEffectService._();

  static final EmojiEffectService instance = EmojiEffectService._();

  static const String baseUrl =
      'https://pub-fd1ebd25ee774b489fc5e915acd642a5.r2.dev/emoji-effects';

  static const String animatedEmojiBaseUrl =
      'https://pub-fd1ebd25ee774b489fc5e915acd642a5.r2.dev/animated-emoji';

  static const String animatedEmojiLottieBaseUrl =
      'https://pub-fd1ebd25ee774b489fc5e915acd642a5.r2.dev/animated-emoji-lottie';

  static const String notoLottieBaseUrl =
      'https://fonts.gstatic.com/s/e/notoemoji/latest';

  static const Duration _downloadTimeout = Duration(seconds: 8);

  final Set<String> _missingKeys = <String>{};
  final Map<String, File> _resolvedFiles = <String, File>{};
  final Map<String, Future<File?>> _inFlight = <String, Future<File?>>{};
  final Map<_EmojiAssetKind, Directory> _cachedDirs =
      <_EmojiAssetKind, Directory>{};
  Directory? _cachedNotoDir;
  Directory? _cachedAnimatedLottieDir;

  @visibleForTesting
  http.Client? httpClientOverride;

  @visibleForTesting
  Directory? cacheDirOverride;

  @visibleForTesting
  void resetForTest() {
    _missingKeys.clear();
    _resolvedFiles.clear();
    _inFlight.clear();
    _cachedDirs.clear();
    _cachedNotoDir = null;
    _cachedAnimatedLottieDir = null;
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

  /// Builds the R2 URL for an emoji effect asset.
  static String effectUrl(String code, {int index = 0}) {
    return '$baseUrl/$code/$index.webp';
  }

  /// Builds the R2 URL for an in-bubble animated emoji asset.
  static String animatedEmojiUrl(String code, {int index = 0}) {
    return '$animatedEmojiBaseUrl/$code/$index.webp';
  }

  /// Builds the R2 URL for a gzipped Lottie animated emoji asset.
  static String animatedEmojiLottieUrl(String code, {int index = 0}) {
    return '$animatedEmojiLottieBaseUrl/$code/$index.json.gz';
  }

  /// Maps an emoji string to Google Noto's lowercase hex `<CODE>` segment
  /// joined by `_` (e.g. `1f600`, `1f525`, `2764_fe0f`).
  ///
  /// Preserves full multi-codepoint sequences (including `200d` ZWJ and skin
  /// tones). Set [stripFe0f] to `true` for the single 404 fallback retry.
  static String emojiToNotoCode(String emoji, {bool stripFe0f = false}) {
    final parts = <String>[];
    for (final rune in emoji.runes) {
      if (stripFe0f && rune == 0xFE0F) continue;
      parts.add(rune.toRadixString(16).toLowerCase());
    }
    return parts.join('_');
  }

  /// Builds the Google Noto Emoji Lottie JSON URL for [notoCode].
  static String notoLottieUrl(String notoCode) {
    return '$notoLottieBaseUrl/$notoCode/lottie.json';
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

  String? _cacheKeyFor(_EmojiAssetKind kind, String rawText, int index) {
    final emoji = extractSingleEmoji(rawText);
    if (emoji == null) return null;
    final code = emojiToCode(emoji);
    if (code.isEmpty) return null;
    return '${kind.keyPrefix}:${code}_$index';
  }

  /// Synchronously returns an already-resolved local [File] for an in-bubble
  /// animated emoji if previously loaded in this session, avoiding any frame
  /// flicker when scrolling back to cached bubbles.
  File? getCachedAnimatedEmojiFileSync(String rawText, {int index = 0}) {
    final key = _cacheKeyFor(_EmojiAssetKind.animatedEmoji, rawText, index);
    if (key == null) return null;
    return _resolvedFiles[key];
  }

  /// Returns `true` if this emoji already returned 404 for animated-emoji.
  bool isAnimatedEmojiKnownMissing(String rawText, {int index = 0}) {
    final key = _cacheKeyFor(_EmojiAssetKind.animatedEmoji, rawText, index);
    if (key == null) return true;
    return _missingKeys.contains(key);
  }

  String? _animatedLottieCacheKeyFor(String rawText, int index) {
    final emoji = extractSingleEmoji(rawText);
    if (emoji == null) return null;
    final code = emojiToCode(emoji);
    if (code.isEmpty) return null;
    return 'animated_lottie:${code}_$index';
  }

  /// Synchronously returns an already-resolved local gunzipped Lottie JSON
  /// [File] for an animated emoji if previously loaded in this session.
  File? getCachedAnimatedEmojiLottieFileSync(String rawText, {int index = 0}) {
    final key = _animatedLottieCacheKeyFor(rawText, index);
    if (key == null) return null;
    return _resolvedFiles[key];
  }

  /// Returns `true` if this emoji already returned 404 for
  /// `animated-emoji-lottie`.
  bool isAnimatedEmojiLottieKnownMissing(String rawText, {int index = 0}) {
    final key = _animatedLottieCacheKeyFor(rawText, index);
    if (key == null) return true;
    return _missingKeys.contains(key);
  }

  Future<Directory> _getAnimatedLottieCacheDirectory() async {
    if (cacheDirOverride != null) {
      final sub = Directory('${cacheDirOverride!.path}/animated_emoji_lottie');
      if (!await sub.exists()) {
        await sub.create(recursive: true);
      }
      return sub;
    }
    if (_cachedAnimatedLottieDir != null) return _cachedAnimatedLottieDir!;
    final tempDir = await getTemporaryDirectory();
    final dir = Directory('${tempDir.path}/animated_emoji_lottie');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    _cachedAnimatedLottieDir = dir;
    return dir;
  }

  /// Resolves the local cached gunzipped Lottie JSON [File] for an animated
  /// emoji (`animated-emoji-lottie/<CODE>/<index>.json.gz`) on demand.
  Future<File?> resolveAnimatedEmojiLottieFile(
    String rawText, {
    int index = 0,
  }) async {
    final emoji = extractSingleEmoji(rawText);
    if (emoji == null) return null;

    final code = emojiToCode(emoji);
    if (code.isEmpty) return null;

    final fileStem = '${code}_$index';
    final cacheKey = 'animated_lottie:$fileStem';

    final memFile = _resolvedFiles[cacheKey];
    if (memFile != null) return memFile;
    if (_missingKeys.contains(cacheKey)) return null;

    final existingInFlight = _inFlight[cacheKey];
    if (existingInFlight != null) return existingInFlight;

    final future =
        _fetchOrReadCachedAnimatedLottie(code, index, fileStem, cacheKey);
    _inFlight[cacheKey] = future;
    try {
      return await future;
    } finally {
      if (identical(_inFlight[cacheKey], future)) {
        _inFlight.remove(cacheKey);
      }
    }
  }

  Future<File?> _fetchOrReadCachedAnimatedLottie(
    String code,
    int index,
    String fileStem,
    String cacheKey,
  ) async {
    try {
      final dir = await _getAnimatedLottieCacheDirectory();
      final targetFile = File('${dir.path}/$fileStem.json');
      if (await targetFile.exists()) {
        final len = await targetFile.length();
        if (len > 0) {
          _resolvedFiles[cacheKey] = targetFile;
          return targetFile;
        }
      }

      final uri = Uri.parse(animatedEmojiLottieUrl(code, index: index));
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

        final rawBytes = response.bodyBytes;
        final List<int> jsonBytes;
        if (rawBytes.length >= 2 &&
            rawBytes[0] == 0x1f &&
            rawBytes[1] == 0x8b) {
          jsonBytes = GZipCodec().decode(rawBytes);
        } else {
          jsonBytes = rawBytes;
        }
        if (jsonBytes.isEmpty) return null;

        final tmpFile = File('${targetFile.path}.tmp');
        await tmpFile.writeAsBytes(jsonBytes, flush: true);
        if (await targetFile.exists()) {
          await targetFile.delete();
        }
        await tmpFile.rename(targetFile.path);
        _resolvedFiles[cacheKey] = targetFile;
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

  String? _notoCacheKeyFor(String rawText) {
    final emoji = extractSingleEmoji(rawText);
    if (emoji == null) return null;
    final code = emojiToNotoCode(emoji);
    if (code.isEmpty) return null;
    return 'noto:$code';
  }

  /// Synchronously returns an already-resolved local Noto Lottie JSON [File].
  File? getCachedNotoLottieFileSync(String rawText) {
    final key = _notoCacheKeyFor(rawText);
    if (key == null) return null;
    return _resolvedFiles[key];
  }

  /// Returns `true` if this emoji already returned 404 from Google Noto Lottie.
  bool isNotoLottieKnownMissing(String rawText) {
    final key = _notoCacheKeyFor(rawText);
    if (key == null) return true;
    return _missingKeys.contains(key);
  }

  Future<Directory> _getNotoCacheDirectory() async {
    if (cacheDirOverride != null) {
      final sub = Directory('${cacheDirOverride!.path}/noto_lottie');
      if (!await sub.exists()) {
        await sub.create(recursive: true);
      }
      return sub;
    }
    if (_cachedNotoDir != null) return _cachedNotoDir!;
    final tempDir = await getTemporaryDirectory();
    final dir = Directory('${tempDir.path}/noto_lottie');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    _cachedNotoDir = dir;
    return dir;
  }

  /// Resolves the local cached Google Noto Lottie JSON [File] for [rawText]
  /// on demand. Retries once with `fe0f` stripped if the full sequence 404s.
  Future<File?> resolveNotoLottieFile(String rawText) async {
    final emoji = extractSingleEmoji(rawText);
    if (emoji == null) return null;

    final fullCode = emojiToNotoCode(emoji);
    if (fullCode.isEmpty) return null;

    final cacheKey = 'noto:$fullCode';
    final memFile = _resolvedFiles[cacheKey];
    if (memFile != null) return memFile;
    if (_missingKeys.contains(cacheKey)) return null;

    final existingInFlight = _inFlight[cacheKey];
    if (existingInFlight != null) return existingInFlight;

    final future = _fetchOrReadCachedNoto(emoji, fullCode, cacheKey);
    _inFlight[cacheKey] = future;
    try {
      return await future;
    } finally {
      if (identical(_inFlight[cacheKey], future)) {
        _inFlight.remove(cacheKey);
      }
    }
  }

  Future<File?> _fetchOrReadCachedNoto(
    String emoji,
    String fullCode,
    String cacheKey,
  ) async {
    try {
      final dir = await _getNotoCacheDirectory();
      final targetFile = File('${dir.path}/$fullCode.json');
      if (await targetFile.exists()) {
        final len = await targetFile.length();
        if (len > 0) {
          _resolvedFiles[cacheKey] = targetFile;
          return targetFile;
        }
      }

      final client = httpClientOverride ?? http.Client();
      final ownsClient = httpClientOverride == null;
      try {
        var response = await client
            .get(Uri.parse(notoLottieUrl(fullCode)))
            .timeout(_downloadTimeout);

        // If full sequence 404s and contains fe0f, retry once with fe0f stripped.
        if (response.statusCode == 404) {
          final strippedCode = emojiToNotoCode(emoji, stripFe0f: true);
          if (strippedCode.isNotEmpty && strippedCode != fullCode) {
            response = await client
                .get(Uri.parse(notoLottieUrl(strippedCode)))
                .timeout(_downloadTimeout);
          }
        }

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
        _resolvedFiles[cacheKey] = targetFile;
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

  Future<Directory> _getCacheDirectory(_EmojiAssetKind kind) async {
    if (cacheDirOverride != null) {
      final sub = Directory('${cacheDirOverride!.path}/${kind.cacheSubdir}');
      if (!await sub.exists()) {
        await sub.create(recursive: true);
      }
      return sub;
    }
    final existing = _cachedDirs[kind];
    if (existing != null) return existing;

    final tempDir = await getTemporaryDirectory();
    final dir = Directory('${tempDir.path}/${kind.cacheSubdir}');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    _cachedDirs[kind] = dir;
    return dir;
  }

  /// Resolves the local cached animated WebP [File] for a reaction pill effect.
  Future<File?> resolveEffectFile(String rawText, {int index = 0}) {
    return _resolveAssetFile(_EmojiAssetKind.effect, rawText, index: index);
  }

  /// Resolves the local cached animated WebP [File] for an in-bubble animated
  /// emoji (`animated-emoji/<CODE>/<index>.webp`).
  Future<File?> resolveAnimatedEmojiFile(String rawText, {int index = 0}) {
    return _resolveAssetFile(
      _EmojiAssetKind.animatedEmoji,
      rawText,
      index: index,
    );
  }

  Future<File?> _resolveAssetFile(
    _EmojiAssetKind kind,
    String rawText, {
    int index = 0,
  }) async {
    final emoji = extractSingleEmoji(rawText);
    if (emoji == null) return null;

    final code = emojiToCode(emoji);
    if (code.isEmpty) return null;

    final fileStem = '${code}_$index';
    final cacheKey = '${kind.keyPrefix}:$fileStem';

    final memFile = _resolvedFiles[cacheKey];
    if (memFile != null) {
      return memFile;
    }
    if (_missingKeys.contains(cacheKey)) {
      return null;
    }

    final existingInFlight = _inFlight[cacheKey];
    if (existingInFlight != null) {
      return existingInFlight;
    }

    final future = _fetchOrReadCached(kind, code, index, fileStem, cacheKey);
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
    _EmojiAssetKind kind,
    String code,
    int index,
    String fileStem,
    String cacheKey,
  ) async {
    try {
      final dir = await _getCacheDirectory(kind);
      final targetFile = File('${dir.path}/$fileStem.webp');
      if (await targetFile.exists()) {
        final len = await targetFile.length();
        if (len > 0) {
          _resolvedFiles[cacheKey] = targetFile;
          return targetFile;
        }
      }

      final uri = Uri.parse('${kind.baseUrl}/$code/$index.webp');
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
        _resolvedFiles[cacheKey] = targetFile;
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
