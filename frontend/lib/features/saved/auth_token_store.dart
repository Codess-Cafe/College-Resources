import 'auth_token_store_native.dart'
    if (dart.library.js_interop) 'auth_token_store_web.dart'
    as platform;

abstract interface class AuthTokenStore {
  Future<String?> read();
  Future<void> write(String? token);
}

AuthTokenStore createAuthTokenStore() => platform.createAuthTokenStore();
