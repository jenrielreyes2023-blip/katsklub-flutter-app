import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/services.dart';
import 'uno_models.dart';
import 'uno_resource_manager.dart';

/// Leak-free UNO Studio SFX, Lively Male Announcer Voice, & Lounge BGM controller.
/// - Disables `positionUpdater = null` on EVERY `AudioPlayer` to avoid Android
///   `FramePositionUpdater` vsync leaks.
/// - Rapid card SFX run on fixed low-latency SoundPool voices.
/// - Special action SFX share a 2-voice MediaPlayer pool.
/// - Lively male announcer (`vo_*`) runs on a dedicated voice bus with sequential
///   queuing (e.g. "Draw four!" -> "Green!") and automatic BGM ducking.
/// - `AndroidAudioFocus.none` + `mixWithOthers` keeps Voice Room audio crisp.
class UnoSfx {
  UnoSfx({
    this.muted = false,
    this.bgmEnabled = true,
    this.voiceEnabled = true,
    this.isInVoiceRoom = false,
  }) {
    _initPlayers();
  }

  bool muted;
  bool bgmEnabled;
  bool voiceEnabled;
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

  // Dedicated male announcer channel with clean queue + BGM ducking
  AudioPlayer? _voicePlayer;
  final List<({String key, int holdMs})> _voiceQueue = [];
  bool _drainingVoice = false;
  int _voiceEpoch = 0;
  bool _bgmDucked = false;

  AudioPlayer? _bgmPlayer;
  bool _bgmPlaying = false;
  bool _disposed = false;

  late final Uint8List _fallbackCardSnap;
  late final AudioContext _audioCtx;
  late final Future<void> _playersConfigured;

  static const double _bgmNormalVolume = 0.24;
  static const double _bgmDuckedVolume = 0.08;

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

    _voicePlayer = _createSilentPlayer();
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
      if (_voicePlayer != null)
        cfg(_voicePlayer!, PlayerMode.mediaPlayer, ReleaseMode.stop),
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

    await Future.wait([
      if (_playVoices.isNotEmpty) bind(_playVoices[0], 'card_play_1', 0.84),
      if (_playVoices.length > 1) bind(_playVoices[1], 'card_play_2', 0.84),
      if (_dealVoices.isNotEmpty) bind(_dealVoices[0], 'card_deal', 0.56),
      bind(_drawVoice, 'card_draw', 0.78),
      bind(_selectVoice, 'card_select', 0.68),
    ]);

