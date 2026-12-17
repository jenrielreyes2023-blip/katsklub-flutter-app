import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:socket_io_client/socket_io_client.dart' as io;

import '../config/api_config.dart';
import 'auth_service.dart';

class PresenceState {
  const PresenceState({
    required this.userId,
    required this.isOnline,
    this.lastSeenAt,
    this.fetchedAt,
    this.activeVoiceRoomId,
    this.activeVoiceRoomTitle,
  });

  final String userId;
  final bool isOnline;
  final DateTime? lastSeenAt;
  final DateTime? fetchedAt;
  final int? activeVoiceRoomId;
  final String? activeVoiceRoomTitle;

  bool get isInVoiceRoom => activeVoiceRoomId != null && activeVoiceRoomId! > 0;

  PresenceState copyWith({
    bool? isOnline,
    DateTime? lastSeenAt,
    DateTime? fetchedAt,
    int? activeVoiceRoomId,
    String? activeVoiceRoomTitle,
    bool clearVoiceRoom = false,
  }) {
    return PresenceState(
      userId: userId,
      isOnline: isOnline ?? this.isOnline,
      lastSeenAt: lastSeenAt ?? this.lastSeenAt,
      fetchedAt: fetchedAt ?? this.fetchedAt,
      activeVoiceRoomId:
          clearVoiceRoom ? null : (activeVoiceRoomId ?? this.activeVoiceRoomId),
      activeVoiceRoomTitle: clearVoiceRoom
          ? null
          : (activeVoiceRoomTitle ?? this.activeVoiceRoomTitle),
    );
  }
}

class PresenceService {
  PresenceService._();

  static final ValueNotifier<Map<String, PresenceState>> presenceNotifier =
      ValueNotifier<Map<String, PresenceState>>(
    const <String, PresenceState>{},
  );

  static io.Socket? _socket;
  static Timer? _heartbeatTimer;
  static final Set<String> _pendingFetch = <String>{};
  static Timer? _fetchDebounce;

  static void attach(io.Socket socket) {
    if (_socket != null && !identical(_socket, socket)) {
      _socket?.off('presence:user');
      _socket?.off('connect');
    }
    _socket = socket;
    socket.off('presence:user');

    socket.on('presence:user', (payload) {
      if (payload is! Map) return;
      final map = Map<String, dynamic>.from(
        payload.map((k, v) => MapEntry(k.toString(), v)),
      );
      _applyPresence(map);
    });

    socket.on('connect', (_) {
      final s = _socket;
      if (s != null && s.connected) {
        s.emit('presence:heartbeat');
      }
      if (presenceNotifier.value.isNotEmpty) {
        refreshAll(presenceNotifier.value.keys);
      }
    });

    _heartbeatTimer?.cancel();
    _heartbeatTimer = Timer.periodic(
      const Duration(seconds: 25),
      (_) {
        final s = _socket;
        if (s != null && s.connected) {
          s.emit('presence:heartbeat');
        }
      },
    );
  }

  static void detach() {
    _heartbeatTimer?.cancel();
    _heartbeatTimer = null;
    _fetchDebounce?.cancel();
    _fetchDebounce = null;
    _pendingFetch.clear();
    _socket?.off('presence:user');
    _socket = null;
  }

  static PresenceState? presenceFor(String userId) {
    return presenceNotifier.value[userId];
  }

  /// Request presence for a user. Batched + debounced so multiple widgets
  /// asking near-simultaneously share one HTTP call.
  static void ensureLoaded(String userId, {bool force = false}) {
    if (userId.isEmpty) return;
    final existing = presenceNotifier.value[userId];
    if (!force && existing != null && existing.fetchedAt != null) {
      final age = DateTime.now().difference(existing.fetchedAt!);
      if (age < const Duration(seconds: 45)) {
        return;
      }
    }
    _pendingFetch.add(userId);
    _fetchDebounce?.cancel();
    _fetchDebounce = Timer(const Duration(milliseconds: 120), _flushFetch);
  }

  static void refresh(String userId) {
    ensureLoaded(userId, force: true);
  }

  static void refreshAll(Iterable<String> userIds) {
    for (final id in userIds) {
      if (id.isNotEmpty) {
        _pendingFetch.add(id);
      }
    }
    _fetchDebounce?.cancel();
    _fetchDebounce = Timer(const Duration(milliseconds: 120), _flushFetch);
  }

