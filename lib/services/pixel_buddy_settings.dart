import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Local-only preference for the animated pixel name buddies shown beside
/// owner, admin, and author names. Defaults to on; persisted via
/// SharedPreferences so the choice survives restarts.
class PixelBuddySettings {
  static const String _kEnabledKey = 'katsklub_pixel_name_buddies_enabled';

  static final ValueNotifier<bool> enabled = ValueNotifier<bool>(true);

  static Future<void> init() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      enabled.value = prefs.getBool(_kEnabledKey) ?? true;
    } catch (_) {
      enabled.value = true;
    }
  }

  static Future<void> setEnabled(bool value) async {
    enabled.value = value;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_kEnabledKey, value);
    } catch (_) {}
  }
}
