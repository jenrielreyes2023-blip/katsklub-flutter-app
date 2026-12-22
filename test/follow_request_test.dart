import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:katsklub_flutter/models/user.dart';
import 'package:katsklub_flutter/services/auth_service.dart';
import 'package:katsklub_flutter/services/feed_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Following a private account only sends a request, so the number of people
/// I follow must stay the same until the request is accepted.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<(User?, int?)> run(
    Future<User?> Function(FeedService) action, {
    required bool isFollowing,
    required bool isRequested,
    bool? wasFollowing,
  }) async {
    SharedPreferences.setMockInitialValues({'katsklub_auth_token': 'token'});
    final auth = AuthService();
    await auth.saveCurrentUser(
      User.fromJson({'id': '1', 'username': 'me', 'followingCount': 10}),
    );
    final client = MockClient((request) async {
      if (!request.url.path.endsWith('/api/users/alice/follow')) {
        return http.Response('{}', 404);
      }
      return http.Response(
        jsonEncode({
          'ok': true,
          if (wasFollowing != null) 'wasFollowing': wasFollowing,
          'user': {
            'id': '2',
            'username': 'alice',
            'isFollowing': isFollowing,
            'isRequested': isRequested,
          },
        }),
        200,
      );
    });
    final updated = await http.runWithClient(
      () => action(FeedService()),
      () => client,
    );
    return (updated, (await auth.getSavedUser())?.followingCount);
  }

  test('a request does not count as a follow', () async {
    final (user, count) = await run((s) => s.followUser('alice'),
        isFollowing: false, isRequested: true);
    expect(user!.isRequested, isTrue);
    expect(user.isFollowing, isFalse);
    expect(count, 10);
  });

  test('cancelling a request keeps the count', () async {
    final (_, count) = await run((s) => s.unfollowUser('alice'),
        isFollowing: false, isRequested: false, wasFollowing: false);
    expect(count, 10);
  });

  test('a real follow and unfollow still change the count', () async {
    final (_, followed) = await run((s) => s.followUser('alice'),
        isFollowing: true, isRequested: false);
    expect(followed, 11);
    final (_, unfollowed) = await run((s) => s.unfollowUser('alice'),
        isFollowing: false, isRequested: false, wasFollowing: true);
    expect(unfollowed, 9);
  });
}
