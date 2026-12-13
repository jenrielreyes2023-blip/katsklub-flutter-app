import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart' as yte;
import '../config/api_config.dart';
import '../models/voice_room_music_track.dart';
import 'auth_service.dart';

class VoiceRoomCustomPlaylist {
  final String id;
  final String name;
  final List<VoiceRoomMusicTrack> tracks;

  const VoiceRoomCustomPlaylist({
    required this.id,
    required this.name,
    required this.tracks,
  });

  factory VoiceRoomCustomPlaylist.fromJson(Map<String, dynamic> json) {
    final rawTracks = json['tracks'];
    final tracks = rawTracks is List
        ? rawTracks
            .whereType<Map>()
            .map((m) => VoiceRoomMusicTrack.fromJson(Map<String, dynamic>.from(m)))
            .toList()
        : <VoiceRoomMusicTrack>[];
    return VoiceRoomCustomPlaylist(
      id: (json['id'] ?? '').toString(),
      name: (json['name'] ?? 'Playlist').toString(),
      tracks: tracks,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'tracks': tracks.map((t) => t.toJson()).toList(),
      };
}

class VoiceRoomMusicResult {
  final List<String> genres;
  final List<VoiceRoomMusicTrack> tracks;

  const VoiceRoomMusicResult({
    required this.genres,
    required this.tracks,
  });
}

class VoiceRoomMusicService {
  factory VoiceRoomMusicService() => _instance;
  VoiceRoomMusicService._internal();
  static final VoiceRoomMusicService _instance = VoiceRoomMusicService._internal();

  static const String _favKey = 'voice_room_fav_tracks_v1';

  List<VoiceRoomMusicTrack>? _cachedTracks;
  List<String>? _cachedGenres;
  final Set<String> _cosCacheAttemptedIds = {};

  bool get hasCachedTracks => _cachedTracks != null && _cachedTracks!.isNotEmpty;
  VoiceRoomMusicResult? get cachedResult => _cachedTracks != null
      ? VoiceRoomMusicResult(
          genres: _cachedGenres ?? ['All'],
          tracks: _cachedTracks!,
        )
      : null;

  Future<VoiceRoomMusicResult> getTracks({
    String? query,
    String? genre,
    bool forceRefresh = false,
  }) async {
    if (!forceRefresh && _cachedTracks != null && (query == null || query.isEmpty) && (genre == null || genre == 'All')) {
      return VoiceRoomMusicResult(
        genres: _cachedGenres ?? ['All'],
        tracks: _cachedTracks!,
      );
    }

    try {
      final queryParams = <String, String>{};
      if (query != null && query.trim().isNotEmpty) {
        queryParams['q'] = query.trim();
      }
      if (genre != null && genre != 'All') {
        queryParams['genre'] = genre;
      }
      if (forceRefresh) {
        queryParams['refresh'] = 'true';
      }

      final uri = Uri.parse('${ApiConfig.baseUrl}${ApiConfig.voiceRoomMusicTracksPath}').replace(
        queryParameters: queryParams.isNotEmpty ? queryParams : null,
      );

      final response = await http.get(
        uri,
        headers: {
          'Accept': 'application/json',
        },
      ).timeout(const Duration(seconds: 10));

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        if (data is Map<String, dynamic> && data['success'] == true) {
          final rawGenres = data['genres'];
          final genres = rawGenres is List ? rawGenres.map((g) => g.toString()).toList() : <String>['All'];

          final rawTracks = data['tracks'];
          final tracks = rawTracks is List
              ? rawTracks
                  .whereType<Map<String, dynamic>>()
                  .map(VoiceRoomMusicTrack.fromJson)
                  .toList()
              : <VoiceRoomMusicTrack>[];

          // If user searched or backend returned very few tracks, supplement with client-side youtube_explode_dart
          if (tracks.length < 5 && (query != null && query.trim().isNotEmpty)) {
            final ytFallback = await _searchYoutubeExplode(
              query.trim(),
              genre: (genre != null && genre != 'All') ? genre : 'General',
            );
            final existingIds = tracks.map((t) => t.id).toSet();
            for (final t in ytFallback) {
              if (!existingIds.contains(t.id)) {
                tracks.add(t);
                existingIds.add(t.id);
              }
            }
          }

          if ((query == null || query.isEmpty) && (genre == null || genre == 'All')) {
            _cachedTracks = tracks;
            _cachedGenres = genres;
          }

          return VoiceRoomMusicResult(genres: genres, tracks: tracks);
        }
      }
    } catch (e) {
      debugPrint('[VoiceRoomMusicService] getTracks error: $e');
    }

