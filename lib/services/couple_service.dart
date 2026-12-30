import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../config/api_config.dart';
import '../models/couple.dart';
import 'auth_service.dart';

enum ProposalReply { accept, decline, cancel }

enum BreakupAction { ask, agree, cancel }

class CoupleException implements Exception {
  const CoupleException(this.message);

  final String message;
}

class CoupleService {
  CoupleService({http.Client? client}) : _client = client;

  final http.Client? _client;

  /// What the signed-in account sees on this profile. Null when the profile is
  /// not there for them.
  Future<CoupleState?> load(String username) async {
    final data = await _send(
      'GET',
      '/api/users/${Uri.encodeComponent(username)}/couple',
    );
    if (data == null) return null;
    try {
      return CoupleState.fromJson(data);
    } catch (e) {
      debugPrint('[Couple] Unexpected answer: $e');
      throw const CoupleException(_failed);
    }
  }

  /// [ring] carries the price that was shown, so nobody pays another one.
  Future<void> propose(String username, CoupleRing ring) => _send(
        'POST',
        '/api/couple/propose',
        {'username': username, 'ringKey': ring.key, 'price': ring.price},
      );

  Future<void> answer(CoupleProposal proposal, ProposalReply reply) =>
      _send('POST', '/api/couple/proposals/${proposal.id}/${reply.name}');

  /// Buys a ring from the Shop and stores it unused in My Inventory.
  Future<void> buyRingToBag(CoupleRing ring) => _send(
        'POST',
        '/api/couple/rings/buy',
        {'ringKey': ring.key, 'price': ring.price},
      );

  /// Adds another ring to the active couple's Ring Box (uses Inventory bag first).
  Future<void> buyRing(CoupleRing ring) => _send(
        'POST',
        '/api/couple/rings',
        {'ringKey': ring.key, 'price': ring.price},
      );

  /// Sends a real Blessing Gift to the Couple Home of [username].
  Future<void> sendBlessing(String username, CoupleBlessingGift gift) => _send(
        'POST',
        '/api/couple/bless',
        {'username': username, 'giftKey': gift.key, 'price': gift.price},
      );

  Future<void> updateSettings({
    String? backgroundImageDataUrl,
    String? backgroundUrl,
    String? giftPermission,
    String? equippedRing,
  }) {
    final body = <String, Object>{};
    if (backgroundImageDataUrl != null) {
      body['backgroundImageDataUrl'] = backgroundImageDataUrl;
    }
    if (backgroundUrl != null) body['backgroundUrl'] = backgroundUrl;
    if (giftPermission != null) body['giftPermission'] = giftPermission;
    if (equippedRing != null) body['equippedRing'] = equippedRing;
    return _send('PATCH', '/api/couple/settings', body);
  }

  Future<void> breakup(BreakupAction action) =>
      _send('POST', '/api/couple/breakup', {'action': action.name});

  static const _failed = 'Something went wrong. Please try again';

  Future<Map<String, dynamic>?> _send(
    String method,
    String path, [
    Map<String, Object>? body,
  ]) async {
    final token = await AuthService().getToken();
    final client = _client ?? http.Client();
    try {
      final request = http.Request(method, ApiConfig.uri(path))
        ..headers['Accept'] = 'application/json';
      if (token != null && token.isNotEmpty) {
        request.headers['Authorization'] = 'Bearer $token';
      }
      if (body != null) {
        request.headers['Content-Type'] = 'application/json';
        request.body = jsonEncode(body);
      }
      final response = await http.Response.fromStream(await client.send(request))
          .timeout(const Duration(seconds: 20));
      if (method == 'GET' && response.statusCode == 404) return null;
      final data = jsonDecode(response.body);
      if (data is Map<String, dynamic>) {
        if (response.statusCode == 200 && data['ok'] == true) return data;
        if (response.statusCode < 500 && data['error'] is String) {
          throw CoupleException(data['error'] as String);
        }
      }
      throw const CoupleException(_failed);
    } on CoupleException {
      rethrow;
    } catch (e) {
      debugPrint('[Couple] $path: $e');
      throw const CoupleException('No connection. Please try again');
    } finally {
      if (_client == null) client.close();
    }
  }
}
