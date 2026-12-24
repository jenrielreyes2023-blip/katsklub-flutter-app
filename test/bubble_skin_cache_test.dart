import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:katsklub_flutter/services/dynamic_bubble_skin_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _parts = ['bubble', 'tl', 'tr', 'bl', 'br'];

/// Counts real downloads. The store around it is the real one, on disk.
class _Downloads extends FileService {
  final List<String> urls = <String>[];
  bool offline = false;

  @override
  Future<FileServiceResponse> get(
    String url, {
    Map<String, String>? headers,
  }) async {
    if (offline) throw const SocketException('offline');
    urls.add(url);
    return HttpGetResponse(
      http.StreamedResponse(
        Stream.value(base64Decode(
          'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
        )),
        200,
        headers: {'content-type': 'image/png'},
      ),
    );
  }
}

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  late _Downloads downloads;
  late BaseCacheManager original;

  Map<String, dynamic> skin(String key) => {
        'id': 1,
        'key': key,
        'name': key,
        'skinType': 'image',
        'bubbleImageUrl': 'https://img.test/$key-bubble.png',
        'topLeftUrl': 'https://img.test/$key-tl.png',
        'topRightUrl': 'https://img.test/$key-tr.png',
        'bottomLeftUrl': 'https://img.test/$key-bl.png',
        'bottomRightUrl': 'https://img.test/$key-br.png',
      };
  Set<String> files(String key) =>
      {for (final p in _parts) 'https://img.test/$key-$p.png'};

  CacheManager openStore() => CacheManager(Config(
        'skins',
        repo: JsonCacheInfoRepository(path: '${dir.path}/info.json'),
        fileService: downloads,
      ));

  /// The app is closed and opened again: memory is gone, the disk stays.
  void restart() {
    DynamicBubbleSkinStore.resetForTest();
    binding.imageCache.clear();
    binding.imageCache.clearLiveImages();
    DynamicBubbleSkinStore.imageStore = openStore();
  }

  http.Client server() => MockClient((_) async {
        if (downloads.offline) throw const SocketException('offline');
        return http.Response(
          jsonEncode({
            'ok': true,
            'skins': [skin('luna'), skin('honey_bear')],
          }),
          200,
        );
      });

  Future<void> until(bool Function() done) async {
    for (var i = 0; i < 150 && !done(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
  }

  bool inMemory(String key) => files(key).every(
        (url) =>
            binding.imageCache
                .statusForKey(DynamicBubbleSkinStore.providerFor(url))
                .keepAlive,
      );

  setUpAll(() {
    dir = Directory.systemTemp.createTempSync('kkskin');
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => dir.path,
    );
    original = DynamicBubbleSkinStore.imageStore;
  });
  setUp(() {
    SharedPreferences.setMockInitialValues({'katsklub_auth_token': 'token'});
    dir = Directory.systemTemp.createTempSync('kkskin');
    downloads = _Downloads();
    restart();
  });
  tearDown(() {
    DynamicBubbleSkinStore.resetForTest();
    DynamicBubbleSkinStore.imageStore = original;
  });

  testWidgets('a used skin is ready after a restart without internet',
      (tester) async {
    await tester.runAsync(() => http.runWithClient(() async {
          await DynamicBubbleSkinStore.keepReady('luna');
          await until(() => inMemory('luna'));
          expect(downloads.urls.toSet(), files('luna'));
          // Let the store finish writing its index.
          await Future<void>.delayed(const Duration(seconds: 4));

          restart();
          downloads
            ..urls.clear()
            ..offline = true;
          expect(inMemory('luna'), isFalse);

          await DynamicBubbleSkinStore.ensureInitialized();
          expect(DynamicBubbleSkinStore.byKey('luna'), isNotNull);
          await until(() => inMemory('luna'));
          expect(inMemory('luna'), isTrue);
          expect(downloads.urls, isEmpty);
        }, server));
  });

  testWidgets('skins nobody uses are not downloaded at start', (tester) async {
    await tester.runAsync(() => http.runWithClient(() async {
          await DynamicBubbleSkinStore.ensureInitialized();
          await until(() => DynamicBubbleSkinStore.byKey('luna') != null);
          await Future<void>.delayed(const Duration(milliseconds: 200));
          expect(downloads.urls, isEmpty);
        }, server));
  });

  testWidgets('a failed download is tried again on the next use',
      (tester) async {
    await tester.runAsync(() => http.runWithClient(() async {
          await DynamicBubbleSkinStore.refresh(force: true);
          downloads.offline = true;
          await DynamicBubbleSkinStore.keepReady('honey_bear');
          await Future<void>.delayed(const Duration(milliseconds: 500));
          expect(inMemory('honey_bear'), isFalse);

          downloads.offline = false;
          await DynamicBubbleSkinStore.keepReady('honey_bear');
          await until(() => inMemory('honey_bear'));
          expect(inMemory('honey_bear'), isTrue);
        }, server));
  });

  test('skins do not share the store of feed photos', () {
    DynamicBubbleSkinStore.imageStore = original;
    final provider = DynamicBubbleSkinStore.providerFor('https://img.test/a');
    expect(provider.cacheManager, same(original));
    expect(original, isNot(isA<DefaultCacheManager>()));
  });
}