    // Full client-side youtube_explode_dart fallback when backend is unreachable or returned empty
    final fallbackQuery = (query != null && query.trim().isNotEmpty)
        ? query.trim()
        : (genre != null && genre != 'All' ? '$genre music hits' : 'OPM hits music');
    final ytTracks = await _searchYoutubeExplode(
      fallbackQuery,
      genre: (genre != null && genre != 'All') ? genre : 'General',
    );
    if (ytTracks.isNotEmpty) {
      return VoiceRoomMusicResult(
        genres: _cachedGenres ?? ['All', 'OPM', 'Lofi', 'Pop', 'K-pop', 'Anime', 'R&B', 'Acoustic', 'Hip-hop', 'Edm'],
        tracks: ytTracks,
      );
    }

    return VoiceRoomMusicResult(
      genres: _cachedGenres ?? ['All'],
      tracks: _cachedTracks ?? [],
    );
  }

  /// Searches YouTube directly on-device via `youtube_explode_dart` in a background isolate.
  Future<List<VoiceRoomMusicTrack>> _searchYoutubeExplode(
    String query, {
    String genre = 'General',
    int limit = 15,
  }) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return const [];
    try {
      final rawItems = await Isolate.run(() async {
        final yt = yte.YoutubeExplode();
        try {
          final results = await yt.search.search(trimmed);
          final items = <Map<String, dynamic>>[];
          for (final v in results.take(limit)) {
            if (v.isLive) continue;
            final d = v.duration;
            final secs = d?.inSeconds ?? 0;
            final durationStr = d != null
                ? '${d.inMinutes}:${(d.inSeconds % 60).toString().padLeft(2, '0')}'
                : '3:00';
            final thumb = v.thumbnails.highResUrl.isNotEmpty
                ? v.thumbnails.highResUrl
                : (v.thumbnails.standardResUrl.isNotEmpty
                    ? v.thumbnails.standardResUrl
                    : v.thumbnails.lowResUrl);
            items.add({
              'id': 'yt_${v.id.value}',
              'title': v.title,
              'artist': v.author.isNotEmpty ? v.author : 'YouTube',
              'genre': genre,
              'artworkUrl': thumb,
              'duration': durationStr,
              'durationSeconds': secs,
              'streamUrl': 'youtube:${v.id.value}',
            });
          }
          return items;
        } catch (_) {
          return const <Map<String, dynamic>>[];
        } finally {
          yt.close();
        }
      }).timeout(
        const Duration(seconds: 8),
        onTimeout: () => const <Map<String, dynamic>>[],
      );
      return rawItems.map(VoiceRoomMusicTrack.fromJson).toList();
    } catch (e) {
      debugPrint('[VoiceRoomMusicService] _searchYoutubeExplode error: $e');
      return const [];
    }
  }

  /// Get list of saved favorite tracks from local storage
  Future<List<VoiceRoomMusicTrack>> getFavoriteTracks() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final list = prefs.getStringList(_favKey) ?? [];
      return list.map((item) {
        try {
          return VoiceRoomMusicTrack.fromJson(jsonDecode(item));
        } catch (_) {
          return null;
        }
      }).whereType<VoiceRoomMusicTrack>().toList();
    } catch (e) {
      debugPrint('[VoiceRoomMusicService] getFavoriteTracks error: $e');
      return [];
    }
  }

  /// Get set of favorite track IDs for fast O(1) lookup
  Future<Set<String>> getFavoriteTrackIds() async {
    try {
      final tracks = await getFavoriteTracks();
      return tracks.map((t) => t.id).toSet();
    } catch (_) {
      return {};
    }
  }

  /// Toggle favorite status of a track. Returns true if now favorited, false if removed.
  Future<bool> toggleFavorite(VoiceRoomMusicTrack track) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final list = prefs.getStringList(_favKey) ?? [];

      final existingIndex = list.indexWhere((item) {
        try {
          final map = jsonDecode(item);
          return map['id'].toString() == track.id;
        } catch (_) {
          return false;
        }
      });

      bool isNowFav;
      if (existingIndex >= 0) {
        list.removeAt(existingIndex);
        isNowFav = false;
      } else {
        list.insert(0, jsonEncode(track.toJson()));
        isNowFav = true;
      }

      await prefs.setStringList(_favKey, list);
      return isNowFav;
    } catch (e) {
      debugPrint('[VoiceRoomMusicService] toggleFavorite error: $e');
      return false;
    }
  }

  static const String _recentKey = 'voice_room_recent_tracks_v1';

  /// Get list of recently queued/played tracks from local storage
  Future<List<VoiceRoomMusicTrack>> getRecentTracks() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final list = prefs.getStringList(_recentKey) ?? [];
      return list.map((item) {
        try {
          return VoiceRoomMusicTrack.fromJson(jsonDecode(item));
        } catch (_) {
          return null;
        }
      }).whereType<VoiceRoomMusicTrack>().toList();
    } catch (e) {
      debugPrint('[VoiceRoomMusicService] getRecentTracks error: $e');
      return [];
    }
  }

  /// Add track to recent list (keeps top 25 deduplicated)
  Future<void> addRecentTrack(VoiceRoomMusicTrack track) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final list = prefs.getStringList(_recentKey) ?? [];
      list.removeWhere((item) {
        try {
          final map = jsonDecode(item);
          return map['id']?.toString() == track.id;
        } catch (_) {
          return false;
        }
      });
      list.insert(0, jsonEncode(track.toJson()));
      if (list.length > 25) {
        list.removeRange(25, list.length);
      }
      await prefs.setStringList(_recentKey, list);
    } catch (e) {
      debugPrint('[VoiceRoomMusicService] addRecentTrack error: $e');
    }
  }

  static const String _playlistsKey = 'voice_room_custom_playlists_v1';

  Future<List<VoiceRoomCustomPlaylist>> getCustomPlaylists() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_playlistsKey);
      if (raw == null || raw.isEmpty) return [];
      final decoded = jsonDecode(raw);
      if (decoded is! List) return [];
      return decoded
          .whereType<Map>()
          .map((m) => VoiceRoomCustomPlaylist.fromJson(Map<String, dynamic>.from(m)))
          .toList();
    } catch (e) {
      debugPrint('[VoiceRoomMusicService] getCustomPlaylists error: $e');
      return [];
    }
  }

  Future<void> _saveCustomPlaylists(List<VoiceRoomCustomPlaylist> playlists) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _playlistsKey,
        jsonEncode(playlists.map((p) => p.toJson()).toList()),
      );
    } catch (e) {
      debugPrint('[VoiceRoomMusicService] _saveCustomPlaylists error: $e');
    }
  }

  Future<VoiceRoomCustomPlaylist> createCustomPlaylist(String name) async {
    final trimmed = name.trim();
    final playlists = await getCustomPlaylists();
    final created = VoiceRoomCustomPlaylist(
      id: 'pl_${DateTime.now().millisecondsSinceEpoch}',
      name: trimmed.isEmpty ? 'My Playlist' : trimmed,
      tracks: const [],
    );
    playlists.add(created);
    await _saveCustomPlaylists(playlists);
    return created;
  }

  Future<void> deleteCustomPlaylist(String playlistId) async {
    final playlists = await getCustomPlaylists();
    playlists.removeWhere((p) => p.id == playlistId);
    await _saveCustomPlaylists(playlists);
  }

  Future<bool> addTrackToCustomPlaylist(String playlistId, VoiceRoomMusicTrack track) async {
    final playlists = await getCustomPlaylists();
    final idx = playlists.indexWhere((p) => p.id == playlistId);
    if (idx == -1) return false;
    final pl = playlists[idx];
    if (pl.tracks.any((t) => t.id == track.id)) return false;
    playlists[idx] = VoiceRoomCustomPlaylist(
      id: pl.id,
      name: pl.name,
      tracks: [track, ...pl.tracks],
    );
    await _saveCustomPlaylists(playlists);
    return true;
  }

  Future<void> removeTrackFromCustomPlaylist(String playlistId, String trackId) async {
    final playlists = await getCustomPlaylists();
    final idx = playlists.indexWhere((p) => p.id == playlistId);
    if (idx == -1) return;
    final pl = playlists[idx];
    playlists[idx] = VoiceRoomCustomPlaylist(
      id: pl.id,
      name: pl.name,
      tracks: pl.tracks.where((t) => t.id != trackId).toList(),
    );
    await _saveCustomPlaylists(playlists);
  }

  /// Returns Top 20 Shared / Trending Tracks played across Voice Rooms
  Future<List<VoiceRoomMusicTrack>> getTrendingTracks({bool forceRefresh = false}) async {
    final res = await getTracks(forceRefresh: forceRefresh);
    if (res.tracks.isEmpty) return [];
    return res.tracks.take(20).toList();
  }

  /// Background auto-cache: uploads a locally downloaded YouTube audio file
  /// (or downloads a direct YouTube audio stream, capped at 25MB) directly to
  /// Tencent COS via a backend presigned PUT URL so subsequent plays across all
  /// users stream straight from Tencent COS.
  Future<void> cacheYoutubeTrackToCosInBackground({
    required String videoId,
    required String directAudioUrl,
    required VoiceRoomMusicTrack track,
  }) async {
    final cleanId = videoId.trim();
    final cleanUrl = directAudioUrl.trim();
    if (cleanId.isEmpty || cleanUrl.isEmpty) return;
    if (cleanUrl.toLowerCase().contains('.m3u8')) return;
    if (_cosCacheAttemptedIds.contains(cleanId)) return;
    _cosCacheAttemptedIds.add(cleanId);

    try {
      final token = await AuthService().getToken();
      if (token == null || token.isEmpty) {
        _cosCacheAttemptedIds.remove(cleanId);
        return;
      }

      final isLocalFile = cleanUrl.startsWith('file://') || cleanUrl.startsWith('/');
      final localPath = cleanUrl.startsWith('file://')
          ? Uri.parse(cleanUrl).toFilePath()
          : cleanUrl;

      final lowerUrl = cleanUrl.toLowerCase();
      final mimeType = (lowerUrl.contains('audio%2fwebm') ||
              lowerUrl.contains('audio/webm') ||
              lowerUrl.contains('.webm'))
          ? 'audio/webm'
          : 'audio/mp4';

      // 1. Ask backend for a presigned Tencent COS PUT URL
      final presignRes = await http
          .post(
            Uri.parse('${ApiConfig.baseUrl}/api/voice-rooms/music/cos-upload-url'),
            headers: {
              'Authorization': 'Bearer $token',
              'Content-Type': 'application/json',
              'Accept': 'application/json',
            },
            body: jsonEncode({
              'videoId': cleanId,
              'title': track.title,
              'artist': track.artist,
              'genre': track.genre,
              'mimeType': mimeType,
            }),
          )
          .timeout(const Duration(seconds: 12));

      if (presignRes.statusCode != 200) return;
      final presignData = jsonDecode(presignRes.body);
      if (presignData is! Map<String, dynamic> || presignData['success'] != true) {
        return;
      }
      if (presignData['alreadyCached'] == true) {
        debugPrint('[VoiceRoomMusicService] COS already has $cleanId, skipping upload');
        return;
      }

      final uploadUrl = presignData['uploadUrl']?.toString() ?? '';
      final objectKey = presignData['objectKey']?.toString() ?? '';
      final contentType = presignData['contentType']?.toString() ?? mimeType;
      if (uploadUrl.isEmpty || objectKey.isEmpty) return;

      // 2. Read local file (or download remote audio) & PUT straight to Tencent COS in a worker isolate
      final uploaded = await Isolate.run(() async {
        const maxBytes = 25 * 1024 * 1024;
        const minBytes = 10 * 1024;
        final client = http.Client();
        try {
          Uint8List bytes;
          if (isLocalFile) {
            final f = File(localPath);
            if (!f.existsSync()) return false;
            final len = f.lengthSync();
            if (len < minBytes || len > maxBytes) return false;
            bytes = await f.readAsBytes();
          } else {
            final req = http.Request('GET', Uri.parse(cleanUrl));
            req.headers['User-Agent'] =
                'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36';
            final streamed = await client.send(req).timeout(const Duration(seconds: 45));
            if (streamed.statusCode < 200 || streamed.statusCode >= 300) {
              return false;
            }
            final contentLen = streamed.contentLength ?? 0;
            if (contentLen > maxBytes) return false;

            final builder = BytesBuilder(copy: false);
            int total = 0;
            await for (final chunk in streamed.stream.timeout(const Duration(seconds: 60))) {
              total += chunk.length;
              if (total > maxBytes) return false;
              builder.add(chunk);
            }
            if (total < minBytes) return false;
            bytes = builder.takeBytes();
          }

          final putRes = await client
              .put(
                Uri.parse(uploadUrl),
                headers: {
                  'Content-Type': contentType,
                  'Content-Length': bytes.length.toString(),
                },
                body: bytes,
              )
              .timeout(const Duration(seconds: 90));
          return putRes.statusCode >= 200 && putRes.statusCode < 300;
        } catch (_) {
          return false;
        } finally {
          client.close();
        }
      });

      if (!uploaded) {
        debugPrint('[VoiceRoomMusicService] COS background upload failed for $cleanId');
        _cosCacheAttemptedIds.remove(cleanId);
        return;
      }

      // 3. Notify backend so COS index refreshes immediately
      await http
          .post(
            Uri.parse('${ApiConfig.baseUrl}/api/voice-rooms/music/cos-upload-complete'),
            headers: {
              'Authorization': 'Bearer $token',
              'Content-Type': 'application/json',
              'Accept': 'application/json',
            },
            body: jsonEncode({
              'videoId': cleanId,
              'objectKey': objectKey,
            }),
          )
          .timeout(const Duration(seconds: 10));

      _cachedTracks = null; // refresh picker list on next open so COS URL is used
      debugPrint('[VoiceRoomMusicService] ✅ Cached $cleanId to Tencent COS: $objectKey');
    } catch (e) {
      debugPrint('[VoiceRoomMusicService] cacheYoutubeTrackToCosInBackground error: $e');
      _cosCacheAttemptedIds.remove(cleanId);
    }
  }
}
