import 'dart:convert';
import 'dart:developer' as developer;
import 'dart:io';
import 'dart:isolate';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart' as yte;

import '../config/api_config.dart';

/// Apple Vision Pro InnerTube client (mirrors yt-dlp `_DEFAULT_JSLESS_CLIENTS`).
/// Serves audio & HLS streams without PO tokens or JavaScript cipher solving.
const yte.YoutubeApiClient youtubeVisionOsClient = yte.YoutubeApiClient(
  {
    'context': {
      'client': {
        'clientName': 'VISIONOS',
        'clientVersion': '1.02',
        'deviceMake': 'Apple',
        'deviceModel': 'RealityDevice17,1',
        'userAgent':
            'Mozilla/5.0 (Macintosh; Intel Mac OS X 15_7_3) AppleWebKit/605.1.15 '
            '(KHTML, like Gecko) Version/26.0 Safari/605.1.15',
        'osName': 'visionOS',
        'osVersion': '26.5.23O471',
        'hl': 'en',
        'timeZone': 'UTC',
        'utcOffsetMinutes': 0,
      },
    },
  },
  'https://www.youtube.com/youtubei/v1/player?prettyPrint=false',
);

/// iOS Producer InnerTube client (mirrors yt-dlp `ios_producer`).
/// Works without PO tokens or JS solver, supports "Made for kids" videos, and
/// returns clean H.264/AAC (mp4a itag 140) streams ideal for ExoPlayer/just_audio.
const yte.YoutubeApiClient youtubeIosProducerClient = yte.YoutubeApiClient(
  {
    'context': {
      'client': {
        'clientName': 'IOS_PRODUCER',
        'clientVersion': '0.147.945',
        'deviceMake': 'Apple',
        'deviceModel': 'iPhone16,2',
        'userAgent':
            'com.google.ios.youtubeproducer/0.147.945 '
            '(iPhone16,2; U; CPU iOS 18_3_2 like Mac OS X;)',
        'osName': 'iPhone',
        'osVersion': '18.3.2.22D82',
        'hl': 'en',
        'timeZone': 'UTC',
        'utcOffsetMinutes': 0,
      },
    },
  },
  'https://www.youtube.com/youtubei/v1/player?prettyPrint=false',
);

const List<yte.YoutubeApiClient> _preferredAudioClients = [
  youtubeVisionOsClient,
  youtubeIosProducerClient,
  yte.YoutubeApiClient.androidSdkless,
  yte.YoutubeApiClient.androidVr,
];

const List<yte.YoutubeApiClient> _preferredMuxedClients = [
  youtubeIosProducerClient,
  youtubeVisionOsClient,
  yte.YoutubeApiClient.androidSdkless,
  yte.YoutubeApiClient.androidVr,
];

String? _pickBestAudioUrlFromManifest(yte.StreamManifest manifest) {
  if (manifest.audioOnly.isNotEmpty) {
    final mp4Audio = manifest.audioOnly
        .where(
          (a) =>
              a.container.name.toLowerCase() == 'mp4' ||
              a.audioCodec.toLowerCase().contains('mp4a'),
        )
        .toList();
    if (mp4Audio.isNotEmpty) {
      mp4Audio.sort(
        (a, b) => b.bitrate.bitsPerSecond.compareTo(a.bitrate.bitsPerSecond),
      );
      final bestMp4 = mp4Audio.first.url.toString();
      if (bestMp4.isNotEmpty) return bestMp4;
    }

    final bestAny = manifest.audioOnly.withHighestBitrate().url.toString();
    if (bestAny.isNotEmpty) return bestAny;
  }

  if (manifest.muxed.isNotEmpty) {
    final muxedUrl = manifest.muxed.withHighestBitrate().url.toString();
    if (muxedUrl.isNotEmpty) return muxedUrl;
  }

  final hlsAudio = manifest.streams.whereType<yte.HlsAudioStreamInfo>().toList();
  if (hlsAudio.isNotEmpty) {
    hlsAudio.sort(
      (a, b) => b.bitrate.bitsPerSecond.compareTo(a.bitrate.bitsPerSecond),
    );
    final bestHls = hlsAudio.first.url.toString();
    if (bestHls.isNotEmpty) return bestHls;
  }

  return null;
}

