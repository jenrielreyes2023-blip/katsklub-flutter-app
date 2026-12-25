import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:katsklub_flutter/models/remote_theme_config.dart';
import 'package:katsklub_flutter/models/user.dart';
import 'package:katsklub_flutter/providers/theme_provider.dart';
import 'package:katsklub_flutter/widgets/profile/profile_hero_header.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _camera = 'https://example.com/camera.webp';

void main() {
  testWidgets('the cover camera follows a theme change on an open profile',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final themes = ThemeProvider();
    addTearDown(themes.dispose);
    final delegate = ProfileHeroSliverDelegate(
      theme: ThemeData(),
      user: User.fromJson(const {'id': 1, 'username': 'kat', 'fullName': 'Kat'}),
      stories: const [],
      isOwnProfile: true,
      canGoBack: false,
      topPadding: 24,
      pinnedBarHeight: 48,
      coverHeight: 200,
      avatarSize: 90,
      overlap: 45,
      belowCover: 120,
      bottomPad: 8,
      fadeStart: 60,
      fadeEnd: 120,
      onBack: () {},
      onOpenNotifications: () {},
      onShowMenu: () {},
      onTapStory: () {},
      onTapFollowing: () {},
      onTapFollowers: () {},
      onChangeCover: () {},
    );
    await tester.pumpWidget(
      ChangeNotifierProvider<ThemeProvider>.value(
        value: themes,
        child: ScreenUtilInit(
          designSize: const Size(360, 690),
          builder: (_, __) => MaterialApp(
            home: Scaffold(
              body: CustomScrollView(
                slivers: [
                  SliverPersistentHeader(pinned: true, delegate: delegate),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    final themed = find.byWidgetPredicate(
      (w) => w is CachedNetworkImage && w.imageUrl == _camera,
    );
    expect(find.byIcon(Icons.photo_camera_outlined), findsOneWidget);
    expect(themed, findsNothing);

    themes.applyRemoteTheme(
      RemoteThemeConfig.fromJson(const {
        'themeKey': 'christmas',
        'icons': {'camera': _camera},
      }),
    );
    await tester.pump();
    expect(themed, findsOneWidget);
    // Let the presence lookup timer finish
    await tester.pump(const Duration(milliseconds: 200));
  });
}
