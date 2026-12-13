import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

/// Local disk cache for remote Voice Room audio tracks (Cloudflare R2 or legacy COS URLs).
///
/// Downloads each remote track once into `<appCacheDir>/voice_room_music_cache/`,
/// keyed by a stable track ID (or normalized URL hash), so repeat plays feed
/// ZegoMediaPlayer directly from disk with zero remote egress.
///
/// Enforces a total size cap with oldest-first (LRU) eviction and uses atomic
/// `.part` writes so partial downloads never corrupt the cache.
class RemoteAudioCacheManager {
  RemoteAudioCacheManager({
    Future<Directory> Function()? cacheDirProvider,
    http.Client Function()? httpClientFactory,
    this.maxCacheBytes = defaultMaxCacheBytes,
    this.minValidBytes = defaultMinValidBytes,
    this.maxSingleFileBytes = defaultMaxSingleFileBytes,
    this.downloadTimeout = const Duration(seconds: 60),
  })  : _cacheDirProvider = cacheDirProvider,
        _httpClientFactory = httpClientFactory;

  static final RemoteAudioCacheManager instance = RemoteAudioCacheManager();

  static const String cacheSubdirName = 'voice_room_music_cache';
  static const int defaultMaxCacheBytes = 150 * 1024 * 1024; // 150 MB (~35-45 tracks)
  static const int defaultMinValidBytes = 10 * 1024; // 10 KB minimum valid audio
  static const int defaultMaxSingleFileBytes = 30 * 1024 * 1024; // 30 MB per track cap

  static const List<String> _knownExtensions = [
    'm4a',
    'mp3',
    'webm',
    'ogg',
    'aac',
    'wav',
    'flac',
    'opus',
  ];

  static final RegExp _unsafeKeyChars = RegExp(r'[^A-Za-z0-9_-]+');
  static final RegExp _ephemeralQueryParam = RegExp(
    r'^(x-amz-|q-sign|q-ak$|q-signature$|q-key-time$|q-header-list$|q-url-param-list$|token$|expires$|signature$)',
    caseSensitive: false,
  );

  final Future<Directory> Function()? _cacheDirProvider;
  final http.Client Function()? _httpClientFactory;
  final int maxCacheBytes;
  final int minValidBytes;
  final int maxSingleFileBytes;
  final Duration downloadTimeout;

  final Map<String, Future<String?>> _inFlight = {};

  /// Builds a filesystem-safe, stable cache key from [trackId] (preferred) or
  /// a normalized hash of [url] (stripping ephemeral presigned query params).
  String buildCacheKey({String? trackId, required String url}) {
    final cleanId = (trackId ?? '').trim();
    if (cleanId.isNotEmpty) {
      final sanitized = cleanId.replaceAll(_unsafeKeyChars, '_');
      if (sanitized.isNotEmpty && sanitized.length <= 64) {
        return 'track_$sanitized';
      }
      final digest = sha256.convert(utf8.encode(cleanId)).toString();
      return 'track_${digest.substring(0, 24)}';
    }

    final normalizedUrl = _normalizeUrlForKey(url);
    final digest = sha256.convert(utf8.encode(normalizedUrl)).toString();
    return 'url_${digest.substring(0, 24)}';
  }

  String _normalizeUrlForKey(String rawUrl) {
    final trimmed = rawUrl.trim();
    final uri = Uri.tryParse(trimmed);
    if (uri == null) return trimmed;
    if (uri.queryParameters.isEmpty) return uri.toString();

    final stableParams = Map<String, String>.fromEntries(
      uri.queryParameters.entries
          .where((e) => !_ephemeralQueryParam.hasMatch(e.key)),
    );
    return Uri(
      scheme: uri.scheme,
      userInfo: uri.userInfo,
      host: uri.host,
      port: uri.hasPort ? uri.port : null,
      path: uri.path,
      queryParameters: stableParams.isEmpty ? null : stableParams,
    ).toString();
  }