    if (_disposed) return;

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
        _bgmDucked = false;
        await bgm.stop().catchError((_) {});
      }
      return;
    }
    if (_bgmPlaying) return;

    final path = _resolvePath('table_bgm');
    if (path != null) {
      try {
        await bgm.setVolume(_bgmDucked ? _bgmDuckedVolume : _bgmNormalVolume);
        await bgm.play(DeviceFileSource(path));
        if (!_disposed) _bgmPlaying = true;
      } catch (_) {}
    }
  }

  Future<void> _setBgmDucked(bool ducked) async {
    if (_bgmDucked == ducked) return;
    _bgmDucked = ducked;
    final bgm = _bgmPlayer;
    if (bgm == null || _disposed || !_bgmPlaying) return;
    try {
      await bgm.setVolume(ducked ? _bgmDuckedVolume : _bgmNormalVolume);
    } catch (_) {}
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

  // ---------- Card & Action SFX ----------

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

  void playCardDealBurst({int count = 6}) {
    if (muted) return;
    final n = count.clamp(1, 8);
    for (int i = 0; i < n; i++) {
      Future.delayed(Duration(milliseconds: i * 58), () {
        if (!_disposed && !muted) {
          playCardDeal(volume: (0.48 + i * 0.04).clamp(0.0, 0.85));
        }
      });
    }
  }

  void playSkip() {
    HapticFeedback.mediumImpact();
    if (muted) return;
    _playFxKey('action_skip', volume: 0.80);
  }

  void playReverse() {
    HapticFeedback.mediumImpact();
    if (muted) return;
    _playFxKey('action_reverse', volume: 0.78);
  }

  void playDrawStack() {
    HapticFeedback.heavyImpact();
    if (muted) return;
    _playFxKey('action_draw_stack', volume: 0.84);
  }

  void playWildChoose() {
    HapticFeedback.mediumImpact();
    if (muted) return;
    _playFxKey('wild_choose', volume: 0.78);
  }

  void playUnoShout() {
    HapticFeedback.heavyImpact();
    if (muted) return;
    _playFxKey('uno_shout', volume: 0.82);
  }

  void playCatchPenalty() {
    HapticFeedback.heavyImpact();
    if (muted) return;
    _playFxKey('catch_penalty', volume: 0.82);
  }

  void playTurnBell({double volume = 0.64}) {
    HapticFeedback.lightImpact();
    if (muted) return;
    _playFxKey('turn_bell', volume: volume);
  }

  void playVictory() {
    HapticFeedback.heavyImpact();
    if (muted) return;
    _playFxKey('victory', volume: 0.84);
  }

  void playDefeat() {
    HapticFeedback.mediumImpact();
    if (muted) return;
    _playFxKey('defeat', volume: 0.80);
  }

  // ---------- Lively Male Announcer Voice Calls ----------

  String? _colorVoiceKey(UnoColor color) {
    switch (color) {
      case UnoColor.red:
        return 'vo_red';
      case UnoColor.blue:
        return 'vo_blue';
      case UnoColor.green:
        return 'vo_green';
      case UnoColor.yellow:
        return 'vo_yellow';
      case UnoColor.wild:
        return null;
    }
  }

  String _drawStackVoiceKey(int count) {
    if (count >= 8) return 'vo_draw_eight';
    if (count >= 6) return 'vo_draw_six';
    if (count >= 4) return 'vo_draw_four';
    return 'vo_draw_two';
  }

  void announceSkip() {
    _enqueueVoiceSequence([(key: 'vo_skip', holdMs: 560)]);
  }

  void announceReverse() {
    _enqueueVoiceSequence([(key: 'vo_reverse', holdMs: 680)]);
  }

  void announceDrawStack(int pendingCount) {
    _enqueueVoiceSequence([(key: _drawStackVoiceKey(pendingCount), holdMs: 740)]);
  }

  void announceWildColor(UnoColor chosenColor) {
    final ck = _colorVoiceKey(chosenColor);
    _enqueueVoiceSequence([
      (key: 'vo_wild', holdMs: 560),
      if (ck != null) (key: ck, holdMs: 540),
    ]);
  }

  void announceWildDrawFour(int pendingCount, UnoColor chosenColor) {
    final ck = _colorVoiceKey(chosenColor);
    _enqueueVoiceSequence([
      (key: _drawStackVoiceKey(pendingCount < 4 ? 4 : pendingCount), holdMs: 740),
      if (ck != null) (key: ck, holdMs: 540),
    ]);
  }

  void announceUno() {
    _enqueueVoiceSequence([(key: 'vo_uno', holdMs: 640)]);
  }

  void announceCaught() {
    _enqueueVoiceSequence([(key: 'vo_caught', holdMs: 1150)]);
  }

  void announceWinner() {
    _enqueueVoiceSequence([(key: 'vo_winner', holdMs: 720)]);
  }

  void _enqueueVoiceSequence(List<({String key, int holdMs})> clips) {
    if (_disposed || muted || !voiceEnabled || clips.isEmpty) return;
    // Latest dramatic call preempts any stale queued clip so announcer stays snappy
    _voiceEpoch++;
    _voiceQueue
      ..clear()
      ..addAll(clips);
    if (!_drainingVoice) {
      unawaited(_drainVoiceQueue());
    }
  }

  Future<void> _drainVoiceQueue() async {
    final vp = _voicePlayer;
    if (vp == null || _disposed) return;
    _drainingVoice = true;
    await _playersConfigured;
    if (_disposed) {
      _drainingVoice = false;
      return;
    }

    await _setBgmDucked(true);
    try {
      while (_voiceQueue.isNotEmpty && !_disposed && !muted && voiceEnabled) {
        final item = _voiceQueue.removeAt(0);
        final myEpoch = _voiceEpoch;
        final path = _resolvePath(item.key);
        if (path == null) continue;

        try {
          await vp.stop();
          if (_disposed || muted || !voiceEnabled || _voiceEpoch != myEpoch) {
            continue;
          }
          await vp.play(DeviceFileSource(path), volume: 0.96);
          await Future.delayed(Duration(milliseconds: item.holdMs));
        } catch (_) {}
      }
    } finally {
      _drainingVoice = false;
      if (!_disposed) {
        await Future.delayed(const Duration(milliseconds: 220));
        if (!_drainingVoice && !_disposed) {
          await _setBgmDucked(false);
        }
      }
    }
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
    _voiceQueue.clear();
    _boundVoices.clear();
    _busyVoices.clear();
    _voicePlayer?.dispose();
    _voicePlayer = null;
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
