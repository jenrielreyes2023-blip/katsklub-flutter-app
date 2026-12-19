import 'package:flutter/foundation.dart';
import 'package:audioplayers/audioplayers.dart';

class GameSoundService {
  GameSoundService._();

  static const String _correctAsset = 'sounds/message_in.mp3';
  static const String _wrongAsset = 'sounds/message_out.mp3';

  static bool _initialized = false;
  static AudioPlayer? _sfxPlayer;

  static Future<void> ensureInitialized() async {
    if (_initialized) return;
    _initialized = true;
    _sfxPlayer ??= AudioPlayer()
      ..positionUpdater = null
      ..setPlayerMode(PlayerMode.lowLatency)
      ..setReleaseMode(ReleaseMode.stop);
    debugPrint("GameSoundService: Initialized");
  }

  // Fire-and-forget sound playback using a reused leak-free AudioPlayer
  static Future<void> playCorrect() async {
    _playSound(_correctAsset, 1.0);
  }

  static Future<void> playWrong() async {
    _playSound(_wrongAsset, 1.0);
  }

  static Future<void> playTimeout() async {
    _playSound(_wrongAsset, 0.8);
  }

  static Future<void> playResults() async {
    _playSound(_correctAsset, 1.0);
  }

  static void _playSound(String asset, double volume) async {
    try {
      final player = _sfxPlayer ??= AudioPlayer()
        ..positionUpdater = null
        ..setPlayerMode(PlayerMode.lowLatency)
        ..setReleaseMode(ReleaseMode.stop);
      await player.stop();
      await player.setVolume(volume);
      await player.play(AssetSource(asset), mode: PlayerMode.lowLatency);
      debugPrint("GameSoundService: Playing $asset at volume $volume");
    } catch (e) {
      debugPrint("GameSoundService._playSound error: $e");
    }
  }
}
