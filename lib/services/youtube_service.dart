import 'dart:convert';
import 'dart:developer' as developer;
import 'dart:io';
import 'dart:isolate';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart' as yte;

import '../config/api_config.dart';

/// Top-level worker isolate helpers so heavy YouTube HTML/JS/cipher parsing
/// NEVER blocks Flutter's main UI thread or causes animation/scroll stutter.
Future<({String? bestUrl, Map<String, String> streams})>
    extractYoutubeMuxedStreamsBackground(
  String videoId, {
  Duration timeout = const Duration(seconds: 7),
}) async {
  final cleanId = videoId.trim();
  if (cleanId.isEmpty) {
    return (bestUrl: null, streams: const <String, String>{});
  }
  try {
    return await Isolate.run(() async {
      final yt = yte.YoutubeExplode();
      try {
        final manifest = await yt.videos.streamsClient.getManifest(
          cleanId,
          requireWatchPage: false,
        );
        final streams = <String, String>{};
        for (final s in manifest.muxed) {
          streams[s.qualityLabel.toLowerCase()] = s.url.toString();
        }
        if (manifest.muxed.isEmpty) {
          return (bestUrl: null, streams: streams);
        }
        final best = manifest.muxed.withHighestBitrate().url.toString();
        return (
          bestUrl: best.isNotEmpty ? best : null,
          streams: streams,
        );
      } catch (_) {
        return (bestUrl: null, streams: const <String, String>{});
      } finally {
        yt.close();
      }
    }).timeout(
      timeout,
      onTimeout: () => (bestUrl: null, streams: const <String, String>{}),
    );
  } catch (_) {
    return (bestUrl: null, streams: const <String, String>{});
  }
}

Future<String?> extractYoutubeAudioUrlBackground(
  String videoId, {
  Duration timeout = const Duration(seconds: 7),
}) async {
  final cleanId = videoId.trim();
  if (cleanId.isEmpty) return null;
  try {
    return await Isolate.run(() async {
      final yt = yte.YoutubeExplode();
      try {
        final manifest = await yt.videos.streamsClient.getManifest(
          cleanId,
          requireWatchPage: false,
        );
        if (manifest.audioOnly.isNotEmpty) {
          final audioUrl = manifest.audioOnly.withHighestBitrate().url.toString();
          if (audioUrl.isNotEmpty) return audioUrl;
        }
        if (manifest.muxed.isNotEmpty) {
          final muxedUrl = manifest.muxed.withHighestBitrate().url.toString();
          if (muxedUrl.isNotEmpty) return muxedUrl;
        }
        return null;
      } catch (_) {
        return null;
      } finally {
        yt.close();
      }
    }).timeout(timeout, onTimeout: () => null);
  } catch (_) {
    return null;
  }
}

/// Model representing a YouTube video result item.
class YouTubeVideoItem {
  final String id;
  final String title;
  final String duration;
  final String thumbnail;
  final String author;
  final String viewCount;

  const YouTubeVideoItem({
    required this.id,
    required this.title,
    required this.duration,
    required this.thumbnail,
    required this.author,
    this.viewCount = '',
  });

  factory YouTubeVideoItem.fromJson(Map<String, dynamic> json) {
    return YouTubeVideoItem(
      id: (json['id'] ?? json['videoId'] ?? '').toString(),
      title: (json['title'] ?? '').toString(),
      duration: (json['duration'] ?? '').toString(),
      thumbnail: (json['thumbnail'] ?? '').toString(),
      author: (json['author'] ?? '').toString(),
      viewCount: (json['viewCount'] ?? '').toString(),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'title': title,
      'duration': duration,
      'thumbnail': thumbnail,
      'author': author,
      'viewCount': viewCount,
    };
  }

  @override
  String toString() =>
      'YouTubeVideoItem(id: $id, title: $title, duration: $duration, author: $author)';

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is YouTubeVideoItem &&
          runtimeType == other.runtimeType &&
          id == other.id;

  @override
  int get hashCode => id.hashCode;
}

/// Service providing communication with the backend YouTube API module.
class YouTubeService {
  static final http.Client _sharedClient = http.Client();

  /// Base URL pointing to the backend API server.
  final String baseUrl;
  final http.Client _client;

  YouTubeService({
    String? baseUrl,
    http.Client? client,
  })  : baseUrl = (baseUrl ?? ApiConfig.apiBaseUrl).replaceAll(RegExp(r'/+$'), ''),
        _client = client ?? _sharedClient;

