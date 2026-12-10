import 'package:flutter/material.dart';

class VoiceRoomBackgroundPreset {
  const VoiceRoomBackgroundPreset({
    required this.key,
    required this.name,
    required this.colors,
    this.begin = Alignment.topCenter,
    this.end = Alignment.bottomCenter,
  });

  final String key;
  final String name;
  final List<Color> colors;
  final Alignment begin;
  final Alignment end;

  BoxDecoration toDecoration() {
    if (colors.length == 1) {
      return BoxDecoration(color: colors.first);
    }
    return BoxDecoration(
      gradient: LinearGradient(
        begin: begin,
        end: end,
        colors: colors,
      ),
    );
  }
}

class VoiceRoomBackgrounds {
  static const List<VoiceRoomBackgroundPreset> presets = [
    VoiceRoomBackgroundPreset(
      key: 'cosmic_night',
      name: 'Brief',
      colors: [Color(0xFF2A2B30)],
    ),
    VoiceRoomBackgroundPreset(
      key: 'midnight_indigo',
      name: 'Midnight',
      colors: [Color(0xFF16192B), Color(0xFF242947), Color(0xFF121420)],
    ),
    VoiceRoomBackgroundPreset(
      key: 'ocean_deep',
      name: 'Ocean Deep',
      colors: [Color(0xFF0E2A3A), Color(0xFF16425B), Color(0xFF0B1E2B)],
    ),
    VoiceRoomBackgroundPreset(
      key: 'royal_velvet',
      name: 'Royal Velvet',
      colors: [Color(0xFF28183A), Color(0xFF3E2258), Color(0xFF1A1026)],
    ),
    VoiceRoomBackgroundPreset(
      key: 'sakura_dusk',
      name: 'Sakura Dusk',
      colors: [Color(0xFF3A1D2E), Color(0xFF532840), Color(0xFF22131D)],
    ),
    VoiceRoomBackgroundPreset(
      key: 'emerald_mist',
      name: 'Emerald Mist',
      colors: [Color(0xFF122B27), Color(0xFF1B433C), Color(0xFF0D1E1B)],
    ),
    VoiceRoomBackgroundPreset(
      key: 'warm_sunset',
      name: 'Warm Sunset',
      colors: [Color(0xFF3A2218), Color(0xFF563122), Color(0xFF211410)],
    ),
    VoiceRoomBackgroundPreset(
      key: 'obsidian',
      name: 'Obsidian',
      colors: [Color(0xFF121317), Color(0xFF1D1F26)],
    ),
  ];

  static VoiceRoomBackgroundPreset byKey(String? rawKey) {
    final normalized = (rawKey ?? '').trim().toLowerCase();
    for (final preset in presets) {
      if (preset.key == normalized || preset.name.toLowerCase() == normalized) {
        return preset;
      }
    }
    return presets.first;
  }
}
