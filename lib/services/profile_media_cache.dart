import 'dart:async';
import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';

/// Phone storage for what decorates a profile: avatar frames, nameplates,
/// effects, achievement pills and live covers.
///
/// The default store keeps 200 files for the whole app, so feed photos pushed
/// these out and they were downloaded again on the next visit.
class ProfileMediaCache {
  ProfileMediaCache._();

  static BaseCacheManager store = CacheManager(
    Config(
      'katsklub_profile_media',
      stalePeriod: const Duration(days: 90),
      maxNrOfCacheObjects: 150,
    ),
  );

  static CachedNetworkImageProvider image(String url) =>
      CachedNetworkImageProvider(url, cacheManager: store);

  /// The saved copy when there is one, also without internet. The library's
  /// own lookup asks the server first once a file is a week old; here that
  /// check runs behind the picture that is already showing.
  static Future<File> file(String url) async {
    final saved = await store.getFileFromCache(url);
    if (saved == null || !await saved.file.exists()) {
      return store.getSingleFile(url);
    }
    if (saved.validTill.isBefore(DateTime.now())) {
      unawaited(store.downloadFile(url).then((_) {}, onError: (_) {}));
    }
    return saved.file;
  }

  /// The saved copy of a live cover, or null when it is not on the phone yet.
  static Future<File?> savedVideo(String url) async {
    if (kIsWeb) return null;
    try {
      final saved = await store.getFileFromCache(url);
      if (saved != null && await saved.file.exists()) return saved.file;
    } catch (_) {}
    return null;
  }

  /// Saves a live cover for the next visit.
  static Future<void> saveVideo(String url) async {
    if (kIsWeb) return;
    try {
      await store.getSingleFile(url);
    } catch (_) {}
  }

  static Future<void> forget(String url) async {
    try {
      await store.removeFile(url);
    } catch (_) {}
  }
}
