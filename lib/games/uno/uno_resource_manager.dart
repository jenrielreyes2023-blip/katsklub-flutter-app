import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'uno_assets.dart';

class UnoLoadProgress {
  const UnoLoadProgress({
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

class _UnoManifestEntry {
  const _UnoManifestEntry({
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

  factory _UnoManifestEntry.fromJson(Map<String, dynamic> j) => _UnoManifestEntry(
        key: j['key']?.toString() ?? '',
        filename: j['filename']?.toString() ?? '',
        url: j['url']?.toString() ?? '',
        bytes: (j['bytes'] as num?)?.toInt() ?? 0,
        type: j['type']?.toString() ?? 'other',
      );
}

/// Downloads and caches the Kats UNO R2 resource bundle (HD velvet table,
/// royal card back, 3D icon, tier banners, studio UNO SFX, and lounge BGM).
class UnoResourceManager {
  UnoResourceManager._();
  static final UnoResourceManager instance = UnoResourceManager._();

  static const String _versionPrefKey = 'uno_r2_manifest_version';
  final Map<String, String> _localPaths = {};
  bool _isReady = false;

  bool get isReady => _isReady;

  String? localPathFor(String key) => _localPaths[key];

  Future<Directory> _cacheDir() async {
    final base = await getApplicationSupportDirectory();
    final dir = Directory('${base.path}/uno_resources');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  Future<bool> ensureResources({
    required void Function(UnoLoadProgress progress) onProgress,
  }) async {
    try {
      onProgress(const UnoLoadProgress(
        downloadedBytes: 0,
        totalBytes: 0,
        statusText: 'Checking UNO resources...',
        isDownloading: false,
        isComplete: false,
      ));

      final dir = await _cacheDir();
      final prefs = await SharedPreferences.getInstance();
      final cachedVersion = prefs.getString(_versionPrefKey);
      final localManifestFile = File('${dir.path}/manifest.json');

      Map<String, dynamic>? manifestJson;
      bool usedOfflineCache = false;

      try {
        final resp = await http
            .get(Uri.parse(
                '${UnoAssets.manifestUrl}?t=${DateTime.now().millisecondsSinceEpoch ~/ 60000}'))
            .timeout(const Duration(seconds: 7));
        if (resp.statusCode == 200) {
          manifestJson = jsonDecode(resp.body) as Map<String, dynamic>;
          await localManifestFile.writeAsString(resp.body);
        }
      } catch (e) {
        debugPrint('[UnoResourceManager] Manifest fetch failed, checking cache: $e');
      }

      if (manifestJson == null && await localManifestFile.exists()) {
        manifestJson = jsonDecode(await localManifestFile.readAsString())
            as Map<String, dynamic>;
        usedOfflineCache = true;
      }

      if (manifestJson == null) {
        _isReady = false;
        onProgress(const UnoLoadProgress(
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
          .map((m) => _UnoManifestEntry.fromJson(Map<String, dynamic>.from(m)))
          .where((e) => e.key.isNotEmpty && e.url.isNotEmpty)
          .toList();

      final versionChanged = cachedVersion != remoteVersion;
      final toDownload = <_UnoManifestEntry>[];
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

      if (toDownload.isEmpty) {
        _isReady = true;
        onProgress(UnoLoadProgress(
          downloadedBytes: totalBytes,
          totalBytes: totalBytes,
          statusText: 'Resources ready!',
          isDownloading: false,
          isComplete: true,
        ));
        return true;
      }

      int downloaded = alreadyHaveBytes;
      final client = http.Client();
      try {
        for (final entry in toDownload) {
          final label = _friendlyLabel(entry);
          onProgress(UnoLoadProgress(
            downloadedBytes: downloaded,
            totalBytes: totalBytes,
            statusText: label,
            isDownloading: true,
            isComplete: false,
          ));

          final req = http.Request('GET', Uri.parse(entry.url));
          final streamed =
              await client.send(req).timeout(const Duration(seconds: 20));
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
            onProgress(UnoLoadProgress(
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

          if (fileBytes != entry.bytes) {
            downloaded += (entry.bytes - fileBytes);
          }
        }
      } finally {
        client.close();
      }

      await prefs.setString(_versionPrefKey, remoteVersion);
      _isReady = true;
      onProgress(UnoLoadProgress(
        downloadedBytes: totalBytes,
        totalBytes: totalBytes,
        statusText: 'Ready to play!',
        isDownloading: false,
        isComplete: true,
      ));
      return true;
    } catch (e) {
      debugPrint('[UnoResourceManager] Download error: $e');
      onProgress(UnoLoadProgress(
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

  String _friendlyLabel(_UnoManifestEntry e) {
    if (e.key == 'table_felt') return 'Downloading HD UNO Table...';
    if (e.key == 'card_back') return 'Downloading Royal UNO Deck...';
    if (e.key == 'icon' || e.key.startsWith('banner_')) {
      return 'Downloading Table Art...';
    }
    if (e.key == 'table_bgm') return 'Downloading Lounge Music...';
    if (e.key.startsWith('vo_')) return 'Downloading Announcer Voices...';
    if (e.key.startsWith('card_')) return 'Downloading Card SFX...';
    return 'Downloading Game Audio...';
  }
}