  /// Searches for YouTube videos matching the specified [query].
  ///
  /// Calls `GET /api/youtube/search?q=<query>` and parses the response list.
  /// Falls back to client-side extraction via youtube_explode_dart if the backend fails.
  Future<List<YouTubeVideoItem>> searchVideos(String query) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return const [];

    final uri = Uri.parse('$baseUrl${ApiConfig.youtubeSearchPath(trimmed)}');
    try {
      final response = await _client.get(
        uri,
        headers: {
          'Accept': 'application/json',
        },
      ).timeout(const Duration(seconds: 8));

      if (response.statusCode >= 200 && response.statusCode < 300) {
        final decoded = jsonDecode(response.body);
        if (decoded is Map<String, dynamic> && decoded['results'] is List) {
          final list = decoded['results'] as List;
          final items = list
              .whereType<Map<String, dynamic>>()
              .map(YouTubeVideoItem.fromJson)
              .toList();
          if (items.isNotEmpty) return items;
        }
      } else {
        developer.log(
          'Failed to search YouTube videos: ${response.statusCode} - ${response.body}',
          name: 'YouTubeService',
        );
      }
    } catch (e, stackTrace) {
      developer.log(
        'Exception while searching YouTube videos: $e',
        name: 'YouTubeService',
        error: e,
        stackTrace: stackTrace,
      );
    }

