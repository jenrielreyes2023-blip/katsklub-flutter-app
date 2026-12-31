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
                    onOpen: (design) => showRingDetailDialog(context,
                        ringKey: design.ring.key, name: design.title),
                  ))),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: reduced),
        child: child!,
      ),
    ));
    final context = tester.element(find.byType(RingGallery));
    await tester.runAsync(() async {
      for (final design in RingDesign.values) {
        await precacheImage(design.views.first.image, context);
      }
    });
    await tester.pump();
  }

  testWidgets('each luxury ring opens the Wedding Ring card at one fixed angle',
      (tester) async {
    await openGallery(tester);
    expect(find.text('50,000'), findsNWidgets(9));
    expect(RingDesign.values.map((r) => r.ring.story).toSet(), hasLength(9));
    expect(find.text('Switch angles'), findsNothing);
    await tester.pump();
    expect(find.byType(RingEffects), findsNothing);
    for (final design in RingDesign.values) {
      expect(find.image(design.views.first.image), findsOneWidget);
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
      expect(find.text('Item Description'), findsOneWidget);
      expect(find.byIcon(Icons.diamond_outlined), findsOneWidget);
      expect(find.byIcon(Icons.shield_outlined), findsOneWidget);
      final effect = tester.widget<RingEffects>(find.byType(RingEffects));
      expect(effect.design, design);
      expect(effect.angle, 0);
      await tester.pump(const Duration(milliseconds: 450));
      expect(tester.takeException(), isNull);
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();
      expect(find.byType(RingEffects), findsNothing);
    }
  });

  testWidgets('reduced motion shows the same still image as the grid',
      (tester) async {
    await openGallery(tester, reduced: true);
    await tester.tap(find.text('Eclipse Rose'));
    await tester.pumpAndSettle();
    expect(find.byType(RingEffects), findsNothing);
    expect(find.image(RingDesign.rose.views.first.image), findsNWidgets(2));
  });
}