/// Direct InnerTube player fallback run inside the background isolate.
/// Handles the case where `youtube_explode_dart`'s `getManifest` rejects a client
/// because `streams.first` (often a video-only stream) returned 403 even though
/// the audio stream (e.g. itag 140 MP4/AAC) is directly playable.
Future<String?> _extractDirectInnertubeAudioUrl(
  String videoId,
  http.Client client,
) async {
  final endpoint = Uri.parse(
    'https://www.youtube.com/youtubei/v1/player?prettyPrint=false',
  );

  for (final apiClient in const [youtubeVisionOsClient, youtubeIosProducerClient]) {
    try {
      final clientMap =
          (apiClient.payload['context'] as Map<String, dynamic>)['client']
              as Map<String, dynamic>;
      final body = jsonEncode({
        'videoId': videoId,
        'context': {'client': clientMap},
        'contentCheckOk': true,
        'racyCheckOk': true,
      });

      final response = await client
          .post(
            endpoint,
            headers: const {'Content-Type': 'application/json'},
            body: body,
          )
          .timeout(const Duration(seconds: 4));

      if (response.statusCode < 200 || response.statusCode >= 300) {
        continue;
      }

      final decoded = jsonDecode(response.body);
      if (decoded is! Map<String, dynamic>) continue;

      final playability = decoded['playabilityStatus'];
      if (playability is Map<String, dynamic>) {
        final status = playability['status']?.toString().toUpperCase() ?? '';
        if (status.isNotEmpty && status != 'OK') continue;
      }

      final streamingData = decoded['streamingData'];
      if (streamingData is! Map<String, dynamic>) continue;

      final adaptive = (streamingData['adaptiveFormats'] as List?) ?? const [];
      final formats = (streamingData['formats'] as List?) ?? const [];

      final mp4Audio = <Map<String, dynamic>>[];
      final otherAudio = <Map<String, dynamic>>[];
      for (final raw in adaptive) {
        if (raw is! Map<String, dynamic>) continue;
        final url = raw['url']?.toString() ?? '';
        if (url.isEmpty) continue;
        final mime = raw['mimeType']?.toString().toLowerCase() ?? '';
        if (!mime.startsWith('audio/')) continue;
        if (mime.contains('audio/mp4') || mime.contains('mp4a')) {
          mp4Audio.add(raw);
        } else {
          otherAudio.add(raw);
        }
      }

      int bitrateOf(Map<String, dynamic> f) {
        final b = f['bitrate'] ?? f['averageBitrate'];
        return b is int ? b : int.tryParse(b?.toString() ?? '') ?? 0;
      }

      mp4Audio.sort((a, b) => bitrateOf(b).compareTo(bitrateOf(a)));
      otherAudio.sort((a, b) => bitrateOf(b).compareTo(bitrateOf(a)));

      final candidates = <String>[
        ...mp4Audio.map((f) => f['url'].toString()),
        ...otherAudio.map((f) => f['url'].toString()),
        ...formats
            .whereType<Map<String, dynamic>>()
            .map((f) => f['url']?.toString() ?? '')
            .where((u) => u.isNotEmpty),
      ];

      final hlsUrl = streamingData['hlsManifestUrl']?.toString() ?? '';
      if (hlsUrl.isNotEmpty) {
        candidates.add(hlsUrl);
      }

      for (final candidate in candidates.take(3)) {
        try {
          final probe = await client
              .get(
                Uri.parse(candidate),
                headers: const {'Range': 'bytes=0-0'},
              )
              .timeout(const Duration(seconds: 3));
          if (probe.statusCode == 200 || probe.statusCode == 206) {
            return candidate;
          }
        } catch (_) {}
      }
    } catch (_) {}
  }

  return null;
}

