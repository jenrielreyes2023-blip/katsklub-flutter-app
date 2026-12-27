import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:katsklub_flutter/models/voice_room.dart';
import 'package:katsklub_flutter/widgets/voice_room_gift_overlays.dart';

void main() {
  const gift = VoiceRoomGift(id: 'gift_cat_fish', name: 'Cat Fish', coins: 200, icon: '', svgaUrl: '', desc: '');

  /// The highest and lowest edge of the gift picture up to its peak.
  Future<({double top, double bottom})> play(WidgetTester tester, Size screen, double? clearTop) async {
    tester.view.physicalSize = screen;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ScreenUtilInit(
      designSize: const Size(360, 690),
      builder: (_, __) => MaterialApp(
        home: Stack(children: [
          Positioned.fill(child: VoiceRoomFloatingImageGiftOverlay(gift: gift, clearTop: () => clearTop)),
        ]),
      ),
    ));
    var top = double.infinity;
    var bottom = 0.0;
    for (var ms = 0; ms < 560; ms += 40) {
      await tester.pump(const Duration(milliseconds: 40));
      final rect = tester.getRect(find.byType(CachedNetworkImage));
      top = top < rect.top ? top : rect.top;
      bottom = rect.bottom;
    }
    await tester.pumpWidget(const SizedBox());
    return (top: top, bottom: bottom);
  }

  testWidgets('a small gift stays below the combo count', (tester) async {
    for (final screen in const [Size(360, 690), Size(412, 915), Size(360, 640)]) {
      final banner = screen.height * 0.56;
      final gift = await play(tester, screen, banner);
      expect(gift.top, greaterThanOrEqualTo(banner), reason: '$screen');
      expect(gift.bottom, lessThan(screen.height), reason: '$screen');
    }
  });

  testWidgets('without a banner it plays in the middle, with little room it stays on the screen', (tester) async {
    final middle = await play(tester, const Size(360, 690), null);
    expect((middle.top + middle.bottom) / 2, closeTo(345, 8));
    final low = await play(tester, const Size(360, 690), 640);
    expect(low.bottom, lessThan(690 - 40));
  });
}
