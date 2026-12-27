import 'package:flutter/services.dart';

/// The rare gift rebate: more gold than the whole gift cost.
bool isGiftJackpot({required num giftCost, required num rebateCoins}) =>
    giftCost > 0 && rebateCoins > giftCost;

bool _playing = false;

/// Beats that speed up and end in a burst, so a jackpot does not feel like a normal tap.
/// A second jackpot during the pattern does not start another one on top.
Future<void> playGiftJackpotHaptic() async {
  if (_playing) return;
  _playing = true;
  try {
    for (final pauseMs in const [220, 160, 110, 80]) {
      await HapticFeedback.mediumImpact();
      await Future<void>.delayed(Duration(milliseconds: pauseMs));
    }
    for (var i = 0; i < 3; i++) {
      await HapticFeedback.heavyImpact();
      await Future<void>.delayed(const Duration(milliseconds: 55));
    }
    await HapticFeedback.vibrate();
  } catch (_) {
    // A phone without haptics must not disturb the gift
  } finally {
    _playing = false;
  }
}
