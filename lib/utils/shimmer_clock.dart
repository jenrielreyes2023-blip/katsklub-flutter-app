import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';

/// Shared ref-counted animation clock throttled to ~30fps so multiple visible
/// shimmer widgets (e.g., [GoldShimmerText], [RainbowShimmerText]) never spawn
/// dozens of independent 60fps [AnimationController]s while scrolling Feed/Chat.
class SharedShimmerClock extends ChangeNotifier {
  static final List<SharedShimmerClock> _instances = <SharedShimmerClock>[];

  SharedShimmerClock({
    required int cycleMicros,
    int minFrameStepMicros = 33000, // ~30fps
  })  : _cycleMicros = cycleMicros,
        _minFrameStepMicros = minFrameStepMicros {
    _instances.add(this);
  }

  static final SharedShimmerClock gold =
      SharedShimmerClock(cycleMicros: 2500000);
  static final SharedShimmerClock rainbow =
      SharedShimmerClock(cycleMicros: 3000000);

  final int _cycleMicros;
  final int _minFrameStepMicros;

  Ticker? _ticker;
  int _refCount = 0;
  int? _lastNotifiedMicros;
  int _phaseMicros = 0;
  bool _paused = false;
  Timer? _resumeTimer;

  double get value => _phaseMicros / _cycleMicros;

  bool get isPaused => _paused;

  @visibleForTesting
  int get refCount => _refCount;

  @visibleForTesting
  bool get isTicking => _ticker?.isActive ?? false;

  /// Global pause while a scroll is in progress. Stops the ticker, so no
  /// listeners are notified and shimmer widgets hold their last painted frame
  /// without rebuilding or allocating new shaders.
  static void pauseForScroll() {
    for (final clock in _instances) {
      clock._pause();
    }
  }

  /// Global resume after a scroll ends, debounced so a scroll chain does not
  /// restart the tickers between every frame.
  static void resumeAfterScroll() {
    for (final clock in _instances) {
      clock._scheduleResume();
    }
  }

  void _pause() {
    _resumeTimer?.cancel();
    _paused = true;
    _ticker?.stop();
  }

  void _scheduleResume() {
    if (!_paused) return;
    _resumeTimer?.cancel();
    _resumeTimer = Timer(const Duration(milliseconds: 120), () {
      _paused = false;
      if (_refCount > 0) _start();
    });
  }

  void retain() {
    _refCount++;
    if (_refCount == 1 && !_paused) _start();
  }

  void _start() {
    _lastNotifiedMicros = null;
    _ticker ??= Ticker(_onTick);
    _ticker!.start();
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
    // A restarted ticker counts from zero. Keep the last painted phase.
    final previous = _lastNotifiedMicros ??= micros;
    final delta = micros - previous;
    if (delta < _minFrameStepMicros) return;
    _lastNotifiedMicros = micros;
    _phaseMicros = (_phaseMicros + delta) % _cycleMicros;
    notifyListeners();
  }
}
