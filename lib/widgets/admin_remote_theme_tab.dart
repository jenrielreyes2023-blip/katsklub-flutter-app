import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import '../config/api_config.dart';
import '../models/remote_theme_config.dart';
import '../providers/theme_provider.dart';

class AdminRemoteThemeTab extends StatefulWidget {
  const AdminRemoteThemeTab({
    required this.getToken,
    super.key,
  });

  final Future<String?> Function() getToken;

  @override
  State<AdminRemoteThemeTab> createState() => _AdminRemoteThemeTabState();
}

class _AdminRemoteThemeTabState extends State<AdminRemoteThemeTab> {
  RemoteThemeConfig _activeTheme =
      ThemeProvider.instance?.remoteTheme ?? RemoteThemeConfig.defaultTheme;
  List<RemoteThemeConfig> _presets = const [];
  bool _isLoading = true;
  bool _isSaving = false;
  String? _savingPresetKey;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadThemes();
  }

  Future<void> _loadThemes() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      final token = await widget.getToken();
      if (token == null || token.isEmpty) {
        if (!mounted) return;
        setState(() {
          _isLoading = false;
          _error = 'Missing admin token.';
        });
        return;
      }

      final uri = Uri.parse('${ApiConfig.apiBaseUrl}/api/admin/app-theme');
      final res = await http.get(
        uri,
        headers: {
          'Accept': 'application/json',
          'Authorization': 'Bearer $token',
        },
      ).timeout(const Duration(seconds: 10));

      if (!mounted) return;
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        final rawTheme = data['theme'];
        final rawPresets = data['presets'];
        setState(() {
          if (rawTheme is Map<String, dynamic>) {
            _activeTheme = RemoteThemeConfig.fromJson(rawTheme);
          }
          if (rawPresets is List) {
            _presets = rawPresets
                .whereType<Map<String, dynamic>>()
                .map(RemoteThemeConfig.fromJson)
                .toList(growable: false);
          }
          _isLoading = false;
        });
      } else {
        setState(() {
          _isLoading = false;
          _error = 'Failed to load themes (${res.statusCode}).';
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _error = 'Network error: $e';
      });
    }
  }

  Future<void> _applyPreset(RemoteThemeConfig preset) async {
    if (_isSaving) return;
    setState(() {
      _isSaving = true;
      _savingPresetKey = preset.themeKey;
    });

    try {
      final token = await widget.getToken();
      if (token == null || token.isEmpty) {
        throw Exception('Missing admin token');
      }

      final uri = Uri.parse('${ApiConfig.apiBaseUrl}/api/admin/app-theme');
      final res = await http
          .put(
            uri,
            headers: {
              'Accept': 'application/json',
              'Content-Type': 'application/json',
              'Authorization': 'Bearer $token',
            },
            body: jsonEncode({'presetKey': preset.themeKey}),
          )
          .timeout(const Duration(seconds: 10));

      if (!mounted) return;
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        final rawTheme = data['theme'];
        if (rawTheme is Map<String, dynamic>) {
          final updated = RemoteThemeConfig.fromJson(rawTheme);
          setState(() {
            _activeTheme = updated;
          });
          await ThemeProvider.instance?.applyRemoteTheme(updated);
        }
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              '${preset.emoji} ${preset.name} applied live to all users!',
            ),
            backgroundColor: const Color(0xFF15803D),
          ),
        );
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to update theme (${res.statusCode}).'),
            backgroundColor: Colors.red,
          ),
        );
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Error applying theme: $e'),
          backgroundColor: Colors.red,
        ),
      );
    } finally {
      if (mounted) {
        setState(() {
          _isSaving = false;
          _savingPresetKey = null;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                _error!,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.red),
              ),
              const SizedBox(height: 12),
              ElevatedButton.icon(
                onPressed: _loadThemes,
                icon: const Icon(Icons.refresh),
                label: const Text('Retry'),
              ),
            ],
          ),
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: _loadThemes,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  _activeTheme.partyGradientStart,
                  _activeTheme.partyGradientEnd,
                ],
              ),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'ACTIVE REMOTE THEME (OTA)',
                  style: TextStyle(
                    color: Colors.white70,
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.8,
                  ),
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Text(
                      _activeTheme.emoji,
                      style: const TextStyle(fontSize: 28),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _activeTheme.name,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 20,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          Text(
                            'Effect: ${_activeTheme.ambientEffect} · ${_activeTheme.icons.length} remote icons',
                            style: const TextStyle(
                              color: Colors.white70,
                              fontSize: 12,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          const Text(
            'Seasonal Theme Presets',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w800,
              color: Color(0xFF111827),
            ),
          ),
          const SizedBox(height: 4),
          const Text(
            'Switching a theme updates all online users immediately via Socket.IO — no APK reinstall required.',
            style: TextStyle(
              fontSize: 12.5,
              color: Color(0xFF6B7280),
            ),
          ),
          const SizedBox(height: 12),
          for (final preset in _presets) _buildPresetCard(preset),
        ],
      ),
    );
  }

  Widget _buildPresetCard(RemoteThemeConfig preset) {
    final isActive = _activeTheme.themeKey == preset.themeKey;
    final isThisSaving = _isSaving && _savingPresetKey == preset.themeKey;

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isActive ? preset.primaryColor : const Color(0xFFE5E7EB),
          width: isActive ? 2 : 1,
        ),
        boxShadow: const [
          BoxShadow(
            color: Color(0x0A000000),
            blurRadius: 6,
            offset: Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 42,
                height: 42,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: preset.primaryColor.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  preset.emoji,
                  style: const TextStyle(fontSize: 22),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          preset.name,
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF111827),
                          ),
                        ),
                        if (isActive) ...[
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: preset.primaryColor,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: const Text(
                              'ACTIVE',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 10,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      preset.description,
                      style: const TextStyle(
                        fontSize: 12,
                        color: Color(0xFF6B7280),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              _colorDot(preset.primaryColor),
              const SizedBox(width: 6),
              _colorDot(preset.accentColor),
              const SizedBox(width: 6),
              _colorDot(preset.headerBgLight),
              const SizedBox(width: 6),
              _colorDot(preset.headerBgDark),
              const SizedBox(width: 10),
              Text(
                '${preset.icons.length} icons · ${preset.ambientEffect}',
                style: const TextStyle(
                  fontSize: 11.5,
                  color: Color(0xFF6B7280),
                  fontWeight: FontWeight.w600,
                ),
              ),
              const Spacer(),
              ElevatedButton(
                onPressed: (isActive || _isSaving)
                    ? null
                    : () => _applyPreset(preset),
                style: ElevatedButton.styleFrom(
                  backgroundColor: preset.primaryColor,
                  foregroundColor: Colors.white,
                  disabledBackgroundColor: const Color(0xFFE5E7EB),
                  disabledForegroundColor: const Color(0xFF6B7280),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 8,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                child: isThisSaving
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : Text(
                        isActive ? 'Applied' : 'Activate',
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _colorDot(Color color) {
    return Container(
      width: 16,
      height: 16,
      decoration: BoxDecoration(
        color: color,
        shape: BoxShape.circle,
        border: Border.all(color: const Color(0xFFD1D5DB), width: 1),
      ),
    );
  }
}
