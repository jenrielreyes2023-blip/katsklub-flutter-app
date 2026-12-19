import 'package:flutter/foundation.dart';
import 'package:audioplayers/audioplayers.dart';

class MessageSoundService {
  MessageSoundService._();

  static const String _incomingAsset = 'sounds/ReceivedMessage.m4a';
  static const String _outgoingAsset = 'sounds/SentMessage.m4a';
  static const String _messageAlertAsset = 'sounds/Alert_3rdParty_Haptic.m4a';
  static const String _notificationAsset = 'sounds/notification_in.mp3';

  static AudioPlayer? _incomingPlayer;
  static AudioPlayer? _outgoingPlayer;
  static AudioPlayer? _messageAlertPlayer;
  static AudioPlayer? _notificationPlayer;
  static bool _initialized = false;

  static Future<void> ensureInitialized() async {
    if (_initialized) return;
    _initialized = true;
    try {
      _incomingPlayer = AudioPlayer()..positionUpdater = null;
      _outgoingPlayer = AudioPlayer()..positionUpdater = null;
      _messageAlertPlayer = AudioPlayer()..positionUpdater = null;
      _notificationPlayer = AudioPlayer()..positionUpdater = null;
      debugPrint("MessageSoundService: Initialized");
    } catch (e) {
      debugPrint("MessageSoundService init error: $e");
    }
  }

  static Future<void> playIncoming() async {
    try {
      final player = _incomingPlayer ?? (AudioPlayer()..positionUpdater = null);
      await player.stop();
      await player.play(AssetSource(_incomingAsset));
      debugPrint("MessageSoundService: Playing incoming sound");
    } catch (e, stack) {
      debugPrint("MessageSoundService.playIncoming error: $e\n$stack");
    }
  }

  static Future<void> playOutgoing() async {
    try {
      final player = _outgoingPlayer ?? (AudioPlayer()..positionUpdater = null);
      await player.stop();
      await player.play(AssetSource(_outgoingAsset));
      debugPrint("MessageSoundService: Playing outgoing sound");
    } catch (e, stack) {
      debugPrint("MessageSoundService.playOutgoing error: $e\n$stack");
    }
  }

  static Future<void> playMessageAlert() async {
    try {
      final player =
          _messageAlertPlayer ?? (AudioPlayer()..positionUpdater = null);
      await player.stop();
      await player.play(AssetSource(_messageAlertAsset));
      debugPrint("MessageSoundService: Playing message alert sound");
    } catch (e, stack) {
      debugPrint("MessageSoundService.playMessageAlert error: $e\n$stack");
    }
  }

  static Future<void> playNotification() async {
    try {
      final player =
          _notificationPlayer ?? (AudioPlayer()..positionUpdater = null);
      await player.stop();
      await player.play(AssetSource(_notificationAsset));
      debugPrint("MessageSoundService: Playing notification sound");
    } catch (e, stack) {
      debugPrint("MessageSoundService.playNotification error: $e\n$stack");
    }
  }
}