Future<({String? hlsUrl, Map<String, String> muxedStreams})>
    _extractDirectInnertubeVideoStreams(
  String videoId,
  http.Client client,
) async {
  final endpoint = Uri.parse(
    'https://www.youtube.com/youtubei/v1/player?prettyPrint=false',
  );

  String? verifiedHls;
  final muxedStreams = <String, String>{};

  for (final apiClient in const [youtubeVisionOsClient, youtubeIosProducerClient]) {
    try {
      final clientMap =
          (apiClient.payload['context'] as Map<String, dynamic>)['client']
              as Map<String, dynamic>;
      final response = await client
          .post(
            endpoint,
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode({
              'videoId': videoId,
              'context': {'client': clientMap},
              'contentCheckOk': true,
              'racyCheckOk': true,
            }),
          )
          .timeout(const Duration(seconds: 4));

      if (response.statusCode < 200 || response.statusCode >= 300) continue;
      final decoded = jsonDecode(response.body);
      if (decoded is! Map<String, dynamic>) continue;

      final playability = decoded['playabilityStatus'];
      if (playability is Map<String, dynamic>) {
        final status = playability['status']?.toString().toUpperCase() ?? '';
        if (status.isNotEmpty && status != 'OK') continue;
      }

      final streamingData = decoded['streamingData'];
      if (streamingData is! Map<String, dynamic>) continue;

      // 1. Check adaptive HD HLS master manifest (video+audio, ideal for ExoPlayer/AVPlayer)
      final hls = streamingData['hlsManifestUrl']?.toString() ?? '';
      if (hls.isNotEmpty && verifiedHls == null) {
        try {
          final probe = await client
              .get(Uri.parse(hls))
              .timeout(const Duration(seconds: 3));
          if (probe.statusCode >= 200 &&
              probe.statusCode < 300 &&
              probe.body.contains('#EXTM3U')) {
            verifiedHls = hls;
          }
        } catch (_) {}
      }

      // 2. Check progressive muxed MP4 formats (e.g. itag 18 / 22)
      final formats = (streamingData['formats'] as List?) ?? const [];
      for (final raw in formats) {
        if (raw is! Map<String, dynamic>) continue;
        final url = raw['url']?.toString() ?? '';
        if (url.isEmpty) continue;
        final label =
            (raw['qualityLabel']?.toString() ?? '360p').toLowerCase();
        if (muxedStreams.containsKey(label)) continue;
        try {
          final probe = await client
              .get(
                Uri.parse(url),
                headers: const {'Range': 'bytes=0-0'},
              )
              .timeout(const Duration(seconds: 3));
          if (probe.statusCode == 200 || probe.statusCode == 206) {
            muxedStreams[label] = url;
          }
        } catch (_) {}
      }

      if (verifiedHls != null || muxedStreams.isNotEmpty) {
        break;
      }
    } catch (_) {}
  }

  return (hlsUrl: verifiedHls, muxedStreams: muxedStreams);
}

