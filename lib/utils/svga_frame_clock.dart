import 'dart:async';

import 'package:flutter/scheduler.dart';
import 'package:flutter_svga/flutter_svga.dart';

/// Loops an SVGA at its own frame rate.
///
/// `controller.repeat()` asks for a new screen frame 60 to 120 times a second,
/// even for a 30 fps file. This wakes up only when the next picture is due and
/// lands on a screen refresh, so the motion looks the same for less work.
class SvgaFrameClock {
  SvgaFrameClock(this.controller);

  final SVGAAnimationController controller;

  // A picture due just after a refresh is shown on that refresh, so small
  // timing noise never makes one picture stay twice as long.
  static const int _toleranceUs = 4000;
  // Wake up this long before a picture is due, to be in time for its refresh.
  static const int _leadUs = 8000;

  // Shared, so a room full of frames is drawn on the same refreshes.
  static int? _epochUs;

  Timer? _timer;
  int? _callbackId;
  bool _running = false;
  int? _startStep;
  int _startFrame = 0;
  int _shown = -1;

  bool get isRunning => _running;

  void start() {
    if (_running) return;
    final movie = controller.videoItem;
    if (movie == null || movie.params.frames <= 1) return;
    _running = true;
    _startStep = null;
    _startFrame = controller.currentFrame;
    _shown = _startFrame;
    _requestFrame();
  }

  /// Stays on the current picture; [start] goes on from there.
  void stop() {
    _running = false;
    _timer?.cancel();
    _timer = null;
    final id = _callbackId;
    if (id != null) SchedulerBinding.instance.cancelFrameCallbackWithId(id);
    _callbackId = null;
  }

  void _requestFrame() {
    _timer = null;
    _callbackId = SchedulerBinding.instance.scheduleFrameCallback(_onFrame);
  }

  void _onFrame(Duration timestamp) {
    _callbackId = null;
    final movie = controller.videoItem;
    if (!_running || movie == null) return;
    final frames = movie.params.frames;
    final fps = movie.params.fps > 0 ? movie.params.fps : 20;
    final now = timestamp.inMicroseconds;
    var epoch = _epochUs ??= now;
    if (now < epoch) epoch = _epochUs = now;
    final elapsed = now - epoch;
    final step = (elapsed + _toleranceUs) * fps ~/ 1000000;
    final frame = (_startFrame + step - (_startStep ??= step)) % frames;
    if (frame != _shown) {
      _shown = frame;
      // The middle of the picture's time: never rounds to a neighbour.
      controller.value = (frame + 0.5) / frames;
    }
    final nextDueUs = (step + 1) * 1000000 ~/ fps - _toleranceUs;
    final waitUs = nextDueUs - elapsed - _leadUs;
    if (waitUs <= 0) {
      _requestFrame();
    } else {
      _timer = Timer(Duration(microseconds: waitUs), _requestFrame);
    }
  }
}
