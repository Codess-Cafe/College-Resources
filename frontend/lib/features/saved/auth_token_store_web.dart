import 'auth_token_store.dart';

class _WebAuthTokenStore implements AuthTokenStore {
  @override
  Future<String?> read() async => null;

  @override
  Future<void> write(String? token) async {}
}

AuthTokenStore createAuthTokenStore() => _WebAuthTokenStore();
