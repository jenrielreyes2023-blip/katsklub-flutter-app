import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../config/api_config.dart';
import 'auth_service.dart';

/// Signed login for Tencent RTC. The secret key stays on the backend.
class CallCredentials {
  const CallCredentials({
    required this.sdkAppId,
    required this.userId,
    required this.userSig,
  });

  final int sdkAppId;
  final String userId;
  final String userSig;

  static CallCredentials? fromJson(Object? json) {
    if (json is! Map) return null;
    final sdkAppId = int.tryParse('${json['sdkAppId'] ?? ''}') ?? 0;
    final userId = '${json['userId'] ?? ''}'.trim();
    final userSig = '${json['userSig'] ?? ''}'.trim();
    if (sdkAppId <= 0 || userId.isEmpty || userSig.isEmpty) return null;
    return CallCredentials(
      sdkAppId: sdkAppId,
      userId: userId,
      userSig: userSig,
    );
  }
}

/// Fetches call credentials from `GET /api/calls/usersig` and keeps them in
/// memory, so starting or answering a call normally needs no extra request.
class CallCredentialService {
  CallCredentialService({http.Client? client, AuthService? authService})
      : _client = client ?? http.Client(),
        _authService = authService ?? AuthService();

  static final CallCredentialService instance = CallCredentialService();

  /// The backend signs for 24 hours. Measured from the time of the request, so
  /// a wrong phone clock does not matter.
  static const Duration _maxAge = Duration(hours: 12);
  static const Duration _timeout = Duration(seconds: 6);

  final http.Client _client;
  final AuthService _authService;

  CallCredentials? _cached;
  final Stopwatch _age = Stopwatch();
  Future<CallCredentials?>? _inFlight;
  String? _inFlightToken;
  String? _cachedToken;

  /// Returns null when the user is logged out or the server cannot be reached.
  Future<CallCredentials?> get() async {
    final token = await _authService.getToken();
    if (token == null || token.isEmpty) return null;

    // Tied to the login token, so switching accounts never reuses a signature
    if (_cached != null && _cachedToken == token && _age.elapsed < _maxAge) {
      return _cached;
    }
    final pending = _inFlight;
    if (pending != null && _inFlightToken == token) return pending;

    final request = _fetchWithRetry(token);
    _inFlight = request;
    _inFlightToken = token;
    try {
      final fresh = await request;
      if (fresh != null && identical(_inFlight, request)) {
        _cached = fresh;
        _cachedToken = token;
        _age
          ..reset()
          ..start();
      }
      return fresh;
    } finally {
      if (identical(_inFlight, request)) {
        _inFlight = null;
        _inFlightToken = null;
      }
    }
  }

  void clear() {
    _cached = null;
    _cachedToken = null;
  }

  Future<CallCredentials?> _fetchWithRetry(String token) async {
    for (var attempt = 0; attempt < 2; attempt++) {
      try {
        final response = await _client.get(
          ApiConfig.uri('/api/calls/usersig'),
          headers: {
            'Accept': 'application/json',
            'Authorization': 'Bearer $token',
          },
        ).timeout(_timeout);
        if (response.statusCode == 200) {
          return CallCredentials.fromJson(jsonDecode(response.body));
        }
        debugPrint('[TRTC] usersig returned ${response.statusCode}');
        if (response.statusCode < 500) return null;
      } catch (e) {
        debugPrint('[TRTC] usersig request failed: $e');
      }
    }
    return null;
  }
}
