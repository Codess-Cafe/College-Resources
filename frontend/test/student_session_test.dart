import 'dart:convert';

import 'package:codess_study_hub/features/saved/auth_token_store.dart';
import 'package:codess_study_hub/features/saved/backend_auth.dart';
import 'package:codess_study_hub/features/saved/mock_auth.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Tokens implements AuthTokenStore {
  String? value;
  @override
  Future<String?> read() async => value;
  @override
  Future<void> write(String? token) async => value = token;
}

void main() {
  test(
    'student identity survives restart, rotates once and logs out',
    () async {
      SharedPreferences.setMockInitialValues({});
      final tokens = _Tokens();
      final calls = <String>[];
      MockAuth connect() {
        final adapter = BackendAuthenticationAdapter(
          tokenStore: tokens,
          client: MockClient((request) async {
            final path = request.url.pathSegments.last;
            calls.add(path);
            final body = jsonDecode(request.body);
            if (path == 'google') {
              expect(body, {'accountIntent': 'user', 'idToken': 'fixture'});
            } else if (path == 'refresh') {
              expect(
                body['refreshToken'],
                calls.length == 2 ? 'first' : 'rotated',
              );
            } else {
              expect(path, 'logout');
              expect(body['refreshToken'], 'latest');
              return http.Response('', 204);
            }
            return http.Response(
              jsonEncode({
                'accessToken': 'access',
                'refreshToken': switch (calls.length) {
                  1 => 'first',
                  2 => 'rotated',
                  _ => 'latest',
                },
                'expiresIn': 900,
                'user': {
                  'id': 'student-17',
                  'role': 'user',
                  'displayName': 'Test Student',
                  'email': 'test@example.com',
                  'avatarUrl': 'https://example.com/photo',
                },
              }),
              200,
            );
          }),
        );
        return MockAuth(
          SharedPreferences.getInstance(),
          authentication: adapter,
        );
      }

      final first = connect();
      await first.signInWithGoogleIdToken('fixture', accountIntent: 'user');
      first.dispose();
      final restored = connect();
      addTearDown(restored.dispose);
      await Future.wait([restored.restore(), restored.restore()]);
      expect(restored.userId, 'student-17');
      expect(restored.identity?.displayName, 'Test Student');
      expect(restored.identity?.email, 'test@example.com');
      expect(
        restored.identity?.avatarUrl,
        Uri.parse('https://example.com/photo'),
      );
      await Future.wait([
        restored.refreshSession(),
        restored.refreshSession(),
        restored.signOut(),
      ]);
      expect(restored.userId, isNull);
      expect(tokens.value, isNull);
      expect(calls, ['google', 'refresh', 'refresh', 'logout']);
    },
  );

  test('an expired refresh token returns the app to guest access', () async {
    SharedPreferences.setMockInitialValues({});
    final tokens = _Tokens()..value = 'expired';
    final auth = MockAuth(
      SharedPreferences.getInstance(),
      authentication: BackendAuthenticationAdapter(
        tokenStore: tokens,
        client: MockClient((_) async => http.Response('', 401)),
      ),
    );
    addTearDown(auth.dispose);
    await auth.restore();
    expect(auth.initialized, isTrue);
    expect(auth.role, isNull);
    expect(tokens.value, isNull);
  });
}
