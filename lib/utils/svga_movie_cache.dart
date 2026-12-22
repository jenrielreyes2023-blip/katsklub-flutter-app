import 'package:flutter_svga/flutter_svga.dart';

/// Bounded reference-counted LRU in-memory cache for parsed SVGA animation entities.
/// Prevents redundant zip decompression/protobuf parsing while bounding GPU texture memory.
class SvgaMovieCache {
  static const int _maxEntries = 8;
  static final Map<String, MovieEntity> _cache = {};
  static final Map<String, int> _refCounts = {};
  static final Map<String, Future<MovieEntity?>> inFlight = {};

  static MovieEntity? get(String path) {
    final entity = _cache.remove(path);
    if (entity != null) {
      _cache[path] = entity; // mark most-recently-used
    }
    return entity;
  }

  static void acquire(String path) {
    _refCounts[path] = (_refCounts[path] ?? 0) + 1;
  }

  static void release(String path) {
    final count = (_refCounts[path] ?? 0) - 1;
    if (count <= 0) {
      _refCounts.remove(path);
      _evictIfNeeded();
    } else {
      _refCounts[path] = count;
    }
  }

  static void put(String path, MovieEntity entity) {
    // Keep autorelease = false so individual controller disposal does not free shared textures.
    entity.autorelease = false;
    final previous = _cache.remove(path);
    if (previous != null && !identical(previous, entity) && (_refCounts[path] ?? 0) <= 0) {
      try {
        previous.dispose();
      } catch (_) {}
    }
    _cache[path] = entity;
    _evictIfNeeded();
  }

  static void _evictIfNeeded() {
    if (_cache.length <= _maxEntries) return;
    final keys = _cache.keys.toList(growable: false);
    for (final key in keys) {
      if (_cache.length <= _maxEntries) break;
      if ((_refCounts[key] ?? 0) > 0) continue;
      final evicted = _cache.remove(key);
      if (evicted != null) {
        try {
          evicted.dispose();
        } catch (_) {}
      }
    }
  }
}
