import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/services.dart';
import 'jackaroo_resource_manager.dart';

/// Studio Wood-Marble SFX & Acoustic Lounge BGM controller for Jackaroo.
///
/// Leak-free long-session architecture:
/// - Hot rapid SFX (`marble_step`, `marble_wood_1/2`, `card_play`, `card_flip`,
///   `card_deal`) each own dedicated `PlayerMode.lowLatency` (`SoundPool`) voices
///   whose source is bound ONCE at preload time — zero `SoundPool.load()` churn
///   or native AudioFlinger memory buildup even across 1+ hour sessions!
/// - Infrequent longer SFX (`deploy`, `swap`, `capture`, `home`, `burn`,
///   `turn_bell`, `victory`) share a small 2-player `MediaPlayer` pool.
/// - `AndroidAudioFocus.none` + `mixWithOthers` keeps Zego Voice Room audio crisp.
class JackarooSfx {
  JackarooSfx({
    this.muted = false,
    this.bgmEnabled = true,
    this.isInVoiceRoom = false,
  }) {
    _initPlayers();
  }

  bool muted;
  bool bgmEnabled;
  final bool isInVoiceRoom;

  final Map<String, String?> _verifiedPaths = {};

  // Dedicated fixed-source low-latency SoundPool voices (zero source-swapping!)
  final List<AudioPlayer> _stepVoices = [];
  final List<AudioPlayer> _landVoices = [];
  final List<AudioPlayer> _dealVoices = [];
  AudioPlayer? _cardPlayVoice;
  AudioPlayer? _cardFlipVoice;
  bool _hotVoicesBound = false;

  int _stepCursor = 0;
  int _landCursor = 0;
  int _dealCursor = 0;
  int _lastStepMs = 0;

  // Shared 2-voice MediaPlayer pool for infrequent longer SFX
  final List<AudioPlayer> _fxPool = [];
  int _fxCursor = 0;

  AudioPlayer? _bgmPlayer;
  bool _disposed = false;

  late final Uint8List _fallbackWoodClick;
  late final AudioContext _audioCtx;

