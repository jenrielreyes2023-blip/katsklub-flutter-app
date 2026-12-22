import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_svga/flutter_svga.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:katsklub_flutter/widgets/profile/profile_achievements.dart';
import 'package:visibility_detector/visibility_detector.dart';

Widget _badges({bool reduceMotion = false}) => ScreenUtilInit(
      designSize: const Size(360, 690),
      child: MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(disableAnimations: reduceMotion),
          child: const Center(
            child: ProfileAchievementPillGroup(achievementKeys: ['badge_snow']),
          ),
        ),
      ),
    );

void main() {
  testWidgets('SVGA badge is decoded once and respects reduced motion',
      (tester) async {
    VisibilityDetectorController.instance.updateInterval = Duration.zero;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => '/tmp',
    );

    await tester.pumpWidget(_badges());
    for (var i = 0; i < 60 && find.byType(SVGAImage).evaluate().isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(find.byType(SVGAImage), findsOneWidget);
    expect(tester.binding.transientCallbackCount, greaterThan(0));

    // Remounting needs no async load: the badge is there on the first frame,
    // and with reduced motion nothing keeps ticking.
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(_badges(reduceMotion: true));
    expect(find.byType(SVGAImage), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
    expect(tester.binding.transientCallbackCount, 0);

    await tester.pumpWidget(const SizedBox());
    // Let the cache manager's 10s cleanup timer run out.
    await tester.pump(const Duration(seconds: 11));
  });
}
