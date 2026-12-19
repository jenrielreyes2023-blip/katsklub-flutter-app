import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'jackaroo_assets.dart';

/// Progress snapshot emitted while downloading/verifying Jackaroo R2 resources.
class JackarooLoadProgress {
  const JackarooLoadProgress({
    required this.downloadedBytes,
    required this.totalBytes,
    required this.statusText,
    required this.isDownloading,
    required this.isComplete,
    this.error,
  });

  final int downloadedBytes;
  final int totalBytes;
  final String statusText;
  final bool isDownloading;
  final bool isComplete;
  final String? error;

  double get fraction =>
      totalBytes > 0 ? (downloadedBytes / totalBytes).clamp(0.0, 1.0) : 0.0;

  int get percent => (fraction * 100).round();

  String get downloadedMb => (downloadedBytes / (1024 * 1024)).toStringAsFixed(2);
  String get totalMb => (totalBytes / (1024 * 1024)).toStringAsFixed(2);
}

class _ManifestEntry {
  const _ManifestEntry({
    required this.key,
    required this.filename,
    required this.url,
    required this.bytes,
    required this.type,
  });

  final String key;
  final String filename;
  final String url;
  final int bytes;
  final String type;

  factory _ManifestEntry.fromJson(Map<String, dynamic> j) => _ManifestEntry(
        key: j['key']?.toString() ?? '',
        filename: j['filename']?.toString() ?? '',
        url: j['url']?.toString() ?? '',
        bytes: (j['bytes'] as num?)?.toInt() ?? 0,
        type: j['type']?.toString() ?? 'other',
      );
}

/// Downloads and caches the Jackaroo R2 resource bundle (HD board, card back,
/// 3D icon, studio wood-marble SFX clips, and lounge BGM) into local app storage.
///
/// - First launch: streams every file with real byte-level MB & % progress.
/// - Subsequent launches: verifies cached version & files locally (<200ms) and skips download.
/// - Remote updates: bumping `version` in R2 `manifest.json` automatically pulls fresh files
///   with zero APK rebuild!
class JackarooResourceManager {
  JackarooResourceManager._();
  static final JackarooResourceManager instance = JackarooResourceManager._();

  static const String _versionPrefKey = 'jackaroo_r2_manifest_version';
  final Map<String, String> _localPaths = {};
  bool _isReady = false;

  bool get isReady => _isReady;

  String? localPathFor(String key) => _localPaths[key];