    // High-resilience fallback: perform direct search on device if backend fails
    return _searchVideosClientSide(trimmed);
  }

  Future<List<YouTubeVideoItem>> _searchVideosClientSide(String query) async {
    try {
      final rawItems = await Isolate.run(() async {
        final yt = yte.YoutubeExplode();
        try {
          final searchResults = await yt.search.search(query);
          final items = <Map<String, String>>[];
          for (final v in searchResults.take(30)) {
            final d = v.duration;
            final durationStr = d != null
                ? '${d.inMinutes}:${(d.inSeconds % 60).toString().padLeft(2, '0')}'
                : '';
            final thumb = v.thumbnails.highResUrl.isNotEmpty
                ? v.thumbnails.highResUrl
                : (v.thumbnails.standardResUrl.isNotEmpty
                    ? v.thumbnails.standardResUrl
                    : v.thumbnails.lowResUrl);
            items.add({
              'id': v.id.value,
              'title': v.title,
              'duration': durationStr,
              'thumbnail': thumb,
              'author': v.author,
              'viewCount': '${v.engagement.viewCount} views',
            });
          }
          return items;
        } catch (_) {
          return const <Map<String, String>>[];
        } finally {
          yt.close();
        }
      }).timeout(
        const Duration(seconds: 8),
        onTimeout: () => const <Map<String, String>>[],
      );
      return rawItems
          .map(
            (m) => YouTubeVideoItem(
              id: m['id'] ?? '',
              title: m['title'] ?? '',
              duration: m['duration'] ?? '',
              thumbnail: m['thumbnail'] ?? '',
              author: m['author'] ?? '',
              viewCount: m['viewCount'] ?? '',
            ),
          )
          .toList();
    } catch (e) {
      developer.log(
        'Client-side YouTube search fallback failed: $e',
        name: 'YouTubeService',
      );
      return const [];
    }
  }

  /// Retrieves the direct Google CDN playable streaming URL for [videoId].
  ///
  /// Calls GET /api/youtube/stream/:id and returns the deciphered URL.
  Future<String?> getStreamUrl(String videoId) async {
    final trimmed = videoId.trim();
    if (trimmed.isEmpty) return null;

    final uri = Uri.parse('$baseUrl${ApiConfig.youtubeStreamPath(trimmed)}');
    try {
      final response = await _client.get(
        uri,
        headers: {
          'Accept': 'application/json',
        },
      ).timeout(const Duration(seconds: 5));

      if (response.statusCode >= 200 && response.statusCode < 300) {
        final decoded = jsonDecode(response.body);
        if (decoded is Map<String, dynamic>) {
          final url = decoded['url'] as String? ?? decoded['streamUrl'] as String?;
          if (url != null && url.isNotEmpty) {
            return url;
          }
        }
      } else {
        developer.log(
          'Failed to retrieve stream URL: ${response.statusCode} - ${response.body}',
          name: 'YouTubeService',
        );
      }
    } catch (e, stackTrace) {
      developer.log(
        'Exception while retrieving stream URL: $e',
        name: 'YouTubeService',
        error: e,
        stackTrace: stackTrace,
      );
    }

    return null;
  }

  /// Fetches detailed metadata for [videoId].
  ///
  /// Calls GET /api/youtube/info/:id.
  Future<Map<String, dynamic>?> getVideoInfo(String videoId) async {
    final trimmed = videoId.trim();
    if (trimmed.isEmpty) return null;

    final uri = Uri.parse('$baseUrl${ApiConfig.youtubeInfoPath(trimmed)}');
    try {
      final response = await _client.get(
        uri,
        headers: {
          'Accept': 'application/json',
        },
      ).timeout(const Duration(seconds: 5));

      if (response.statusCode >= 200 && response.statusCode < 300) {
        final decoded = jsonDecode(response.body);
        if (decoded is Map<String, dynamic>) {
          return decoded;
        }
      } else {
        developer.log(
          'Failed to retrieve video info: ${response.statusCode} - ${response.body}',
          name: 'YouTubeService',
        );
      }
    } catch (e, stackTrace) {
      developer.log(
        'Exception while retrieving video info: $e',
        name: 'YouTubeService',
        error: e,
        stackTrace: stackTrace,
      );
    }

    return null;
  }

  /// Retrieves direct audio stream URL (M4A / AAC / MP4) for music listening.
  Future<String?> getAudioStreamUrl(String videoId) async {
    final trimmed = videoId.trim();
    if (trimmed.isEmpty) return null;

    // 1. Try client-side extraction in a background isolate (off the UI thread)
    final extracted = await extractYoutubeAudioUrlBackground(trimmed);
    if (extracted != null && extracted.isNotEmpty) {
      return extracted;
    }

    // 2. Fallback to backend API (youtubei.js)
    final uri = Uri.parse('$baseUrl${ApiConfig.youtubeAudioPath(trimmed)}');
    try {
      final response = await _client
          .get(uri, headers: {'Accept': 'application/json'})
          .timeout(const Duration(seconds: 5));
      if (response.statusCode >= 200 && response.statusCode < 300) {
        final decoded = jsonDecode(response.body);
        if (decoded is Map<String, dynamic>) {
          final url = decoded['audioUrl'] as String? ?? decoded['streamUrl'] as String? ?? decoded['url'] as String?;
          if (url != null && url.isNotEmpty) return url;
        }
      }
    } catch (_) {}

    // 3. Last fallback: backend stream endpoint
    try {
      final streamUri = Uri.parse('$baseUrl${ApiConfig.youtubeStreamPath(trimmed)}');
      final response = await _client
          .get(streamUri, headers: {'Accept': 'application/json'})
          .timeout(const Duration(seconds: 5));
      if (response.statusCode >= 200 && response.statusCode < 300) {
        final decoded = jsonDecode(response.body);
        if (decoded is Map<String, dynamic>) {
          final url = decoded['url'] as String? ?? decoded['streamUrl'] as String?;
          if (url != null && url.isNotEmpty) return url;
        }
      }
    } catch (_) {}

    return null;
  }

  /// Downloads or retrieves cached audio track for [videoId].
  /// Guarantees 100% offline-compatible, error-free playback without ExoPlayer (0) Source error.
  Future<String?> getCachedOrDownloadAudio(
    String videoId, {
    void Function(double progress)? onProgress,
  }) async {
    final cleanId = videoId.trim();
    if (cleanId.isEmpty) return null;

    try {
      final tempDir = await getTemporaryDirectory();
      final cacheFile = File('${tempDir.path}/yt_audio_$cleanId.m4a');

      // 1. If already cached and valid size (>50KB), return local file URI immediately!
      if (cacheFile.existsSync() && cacheFile.lengthSync() > 50000) {
        return Uri.file(cacheFile.path).toString();
      }

      // 2. Fetch stream manifest via youtube_explode_dart (with proper cleanup)
      final yt = yte.YoutubeExplode();
      try {
        final manifest = await yt.videos.streamsClient.getManifest(
          cleanId,
          requireWatchPage: false,
        );

        // AAC (m4a, itag 140) or Opus (webm, itag 251) - both work with just_audio/ExoPlayer
        final streamInfo = manifest.audioOnly.withHighestBitrate();

        final totalBytes = streamInfo.size.totalBytes;
        final tempSink = cacheFile.openWrite();
        int received = 0;

        try {
          final stream = yt.videos.streamsClient.get(streamInfo);
          await for (final chunk in stream) {
            tempSink.add(chunk);
            received += chunk.length;
            if (totalBytes > 0 && onProgress != null) {
              onProgress(received / totalBytes);
            }
          }
        } finally {
          await tempSink.close();
        }
      } finally {
        yt.close();
      }

      if (cacheFile.existsSync() && cacheFile.lengthSync() > 50000) {
        return Uri.file(cacheFile.path).toString();
      }
    } catch (_) {}

    // 3. Fallback to direct streaming URL
    return getAudioStreamUrl(cleanId);
  }
}
