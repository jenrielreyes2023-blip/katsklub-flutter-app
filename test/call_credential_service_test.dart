import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:katsklub_flutter/services/auth_service.dart';
import 'package:katsklub_flutter/services/call_credential_service.dart';

class _FakeAuth extends AuthService {
  String? token = 'token-1';

  @override
  Future<String?> getToken() async => token;
}

void main() {
  late _FakeAuth auth;
  late List<http.Request> requests;

  http.Response signed(String userId) => http.Response(
        jsonEncode({
          'ok': true,
          'sdkAppId': 123,
          'userId': userId,
          'userSig': 'sig-$userId',
        }),
        200,
      );

  CallCredentialService build(
    FutureOr<http.Response> Function(http.Request) reply,
  ) =>
      CallCredentialService(
        authService: auth,
        client: MockClient((request) async {
          requests.add(request);
          return reply(request);
        }),
      );

  setUp(() {
    auth = _FakeAuth();
    requests = [];
  });

  test('signs in with the login token and reuses the result', () async {
    final service = build((_) => signed('7'));
    final results = await Future.wait([service.get(), service.get()]);
    final later = await service.get();

    expect(results.map((r) => r?.userSig), ['sig-7', 'sig-7']);
    expect(later?.sdkAppId, 123);
    expect(requests, hasLength(1));
    expect(requests.single.url.path, '/api/calls/usersig');
    expect(requests.single.headers['Authorization'], 'Bearer token-1');
  });

  test('another account never gets the previous signature', () async {
    final service = build(
      (r) => signed(r.headers['Authorization'] == 'Bearer token-1' ? '7' : '8'),
    );
    expect((await service.get())?.userId, '7');
    auth.token = 'token-2';
    expect((await service.get())?.userId, '8');
    auth.token = null;
    expect(await service.get(), isNull);
  });

  test('retries a server error once', () async {
    var calls = 0;
    final service = build(
      (_) => ++calls == 1 ? http.Response('busy', 503) : signed('7'),
    );
    expect((await service.get())?.userId, '7');
    expect(requests, hasLength(2));
  });

  test('failures return null and are not remembered', () async {
    var reply = http.Response('no', 401);
    final service = build((_) => reply);
    expect(await service.get(), isNull);
    reply = http.Response('{"ok":true}', 200);
    expect(await service.get(), isNull);
    reply = signed('7');
    expect((await service.get())?.userId, '7');
  });

  test('clear forces a new signature', () async {
    final service = build((_) => signed('7'));
    await service.get();
    service.clear();
    await service.get();
    expect(requests, hasLength(2));
  });
}