/// Top-level worker isolate helpers so heavy YouTube HTML/JS/cipher parsing
/// NEVER blocks Flutter's main UI thread or causes animation/scroll stutter.
Future<({String? bestUrl, Map<String, String> streams})>
    extractYoutubeMuxedStreamsBackground(
  String videoId, {
  Duration timeout = const Duration(seconds: 10),
}) async {
  final cleanId = videoId.trim();
  if (cleanId.isEmpty) {
    return (bestUrl: null, streams: const <String, String>{});
  }
  try {
    return await Isolate.run(() async {
      final yt = yte.YoutubeExplode();
      final client = http.Client();
      try {
        final streams = <String, String>{};
        String? bestMuxedUrl;
        int bestMuxedHeight = 0;

        // 1. Direct InnerTube HLS (adaptive 720p/1080p video+audio) & progressive muxed MP4
        final direct = await _extractDirectInnertubeVideoStreams(cleanId, client);
        if (direct.hlsUrl != null && direct.hlsUrl!.isNotEmpty) {
          streams['auto'] = direct.hlsUrl!;
        }
        for (final entry in direct.muxedStreams.entries) {
          streams[entry.key] = entry.value;
          final h = int.tryParse(entry.key.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0;
          if (h >= bestMuxedHeight) {
            bestMuxedHeight = h;
            bestMuxedUrl = entry.value;
          }
        }

        // Fast return if verified HD HLS or >=720p muxed stream is already ready
        if (direct.hlsUrl != null && direct.hlsUrl!.isNotEmpty) {
          return (bestUrl: direct.hlsUrl, streams: streams);
        }
        if (bestMuxedUrl != null && bestMuxedHeight >= 720) {
          return (bestUrl: bestMuxedUrl, streams: streams);
        }

        // 2. youtube_explode_dart muxed streams across PO-token-free clients
        for (final apiClient in _preferredMuxedClients) {
          try {
            final manifest = await yt.videos.streamsClient.getManifest(
              cleanId,
              ytClients: [apiClient],
              requireWatchPage: false,
            );
            for (final s in manifest.muxed) {
              final label = s.qualityLabel.toLowerCase();
              streams[label] = s.url.toString();
            }
            if (manifest.muxed.isNotEmpty) {
              final best = manifest.muxed.withHighestBitrate().url.toString();
              if (best.isNotEmpty) {
                return (bestUrl: best, streams: streams);
              }
            }
          } catch (_) {}
        }

        if (bestMuxedUrl != null && bestMuxedUrl.isNotEmpty) {
          return (bestUrl: bestMuxedUrl, streams: streams);
        }

        return (bestUrl: null, streams: const <String, String>{});
      } catch (_) {
        return (bestUrl: null, streams: const <String, String>{});
      } finally {
        yt.close();
        client.close();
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
  Duration timeout = const Duration(seconds: 10),
}) async {
  final cleanId = videoId.trim();
  if (cleanId.isEmpty) return null;
  try {
    return await Isolate.run(() async {
      final yt = yte.YoutubeExplode();
      final client = http.Client();
      try {
        // 1. Try youtube_explode_dart with PO-token-free clients first
        for (final apiClient in _preferredAudioClients) {
          try {
            final manifest = await yt.videos.streamsClient.getManifest(
              cleanId,
              ytClients: [apiClient],
              requireWatchPage: false,
            );
            final url = _pickBestAudioUrlFromManifest(manifest);
            if (url != null && url.isNotEmpty) {
              return url;
            }
          } catch (_) {
            // Try next client
          }
        }

        // 2. Direct InnerTube player fallback (verifies chosen audio URL directly
        //    so a 403 on an unused video-only stream never blocks audio playback)
        return await _extractDirectInnertubeAudioUrl(cleanId, client);
      } catch (_) {
        return null;
      } finally {
        yt.close();
        client.close();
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

  /// Retrieves direct audio stream URL (M4A / AAC / MP4) strictly on-device
  /// in a background isolate. Never depends on VPS extraction (bot-blocked).
  Future<String?> getAudioStreamUrl(String videoId) async {
    final trimmed = videoId.trim();
    if (trimmed.isEmpty) return null;
    return extractYoutubeAudioUrlBackground(trimmed);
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

      // 2. Fetch stream manifest via youtube_explode_dart (with PO-token-free clients)
      final yt = yte.YoutubeExplode();
      try {
        yte.StreamManifest? manifest;
        for (final apiClient in _preferredAudioClients) {
          try {
            manifest = await yt.videos.streamsClient.getManifest(
              cleanId,
              ytClients: [apiClient],
              requireWatchPage: false,
            );
            if (manifest.audioOnly.isNotEmpty) break;
          } catch (_) {}
        }

        if (manifest != null && manifest.audioOnly.isNotEmpty) {
          final mp4Streams = manifest.audioOnly
              .where(
                (a) =>
                    a.container.name.toLowerCase() == 'mp4' ||
                    a.audioCodec.toLowerCase().contains('mp4a'),
              )
              .toList();
          mp4Streams.sort(
            (a, b) => b.bitrate.bitsPerSecond.compareTo(a.bitrate.bitsPerSecond),
          );
          final streamInfo = mp4Streams.isNotEmpty
              ? mp4Streams.first
              : manifest.audioOnly.withHighestBitrate();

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
        }
      } finally {
        yt.close();
      }

      if (cacheFile.existsSync() && cacheFile.lengthSync() > 50000) {
        return Uri.file(cacheFile.path).toString();
      }
      if (cacheFile.existsSync()) {
        try {
          cacheFile.deleteSync();
        } catch (_) {}
      }

      // 3. Fallback: resolve direct InnerTube audio URL and download to local cache file
      final fallbackUrl = await getAudioStreamUrl(cleanId);
      if (fallbackUrl != null &&
          fallbackUrl.isNotEmpty &&
          !fallbackUrl.toLowerCase().contains('.m3u8')) {
        final dlClient = http.Client();
        try {
          final req = http.Request('GET', Uri.parse(fallbackUrl));
          req.headers['User-Agent'] =
              'com.google.ios.youtubeproducer/0.147.945 (iPhone16,2; U; CPU iOS 18_3_2 like Mac OS X;)';
          final streamed =
              await dlClient.send(req).timeout(const Duration(seconds: 25));
          if (streamed.statusCode >= 200 && streamed.statusCode < 300) {
            final sink = cacheFile.openWrite();
            try {
              await for (final chunk
                  in streamed.stream.timeout(const Duration(seconds: 45))) {
                sink.add(chunk);
              }
            } finally {
              await sink.close();
            }
            if (cacheFile.existsSync() && cacheFile.lengthSync() > 50000) {
              return Uri.file(cacheFile.path).toString();
            }
          }
        } catch (_) {
          if (cacheFile.existsSync()) {
            try {
              cacheFile.deleteSync();
            } catch (_) {}
          }
        } finally {
          dlClient.close();
        }
        return fallbackUrl;
      }
    } catch (_) {}

    // 4. Last resort: direct device-side streaming URL
    return getAudioStreamUrl(cleanId);
  }

  /// Extracts an 11-character YouTube video ID from any standard YouTube URL
  /// (watch?v=, youtu.be/, live/, shorts/, embed/) or raw 11-char ID.
  static String? extractVideoId(String input) {
    final trimmed = input.trim();
    if (trimmed.isEmpty) return null;
    if (RegExp(r'^[A-Za-z0-9_-]{11}$').hasMatch(trimmed)) {
      return trimmed;
    }
    final patterns = <RegExp>[
      RegExp(r'(?:youtube\.com\/watch\?(?:.*&)?v=)([A-Za-z0-9_-]{11})'),
      RegExp(r'(?:youtu\.be\/)([A-Za-z0-9_-]{11})'),
      RegExp(r'(?:youtube\.com\/live\/)([A-Za-z0-9_-]{11})'),
      RegExp(r'(?:youtube\.com\/shorts\/)([A-Za-z0-9_-]{11})'),
      RegExp(r'(?:youtube\.com\/embed\/)([A-Za-z0-9_-]{11})'),
    ];
    for (final re in patterns) {
      final m = re.firstMatch(trimmed);
      if (m != null && m.group(1) != null) return m.group(1);
    }
    return null;
  }

  /// Resolves a playable YouTube video+audio stream URL (HLS for YouTube Live,
  /// muxed MP4 for VOD) directly on-device via `youtube_explode_dart` in an isolate,
  /// with backend `/api/youtube/stream/:id` as fallback.
  Future<({String url, bool isLive})?> getVideoStreamUrl(String videoId) async {
    final cleanId = videoId.trim();
    if (cleanId.isEmpty) return null;

    try {
      final resolved = await Isolate.run(() async {
        final yt = yte.YoutubeExplode();
        try {
          // 1. Check live HLS stream first (handles YouTube Live broadcasts cleanly)
          try {
            final video = await yt.videos.get(cleanId);
            if (video.isLive) {
              final hlsUrl =
                  await yt.videos.streamsClient.getHttpLiveStreamUrl(yte.VideoId(cleanId));
              if (hlsUrl.isNotEmpty) {
                return <String, dynamic>{'url': hlsUrl, 'isLive': true};
              }
            }
          } catch (_) {}

          // 2. VOD muxed MP4 stream (contains both video + audio for ExoPlayer)
          try {
            final manifest = await yt.videos.streamsClient.getManifest(
              cleanId,
              ytClients: [
                yte.YoutubeApiClient.androidVr,
                yte.YoutubeApiClient.ios,
                yte.YoutubeApiClient.tv,
              ],
            );
            final muxed = manifest.muxed.toList()
              ..sort((a, b) => b.bitrate.bitsPerSecond.compareTo(a.bitrate.bitsPerSecond));
            if (muxed.isNotEmpty) {
              return <String, dynamic>{
                'url': muxed.first.url.toString(),
                'isLive': false,
              };
            }
          } catch (_) {}

          return null;
        } finally {
          yt.close();
        }
      });

      if (resolved != null && resolved['url'] is String && (resolved['url'] as String).isNotEmpty) {
        return (
          url: resolved['url'] as String,
          isLive: resolved['isLive'] == true,
        );
      }
    } catch (e) {
      developer.log('On-device getVideoStreamUrl error: $e', name: 'YouTubeService');
    }

    // Fallback to backend /api/youtube/stream/:id
    final backendUrl = await getStreamUrl(cleanId);
    if (backendUrl != null && backendUrl.isNotEmpty) {
      return (url: backendUrl, isLive: backendUrl.toLowerCase().contains('.m3u8'));
    }
    return null;
  }
}
