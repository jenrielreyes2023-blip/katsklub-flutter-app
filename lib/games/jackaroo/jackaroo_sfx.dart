import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/services.dart';
import 'jackaroo_resource_manager.dart';

/// Studio Wood-Marble SFX & Lounge BGM controller for Jackaroo.
///
/// Plays high-fidelity R2-cached physical-modeled MP3 clips (`DeviceFileSource`)
/// through a fixed low-latency `AudioPlayer` pool with:
/// - No-repeat random rotation across 4 marble-on-wood clack takes
/// - Separate subtle wood-step tick & smooth wooden groove roll sound
/// - Optional lounge BGM player (auto-disabled when inside a Voice Room)
/// - `AndroidAudioFocus.none` + `mixWithOthers` so Zego Voice Room audio stays crisp
/// - Seamless procedural fallback if user plays offline on first launch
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
  AudioPlayer? _bgmPlayer;
  int _poolCursor = 0;
  int _lastWoodTake = -1;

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

    for (int i = 0; i < 4; i++) {
      final p = AudioPlayer();
      p.setAudioContext(ctx);
      p.setReleaseMode(ReleaseMode.stop);
      _pool.add(p);
    }

    _bgmPlayer = AudioPlayer()
      ..setAudioContext(ctx)
      ..setReleaseMode(ReleaseMode.loop);
  }

  /// Starts gentle wooden-lounge BGM once R2 resources are cached (skipped inside Voice Rooms).
  Future<void> syncBgm() async {
    final bgm = _bgmPlayer;
    if (bgm == null) return;
    if (muted || !bgmEnabled || isInVoiceRoom) {
      await bgm.stop().catchError((_) {});
      return;
    }
    final path = JackarooResourceManager.instance.localPathFor('table_bgm');
    if (path != null && File(path).existsSync()) {
      try {
        await bgm.setVolume(0.28);
        await bgm.play(DeviceFileSource(path));
      } catch (_) {}
    }
  }

  /// Realistic glass-marble settling into a carved walnut/oak pocket (rotated 4 takes).
  void playMarbleLand({double volume = 0.85}) {
    HapticFeedback.selectionClick();
    if (muted) return;
    int idx = _rng.nextInt(_woodTakeKeys.length);
    if (idx == _lastWoodTake) {
      idx = (idx + 1) % _woodTakeKeys.length;
    }
    _lastWoodTake = idx;
    _playKey(_woodTakeKeys[idx], volume: volume);
  }

  /// Soft single wood-tick as a marble hops/passes a hole.
  void playMarbleStep({double volume = 0.52}) {
    if (muted) return;
    _playKey('marble_step', volume: volume);
  }

  /// Smooth glass-on-wood rolling glide sound for long 5–13 step moves.
  void playMarbleRoll({double volume = 0.62}) {
    HapticFeedback.selectionClick();
    if (muted) return;
    _playKey('marble_roll', volume: volume);
  }

  void playCardSelect() {
    HapticFeedback.selectionClick();
    if (muted) return;
    _playKey('card_flip', volume: 0.72);
  }

  void playDeploy() {
    HapticFeedback.lightImpact();
    if (muted) return;
    playMarbleLand(volume: 0.92);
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
    _playKey('card_swap', volume: 0.80);
  }

  void playBurn() {
    HapticFeedback.lightImpact();
    if (muted) return;
    _playKey('card_burn', volume: 0.75);
  }

  void playVictory() {
    HapticFeedback.heavyImpact();
    if (muted) return;
    _playKey('victory', volume: 0.92);
  }

  void _playKey(String key, {double volume = 0.8}) {
    if (_pool.isEmpty) return;
    final player = _pool[_poolCursor];
    _poolCursor = (_poolCursor + 1) % _pool.length;

    final localPath = JackarooResourceManager.instance.localPathFor(key);
    final hasFile = localPath != null && File(localPath).existsSync();

    player.setVolume(volume.clamp(0.0, 1.0)).then((_) {
      if (hasFile) {
        return player.play(DeviceFileSource(localPath));
      }
      return player.play(BytesSource(_fallbackWoodClick));
    }).catchError((_) {});
  }

  void dispose() {
    _bgmPlayer?.dispose();
    _bgmPlayer = null;
    for (final p in _pool) {
      p.dispose();
    }
    _pool.clear();
  }

  /// Offline fallback: short warm wooden knock (not a sine beep).
  static Uint8List _buildFallbackWoodTap() {
    const sr = 22050;
    const count = 2400; // ~108ms
    final samples = Int16List(count);
    final rng = math.Random(7);
    for (int i = 0; i < count; i++) {
      final t = i / sr;
      final att = math.min(1.0, i / 12.0);
      final wood = 0.45 * math.sin(2 * math.pi * 560 * t) * math.exp(-58 * t) +
          0.35 * math.sin(2 * math.pi * 290 * t) * math.exp(-44 * t) +
          0.22 * math.sin(2 * math.pi * 2480 * t) * math.exp(-150 * t) +
          0.25 * (rng.nextDouble() * 2 - 1) * math.exp(-260 * t);
      samples[i] = (wood * att * 0.72).clamp(-0.95, 0.95) * 32767 ~/ 1;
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
