import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/services.dart';
import 'jackaroo_resource_manager.dart';

/// Studio Wood-Marble SFX & Acoustic Lounge BGM controller for Jackaroo.
///
/// Plays crisp R2-cached physical-modeled MP3 clips (`DeviceFileSource`)
/// through an 8-voice low-latency `AudioPlayer` pool so rapid 1–13 step
/// wood-pocket marble knocks (`tok-tok-tok-TAK!`), card slaps, card deal bursts,
/// deploy whooshes, and turn chimes never cut each other off.
class JackarooSfx {
  JackarooSfx({
    this.muted = false,
    this.bgmEnabled = true,
    this.isInVoiceRoom = false,
  }) {
    _initPool();
  }

  bool muted;
  bool bgmEnabled;
  final bool isInVoiceRoom;

  final math.Random _rng = math.Random();
  final List<AudioPlayer> _pool = [];
  final Map<String, String?> _verifiedPaths = {};
  AudioPlayer? _bgmPlayer;
  int _poolCursor = 0;
  int _lastWoodTake = -1;
  bool _disposed = false;

  late final Uint8List _fallbackWoodClick;

  static const List<String> _woodTakeKeys = [
    'marble_wood_1',
    'marble_wood_2',
    'marble_wood_3',
    'marble_wood_4',
  ];

  void _initPool() {
    _fallbackWoodClick = _buildFallbackWoodTap();

    final ctx = AudioContext(
      android: AudioContextAndroid(
        isSpeakerphoneOn: false,
        stayAwake: false,
        contentType: AndroidContentType.sonification,
        usageType: AndroidUsageType.game,
        audioFocus: AndroidAudioFocus.none,
      ),
      iOS: AudioContextIOS(
        category: AVAudioSessionCategory.ambient,
        options: {AVAudioSessionOptions.mixWithOthers},
      ),
    );

    // 8 low-latency SoundPool voices so fast 7–13 step marble knocks & deal bursts
    // fire in <5ms with ZERO UI-thread MediaPlayer jank!
    for (int i = 0; i < 8; i++) {
      final p = AudioPlayer();
      p.setPlayerMode(PlayerMode.lowLatency);
      p.setAudioContext(ctx);
      p.setReleaseMode(ReleaseMode.stop);
      _pool.add(p);
    }

    _bgmPlayer = AudioPlayer()
      ..setAudioContext(ctx)
      ..setReleaseMode(ReleaseMode.loop);
  }

  /// Starts gentle nylon-guitar lounge BGM once R2 resources are cached
  /// (automatically paused inside Voice Rooms).
  Future<void> syncBgm() async {
    final bgm = _bgmPlayer;
    if (bgm == null || _disposed) return;
    if (muted || !bgmEnabled || isInVoiceRoom) {
      await bgm.stop().catchError((_) {});
      return;
    }
    final path = JackarooResourceManager.instance.localPathFor('table_bgm');
    if (path != null && File(path).existsSync()) {
      try {
        await bgm.setVolume(0.24);
        await bgm.play(DeviceFileSource(path));
      } catch (_) {}
    }
  }

  /// Realistic glass-marble settling into a carved walnut/oak pocket (4 rotated takes).
  void playMarbleLand({double volume = 0.88}) {
    HapticFeedback.selectionClick();
    if (muted) return;
    int idx = _rng.nextInt(_woodTakeKeys.length);
    if (idx == _lastWoodTake) {
      idx = (idx + 1) % _woodTakeKeys.length;
    }
    _lastWoodTake = idx;
    _playKey(_woodTakeKeys[idx], volume: volume);
  }

  /// Crisp hollow-wood marble hop knock played per hole (`tok-tok-tok!`).
  void playMarbleStep({double volume = 0.68}) {
    if (muted) return;
    // Slight natural volume & take variation keeps rapid 7-13 step hops lifelike
    final v = (volume * (0.90 + _rng.nextDouble() * 0.16)).clamp(0.0, 1.0);
    _playKey('marble_step', volume: v);
  }

  /// Smooth glass-on-wood rolling glide sound (subtle accent).
  void playMarbleRoll({double volume = 0.45}) {
    if (muted) return;
    _playKey('marble_roll', volume: volume);
  }

  /// Light crisp card lift/select flick.
  void playCardSelect() {
    HapticFeedback.selectionClick();
    if (muted) return;
    _playKey('card_flip', volume: 0.72);
  }

  /// Snappy paper card toss + dry table slap when any player throws a card to center.
  void playCardPlay({double volume = 0.82}) {
    if (muted) return;
    _playKey('card_play', volume: volume);
  }

  /// Single light card-deal flick.
  void playCardDeal({double volume = 0.56}) {
    if (muted) return;
    _playKey('card_deal', volume: volume);
  }

