import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:http/http.dart' as http;

import '../../data/models/mock_role.dart';
import 'auth_http_client.dart';
import 'auth_token_store.dart';
import 'mock_auth.dart';

const _defaultApiBaseUrl = String.fromEnvironment(
  'STUDY_HUB_API_BASE_URL',
  defaultValue: 'http://localhost:8080/api/v1',
);
const _googleServerClientId = String.fromEnvironment('GOOGLE_SERVER_CLIENT_ID');

Uri resourcePdfUri(String id) => Uri.parse(
  '${_defaultApiBaseUrl.replaceFirst(RegExp(r'/$'), '')}/resources/${Uri.encodeComponent(id)}/pdf',
);

class BackendAuthenticationAdapter
    implements
        GoogleIdTokenAuthenticationAdapter,
        AdminApiAdapter,
        StudentContributionApiAdapter,
        InstitutionRequestApiAdapter {
  BackendAuthenticationAdapter({
    http.Client? client,
    AuthTokenStore? tokenStore,
    GoogleSignIn? googleSignIn,
    String apiBaseUrl = _defaultApiBaseUrl,
    this.serverClientId = _googleServerClientId,
  }) : _client = client ?? createAuthHttpClient(),
       _tokenStore = tokenStore ?? createAuthTokenStore(),
       _googleSignIn = googleSignIn ?? GoogleSignIn.instance,
       _apiBaseUrl = apiBaseUrl.replaceFirst(RegExp(r'/$'), '');

  final http.Client _client;
  final AuthTokenStore _tokenStore;
  final GoogleSignIn _googleSignIn;
  final String _apiBaseUrl;
  final String serverClientId;
  static Future<void>? _sharedGoogleInitialization;
  Future<void>? _googleInitialization;
  String? _accessToken;

  @override
  Future<void> initializeGoogleSignIn() {
    final useSharedSingleton = identical(_googleSignIn, GoogleSignIn.instance);
    final existing = useSharedSingleton
        ? _sharedGoogleInitialization
        : _googleInitialization;
    if (existing != null) return existing;
    final initialized = _googleSignIn
        .initialize(
          serverClientId: kIsWeb || serverClientId.isEmpty
              ? null
              : serverClientId,
        )
        .catchError((Object error) {
          if (useSharedSingleton) {
            _sharedGoogleInitialization = null;
          } else {
            _googleInitialization = null;
          }
          throw error;
        });
    if (useSharedSingleton) {
      _sharedGoogleInitialization = initialized;
    } else {
      _googleInitialization = initialized;
    }
    return initialized;
  }

  @override
  Future<String> authenticateGoogleAccount(GoogleSignInAccount account) async {
    final idToken = account.authentication.idToken;
    if (idToken == null || idToken.isEmpty) {
      throw const AuthException(
        'Google did not return an ID token. Check the OAuth client configuration.',
      );
    }
    return idToken;
  }

  @override
  Future<String> requestGoogleIdToken() async {
    if (kIsWeb) {
      throw const AuthException(
        'Use the Google sign-in button to continue on the web.',
      );
    }
    if (serverClientId.isEmpty) {
      throw const AuthException(
        'Google sign-in is not configured. Set GOOGLE_SERVER_CLIENT_ID at build time.',
      );
    }
    await initializeGoogleSignIn();
    try {
      final account = await _googleSignIn.authenticate();
      return await authenticateGoogleAccount(account);
    } on AuthException {
      rethrow;
    } catch (error) {
      throw AuthException('Google sign-in failed: $error');
    }
  }

  @override
  Future<AuthenticatedIdentity> authenticate({
    required String identifier,
    required String password,
  }) async {
    throw const AuthException(
      'Password authentication is unavailable for backend accounts.',
    );
  }

  @override
  Future<AuthenticatedIdentity> authenticateGoogle({
    required String idToken,
    required String accountIntent,
  }) async {
    final response = await _send(
      'POST',
      '/auth/google',
      body: {'idToken': idToken, 'accountIntent': accountIntent},
    );
    final session = _decodeJson(response);
    final identity = _identityFromSession(session);
    final expectedRole = switch (accountIntent) {
      'admin' => MockRole.admin,
      'contributor' => MockRole.contributor,
      'user' => MockRole.user,
      _ => throw const AuthException('Unsupported Google sign-in role.'),
    };
    if (identity.role != expectedRole &&
        !(expectedRole == MockRole.user &&
            identity.role == MockRole.contributor)) {
      throw const AuthException(
        'The server did not authorize the requested account role.',
      );
    }
    final refreshToken = session['refreshToken'];
    if (!kIsWeb && refreshToken is String) {
      await _tokenStore.write(refreshToken);
    }
    return identity;
  }

  @override
  Future<AuthenticatedIdentity?> refresh() async {
    final refreshToken = await _tokenStore.read();
    if (!kIsWeb && refreshToken == null) return null;
    final response = await _send(
      'POST',
      '/auth/refresh',
      body: refreshToken == null ? const {} : {'refreshToken': refreshToken},
      allowUnauthorized: true,
    );
    if (response.statusCode == 401) {
      _accessToken = null;
      await _tokenStore.write(null);
      return null;
    }
    final session = _decodeJson(response);
    final identity = _identityFromSession(session);
    final rotatedRefreshToken = session['refreshToken'];
    if (!kIsWeb && rotatedRefreshToken is String) {
      await _tokenStore.write(rotatedRefreshToken);
    }
    return identity;
  }

  @override
  Future<void> logout() async {
    final refreshToken = await _tokenStore.read();
    try {
      await _send(
        'POST',
        '/auth/logout',
        body: refreshToken == null ? const {} : {'refreshToken': refreshToken},
        allowUnauthorized: true,
      );
    } finally {
      _accessToken = null;
      await _tokenStore.write(null);
      final initialized = identical(_googleSignIn, GoogleSignIn.instance)
          ? _sharedGoogleInitialization != null
          : _googleInitialization != null;
      if (initialized) await _googleSignIn.signOut();
    }
  }

  @override
  Future<Object?> requestAdminApi(
    String method,
    String path, {
    Map<String, Object?>? body,
  }) async {
    final supportedPath =
        path == '/institutions' ||
        path.startsWith('/admin/institutions') ||
        path.startsWith('/admin/institution-requests') ||
        path.startsWith('/admin/institution-access/') ||
        path.startsWith('/admin/contributors') ||
        path.startsWith('/admin/contributor-institution-assignments/') ||
        path == '/admin/contributions' ||
        path.startsWith('/admin/contributions/') ||
        path.startsWith('/contributor/institution-access/');
    if (!supportedPath) {
      throw const AuthException('Unsupported authenticated API path.');
    }
    final response = await _send(method, path, body: body);
    if (path.endsWith("/pdf")) return response.bodyBytes;
    if (response.body.isEmpty) return null;
    try {
      return jsonDecode(response.body);
    } on FormatException {
      throw const AuthException('The administrator API returned invalid JSON.');
    }
  }

  @override
  Future<Object?> submitInstitutionRequest({
    required String collegeName,
    required String branchName,
    required int semester,
    String? subjectName,
  }) async {
    final response = await _send(
      'POST',
      '/institution-requests',
      body: {
        'collegeName': collegeName,
        'branchName': branchName,
        'semester': semester,
        if (subjectName != null && subjectName.trim().isNotEmpty)
          'subjectName': subjectName.trim(),
      },
    );
    if (response.body.isEmpty) return null;
    try {
      return jsonDecode(response.body);
    } on FormatException {
      throw const AuthException(
        'The institution request API returned invalid JSON.',
      );
    }
  }

  @override
  Future<Object?> requestStudentApi(
    String method,
    String path, {
    Map<String, Object?>? body,
  }) async {
    final supportedPath =
        path == '/uploads' ||
        path == '/contributions' ||
        path == '/me/contributions' ||
        path.startsWith('/me/contributions/');
    if (!supportedPath) {
      throw const AuthException('Unsupported student API path.');
    }
    final response = await _send(method, path, body: body);
    if (response.body.isEmpty) return null;
    try {
      return jsonDecode(response.body);
    } on FormatException {
      throw const AuthException('The student API returned invalid JSON.');
    }
  }

  @override
  Future<void> uploadStudentFile(
    Uri uploadUrl,
    Stream<List<int>> bytes, {
    required int contentLength,
    void Function(int sent, int total)? onProgress,
  }) async {
    final apiUri = Uri.parse('$_apiBaseUrl/');
    final uri = uploadUrl.isAbsolute
        ? uploadUrl
        : apiUri.resolve(uploadUrl.toString());
    if (uri.origin != apiUri.origin || uri.scheme != apiUri.scheme) {
      throw const AuthException('The upload URL is not on the configured API.');
    }
    if (uri.scheme != 'https' &&
        uri.host != 'localhost' &&
        uri.host != '127.0.0.1') {
      throw const AuthException(
        'PDF uploads require HTTPS outside local development.',
      );
    }
    final request = http.StreamedRequest('PUT', uri)
      ..headers['content-type'] = 'application/pdf'
      ..headers['authorization'] = 'Bearer $_accessToken'
      ..contentLength = contentLength;
    if (!kIsWeb) request.headers['x-auth-transport'] = 'native';
    final responseFuture = _client
        .send(request)
        .timeout(const Duration(minutes: 5));
    var sent = 0;
    try {
      await for (final chunk in bytes) {
        if (sent + chunk.length > contentLength) {
          throw const AuthException(
            'The uploaded byte count exceeds the selected PDF size.',
          );
        }
        request.sink.add(chunk);
        sent += chunk.length;
        onProgress?.call(sent, contentLength);
      }
      if (sent != contentLength) {
        throw const AuthException(
          'The uploaded byte count does not match the selected PDF.',
        );
      }
    } catch (error, stackTrace) {
      request.sink.addError(error, stackTrace);
      await request.sink.close();
      try {
        await responseFuture;
      } catch (_) {
        // The original upload error is more useful than the request cancellation.
      }
      Error.throwWithStackTrace(error, stackTrace);
    }
    await request.sink.close();
    final response = await http.Response.fromStream(await responseFuture);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw _apiError(response, 'PDF upload failed.');
    }
  }

  @override
  Future<void> dispose() async {
    _client.close();
  }

  Future<http.Response> _send(
    String method,
    String path, {
    Map<String, Object?>? body,
    bool allowUnauthorized = false,
  }) async {
    final uri = Uri.parse('$_apiBaseUrl$path');
    final isLocalDevelopmentHost =
        uri.host == 'localhost' || uri.host == '127.0.0.1';
    if (uri.scheme != 'https' && !isLocalDevelopmentHost) {
      throw const AuthException(
        'Authentication requests require HTTPS outside local development.',
      );
    }
    final headers = <String, String>{'content-type': 'application/json'};
    if (!kIsWeb) headers['x-auth-transport'] = 'native';
    if (_accessToken != null) {
      headers['authorization'] = 'Bearer $_accessToken';
    }
    final normalizedMethod = method.toUpperCase();
    final request = http.Request(normalizedMethod, uri)
      ..headers.addAll(headers);
    if (normalizedMethod != 'GET' && normalizedMethod != 'HEAD') {
      request.body = jsonEncode(body ?? const <String, Object?>{});
    }
    final http.Response response;
    try {
      final streamed = await _client
          .send(request)
          .timeout(
            Duration(
              seconds: path.endsWith('/pdf') || path == '/contributions'
                  ? 30
                  : 15,
            ),
          );
      response = await http.Response.fromStream(streamed);
    } on TimeoutException {
      throw const AuthException(
        'The authentication server took too long to respond. Try again.',
      );
    } on http.ClientException {
      throw const AuthException(
        'Unable to reach the authentication server. Check that the backend is running and this browser origin is allowed.',
      );
    }
    if (response.statusCode >= 200 && response.statusCode < 300) {
      return response;
    }
    if (allowUnauthorized && response.statusCode == 401) return response;
    String message = 'Authentication request failed.';
    try {
      final decoded = jsonDecode(response.body);
      if (decoded is Map<String, dynamic> &&
          decoded['error'] is Map<String, dynamic>) {
        message =
            (decoded['error'] as Map<String, dynamic>)['message'] as String? ??
            message;
      }
    } on FormatException {
      // Keep a useful generic message for non-JSON server errors.
    }
    throw AuthException(message, statusCode: response.statusCode);
  }

  AuthException _apiError(http.Response response, String fallback) {
    var message = fallback;
    try {
      final decoded = jsonDecode(response.body);
      if (decoded is Map<String, dynamic> &&
          decoded['error'] is Map<String, dynamic>) {
        message =
            (decoded['error'] as Map<String, dynamic>)['message'] as String? ??
            message;
      }
    } on FormatException {
      // Keep a useful generic message for non-JSON API errors.
    }
    return AuthException(message, statusCode: response.statusCode);
  }

  Map<String, dynamic> _decodeJson(http.Response response) {
    final Object? decoded;
    try {
      decoded = jsonDecode(response.body);
    } on FormatException {
      throw const AuthException(
        'The authentication server returned invalid data.',
      );
    }
    if (decoded is! Map<String, dynamic>) {
      throw const AuthException(
        'The authentication server returned invalid data.',
      );
    }
    return decoded;
  }

  AuthenticatedIdentity _identityFromSession(Map<String, dynamic> session) {
    final user = session['user'];
    final accessToken = session['accessToken'];
    final expiresIn = session['expiresIn'];
    if (user is! Map<String, dynamic> ||
        accessToken is! String ||
        expiresIn is! int) {
      throw const AuthException(
        'The authentication server returned an invalid session.',
      );
    }
    final role = switch (user['role']) {
      'admin' => MockRole.admin,
      'contributor' => MockRole.contributor,
      'user' => MockRole.user,
      _ => throw const AuthException(
        'The server returned an unsupported account role.',
      ),
    };
    final id = user['id'];
    if (id is! String ||
        id.trim().isEmpty ||
        expiresIn <= 0 ||
        accessToken.isEmpty) {
      throw const AuthException(
        'The authentication server returned an invalid user.',
      );
    }
    final picture = Uri.tryParse(user['avatarUrl'] as String? ?? '');
    _accessToken = accessToken;
    return AuthenticatedIdentity(
      id: id,
      role: role,
      displayName: user['displayName'] as String?,
      email: user['email'] as String?,
      avatarUrl:
          picture != null &&
              picture.scheme == 'https' &&
              picture.host.isNotEmpty
          ? picture
          : null,
      expiresAt: DateTime.now().add(Duration(seconds: expiresIn)),
    );
  }
}
