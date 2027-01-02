import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:katsklub_flutter/models/couple.dart';
import 'package:katsklub_flutter/widgets/couple/couple_ring.dart';

void main() {
  testWidgets(
      'profile ring freezes during drag and resumes from the same phase',
      (tester) async {
    final state = CoupleState.fromJson(
      {
        'ring': {'key': 'swan', 'name': 'Royal Swan Ring', 'price': 10000},
        'person': {'id': '101', 'username': 'luna', 'fullName': 'Luna'},
        'couple': {
          'partner': {'id': '102', 'username': 'mika', 'fullName': 'Mika'},
          'since': '2026-12-01T00:00:00Z',
          'ringKey': 'swan',
        },
      },
    );
    await tester.pumpWidget(
      ScreenUtilInit(
          child: MaterialApp(
        home: Scaffold(
          body: ListView(
            children: [
              Center(
                  child: ProfileRingCard(state: state, size: 46, onTap: () {})),
              const SizedBox(height: 1200),
            ],
          ),
        ),
      )),
    );
    await tester.pump(const Duration(milliseconds: 400));
    final animation = tester
        .widgetList<AnimatedBuilder>(find.descendant(
          of: find.byType(ProfileRingCard),
          matching: find.byType(AnimatedBuilder),
        ))
        .map((builder) => builder.listenable)
        .whereType<AnimationController>()
        .firstWhere(
            (ctrl) => ctrl.duration == const Duration(milliseconds: 2800));
    expect(animation.isAnimating, isTrue);
    final gesture = await tester.startGesture(const Offset(200, 400));
    await gesture.moveBy(const Offset(0, -25));
    await tester.pump();
    expect(animation.isAnimating, isFalse);
    final phase = animation.value;
    await tester.pump(const Duration(milliseconds: 750));
    expect(animation.value, phase);
    await gesture.up();
    await tester.pump();
    expect(animation.isAnimating, isTrue);
    expect(animation.value, closeTo(phase, 0.001));
    await tester.pump(const Duration(milliseconds: 100));
    expect(animation.value, greaterThan(phase));
  });
}
