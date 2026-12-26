import 'package:flutter/material.dart';

enum UnoColor { red, blue, green, yellow, wild }

enum UnoCardType { number, skip, reverse, drawTwo, wild, wildDrawFour }

class UnoCard {
  const UnoCard({
    required this.id,
    required this.color,
    required this.type,
    this.value,
  });

  final int id;
  final UnoColor color;
  final UnoCardType type;
  final int? value;

  bool get isWild => color == UnoColor.wild;

  int get points {
    if (type == UnoCardType.number) return value ?? 0;
    if (type == UnoCardType.wild || type == UnoCardType.wildDrawFour) return 50;
    return 20;
  }

  String get cornerLabel {
    switch (type) {
      case UnoCardType.number:
        return '${value ?? 0}';
      case UnoCardType.skip:
        return '⊘';
      case UnoCardType.reverse:
        return '⇄';
      case UnoCardType.drawTwo:
        return '+2';
      case UnoCardType.wild:
        return 'W';
      case UnoCardType.wildDrawFour:
        return '+4';
    }
  }

  String get displayName {
    final colPrefix = color == UnoColor.wild ? '' : '${unoColorLabel(color)} ';
    switch (type) {
      case UnoCardType.number:
        return '$colPrefix${value ?? 0}';
      case UnoCardType.skip:
        return '${colPrefix}Skip';
      case UnoCardType.reverse:
        return '${colPrefix}Reverse';
      case UnoCardType.drawTwo:
        return '$colPrefix+2';
      case UnoCardType.wild:
        return 'Wild';
      case UnoCardType.wildDrawFour:
        return 'Wild +4';
    }
  }

  static UnoCard fromJson(Map<String, dynamic> j) {
    final color = parseUnoColor(j['color']?.toString());
    final type = parseUnoCardType(j['type']?.toString());
    return UnoCard(
      id: (j['id'] as num?)?.toInt() ?? 0,
      color: color,
      type: type,
      value: (j['value'] as num?)?.toInt(),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'color': color.name,
        'type': type.name,
        'value': value,
      };
}

UnoColor parseUnoColor(String? raw) {
  switch (raw) {
    case 'red':
      return UnoColor.red;
    case 'blue':
      return UnoColor.blue;
    case 'green':
      return UnoColor.green;
    case 'yellow':
      return UnoColor.yellow;
    default:
      return UnoColor.wild;
  }
}

UnoCardType parseUnoCardType(String? raw) {
  switch (raw) {
    case 'skip':
      return UnoCardType.skip;
    case 'reverse':
      return UnoCardType.reverse;
    case 'drawTwo':
      return UnoCardType.drawTwo;
    case 'wild':
      return UnoCardType.wild;
    case 'wildDrawFour':
      return UnoCardType.wildDrawFour;
    default:
      return UnoCardType.number;
  }
}

String unoColorLabel(UnoColor c) {
  switch (c) {
    case UnoColor.red:
      return 'Red';
    case UnoColor.blue:
      return 'Blue';
    case UnoColor.green:
      return 'Green';
    case UnoColor.yellow:
      return 'Yellow';
    case UnoColor.wild:
      return 'Wild';
  }
}

Color unoPrimaryColor(UnoColor c) {
  switch (c) {
    case UnoColor.red:
      return const Color(0xFFE53935);
    case UnoColor.blue:
      return const Color(0xFF1E88E5);
    case UnoColor.green:
      return const Color(0xFF2E9F4E);
    case UnoColor.yellow:
      return const Color(0xFFF5B21A);
    case UnoColor.wild:
      return const Color(0xFF1A1C28);
  }
}

Color unoLightColor(UnoColor c) {
  switch (c) {
    case UnoColor.red:
      return const Color(0xFFFF6B5B);
    case UnoColor.blue:
      return const Color(0xFF4FC3F7);
    case UnoColor.green:
      return const Color(0xFF56D479);
    case UnoColor.yellow:
      return const Color(0xFFFFDE59);
    case UnoColor.wild:
      return const Color(0xFF34384E);
  }
}

Color unoDarkColor(UnoColor c) {
  switch (c) {
    case UnoColor.red:
      return const Color(0xFFA71B20);
    case UnoColor.blue:
      return const Color(0xFF0E4FA8);
    case UnoColor.green:
      return const Color(0xFF156B31);
    case UnoColor.yellow:
      return const Color(0xFFC47A00);
    case UnoColor.wild:
      return const Color(0xFF0D0F18);
  }
}

class UnoSeatProfile {
  const UnoSeatProfile({
    required this.seatIndex,
    required this.name,
    required this.avatarUrl,
    this.avatarFrame,
    this.isHuman = false,
    this.isBot = false,
    this.isConnected = true,
    required this.accentColor,
  });

  final int seatIndex;
  final String name;
  final String avatarUrl;
  final String? avatarFrame;
  final bool isHuman;
  final bool isBot;
  final bool isConnected;
  final Color accentColor;
}