  Future<Directory> _resolveCacheDirectory() async {
    final root = _cacheDirProvider != null
        ? await _cacheDirProvider()
        : await getTemporaryDirectory();
    final dir = Directory('${root.path}/$cacheSubdirName');
    if (!dir.existsSync()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  /// Checks whether a valid cached local file already exists for [trackId]/[url].
  /// Updates `lastModified` on hit so eviction removes least-recently-used files first.
  Future<String?> getCachedFilePath({
    String? trackId,
    required String url,
  }) async {
    try {
      final dir = await _resolveCacheDirectory();
      final key = buildCacheKey(trackId: trackId, url: url);
      final hit = _findExistingFile(dir, key);
      if (hit != null) {
        unawaited(_touchFile(hit));
        return hit.path;
      }
    } catch (e) {
      debugPrint('[RemoteAudioCache] getCachedFilePath error: $e');
    }
    return null;
  }

  /// Returns a local file path for the remote audio [url].
  ///
  /// - Cache hit: returns the local file immediately with zero network traffic.
  /// - Cache miss: downloads once into the cache directory, runs oldest-first
  ///   eviction if over [maxCacheBytes], and returns the local file path.
  /// - Failure: returns `null` so the caller can fall back to streaming [url].
  Future<String?> getOrDownload({
    String? trackId,
    required String url,
  }) async {
    final trimmedUrl = url.trim();
    if (trimmedUrl.isEmpty) return null;
    if (!trimmedUrl.startsWith('http://') && !trimmedUrl.startsWith('https://')) {
      return null;
    }
    if (trimmedUrl.toLowerCase().contains('.m3u8')) {
      return null;
    }

    final key = buildCacheKey(trackId: trackId, url: trimmedUrl);

    // 1. Fast path: already cached on disk
    try {
      final dir = await _resolveCacheDirectory();
      final existing = _findExistingFile(dir, key);
      if (existing != null) {
        unawaited(_touchFile(existing));
        debugPrint('[RemoteAudioCache] ✅ Cache HIT ($key): ${existing.path}');
        return existing.path;
      }
    } catch (e) {
      debugPrint('[RemoteAudioCache] cache lookup error: $e');
      return null;
    }

    // 2. Deduplicate concurrent downloads for the same key
    final existingTask = _inFlight[key];
    if (existingTask != null) {
      return existingTask;
    }

    final task = _downloadAndCache(key: key, url: trimmedUrl);
    _inFlight[key] = task;
    try {
      return await task;
    } finally {
      _inFlight.remove(key);
    }
  }

  /// Removes any cached file for [trackId]/[url] (e.g., if the player fails to decode it).
  Future<void> invalidate({
    String? trackId,
    required String url,
  }) async {
    try {
      final dir = await _resolveCacheDirectory();
      final key = buildCacheKey(trackId: trackId, url: url);
      for (final ext in _knownExtensions) {
        final f = File('${dir.path}/$key.$ext');
        if (f.existsSync()) {
          try {
            await f.delete();
          } catch (_) {}
        }
      }
    } catch (e) {
      debugPrint('[RemoteAudioCache] invalidate error: $e');
    }
  }

  File? _findExistingFile(Directory dir, String key) {
    for (final ext in _knownExtensions) {
      final candidate = File('${dir.path}/$key.$ext');
      if (candidate.existsSync()) {
        try {
          if (candidate.lengthSync() >= minValidBytes) {
            return candidate;
          }
          // Clean up corrupt/truncated tiny file
          candidate.deleteSync();
        } catch (_) {}
      }
    }
    return null;
  }

  Future<void> _touchFile(File file) async {
    try {
      await file.setLastModified(DateTime.now());
    } catch (_) {}
  }

  String _inferExtension(String url, String? contentType) {
    final uri = Uri.tryParse(url);
    final pathLower = (uri?.path ?? url).toLowerCase();
    for (final ext in _knownExtensions) {
      if (pathLower.endsWith('.$ext')) return ext;
    }

    final ct = (contentType ?? '').split(';').first.trim().toLowerCase();
    if (ct.contains('mpeg') || ct.contains('mp3')) return 'mp3';
    if (ct.contains('webm')) return 'webm';
    if (ct.contains('ogg')) return 'ogg';
    if (ct.contains('opus')) return 'opus';
    if (ct.contains('wav')) return 'wav';
    if (ct.contains('flac')) return 'flac';
    if (ct.contains('aac')) return 'aac';
    return 'm4a';
  }

  Future<String?> _downloadAndCache({
    required String key,
    required String url,
  }) async {
    File? partFile;
    final client = _httpClientFactory != null ? _httpClientFactory() : http.Client();
    try {
      final dir = await _resolveCacheDirectory();
      final uri = Uri.parse(url);
      final req = http.Request('GET', uri);
      req.headers['User-Agent'] = 'KatsKlub/1.0 (AudioCache)';

      debugPrint('[RemoteAudioCache] ⬇️ Downloading ($key): $url');
      final response = await client.send(req).timeout(downloadTimeout);
      if (response.statusCode < 200 || response.statusCode >= 300) {
        debugPrint('[RemoteAudioCache] ⚠️ HTTP ${response.statusCode} for $key');
        return null;
      }

      final contentLength = response.contentLength ?? 0;
      if (contentLength > maxSingleFileBytes) {
        debugPrint('[RemoteAudioCache] ⚠️ Skipping cache for $key (size $contentLength > cap)');
        return null;
      }

      final ext = _inferExtension(url, response.headers['content-type']);
      final finalPath = '${dir.path}/$key.$ext';
      final uniquePart = '$finalPath.${DateTime.now().microsecondsSinceEpoch}.part';
      partFile = File(uniquePart);

      final sink = partFile.openWrite();
      int totalBytes = 0;
      try {
        await for (final chunk in response.stream.timeout(downloadTimeout)) {
          totalBytes += chunk.length;
          if (totalBytes > maxSingleFileBytes) {
            await sink.close();
            _safeDeleteSync(partFile);
            debugPrint('[RemoteAudioCache] ⚠️ Aborted cache for $key (exceeded single-file cap)');
            return null;
          }
          sink.add(chunk);
        }
        await sink.flush();
      } finally {
        await sink.close();
      }

      if (totalBytes < minValidBytes) {
        _safeDeleteSync(partFile);
        debugPrint('[RemoteAudioCache] ⚠️ Downloaded audio too small (${totalBytes}B) for $key');
        return null;
      }

      final finalFile = File(finalPath);
      if (finalFile.existsSync()) {
        _safeDeleteSync(finalFile);
      }
      await partFile.rename(finalPath);
      partFile = null;

      await _evictIfNeeded(dir, protectedPath: finalPath);

      debugPrint(
        '[RemoteAudioCache] ✅ Cached ($key): $finalPath (${(totalBytes / 1024 / 1024).toStringAsFixed(2)} MB)',
      );
      return finalPath;
    } catch (e) {
      debugPrint('[RemoteAudioCache] ⚠️ Download failed for $key: $e');
      if (partFile != null) {
        _safeDeleteSync(partFile);
      }
      return null;
    } finally {
      client.close();
    }
  }

  /// Evicts oldest-modified files first whenever cache size exceeds [maxCacheBytes].
  /// Also removes orphaned `.part` files older than 10 minutes.
  Future<void> _evictIfNeeded(
    Directory dir, {
    required String protectedPath,
  }) async {
    try {
      final now = DateTime.now();
      final entries = <({File file, int size, DateTime modified})>[];
      int totalBytes = 0;

      await for (final entity in dir.list(followLinks: false)) {
        if (entity is! File) continue;
        FileStat stat;
        try {
          stat = await entity.stat();
        } catch (_) {
          continue;
        }

        if (entity.path.endsWith('.part')) {
          if (now.difference(stat.modified) > const Duration(minutes: 10)) {
            _safeDeleteSync(entity);
          }
          continue;
        }

        totalBytes += stat.size;
        entries.add((file: entity, size: stat.size, modified: stat.modified));
      }

      if (totalBytes <= maxCacheBytes) return;

      // Oldest first
      entries.sort((a, b) => a.modified.compareTo(b.modified));

      for (final entry in entries) {
        if (totalBytes <= maxCacheBytes) break;
        if (entry.file.path == protectedPath) continue;
        try {
          await entry.file.delete();
          totalBytes -= entry.size;
          debugPrint('[RemoteAudioCache] 🧹 Evicted oldest cached track: ${entry.file.path}');
        } catch (_) {}
      }
    } catch (e) {
      debugPrint('[RemoteAudioCache] eviction error: $e');
    }
  }

  void _safeDeleteSync(File file) {
    try {
      if (file.existsSync()) {
        file.deleteSync();
      }
    } catch (_) {}
  }
}
