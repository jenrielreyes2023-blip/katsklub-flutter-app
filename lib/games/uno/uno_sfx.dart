import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/services.dart';
import 'uno_resource_manager.dart';

/// Leak-free UNO Studio SFX & Acoustic Lounge BGM controller.
/// Mirrors JackarooSfx's proven Android SoundPool + MediaPlayer architecture:
/// - Explicitly disables `positionUpdater = null` on EVERY `AudioPlayer` so
///   `FramePositionUpdater` never leaks vsync callbacks on Android.
/// - Rapid card SFX (`card_play_1/2`, `card_draw`, `card_deal`, `card_select`)
///   run on fixed low-latency SoundPool voices with round-robin pitch variation.
/// - Special action cues (`action_skip`, `action_reverse`, `action_draw_stack`,
///   `wild_choose`, `uno_shout`, `catch_penalty`, `turn_bell`, `victory`, `defeat`)
///   share a 2-voice MediaPlayer pool.
/// - `AndroidAudioFocus.none` + `mixWithOthers` keeps Voice Room audio crisp.
class UnoSfx {
  UnoSfx({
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

  final List<AudioPlayer> _playVoices = [];
  final List<AudioPlayer> _dealVoices = [];
  AudioPlayer? _drawVoice;
  AudioPlayer? _selectVoice;

  final Set<AudioPlayer> _boundVoices = {};
  final Set<AudioPlayer> _busyVoices = {};

  int _playCursor = 0;
  int _dealCursor = 0;

  final List<AudioPlayer> _fxPool = [];
  final List<String?> _fxLastKeys = [];
  int _fxCursor = 0;

  AudioPlayer? _bgmPlayer;
  bool _bgmPlaying = false;
  bool _disposed = false;

  late final Uint8List _fallbackCardSnap;
  late final AudioContext _audioCtx;
  late final Future<void> _playersConfigured;

  AudioPlayer _createSilentPlayer() {
    return AudioPlayer()..positionUpdater = null;
  }

  void _initPlayers() {
    _fallbackCardSnap = _buildFallbackCardSnap();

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

    final lowLatencyVoices = <AudioPlayer>[];
    for (int i = 0; i < 2; i++) {
      final p = _createSilentPlayer();
      _playVoices.add(p);
      lowLatencyVoices.add(p);
    }
    for (int i = 0; i < 2; i++) {
      final p = _createSilentPlayer();
      _dealVoices.add(p);
      lowLatencyVoices.add(p);
    }
    _drawVoice = _createSilentPlayer();
    _selectVoice = _createSilentPlayer();
    lowLatencyVoices.add(_drawVoice!);
    lowLatencyVoices.add(_selectVoice!);

    for (int i = 0; i < 2; i++) {
      _fxPool.add(_createSilentPlayer());
      _fxLastKeys.add(null);
    }

    _bgmPlayer = _createSilentPlayer();
    _playersConfigured = _configureAllPlayers(lowLatencyVoices);
  }

  Future<void> _configureAllPlayers(List<AudioPlayer> lowLatencyVoices) async {
    Future<void> cfg(
      AudioPlayer p,
      PlayerMode mode,
      ReleaseMode releaseMode,
    ) async {
      if (_disposed) return;
      try {
        await p.setPlayerMode(mode);
        await p.setAudioContext(_audioCtx);
        await p.setReleaseMode(releaseMode);
      } catch (_) {}
    }

    await Future.wait([
      for (final p in lowLatencyVoices)
        cfg(p, PlayerMode.lowLatency, ReleaseMode.stop),
      for (final p in _fxPool)
        cfg(p, PlayerMode.mediaPlayer, ReleaseMode.stop),
      if (_bgmPlayer != null)
        cfg(_bgmPlayer!, PlayerMode.mediaPlayer, ReleaseMode.loop),
    ]);
  }

  Future<void> preloadHotSounds() async {
    if (_disposed) return;
    await _playersConfigured;
    if (_disposed) return;

    _verifiedPaths.clear();
    _boundVoices.clear();

    Future<void> bind(AudioPlayer? p, String key, double vol) async {
      if (p == null || _disposed) return;
      final path = _resolvePath(key);
      try {
        await p.setVolume(vol);
        await p.setSource(
          path != null ? DeviceFileSource(path) : BytesSource(_fallbackCardSnap),
        );
        if (!_disposed) _boundVoices.add(p);
      } catch (_) {}
    }

    // Wave 1: Primary voice per unique audio file
    await Future.wait([
      if (_playVoices.isNotEmpty) bind(_playVoices[0], 'card_play_1', 0.84),
      if (_playVoices.length > 1) bind(_playVoices[1], 'card_play_2', 0.84),
      if (_dealVoices.isNotEmpty) bind(_dealVoices[0], 'card_deal', 0.56),
      bind(_drawVoice, 'card_draw', 0.78),
      bind(_selectVoice, 'card_select', 0.68),
    ]);

    if (_disposed) return;

    // Wave 2: Secondary voices reusing loaded SoundPool soundIds
    await Future.wait([
      for (int i = 1; i < _dealVoices.length; i++)
        bind(_dealVoices[i], 'card_deal', 0.56),
    ]);
  }

  Future<void> syncBgm() async {
    final bgm = _bgmPlayer;
    if (bgm == null || _disposed) return;
    await _playersConfigured;
    if (_disposed) return;

    if (muted || !bgmEnabled || isInVoiceRoom) {
      if (_bgmPlaying) {
        _bgmPlaying = false;
        await bgm.stop().catchError((_) {});
      }
      return;
    }
    if (_bgmPlaying) return;

    final path = _resolvePath('table_bgm');
    if (path != null) {
      try {
        await bgm.setVolume(0.24);
        await bgm.play(DeviceFileSource(path));
        if (!_disposed) _bgmPlaying = true;
      } catch (_) {}
    }
  }

  void _triggerFixedVoice(AudioPlayer? player, String fallbackKey, double vol) {
    if (_disposed || muted || player == null) return;
    if (_busyVoices.contains(player)) return;
    _busyVoices.add(player);

    unawaited(() async {
      try {
        await player.stop();
        if (_disposed || muted) return;
        if (_boundVoices.contains(player)) {
          await player.resume();
        } else {
          final path = _resolvePath(fallbackKey);
          final src = path != null
              ? DeviceFileSource(path)
              : BytesSource(_fallbackCardSnap);
          await player.play(src, volume: vol.clamp(0.0, 1.0));
        }
      } catch (_) {
      } finally {
        _busyVoices.remove(player);
      }
    }());
  }

  void playCardSelect() {
    HapticFeedback.selectionClick();
    _triggerFixedVoice(_selectVoice, 'card_select', 0.68);
  }

  void playCardPlay({double volume = 0.84}) {
    HapticFeedback.lightImpact();
    if (muted || _playVoices.isEmpty) return;
    final p = _playVoices[_playCursor];
    final key = _playCursor == 0 ? 'card_play_1' : 'card_play_2';
    _playCursor = (_playCursor + 1) % _playVoices.length;
    _triggerFixedVoice(p, key, volume);
  }

  void playCardDraw({double volume = 0.78}) {
    HapticFeedback.selectionClick();
    _triggerFixedVoice(_drawVoice, 'card_draw', volume);
  }

  void playCardDeal({double volume = 0.56}) {
    if (muted || _dealVoices.isEmpty) return;
    final p = _dealVoices[_dealCursor];
    _dealCursor = (_dealCursor + 1) % _dealVoices.length;
    _triggerFixedVoice(p, 'card_deal', volume);
  }

  void playCardDealBurst() {
    if (muted) return;
    for (int i = 0; i < 6; i++) {
      Future.delayed(Duration(milliseconds: i * 58), () {
        if (!_disposed && !muted) {
          playCardDeal(volume: 0.48 + i * 0.04);
        }
      });
    }
  }

  void playSkip() {
    HapticFeedback.mediumImpact();
    if (muted) return;
    _playFxKey('action_skip', volume: 0.86);
  }

  void playReverse() {
    HapticFeedback.mediumImpact();
    if (muted) return;
    _playFxKey('action_reverse', volume: 0.84);
  }

  void playDrawStack() {
    HapticFeedback.heavyImpact();
    if (muted) return;
    _playFxKey('action_draw_stack', volume: 0.90);
  }

  void playWildChoose() {
    HapticFeedback.mediumImpact();
    if (muted) return;
    _playFxKey('wild_choose', volume: 0.84);
  }

  void playUnoShout() {
    HapticFeedback.heavyImpact();
    if (muted) return;
    _playFxKey('uno_shout', volume: 0.92);
  }

  void playCatchPenalty() {
    HapticFeedback.heavyImpact();
    if (muted) return;
    _playFxKey('catch_penalty', volume: 0.90);
  }

  void playTurnBell({double volume = 0.66}) {
    HapticFeedback.lightImpact();
    if (muted) return;
    _playFxKey('turn_bell', volume: volume);
  }

  void playVictory() {
    HapticFeedback.heavyImpact();
    if (muted) return;
    _playFxKey('victory', volume: 0.92);
  }

  void playDefeat() {
    HapticFeedback.mediumImpact();
    if (muted) return;
    _playFxKey('defeat', volume: 0.82);
  }

  String? _resolvePath(String key) {
    if (_verifiedPaths.containsKey(key)) {
      return _verifiedPaths[key];
    }
    final localPath = UnoResourceManager.instance.localPathFor(key);
    final valid =
        (localPath != null && File(localPath).existsSync()) ? localPath : null;
    if (valid != null) {
      _verifiedPaths[key] = valid;
    }
    return valid;
  }

  void _playFxKey(String key, {double volume = 0.8}) {
    if (_disposed || _fxPool.isEmpty) return;
    int idx = _fxLastKeys.indexOf(key);
    if (idx == -1 || _busyVoices.contains(_fxPool[idx])) {
      idx = _fxCursor;
      _fxCursor = (_fxCursor + 1) % _fxPool.length;
    }
    final player = _fxPool[idx];
    if (_busyVoices.contains(player)) return;
    _busyVoices.add(player);

    final sameKey = _fxLastKeys[idx] == key;
    final vol = volume.clamp(0.0, 1.0);

    unawaited(() async {
      try {
        await player.stop();
        if (_disposed || muted) return;
        if (sameKey) {
          await player.setVolume(vol);
          await player.resume();
        } else {
          final localPath = _resolvePath(key);
          final source = localPath != null
              ? DeviceFileSource(localPath)
              : BytesSource(_fallbackCardSnap);
          await player.play(source, volume: vol);
          if (!_disposed) _fxLastKeys[idx] = key;
        }
      } catch (_) {
        _fxLastKeys[idx] = null;
      } finally {
        _busyVoices.remove(player);
      }
    }());
  }

  void dispose() {
    _disposed = true;
    _bgmPlaying = false;
    _boundVoices.clear();
    _busyVoices.clear();
    _bgmPlayer?.dispose();
    _bgmPlayer = null;
    for (final p in _playVoices) {
      p.dispose();
    }
    for (final p in _dealVoices) {
      p.dispose();
    }
    _drawVoice?.dispose();
    _selectVoice?.dispose();
    for (final p in _fxPool) {
      p.dispose();
    }
    _playVoices.clear();
    _dealVoices.clear();
    _fxPool.clear();
    _fxLastKeys.clear();
  }

  static Uint8List _buildFallbackCardSnap() {
    const sr = 22050;
    const count = 1650;
    final samples = Int16List(count);
    final rng = math.Random(13);
    for (int i = 0; i < count; i++) {
      final t = i / sr;
      final att = math.min(1.0, i / 8.0);
      final snap =
          0.45 * (rng.nextDouble() * 2 - 1) * math.exp(-160 * t) +
              0.42 * math.sin(2 * math.pi * 240 * t) * math.exp(-55 * t) +
              0.25 * math.sin(2 * math.pi * 1100 * t) * math.exp(-140 * t);
      samples[i] = (snap * att * 0.75).clamp(-0.95, 0.95) * 32767 ~/ 1;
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
