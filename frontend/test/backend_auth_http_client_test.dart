import 'dart:convert';

import 'package:codess_study_hub/features/saved/backend_auth.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

class _RecordingClient extends http.BaseClient {
  final requests = <http.Request>[];

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final outgoing = request as http.Request;
    requests.add(outgoing);
    final body = outgoing.url.path.endsWith('/auth/google')
        ? jsonEncode({
            'user': {'id': 'admin-1', 'role': 'admin'},
            'accessToken': 'test-access-token',
            'expiresIn': 900,
          })
        : '{}';
    return http.StreamedResponse(
      Stream.value(utf8.encode(body)),
      200,
      request: outgoing,
    );
  }
}

void main() {
  test(
    'GET and HEAD omit bodies while preserving query and auth headers',
    () async {
      final client = _RecordingClient();
      final auth = BackendAuthenticationAdapter(
        client: client,
        apiBaseUrl: 'https://study-hub.example/api/v1',
      );
      addTearDown(auth.dispose);

      await auth.authenticateGoogle(
        idToken: 'google-id-token',
        accountIntent: 'admin',
      );
      await auth.requestAdminApi(
        'GET',
        '/admin/institutions?search=Delhi%20Tech&page=2&pageSize=10',
        body: {'mustNotBeSent': true},
      );
      await auth.requestAdminApi(
        'HEAD',
        '/admin/institutions?page=1',
        body: {'mustNotBeSent': true},
      );

      final get = client.requests[1];
      expect(get.method, 'GET');
      expect(get.body, isEmpty);
      expect(get.url.queryParameters, {
        'search': 'Delhi Tech',
        'page': '2',
        'pageSize': '10',
      });
      expect(get.headers['authorization'], 'Bearer test-access-token');

      final head = client.requests[2];
      expect(head.method, 'HEAD');
      expect(head.body, isEmpty);
      expect(head.headers['authorization'], 'Bearer test-access-token');
    },
  );

  test('POST and PATCH retain their JSON request bodies', () async {
    final client = _RecordingClient();
    final auth = BackendAuthenticationAdapter(
      client: client,
      apiBaseUrl: 'https://study-hub.example/api/v1',
    );
    addTearDown(auth.dispose);

    await auth.requestAdminApi(
      'POST',
      '/admin/institutions',
      body: {'name': 'Delhi Tech'},
    );
    await auth.requestAdminApi(
      'PATCH',
      '/admin/institutions/123',
      body: {'name': 'Updated name'},
    );

    expect(jsonDecode(client.requests[0].body), {'name': 'Delhi Tech'});
    expect(jsonDecode(client.requests[1].body), {'name': 'Updated name'});
  });
}
