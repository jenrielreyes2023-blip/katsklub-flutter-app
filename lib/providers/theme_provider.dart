import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../config/api_config.dart';
import '../models/remote_theme_config.dart';

class ThemeProvider extends ChangeNotifier {
  static const String _remoteThemeCacheKey = 'remote_app_theme_json_v1';
  static ThemeProvider? _instance;
  static ThemeProvider? get instance => _instance;

  ThemeProvider() {
    _instance = this;
    _loadThemeMode();
    _initRemoteTheme();
  }

  ThemeMode _themeMode = ThemeMode.system;
  RemoteThemeConfig _remoteTheme = RemoteThemeConfig.defaultTheme;

  ThemeMode get themeMode => _themeMode;
  RemoteThemeConfig get remoteTheme => _remoteTheme;

  bool get isDarkMode {
    if (_themeMode == ThemeMode.system) {
      return WidgetsBinding.instance.platformDispatcher.platformBrightness == Brightness.dark;
    }
    return _themeMode == ThemeMode.dark;
  }

  Future<void> toggleTheme(bool dark) async {
    _themeMode = dark ? ThemeMode.dark : ThemeMode.light;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('theme_mode', dark ? 'dark' : 'light');
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    _themeMode = mode;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    if (mode == ThemeMode.system) {
      await prefs.remove('theme_mode');
    } else {
      await prefs.setString('theme_mode', mode == ThemeMode.dark ? 'dark' : 'light');
    }
  }

  Future<void> _loadThemeMode() async {
    final prefs = await SharedPreferences.getInstance();
    if (prefs.containsKey('is_dark_mode') && !prefs.containsKey('theme_mode')) {
      await prefs.remove('is_dark_mode');
    }
    final savedMode = prefs.getString('theme_mode');
    if (savedMode == 'dark') {
      _themeMode = ThemeMode.dark;
    } else if (savedMode == 'light') {
      _themeMode = ThemeMode.light;
    } else {
      _themeMode = ThemeMode.system;
    }
    notifyListeners();
  }

  Future<void> _initRemoteTheme() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final cachedRaw = prefs.getString(_remoteThemeCacheKey);
      if (cachedRaw != null && cachedRaw.isNotEmpty) {
        final decoded = jsonDecode(cachedRaw);
        if (decoded is Map<String, dynamic>) {
          _remoteTheme = RemoteThemeConfig.fromJson(decoded);
          notifyListeners();
        }
      }
    } catch (_) {
      // Offline / corrupted cache: keep defaultTheme
    }

    unawaited(syncRemoteTheme());
  }

  Future<void> syncRemoteTheme() async {
    try {
      final uri = Uri.parse('${ApiConfig.apiBaseUrl}/api/app-theme');
      final response = await http.get(uri).timeout(const Duration(seconds: 8));
      if (response.statusCode == 200) {
        final decoded = jsonDecode(response.body);
        if (decoded is Map<String, dynamic> && decoded['theme'] is Map<String, dynamic>) {
          await applyRemoteTheme(
            RemoteThemeConfig.fromJson(
              Map<String, dynamic>.from(decoded['theme'] as Map),
            ),
          );
        }
      }
    } catch (_) {
      // Offline or timeout: silently retain cached/default theme
    }
  }

  Future<void> applyRemoteTheme(RemoteThemeConfig next) async {
    _remoteTheme = next;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_remoteThemeCacheKey, jsonEncode(next.toJson()));
    } catch (_) {}
  }

  static void applyRemoteThemePayload(dynamic payload) {
    if (payload is! Map) return;
    final rawTheme = payload['theme'] is Map ? payload['theme'] : payload;
    if (rawTheme is! Map) return;
    final parsed = RemoteThemeConfig.fromJson(
      Map<String, dynamic>.from(rawTheme),
    );
    _instance?.applyRemoteTheme(parsed);
  }
}
