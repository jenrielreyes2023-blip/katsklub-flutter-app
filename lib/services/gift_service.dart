import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../config/api_config.dart';
import '../models/gift_wall.dart';
import 'auth_service.dart';

enum GiftHistoryKind { received, sent }

class GiftException implements Exception {
  const GiftException(this.message);

  final String message;
}

class GiftService {
  GiftService({http.Client? client}) : _client = client;

  final http.Client? _client;

  Future<GiftWall> loadWall(String username) async {
    final data = await _get(
      '/api/users/${Uri.encodeComponent(username)}/gift-wall',
    );
    return _read(() => GiftWall.fromJson(data['wall'] as Map<String, dynamic>));
  }

  /// Always the history of the signed-in account.
  Future<GiftRecordPage> loadHistory(
    GiftHistoryKind kind, {
    String? before,
  }) async {
    final data = await _get(
      '/api/me/gifts?kind=${kind.name}${before == null ? '' : '&before=$before'}',
    );
    return _read(
      () => GiftRecordPage(
        items: [
          for (final item in data['items'] as List)
            GiftRecord.fromJson(item as Map<String, dynamic>),
        ],
        total: (data['total'] as num?)?.toInt(),
        next: data['next'] as String?,
      ),
    );
  }

  T _read<T>(T Function() parse) {
    try {
      return parse();
    } catch (e) {
      debugPrint('[Gifts] Unexpected answer: $e');
      throw const GiftException('Something went wrong. Please try again');
    }
  }

  Future<Map<String, dynamic>> _get(String path) async {
    final token = await AuthService().getToken();
    final client = _client ?? http.Client();
    try {
      final response = await client.get(
        ApiConfig.uri(path),
        headers: {
          'Accept': 'application/json',
          if (token != null && token.isNotEmpty)
            'Authorization': 'Bearer $token',
        },
      ).timeout(const Duration(seconds: 12));
      final data = jsonDecode(response.body);
      if (response.statusCode == 200 &&
          data is Map<String, dynamic> &&
          data['ok'] == true) {
        return data;
      }
      throw const GiftException('Something went wrong. Please try again');
    } on GiftException {
      rethrow;
    } catch (e) {
      debugPrint('[Gifts] $path: $e');
      throw const GiftException('No connection. Please try again');
    } finally {
      if (_client == null) client.close();
    }
  }
}
