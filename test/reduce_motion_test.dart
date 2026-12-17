import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:katsklub_flutter/utils/motion_prefs.dart';
import 'package:katsklub_flutter/utils/shimmer_clock.dart';
import 'package:katsklub_flutter/widgets/gold_shimmer_text.dart';
import 'package:katsklub_flutter/widgets/marquee_text.dart';
import 'package:katsklub_flutter/widgets/profile_effect_widget.dart';
import 'package:katsklub_flutter/widgets/rainbow_shimmer_text.dart';

void main() {
  testWidgets('shouldReduceMotion reflects MediaQuery reduceMotion and disableAnimations',
      (tester) async {
    bool? observed;

    Widget buildHarness({
      bool reduceMotion = false,
      bool disableAnimations = false,
    }) {
      return MediaQuery(
        data: MediaQueryData(
          reduceMotion: reduceMotion,
          disableAnimations: disableAnimations,
        ),
        child: Builder(
          builder: (context) {
            observed = shouldReduceMotion(context);
            return const SizedBox.shrink();
          },
        ),
      );
    }

    await tester.pumpWidget(buildHarness());
    expect(observed, isFalse);

    await tester.pumpWidget(buildHarness(reduceMotion: true));
    expect(observed, isTrue);

    await tester.pumpWidget(buildHarness(disableAnimations: true));
    expect(observed, isTrue);
  });

  testWidgets('Shimmer, marquee, and profile effect widgets respect reduceMotion',
      (tester) async {
    await tester.pumpWidget(
      const MediaQuery(
        data: MediaQueryData(reduceMotion: true),
        child: MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                GoldShimmerText(
                  text: 'Gold User',
                  style: TextStyle(fontSize: 16),
                ),
                RainbowShimmerText(
                  text: 'Rainbow User',
                  style: TextStyle(fontSize: 16),
                ),
                MarqueeText(
                  text: 'A very long song title that would normally scroll continuously',
                  style: TextStyle(fontSize: 14),
                  maxWidth: 80,
                ),
                ProfileEffectWidget(
                  effect: 'sakura_dreams',
                  height: 200,
                ),
              ],
            ),
          ),
        ),
      ),
    );

    // Pump a single frame; if any infinite AnimationController were still repeating,
    // pumpAndSettle would time out.
    await tester.pumpAndSettle();

    expect(find.text('Gold User'), findsOneWidget);
    expect(find.text('Rainbow User'), findsOneWidget);
    expect(
      find.text('A very long song title that would normally scroll continuously'),
      findsOneWidget,
    );
    expect(find.byType(Image), findsNothing);
    expect(SharedShimmerClock.gold.refCount, 0);
    expect(SharedShimmerClock.gold.isTicking, isFalse);
    expect(SharedShimmerClock.rainbow.refCount, 0);
    expect(SharedShimmerClock.rainbow.isTicking, isFalse);
  });

  testWidgets('Gold and rainbow shimmer texts share ref-counted clocks cleanly',
      (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              GoldShimmerText(text: 'Gold 1', style: TextStyle(fontSize: 16)),
              GoldShimmerText(text: 'Gold 2', style: TextStyle(fontSize: 16)),
              RainbowShimmerText(
                text: 'Rainbow 1',
                style: TextStyle(fontSize: 16),
              ),
            ],
          ),
        ),
      ),
    );

    expect(SharedShimmerClock.gold.refCount, 2);
    expect(SharedShimmerClock.gold.isTicking, isTrue);
    expect(SharedShimmerClock.rainbow.refCount, 1);
    expect(SharedShimmerClock.rainbow.isTicking, isTrue);

    // Unmount everything — both shared clocks must stop cleanly (refCount == 0).
    await tester.pumpWidget(const SizedBox.shrink());
    expect(SharedShimmerClock.gold.refCount, 0);
    expect(SharedShimmerClock.gold.isTicking, isFalse);
    expect(SharedShimmerClock.rainbow.refCount, 0);
    expect(SharedShimmerClock.rainbow.isTicking, isFalse);
  });
}