  void _initPlayers() {
    _fallbackWoodClick = _buildFallbackWoodTap();

    _audioCtx = AudioContext(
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

    AudioPlayer makeLowLatency() => AudioPlayer()
      ..setPlayerMode(PlayerMode.lowLatency)
      ..setAudioContext(_audioCtx)
      ..setReleaseMode(ReleaseMode.stop);

    for (int i = 0; i < 3; i++) {
      _stepVoices.add(makeLowLatency());
    }
    for (int i = 0; i < 2; i++) {
      _landVoices.add(makeLowLatency());
    }
    for (int i = 0; i < 2; i++) {
      _dealVoices.add(makeLowLatency());
    }
    _cardPlayVoice = makeLowLatency();
    _cardFlipVoice = makeLowLatency();

    for (int i = 0; i < 2; i++) {
      _fxPool.add(
        AudioPlayer()
          ..setPlayerMode(PlayerMode.mediaPlayer)
          ..setAudioContext(_audioCtx)
          ..setReleaseMode(ReleaseMode.stop),
      );
    }

    _bgmPlayer = AudioPlayer()
      ..setAudioContext(_audioCtx)
      ..setReleaseMode(ReleaseMode.loop);
  }

  /// Pre-binds each hot low-latency voice to its fixed R2 MP3 file ONCE so
  /// playing rapid steps never triggers repeated native SoundPool decoding.
  Future<void> preloadHotSounds() async {
    if (_disposed) return;
    _verifiedPaths.clear();
    _hotVoicesBound = false;

    Future<void> bind(AudioPlayer? p, String key, double vol) async {
      if (p == null || _disposed) return;
      final path = _resolvePath(key);
      try {
        await p.setVolume(vol);
        await p.setSource(
          path != null ? DeviceFileSource(path) : BytesSource(_fallbackWoodClick),
        );
      } catch (_) {}
    }

    final landKeys = ['marble_wood_1', 'marble_wood_2'];
    await Future.wait([
      for (final p in _stepVoices) bind(p, 'marble_step', 0.68),
      for (int i = 0; i < _landVoices.length; i++)
        bind(_landVoices[i], landKeys[i % landKeys.length], 0.88),
      for (final p in _dealVoices) bind(p, 'card_deal', 0.56),
      bind(_cardPlayVoice, 'card_play', 0.82),
      bind(_cardFlipVoice, 'card_flip', 0.72),
    ]);

    if (!_disposed) {
      _hotVoicesBound = true;
    }
  }

  /// Starts gentle warm Rhodes lounge BGM once R2 resources are cached
  /// (automatically disabled inside Voice Rooms).
  Future<void> syncBgm() async {
    final bgm = _bgmPlayer;
    if (bgm == null || _disposed) return;
    if (muted || !bgmEnabled || isInVoiceRoom) {
      await bgm.stop().catchError((_) {});
      return;
    }
    final path = _resolvePath('table_bgm');
    if (path != null) {
      try {
        await bgm.setVolume(0.24);
        await bgm.play(DeviceFileSource(path));
      } catch (_) {}
    }
  }

  void _triggerFixedVoice(AudioPlayer? player, String fallbackKey, double vol) {
    if (_disposed || muted || player == null) return;
    if (_hotVoicesBound) {
      // Single Binder IPC call (volume pre-bound at preload): zero source reload!
      player.resume().catchError((_) {});
    } else {
      final path = _resolvePath(fallbackKey);
      final src = path != null
          ? DeviceFileSource(path)
          : BytesSource(_fallbackWoodClick);
      player.play(src, volume: vol.clamp(0.0, 1.0)).catchError((_) {});
    }
  }

  /// Realistic glass-marble settling into a carved walnut/oak pocket.
  void playMarbleLand({double volume = 0.88}) {
    HapticFeedback.selectionClick();
    if (muted || _landVoices.isEmpty) return;
    final p = _landVoices[_landCursor];
    final key = _landCursor == 0 ? 'marble_wood_1' : 'marble_wood_2';
    _landCursor = (_landCursor + 1) % _landVoices.length;
    _triggerFixedVoice(p, key, volume);
  }

  /// Crisp hollow-wood marble hop knock played per hole (`tok-tok-tok!`).
  /// Throttled to 68ms minimum gap so fast moves never flood Android AudioFlinger.
  void playMarbleStep({double volume = 0.68}) {
    if (muted || _stepVoices.isEmpty) return;
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    if (nowMs - _lastStepMs < 68) return;
    _lastStepMs = nowMs;
    final p = _stepVoices[_stepCursor];
    _stepCursor = (_stepCursor + 1) % _stepVoices.length;
    _triggerFixedVoice(p, 'marble_step', volume);
  }

  void playMarbleRoll({double volume = 0.45}) {
    if (muted) return;
    _playFxKey('marble_roll', volume: volume);
  }

  /// Light crisp card lift/select flick.
  void playCardSelect() {
    HapticFeedback.selectionClick();
    _triggerFixedVoice(_cardFlipVoice, 'card_flip', 0.72);
  }

  /// Snappy paper card toss + dry table slap when any player plays a card.
  void playCardPlay({double volume = 0.82}) {
    _triggerFixedVoice(_cardPlayVoice, 'card_play', volume);
  }

  /// Single light card-deal flick.
  void playCardDeal({double volume = 0.56}) {
    if (muted || _dealVoices.isEmpty) return;
    final p = _dealVoices[_dealCursor];
    _dealCursor = (_dealCursor + 1) % _dealVoices.length;
    _triggerFixedVoice(p, 'card_deal', volume);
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
    _playFxKey('turn_bell', volume: volume);
  }

  /// Rising airy whoosh into a punchy wood-pocket pop when deploying out of base.
  void playDeploy() {
    HapticFeedback.lightImpact();
    if (muted) return;
    _playFxKey('marble_deploy', volume: 0.90);
  }

  void playCapture() {
    HapticFeedback.heavyImpact();
    if (muted) return;
    _playFxKey('marble_capture', volume: 0.92);
  }

  void playEnterHome() {
    HapticFeedback.mediumImpact();
    if (muted) return;
    _playFxKey('marble_home', volume: 0.88);
  }

  void playSwap() {
    HapticFeedback.mediumImpact();
    if (muted) return;
    _playFxKey('card_swap', volume: 0.86);
  }

  void playBurn() {
    HapticFeedback.lightImpact();
    if (muted) return;
    _playFxKey('card_burn', volume: 0.78);
  }

  void playVictory() {
    HapticFeedback.heavyImpact();
    if (muted) return;
    _playFxKey('victory', volume: 0.92);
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

  void _playFxKey(String key, {double volume = 0.8}) {
    if (_disposed || _fxPool.isEmpty) return;
    final player = _fxPool[_fxCursor];
    _fxCursor = (_fxCursor + 1) % _fxPool.length;

    final localPath = _resolvePath(key);
    final vol = volume.clamp(0.0, 1.0);
    final source = localPath != null
        ? DeviceFileSource(localPath)
        : BytesSource(_fallbackWoodClick);
    player.play(source, volume: vol).catchError((_) {});
  }

  void dispose() {
    _disposed = true;
    _bgmPlayer?.dispose();
    _bgmPlayer = null;
    for (final p in _stepVoices) {
      p.dispose();
    }
    for (final p in _landVoices) {
      p.dispose();
    }
    for (final p in _dealVoices) {
      p.dispose();
    }
    _cardPlayVoice?.dispose();
    _cardFlipVoice?.dispose();
    for (final p in _fxPool) {
      p.dispose();
    }
    _stepVoices.clear();
    _landVoices.clear();
    _dealVoices.clear();
    _fxPool.clear();
  }

  /// Offline fallback: short crisp hollow wooden knock.
  static Uint8List _buildFallbackWoodTap() {
    const sr = 22050;
    const count = 1760;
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
