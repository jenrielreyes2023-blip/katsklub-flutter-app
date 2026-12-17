import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';

/// Shared ref-counted animation clock throttled to ~30fps so multiple visible
/// shimmer widgets (e.g., [GoldShimmerText], [RainbowShimmerText]) never spawn
/// dozens of independent 60fps [AnimationController]s while scrolling Feed/Chat.
class SharedShimmerClock extends ChangeNotifier {
  SharedShimmerClock({
    required int cycleMicros,
    int minFrameStepMicros = 33000, // ~30fps
  })  : _cycleMicros = cycleMicros,
        _minFrameStepMicros = minFrameStepMicros;

  static final SharedShimmerClock gold =
      SharedShimmerClock(cycleMicros: 2500000);
  static final SharedShimmerClock rainbow =
      SharedShimmerClock(cycleMicros: 3000000);

  final int _cycleMicros;
  final int _minFrameStepMicros;

  Ticker? _ticker;
  int _refCount = 0;
  int _lastNotifiedMicros = 0;
  double _value = 0.0;

  double get value => _value;

  @visibleForTesting
  int get refCount => _refCount;

  @visibleForTesting
  bool get isTicking => _ticker?.isActive ?? false;

  void retain() {
    _refCount++;
    if (_refCount == 1) {
      _lastNotifiedMicros = -_minFrameStepMicros;
      _ticker ??= Ticker(_onTick);
      if (!_ticker!.isActive) {
        _ticker!.start();
      }
    }
  }

  void release() {
    if (_refCount <= 0) return;
    _refCount--;
    if (_refCount == 0) {
      _ticker?.stop();
    }
  }

  void _onTick(Duration elapsed) {
    final micros = elapsed.inMicroseconds;
    if (micros - _lastNotifiedMicros < _minFrameStepMicros) {
      return;
    }
    _lastNotifiedMicros = micros;
    _value = (micros % _cycleMicros) / _cycleMicros;
    notifyListeners();
  }
}