  Future<Directory> _cacheDir() async {
    final base = await getApplicationSupportDirectory();
    final dir = Directory('${base.path}/jackaroo_resources');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  /// Ensures all Jackaroo R2 resources are present locally, reporting real
  /// byte-level progress via [onProgress].
  Future<bool> ensureResources({
    required void Function(JackarooLoadProgress progress) onProgress,
  }) async {
    try {
      onProgress(const JackarooLoadProgress(
        downloadedBytes: 0,
        totalBytes: 0,
        statusText: 'Checking game resources...',
        isDownloading: false,
        isComplete: false,
      ));

      final dir = await _cacheDir();
      final prefs = await SharedPreferences.getInstance();
      final cachedVersion = prefs.getString(_versionPrefKey);
      final localManifestFile = File('${dir.path}/manifest.json');

      Map<String, dynamic>? manifestJson;
      bool usedOfflineCache = false;

      // 1. Fetch latest manifest from Cloudflare R2 (short timeout so offline fallback is fast)
      try {
        final resp = await http
            .get(Uri.parse('${JackarooAssets.manifestUrl}?t=${DateTime.now().millisecondsSinceEpoch ~/ 60000}'))
            .timeout(const Duration(seconds: 7));
        if (resp.statusCode == 200) {
          manifestJson = jsonDecode(resp.body) as Map<String, dynamic>;
          await localManifestFile.writeAsString(resp.body);
        }
      } catch (e) {
        debugPrint('[JackarooResourceManager] Manifest fetch failed, checking local cache: $e');
      }

      if (manifestJson == null && await localManifestFile.exists()) {
        manifestJson = jsonDecode(await localManifestFile.readAsString())
            as Map<String, dynamic>;
        usedOfflineCache = true;
      }

      if (manifestJson == null) {
        // Offline on first launch: allow fallback to procedural mode
        _isReady = false;
        onProgress(const JackarooLoadProgress(
          downloadedBytes: 0,
          totalBytes: 0,
          statusText: 'Offline mode — using built-in graphics',
          isDownloading: false,
          isComplete: true,
        ));
        return false;
      }

      final remoteVersion = manifestJson['version']?.toString() ?? '1.0.0';
      final rawFiles = (manifestJson['files'] as List<dynamic>? ?? []);
      final entries = rawFiles
          .whereType<Map>()
          .map((m) => _ManifestEntry.fromJson(Map<String, dynamic>.from(m)))
          .where((e) => e.key.isNotEmpty && e.url.isNotEmpty)
          .toList();

      final versionChanged = cachedVersion != remoteVersion;
      final toDownload = <_ManifestEntry>[];
      int totalBytes = 0;
      int alreadyHaveBytes = 0;

      for (final entry in entries) {
        totalBytes += entry.bytes;
        final file = File('${dir.path}/${entry.filename}');
        final exists = await file.exists();
        final sizeOk = exists && (await file.length()) == entry.bytes;
        if (!versionChanged && sizeOk) {
          _localPaths[entry.key] = file.path;
          alreadyHaveBytes += entry.bytes;
        } else if (usedOfflineCache && exists) {
          _localPaths[entry.key] = file.path;
          alreadyHaveBytes += await file.length();
        } else {
          toDownload.add(entry);
        }
      }

      // Everything already cached & up to date!
      if (toDownload.isEmpty) {
        _isReady = true;
        onProgress(JackarooLoadProgress(
          downloadedBytes: totalBytes,
          totalBytes: totalBytes,
          statusText: 'Resources ready!',
          isDownloading: false,
          isComplete: true,
        ));
        return true;
      }

      // 2. Stream missing/updated files with real byte-by-byte progress
      int downloaded = alreadyHaveBytes;
      final client = http.Client();
      try {
        for (final entry in toDownload) {
          final label = _friendlyLabel(entry);
          onProgress(JackarooLoadProgress(
            downloadedBytes: downloaded,
            totalBytes: totalBytes,
            statusText: label,
            isDownloading: true,
            isComplete: false,
          ));

          final req = http.Request('GET', Uri.parse(entry.url));
          final streamed = await client
              .send(req)
              .timeout(const Duration(seconds: 20));
          if (streamed.statusCode != 200) {
            throw HttpException('HTTP ${streamed.statusCode} for ${entry.key}');
          }

          final tmpFile = File('${dir.path}/${entry.filename}.part');
          final sink = tmpFile.openWrite();
          int fileBytes = 0;

          await for (final chunk in streamed.stream) {
            sink.add(chunk);
            fileBytes += chunk.length;
            downloaded += chunk.length;
            onProgress(JackarooLoadProgress(
              downloadedBytes: downloaded.clamp(0, totalBytes),
              totalBytes: totalBytes,
              statusText: label,
              isDownloading: true,
              isComplete: false,
            ));
          }
          await sink.flush();
          await sink.close();

          final finalFile = File('${dir.path}/${entry.filename}');
          if (await finalFile.exists()) {
            await finalFile.delete();
          }
          await tmpFile.rename(finalFile.path);
          _localPaths[entry.key] = finalFile.path;

          // Correct slight byte difference if server compressed/uncompressed differed
          if (fileBytes != entry.bytes) {
            downloaded += (entry.bytes - fileBytes);
          }
        }
      } finally {
        client.close();
      }

      await prefs.setString(_versionPrefKey, remoteVersion);
      _isReady = true;
      onProgress(JackarooLoadProgress(
        downloadedBytes: totalBytes,
        totalBytes: totalBytes,
        statusText: 'Ready to play!',
        isDownloading: false,
        isComplete: true,
      ));
      return true;
    } catch (e) {
      debugPrint('[JackarooResourceManager] Download error: $e');
      onProgress(JackarooLoadProgress(
        downloadedBytes: 0,
        totalBytes: 0,
        statusText: 'Could not download resources',
        isDownloading: false,
        isComplete: false,
        error: e.toString(),
      ));
      return false;
    }
  }

  String _friendlyLabel(_ManifestEntry e) {
    if (e.key == 'wood_board') return 'Downloading HD Wooden Board...';
    if (e.key == 'card_back') return 'Downloading Royal Card Pack...';
    if (e.key == 'icon') return 'Downloading Table Art...';
    if (e.key == 'table_bgm') return 'Downloading Lounge Music...';
    if (e.key.startsWith('marble_')) return 'Downloading Wood-Marble SFX...';
    return 'Downloading Game Audio...';
  }
}
