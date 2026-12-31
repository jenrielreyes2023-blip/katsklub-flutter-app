import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:katsklub_flutter/models/couple.dart';
import 'package:katsklub_flutter/widgets/couple/ring_design.dart';
import 'package:katsklub_flutter/widgets/couple/ring_detail_dialog.dart';
import 'package:katsklub_flutter/widgets/couple/ring_picture.dart';
import 'package:katsklub_flutter/widgets/couple/ring_effects.dart';
import 'package:katsklub_flutter/widgets/couple/ring_gallery.dart';

void main() {
  Future<void> openGallery(WidgetTester tester, {bool reduced = false}) async {
    await tester.binding.setSurfaceSize(const Size(360, 690));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
          body: Builder(
              builder: (context) => RingGallery(
                    background: Colors.white,
                    onOpen: (design, angle) => showRingDetailDialog(context,
                        ringKey: design.ring.key,
                        name: design.title,
                        initialAngle: angle),
                  ))),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: reduced),
        child: child!,
      ),
    ));
    final context = tester.element(find.byType(RingGallery));
    await tester.runAsync(() async {
      for (final design in RingDesign.values) {
        for (final view in design.views) {
          await precacheImage(view.image, context);
        }
      }
    });
    await tester.pump();
  }

  testWidgets('grid stays static and all ring views animate only in the dialog',
      (tester) async {
    await openGallery(tester);
    expect(find.text('50,000'), findsNWidgets(9));
    expect(RingDesign.values.map((r) => r.ring.story).toSet(), hasLength(9));
    await tester.tap(find.text('Switch angles'));
    await tester.pump();
    expect(find.byType(RingEffects), findsNothing);
    for (final design in RingDesign.values) {
      expect(find.image(design.views[1].image), findsOneWidget);
      await tester.tap(find.text(design.title));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      final ring = CoupleRing.byKey(design.ring.key);
      expect(ring.price, 50000);
      expect(ring.charmPts, 10999);
      expect(ring.protectionPts, 10999);
      expect(CoupleRingArt.of(ring.key).ringImage, design.views.first.image);
      expect(find.text(ring.story), findsOneWidget);
      expect(find.text(ring.effect), findsOneWidget);
      for (int i = 0; i < design.views.length; i++) {
        final effect = tester.widget<RingEffects>(find.byType(RingEffects));
        expect(effect.design, design);
        expect(effect.angle, (i + 1) % design.views.length);
        expect(
            find.descendant(
                of: find.byType(RingEffects),
                matching: find.byType(CustomPaint)),
            findsOneWidget);
        await tester.pump(const Duration(milliseconds: 450));
        expect(tester.takeException(), isNull);
        await tester.tap(find.byTooltip('Next angle'));
        await tester.pump();
      }
      await tester.tap(find.byType(CloseButton));
      await tester.pumpAndSettle();
      expect(find.byType(RingEffects), findsNothing);
    }
  });

  testWidgets(
      'reduced motion still allows viewing all four Eclipse Rose angles',
      (tester) async {
    await openGallery(tester, reduced: true);
    await tester.tap(find.text('Eclipse Rose'));
    await tester.pumpAndSettle();
    expect(find.byType(RingEffects), findsNothing);
    await tester.drag(
        find
            .descendant(
                of: find.byType(Dialog), matching: find.byType(AspectRatio))
            .first,
        const Offset(120, 0));

    await tester.pumpAndSettle();
    expect(find.image(RingDesign.rose.views.last.image), findsNWidgets(2));
  });
}
