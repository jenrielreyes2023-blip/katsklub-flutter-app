import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:katsklub_flutter/models/voice_room.dart';
import 'package:katsklub_flutter/widgets/voice_room_gift_jackpot_label.dart';
import 'package:katsklub_flutter/widgets/voice_room_gift_overlays.dart';

void main() {
  // The real font, so the width is the one on a phone
  setUpAll(() async {
    final loader = FontLoader('SF Pro Rounded')
      ..addFont(rootBundle.load('assets/fonts/SFProRounded/SFProRounded-Regular.ttf'))
      ..addFont(rootBundle.load('assets/fonts/SFProRounded/SFProRounded-Black.ttf'));
    await loader.load();
  });

  testWidgets('the biggest jackpot with a long combo stays on a narrow phone', (tester) async {
    tester.view.physicalSize = const Size(360, 690);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    VoiceRoomUser user(int id, String name) => VoiceRoomUser(id: id, username: 'u$id', fullName: name, avatarUrl: '');
    await tester.pumpWidget(ScreenUtilInit(
      designSize: const Size(360, 690),
      builder: (_, __) => MaterialApp(
        home: Stack(children: [
          Positioned(
            left: 0,
            top: 100,
            child: VoiceRoomSlantedGiftBanner(
              sender: user(1, 'A very long name that fills the banner'),
              receiver: user(2, 'Another very long name'),
              gift: const VoiceRoomGift(id: 'g', name: 'G', coins: 30000, icon: '', svgaUrl: '', desc: ''),
              comboCount: 157,
              jackpotCoins: 59999,
              jackpotToken: 1,
            ),
          ),
        ]),
      ),
    ));
    await tester.pump(const Duration(seconds: 3));
    expect(find.text('+59,999'), findsOneWidget);
    expect(tester.getRect(find.byType(VoiceRoomGiftJackpotLabel)).right, lessThanOrEqualTo(360));
    // Small gifts play from 44 below the top of the chat; the banner starts 2 below it
    expect(tester.getSize(find.byType(VoiceRoomSlantedGiftBanner)).height, lessThanOrEqualTo(42));
    expect(tester.takeException(), isNull);
  });
}
