import 'dart:async';
import 'dart:convert';
import 'dart:ui' as ui;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:katsklub_flutter/config/api_config.dart';
import 'package:katsklub_flutter/models/user.dart';
import 'package:katsklub_flutter/providers/theme_provider.dart';
import 'package:katsklub_flutter/screens/profile_screen.dart';
import 'package:katsklub_flutter/screens/visitors_screen.dart';
import 'package:katsklub_flutter/services/auth_service.dart';
import 'package:katsklub_flutter/widgets/featured_photos_section.dart';
import 'package:katsklub_flutter/widgets/profile/profile_visitors_preview.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:visibility_detector/visibility_detector.dart';

const _alice = {'id': '1', 'username': 'alice', 'fullName': 'Alice'};

Map<String, dynamic> _visitor(String name) =>
    {'username': name, 'avatarUrl': '', 'visitedAt': '2026-12-25T01:00:00Z'};

class _Api {
  Completer<void>? holdVisitors;
  bool visitorsFail = false;
  int newCount = 2;
  final List<Uri> requests = [];

  late final client = MockClient((request) async {
    requests.add(request.url);
    final path = request.url.path;
    if (path.endsWith('/api/me/visitors/preview')) {
      final count = newCount;
      await holdVisitors?.future;
      if (visitorsFail) return http.Response('{}', 500);
      return http.Response(
        jsonEncode({
          'ok': true,
          'visitors': [_visitor('ben'), _visitor('cat'), _visitor('dan')],
          'newCount': count,
        }),
        200,
      );
    }
    if (path.endsWith('/api/me/visitors')) {
      return http.Response(jsonEncode({'ok': true, 'visitors': []}), 200);
    }
    if (path.endsWith('/api/users/alice')) {
      return http.Response(
        jsonEncode({
          'user': {..._alice, 'fullName': 'Alice Fresh'},
        }),
        200,
      );
    }
    return http.Response('{}', 404);
  });

  int count(String suffix) =>
      requests.where((uri) => uri.path.endsWith(suffix)).length;
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Widget _app(Widget home) => ChangeNotifierProvider<ThemeProvider>(
      create: (_) => ThemeProvider(),
      child: ScreenUtilInit(
        designSize: const Size(360, 690),
        child: MaterialApp(home: home),
      ),
    );

Future<void> _pumpProfile(
  WidgetTester tester, {
  Map<String, dynamic> fields = const {},
}) async {
  tester.view.physicalSize = const Size(360, 780);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    _app(ProfileScreen(
      user: User.fromJson({..._alice, ...fields}),
      refreshToken: 0,
    )),
  );
  await _settle(tester);
}

