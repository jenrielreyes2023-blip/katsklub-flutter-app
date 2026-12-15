import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Manages the native Android Voice Room foreground service.
///
/// Keeps the voice room RTC connection and background audio active in the OS
/// using a high-priority, pinned ongoing notification without media session
/// controls or Spotify-like lockscreen player.
class VoiceRoomForegroundService {
  static const MethodChannel _channel =
      MethodChannel('com.katsklub.app/voice_room_service');

  static bool _isRunning = false;
  static String? _lastRoomId;
  static String? _lastTitle;
  static String? _lastText;

  /// Starts a pinned, high-priority ongoing Android foreground service notification.
  static Future<void> start({
    String? roomId,
    String? title,
    String? text,
  }) async {
    if (kIsWeb || !Platform.isAndroid) return;
    _isRunning = true;
    _lastRoomId = roomId;
    _lastTitle = title;
    _lastText = text;
    try {
      final defaultTitle = (roomId != null && roomId.isNotEmpty)
          ? 'In a voiceroom. ID: $roomId'
          : 'In a voiceroom.';
      final defaultText = 'Tap to return';
      await _channel.invokeMethod('start', {
        if (roomId != null && roomId.isNotEmpty) 'roomId': roomId,
        'title': title ?? defaultTitle,
        'text': text ?? defaultText,
      });
    } catch (e) {
      debugPrint('[VoiceRoomForegroundService] start error: $e');
    }
  }

  /// Re-invokes start() with the active room metadata so Android 11+ upgrades
  /// the running foreground service to include MICROPHONE once permission is granted.
  static Future<void> refresh() async {
    if (!_isRunning) return;
    await start(
      roomId: _lastRoomId,
      title: _lastTitle,
      text: _lastText,
    );
  }

  /// Stops the foreground service and clears the notification.
  static Future<void> stop() async {
    if (kIsWeb || !Platform.isAndroid) return;
    _isRunning = false;
    _lastRoomId = null;
    _lastTitle = null;
    _lastText = null;
    try {
      await _channel.invokeMethod('stop');
    } catch (e) {
      debugPrint('[VoiceRoomForegroundService] stop error: $e');
    }
  }
}
