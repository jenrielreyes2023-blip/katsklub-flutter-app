import 'dart:math' as math;
import 'dart:typed_data';
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/services.dart';

/// Procedural SFX & haptic feedback controller for Jackaroo.
///
/// Follows audio-design & game-feel best practices:
/// - Pooled fixed-size AudioPlayer ring (no unbounded per-shot leaks)
/// - Pitch-varied takes to eliminate repetitive "machine-gun" marble clicks
/// - Safe headroom (-3 dB peak) and mixWithOthers so Zego Voice Room audio stays live
/// - Clean mute toggle + haptic feedback tiers (small / medium / large)
class JackarooSfx {
  JackarooSfx({this.muted = false}) {
    _initPool();
  }

  bool muted;
  final math.Random _rng = math.Random();
  final List<AudioPlayer> _pool = [];
  int _poolCursor = 0;

  late final List<Uint8List> _marbleClickTakes;
  late final Uint8List _cardSnapWav;
  late final Uint8List _captureBoomWav;
  late final Uint8List _homeChimeWav;
  late final Uint8List _swapWhooshWav;
  late final Uint8List _burnThudWav;
  late final Uint8List _victoryFanfareWav;

  void _initPool() {
    // Generate 3 subtle pitch-varied marble click takes
    _marbleClickTakes = [
      _buildToneWav(freq: 660, durationMs: 42, gain: 0.42, decay: 18),
      _buildToneWav(freq: 710, durationMs: 40, gain: 0.40, decay: 18),
      _buildToneWav(freq: 620, durationMs: 44, gain: 0.42, decay: 17),
    ];
    _cardSnapWav = _buildNoiseClickWav(durationMs: 36, gain: 0.30);
    _captureBoomWav = _buildSweepWav(
      startFreq: 320,
      endFreq: 95,
      durationMs: 180,
      gain: 0.58,
    );
    _homeChimeWav = _buildChordWav(
      freqs: [523.25, 659.25, 783.99, 1046.5],
      stepMs: 55,
      noteMs: 180,
      gain: 0.45,
    );
    _swapWhooshWav = _buildSweepWav(
      startFreq: 360,
      endFreq: 740,
      durationMs: 150,
      gain: 0.42,
    );
    _burnThudWav = _buildSweepWav(
      startFreq: 220,
      endFreq: 130,
      durationMs: 110,
      gain: 0.38,
    );
    _victoryFanfareWav = _buildChordWav(
      freqs: [523.25, 659.25, 783.99, 1046.5, 1318.5],
      stepMs: 85,
      noteMs: 260,
      gain: 0.50,
    );

    final ctx = AudioContext(
      android: AudioContextAndroid(
        isSpeakerphoneOn: false,
        stayAwake: false,
        contentType: AndroidContentType.sonification,
        usageType: AndroidUsageType.game,
        audioFocus: AndroidAudioFocus.none, // Never interrupt Zego Voice Room
      ),
      iOS: AudioContextIOS(
        category: AVAudioSessionCategory.ambient,
        options: {AVAudioSessionOptions.mixWithOthers},
      ),
    );

    for (int i = 0; i < 3; i++) {
      final p = AudioPlayer();
      p.setAudioContext(ctx);
      p.setReleaseMode(ReleaseMode.stop);
      _pool.add(p);
    }
  }

  void playMarbleHop() {
    HapticFeedback.selectionClick();
    if (muted) return;
    final take = _marbleClickTakes[_rng.nextInt(_marbleClickTakes.length)];
    _playBytes(take, volume: 0.65);
  }

  void playCardSelect() {
    HapticFeedback.selectionClick();
    if (muted) return;
    _playBytes(_cardSnapWav, volume: 0.55);
  }

  void playDeploy() {
    HapticFeedback.lightImpact();
    if (muted) return;
    _playBytes(_marbleClickTakes[1], volume: 0.8);
  }

  void playCapture() {
    HapticFeedback.heavyImpact();
    if (muted) return;
    _playBytes(_captureBoomWav, volume: 0.85);
  }

  void playEnterHome() {
    HapticFeedback.mediumImpact();
    if (muted) return;
    _playBytes(_homeChimeWav, volume: 0.85);
  }

  void playSwap() {
    HapticFeedback.mediumImpact();
    if (muted) return;
    _playBytes(_swapWhooshWav, volume: 0.75);
  }

  void playBurn() {
    HapticFeedback.lightImpact();
    if (muted) return;
    _playBytes(_burnThudWav, volume: 0.65);
  }

  void playVictory() {
    HapticFeedback.heavyImpact();
    if (muted) return;
    _playBytes(_victoryFanfareWav, volume: 0.9);
  }