  static Future<void> _flushFetch() async {
    if (_pendingFetch.isEmpty) return;
    final ids = _pendingFetch.toList(growable: false);
    _pendingFetch.clear();

    try {
      final token = await AuthService().getToken();
      if (token == null) return;
      final uri = ApiConfig.uri(
        '/api/presence?userIds=${Uri.encodeComponent(ids.join(','))}',
      );
      final response = await http.get(
        uri,
        headers: {'Authorization': 'Bearer $token'},
      );
      if (response.statusCode != 200) return;
      final body = jsonDecode(response.body);
      if (body is! Map) return;
      final list = body['presence'];
      if (list is! List) return;

      final current = presenceNotifier.value;
      final next = Map<String, PresenceState>.from(current);
      var changed = false;
      for (final entry in list) {
        if (entry is! Map) continue;
        final map = Map<String, dynamic>.from(
          entry.map((k, v) => MapEntry(k.toString(), v)),
        );
        final state = _stateFromMap(map);
        if (state != null) {
          final prev = current[state.userId];
          if (prev == null ||
              prev.isOnline != state.isOnline ||
              prev.lastSeenAt != state.lastSeenAt ||
              prev.activeVoiceRoomId != state.activeVoiceRoomId ||
              prev.activeVoiceRoomTitle != state.activeVoiceRoomTitle) {
            changed = true;
          }
          next[state.userId] = state;
        }
      }
      if (changed) {
        presenceNotifier.value = Map.unmodifiable(next);
      }
    } catch (_) {
      // Silent — presence is best-effort.
    }
  }

  static void _applyPresence(Map<String, dynamic> map) {
    final current = presenceNotifier.value;
    final userId = map['userId']?.toString() ?? '';
    final prev = current[userId];
    final hasVrField = map.containsKey('activeVoiceRoomId') ||
        map.containsKey('active_voice_room_id');
    final parsed = _stateFromMap(
      map,
      fallbackVoiceRoomId: hasVrField ? null : prev?.activeVoiceRoomId,
      fallbackVoiceRoomTitle: hasVrField ? null : prev?.activeVoiceRoomTitle,
    );
    if (parsed == null) return;
    if (prev != null &&
        prev.isOnline == parsed.isOnline &&
        prev.lastSeenAt == parsed.lastSeenAt &&
        prev.activeVoiceRoomId == parsed.activeVoiceRoomId &&
        prev.activeVoiceRoomTitle == parsed.activeVoiceRoomTitle) {
      return;
    }
    final next = Map<String, PresenceState>.from(current);
    next[parsed.userId] = parsed;
    presenceNotifier.value = Map.unmodifiable(next);
  }

  static PresenceState? _stateFromMap(
    Map<String, dynamic> map, {
    int? fallbackVoiceRoomId,
    String? fallbackVoiceRoomTitle,
  }) {
    final userId = map['userId']?.toString() ?? '';
    if (userId.isEmpty) return null;
    final isOnline = map['isOnline'] == true;
    DateTime? lastSeenAt;
    final raw = map['lastSeenAt']?.toString() ?? map['lastSeen']?.toString();
    if (raw != null && raw.isNotEmpty) {
      lastSeenAt = DateTime.tryParse(raw);
    }
    final rawVrId = map['activeVoiceRoomId'] ?? map['active_voice_room_id'];
    int? vrId;
    if (rawVrId is int) {
      vrId = rawVrId > 0 ? rawVrId : null;
    } else if (rawVrId != null) {
      final parsedId = int.tryParse(rawVrId.toString());
      vrId = (parsedId != null && parsedId > 0) ? parsedId : null;
    } else {
      vrId = fallbackVoiceRoomId;
    }
    final rawVrTitle =
        (map['activeVoiceRoomTitle'] ?? map['active_voice_room_title'])
            ?.toString()
            .trim();
    final vrTitle = (rawVrTitle != null && rawVrTitle.isNotEmpty)
        ? rawVrTitle
        : (vrId != null ? fallbackVoiceRoomTitle : null);

    return PresenceState(
      userId: userId,
      isOnline: isOnline,
      lastSeenAt: lastSeenAt,
      fetchedAt: DateTime.now(),
      activeVoiceRoomId: vrId,
      activeVoiceRoomTitle: vrTitle,
    );
  }
}