  /// Rapid 4-card deal flutter when a new round is dealt.
  void playCardDealBurst() {
    if (muted) return;
    for (int i = 0; i < 4; i++) {
      Future.delayed(Duration(milliseconds: i * 68), () {
        if (!_disposed && !muted) {
          playCardDeal(volume: 0.52 + i * 0.04);
        }
      });
    }
  }

  /// Delicate bright crystal bell chime when it becomes the human player's turn.
  void playTurnBell({double volume = 0.68}) {
    HapticFeedback.lightImpact();
    if (muted) return;
    _playKey('turn_bell', volume: volume);
  }

  /// Rising airy whoosh into a punchy wood-pocket pop when deploying out of base.
  void playDeploy() {
    HapticFeedback.lightImpact();
    if (muted) return;
    _playKey('marble_deploy', volume: 0.90);
  }

  void playCapture() {
    HapticFeedback.heavyImpact();
    if (muted) return;
    _playKey('marble_capture', volume: 0.92);
  }

  void playEnterHome() {
    HapticFeedback.mediumImpact();
    if (muted) return;
    _playKey('marble_home', volume: 0.88);
  }

  void playSwap() {
    HapticFeedback.mediumImpact();
    if (muted) return;
    _playKey('card_swap', volume: 0.86);
  }

  void playBurn() {
    HapticFeedback.lightImpact();
    if (muted) return;
    _playKey('card_burn', volume: 0.78);
  }

  void playVictory() {
    HapticFeedback.heavyImpact();
    if (muted) return;
    _playKey('victory', volume: 0.92);
  }

  /// Clears cached file lookups after R2 resources finish downloading.
  void invalidatePathCache() {
    _verifiedPaths.clear();
  }

  String? _resolvePath(String key) {
    if (_verifiedPaths.containsKey(key)) {
      return _verifiedPaths[key];
    }
    final localPath = JackarooResourceManager.instance.localPathFor(key);
    final valid =
        (localPath != null && File(localPath).existsSync()) ? localPath : null;
    if (valid != null) {
      _verifiedPaths[key] = valid;
    }
    return valid;
  }

  void _playKey(String key, {double volume = 0.8}) {
    if (_disposed || _pool.isEmpty) return;
    final player = _pool[_poolCursor];
    _poolCursor = (_poolCursor + 1) % _pool.length;

    final localPath = _resolvePath(key);
    final vol = volume.clamp(0.0, 1.0);

    // Single platform call with volume passed directly to play() — no chained awaits!
    final source = localPath != null
        ? DeviceFileSource(localPath)
        : BytesSource(_fallbackWoodClick);
    player.play(source, volume: vol).catchError((_) {});
  }

  void dispose() {
    _disposed = true;
    _bgmPlayer?.dispose();
    _bgmPlayer = null;
    for (final p in _pool) {
      p.dispose();
    }
    _pool.clear();
  }

  /// Offline fallback: short crisp hollow wooden knock (not a sine beep).
  static Uint8List _buildFallbackWoodTap() {
    const sr = 22050;
    const count = 1760; // ~80ms
    final samples = Int16List(count);
    final rng = math.Random(7);
    for (int i = 0; i < count; i++) {
      final t = i / sr;
      final att = math.min(1.0, i / 10.0);
      final wood = 0.42 * math.sin(2 * math.pi * 430 * t) * math.exp(-52 * t) +
          0.52 * math.sin(2 * math.pi * 920 * t) * math.exp(-78 * t) +
          0.30 * math.sin(2 * math.pi * 1780 * t) * math.exp(-125 * t) +
          0.22 * (rng.nextDouble() * 2 - 1) * math.exp(-320 * t);
      samples[i] = (wood * att * 0.78).clamp(-0.95, 0.95) * 32767 ~/ 1;
    }
    final dataLen = samples.length * 2;
    final bd = ByteData(44 + dataLen);
    void ws(int o, String s) {
      for (int i = 0; i < s.length; i++) {
        bd.setUint8(o + i, s.codeUnitAt(i));
      }
    }

    ws(0, 'RIFF');
    bd.setUint32(4, 36 + dataLen, Endian.little);
    ws(8, 'WAVE');
    ws(12, 'fmt ');
    bd.setUint32(16, 16, Endian.little);
    bd.setUint16(20, 1, Endian.little);
    bd.setUint16(22, 1, Endian.little);
    bd.setUint32(24, sr, Endian.little);
    bd.setUint32(28, sr * 2, Endian.little);
    bd.setUint16(32, 2, Endian.little);
    bd.setUint16(34, 16, Endian.little);
    ws(36, 'data');
    bd.setUint32(40, dataLen, Endian.little);
    for (int i = 0; i < samples.length; i++) {
      bd.setInt16(44 + i * 2, samples[i], Endian.little);
    }
    return bd.buffer.asUint8List();
  }
}
