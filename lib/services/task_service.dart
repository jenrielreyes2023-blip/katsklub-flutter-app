import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../config/api_config.dart';
import '../models/task_status.dart';
import 'auth_service.dart';

enum TaskKind { daily, growth }

class TaskException implements Exception {
  const TaskException(this.message);

  final String message;
}

/// Daily and Growth tasks. The server counts everything and pays the rewards.
class TaskService {
  TaskService({http.Client? client}) : _client = client;

  final http.Client? _client;

  /// The last status received, also used for the dot in the menu.
  static final ValueNotifier<TaskStatus?> statusNotifier =
      ValueNotifier<TaskStatus?>(null);

  static int _session = 0;

  /// Forgets the tasks of the previous account.
  static void clear() {
    _session++;
    statusNotifier.value = null;
  }

  Future<TaskStatus> load() async {
    final session = _session;
    final data = await _send('GET', '/api/tasks');
    final status = _readStatus(data);
    if (session == _session) statusNotifier.value = status;
    return status;
  }

  Future<List<BadgeGoal>> loadBadges() async =>
      BadgeGoal.listFrom((await _send('GET', '/api/badges'))['badges']);

  Future<TaskReward> claim(TaskKind kind, String key) async {
    final session = _session;
    final data = await _send('POST', '/api/tasks/claim', {
      'kind': kind.name,
      'key': key,
    });
    final status = _readStatus(data);
    if (session == _session) statusNotifier.value = status;
    final reward = data['reward'];
    return TaskReward(
      coins: reward is Map ? (reward['coins'] as num?)?.toInt() ?? 0 : 0,
      exp: reward is Map ? (reward['exp'] as num?)?.toInt() ?? 0 : 0,
    );
  }

  TaskStatus _readStatus(Map<String, dynamic> data) {
    final status = data['status'];
    if (status is! Map<String, dynamic>) {
      throw const TaskException('Could not load your tasks');
    }
    return TaskStatus.fromJson(status);
  }

  Future<Map<String, dynamic>> _send(
    String method,
    String path, [
    Map<String, dynamic>? body,
  ]) async {
    final token = await AuthService().getToken();
    if (token == null || token.isEmpty) {
      throw const TaskException('Please sign in again');
    }
    final headers = {
      'Accept': 'application/json',
      'Content-Type': 'application/json',
      'Authorization': 'Bearer $token',
    };
    final uri = ApiConfig.uri(path);
    final client = _client ?? http.Client();
    try {
      final response = await (method == 'POST'
              ? client.post(uri, headers: headers, body: jsonEncode(body))
              : client.get(uri, headers: headers))
          .timeout(const Duration(seconds: 12));
      final data = jsonDecode(response.body);
      if (data is Map<String, dynamic>) {
        if (response.statusCode == 200 && data['ok'] == true) return data;
        // Messages about a claim are written for the person using the app
        if (response.statusCode == 400 && data['error'] is String) {
          throw TaskException(data['error'] as String);
        }
      }
      throw const TaskException('Something went wrong. Please try again');
    } on TaskException {
      rethrow;
    } catch (e) {
      debugPrint('[Tasks] $method $path: $e');
      throw const TaskException('No connection. Please try again');
    } finally {
      if (_client == null) client.close();
    }
  }
}
