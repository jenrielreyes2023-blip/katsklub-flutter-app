import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:katsklub_flutter/services/gift_jackpot_haptic.dart';

void main() {
  test('only gold above the full cost is a jackpot', () {
    expect(isGiftJackpot(giftCost: 200, rebateCoins: 201), isTrue);
    expect(isGiftJackpot(giftCost: 200, rebateCoins: 200), isFalse);
    expect(isGiftJackpot(giftCost: 5, rebateCoins: 0), isFalse);
    expect(isGiftJackpot(giftCost: 0, rebateCoins: 10), isFalse);
  });

  testWidgets('plays one pattern at a time and can play again', (tester) async {
    final calls = <Object?>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'HapticFeedback.vibrate') calls.add(call.arguments);
      return null;
    });
    playGiftJackpotHaptic();
    playGiftJackpotHaptic();
    await tester.pump();
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(calls.length, 8);
    expect(calls.last, isNull); // the long final buzz
    playGiftJackpotHaptic();
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(calls.length, 16);
  });
}