  void _playBytes(Uint8List wav, {double volume = 0.75}) {
    if (_pool.isEmpty) return;
    final player = _pool[_poolCursor];
    _poolCursor = (_poolCursor + 1) % _pool.length;
    player.setVolume(volume.clamp(0.0, 1.0)).then((_) {
      player.play(BytesSource(wav));
    }).catchError((_) {});
  }

  void dispose() {
    for (final p in _pool) {
      p.dispose();
    }
    _pool.clear();
  }

  // ---------- Procedural 16-bit PCM WAV builders (22050 Hz mono) ----------

  static const int _sampleRate = 22050;

  static Uint8List _buildToneWav({
    required double freq,
    required int durationMs,
    required double gain,
    double decay = 14.0,
  }) {
    final count = (_sampleRate * durationMs / 1000).round();
    final samples = Int16List(count);
    for (int i = 0; i < count; i++) {
      final t = i / _sampleRate;
      final env = math.exp(-decay * t);
      final sig = (math.sin(2 * math.pi * freq * t) +
              0.35 * math.sin(2 * math.pi * freq * 2.02 * t)) *
          env *
          gain;
      samples[i] = (sig.clamp(-0.95, 0.95) * 32767).round();
    }
    return _wrapPcm16Wav(samples);
  }

  static Uint8List _buildNoiseClickWav({
    required int durationMs,
    required double gain,
  }) {
    final count = (_sampleRate * durationMs / 1000).round();
    final samples = Int16List(count);
    final rng = math.Random(42);
    for (int i = 0; i < count; i++) {
      final t = i / _sampleRate;
      final env = math.exp(-85 * t);
      final sig =
          ((rng.nextDouble() * 2 - 1) * 0.5 + math.sin(2 * math.pi * 1100 * t) * 0.5) *
              env *
              gain;
      samples[i] = (sig.clamp(-0.95, 0.95) * 32767).round();
    }
    return _wrapPcm16Wav(samples);
  }

  static Uint8List _buildSweepWav({
    required double startFreq,
    required double endFreq,
    required int durationMs,
    required double gain,
  }) {
    final count = (_sampleRate * durationMs / 1000).round();
    final samples = Int16List(count);
    double phase = 0;
    for (int i = 0; i < count; i++) {
      final frac = i / count;
      final f = startFreq + (endFreq - startFreq) * frac;
      phase += 2 * math.pi * f / _sampleRate;
      final env = math.sin(math.pi * frac) * (1 - 0.35 * frac);
      final sig = math.sin(phase) * env * gain;
      samples[i] = (sig.clamp(-0.95, 0.95) * 32767).round();
    }
    return _wrapPcm16Wav(samples);
  }

  static Uint8List _buildChordWav({
    required List<double> freqs,
    required int stepMs,
    required int noteMs,
    required double gain,
  }) {
    final totalMs = (freqs.length - 1) * stepMs + noteMs;
    final count = (_sampleRate * totalMs / 1000).round();
    final mix = Float64List(count);
    for (int n = 0; n < freqs.length; n++) {
      final startSample = (_sampleRate * n * stepMs / 1000).round();
      final noteSamples = (_sampleRate * noteMs / 1000).round();
      final f = freqs[n];
      for (int i = 0; i < noteSamples && startSample + i < count; i++) {
        final t = i / _sampleRate;
        final attack = math.min(1.0, i / 120.0);
        final env = attack * math.exp(-7.5 * t);
        mix[startSample + i] += math.sin(2 * math.pi * f * t) * env * gain * 0.55;
      }
    }
    final samples = Int16List(count);
    for (int i = 0; i < count; i++) {
      samples[i] = (mix[i].clamp(-0.95, 0.95) * 32767).round();
    }
    return _wrapPcm16Wav(samples);
  }

  static Uint8List _wrapPcm16Wav(Int16List samples) {
    final dataLen = samples.length * 2;
    final byteData = ByteData(44 + dataLen);

    void writeStr(int offset, String s) {
      for (int i = 0; i < s.length; i++) {
        byteData.setUint8(offset + i, s.codeUnitAt(i));
      }
    }

    writeStr(0, 'RIFF');
    byteData.setUint32(4, 36 + dataLen, Endian.little);
    writeStr(8, 'WAVE');
    writeStr(12, 'fmt ');
    byteData.setUint32(16, 16, Endian.little); // PCM header size
    byteData.setUint16(20, 1, Endian.little);  // PCM format
    byteData.setUint16(22, 1, Endian.little);  // Mono
    byteData.setUint32(24, _sampleRate, Endian.little);
    byteData.setUint32(28, _sampleRate * 2, Endian.little);
    byteData.setUint16(32, 2, Endian.little);
    byteData.setUint16(34, 16, Endian.little);
    writeStr(36, 'data');
    byteData.setUint32(40, dataLen, Endian.little);

    for (int i = 0; i < samples.length; i++) {
      byteData.setInt16(44 + i * 2, samples[i], Endian.little);
    }
    return byteData.buffer.asUint8List();
  }
}