void main() {
  // The real font and a phone-sized screen, so the row is checked for overflow.
  setUpAll(() async {
    final loader = FontLoader('SF Pro Rounded');
    for (final path in const [
      'assets/fonts/SFProRounded/SFProRounded-Light.ttf',
      'assets/fonts/SFProRounded/SFProRounded-Regular.ttf',
      'assets/fonts/SFProRounded/SFProRounded-Medium.ttf',
      'assets/fonts/SFProRounded/SFProRounded-Bold.ttf',
      'assets/fonts/SFProRounded/SFProRounded-Black.ttf',
    ]) {
      loader.addFont(rootBundle.load(path));
    }
    await loader.load();
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({'katsklub_auth_token': 'token'});
    VisibilityDetectorController.instance.updateInterval = Duration.zero;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => '/tmp',
    );
    await AuthService().saveCurrentUser(User.fromJson(_alice));
  });

  testWidgets('the profile does not wait for visitors, and they redraw alone',
      (tester) async {
    final api = _Api()..holdVisitors = Completer<void>();
    await http.runWithClient(() async {
      await _pumpProfile(tester);
      expect(find.text('Alice Fresh'), findsWidgets);
      expect(find.text('Visitors'), findsNothing);

      final before = tester
          .widget<FeaturedPhotosSection>(find.byType(FeaturedPhotosSection));
      api.holdVisitors!.complete();
      await _settle(tester);

      expect(find.text('Visitors'), findsOneWidget);
      expect(find.text('+2'), findsOneWidget);
      expect(
        tester
            .widget<FeaturedPhotosSection>(find.byType(FeaturedPhotosSection)),
        same(before),
        reason: 'the profile was rebuilt for the visitors',
      );
      expect(api.count('/api/me/visitors'), 0);

      final saved = await AuthService().getSavedUser();
      expect(saved!.fullName, 'Alice Fresh');
      expect(saved.recentVisitors.map((v) => v.username), ['ben', 'cat', 'dan']);
      expect(saved.newVisitorsCount, 2);
    }, () => api.client);
  });

  testWidgets('saved visitors stay when loading fails', (tester) async {
    final api = _Api()..visitorsFail = true;
    await http.runWithClient(() async {
      await _pumpProfile(
        tester,
        fields: {
          'recentVisitors': [_visitor('eve')],
        },
      );
      expect(find.text('Visitors'), findsOneWidget);
      expect(find.text('E'), findsOneWidget);
    }, () => api.client);
  });

  testWidgets('opening the list clears the badge, also for a late answer',
      (tester) async {
    final api = _Api()..holdVisitors = Completer<void>();
    await http.runWithClient(() async {
      await _pumpProfile(
        tester,
        fields: {
          'recentVisitors': [_visitor('eve')],
          'newVisitorsCount': 4,
        },
      );
      expect(find.text('+4'), findsOneWidget);

      await tester.ensureVisible(find.text('Visitors'));
      await tester.tap(find.text('Visitors'));
      await _settle(tester);
      expect(find.byType(VisitorsScreen), findsOneWidget);

      api.newCount = 0;
      api.holdVisitors!.complete();
      await _settle(tester);
      Navigator.of(tester.element(find.byType(VisitorsScreen))).pop();
      await _settle(tester);

      expect(find.byType(VisitorsScreen), findsNothing);
      expect(find.textContaining('+'), findsNothing);
      expect(find.text('B'), findsOneWidget);
      expect(api.count('/api/users/alice'), 1);
      final last = api.requests.lastWhere(
        (uri) => uri.path.endsWith('/visitors/preview'),
      );
      expect(DateTime.parse(last.queryParameters['since']!).isUtc, isTrue);
    }, () => api.client);
  });

  testWidgets('an animated visitor avatar shows its first frame and stops',
      (tester) async {
    final preview = ValueNotifier(
      VisitorsPreview(
        visitors: [
          ProfileVisitorInfo(
            username: 'ben',
            avatarUrl: 'https://example.test/a.gif',
          ),
        ],
      ),
    );
    // Put a stream we control where the avatar will look for its image, so the
    // test never reaches the real image cache or the network.
    final frames = _Frames();
    final key = await ResizeImage(
      CachedNetworkImageProvider(
        ApiConfig.assetUrl('https://example.test/a.gif'),
      ),
      width: 60,
    ).obtainKey(ImageConfiguration.empty);
    PaintingBinding.instance.imageCache.putIfAbsent(key, () => frames);

    await tester.pumpWidget(
      _app(Scaffold(
        body: ProfileVisitorsPreview(preview: preview, onTap: () {}),
      )),
    );
    await tester.pump();

    final first = await tester.runAsync(() => createTestImage(width: 2));
    final second = await tester.runAsync(() => createTestImage(width: 3));
    frames.show(first!);
    await tester.pump();
    expect(tester.widget<RawImage>(find.byType(RawImage)).image!.width, 2);

    frames.show(second!);
    await tester.pump();
    expect(tester.widget<RawImage>(find.byType(RawImage)).image!.width, 2);
    expect(tester.binding.hasScheduledFrame, isFalse);
  });
}

class _Frames extends ImageStreamCompleter {
  void show(ui.Image image) => setImage(ImageInfo(image: image));
}
