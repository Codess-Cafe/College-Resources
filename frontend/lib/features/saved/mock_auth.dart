import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../data/models/mock_role.dart';
export 'login_dialog.dart' show showMockLogin;

class AuthException implements Exception {
  const AuthException(this.message, {this.statusCode});
  final String message;
  final int? statusCode;
  @override
  String toString() => message;
}

class AuthenticatedIdentity {
  const AuthenticatedIdentity({
    required this.id,
    required this.role,
    this.assignedInstitutes = const <String>{},
    required this.expiresAt,
    this.displayName,
    this.email,
    this.avatarUrl,
  });

  final String id;
  final MockRole role;
  final Set<String> assignedInstitutes;
  final DateTime expiresAt;
  final String? displayName, email;
  final Uri? avatarUrl;
}

abstract interface class AuthenticationAdapter {
  Future<AuthenticatedIdentity> authenticate({
    required String identifier,
    required String password,
  });
  Future<AuthenticatedIdentity> authenticateGoogle({
    required String idToken,
    required String accountIntent,
  });
  Future<void> logout();
  Future<AuthenticatedIdentity?> refresh();
  Future<void> dispose();
}

class DevelopmentOnlyAuthenticationAdapter implements AuthenticationAdapter {
  const DevelopmentOnlyAuthenticationAdapter();

  // Development fixtures only. These credentials must never be used by a deployed app.
  static const _credentials = <String, (String, MockRole, Set<String>)>{
    'admin': ('admin123', MockRole.admin, <String>{}),
    'contributor': (
      'contributor123',
      MockRole.contributor,
      <String>{'DTU', 'IIIT Delhi'},
    ),
  };

  @override
  Future<AuthenticatedIdentity> authenticate({
    required String identifier,
    required String password,
  }) async {
    if (!kDebugMode) {
      throw const AuthException(
        'Development authentication is disabled in release builds.',
      );
    }
    final fixture = _credentials[identifier.trim().toLowerCase()];
    if (fixture == null || fixture.$1 != password) {
      throw const AuthException('Invalid username or password.');
    }
    return AuthenticatedIdentity(
      id: 'dev-${identifier.trim().toLowerCase()}',
      role: fixture.$2,
      assignedInstitutes: fixture.$3,
      expiresAt: DateTime.now().add(const Duration(hours: 8)),
    );
  }

  @override
  Future<AuthenticatedIdentity> authenticateGoogle({
    required String idToken,
    required String accountIntent,
  }) async {
    throw const AuthException('Google authentication is not configured.');
  }

  @override
  Future<void> logout() async {}

  @override
  Future<AuthenticatedIdentity?> refresh() async => null;

  @override
  Future<void> dispose() async {}
}

class MockAuth extends ChangeNotifier {
  MockAuth(
    this._preferences, {
    AuthenticationAdapter? authentication,
    AuthenticationAdapter? developmentAuthentication,
  }) : _authentication =
           authentication ?? const DevelopmentOnlyAuthenticationAdapter(),
       _developmentAuthentication =
           developmentAuthentication ??
           (authentication == null
               ? const DevelopmentOnlyAuthenticationAdapter()
               : null);

  static const _demoUser = 'codess-demo-student';
  final Future<SharedPreferences> _preferences;
  final AuthenticationAdapter _authentication;
  final AuthenticationAdapter? _developmentAuthentication;
  String? _userId;
  MockRole? _role;
  Set<String> _assignedInstitutes = const <String>{};
  DateTime? _expiresAt;
  bool _initialized = false;
  AuthenticatedIdentity? _identity;
  Timer? _refreshTimer;
  String? _authError;

  AuthenticatedIdentity? get identity => _identity;
  String? get userId =>
      !isExpired && (_role == MockRole.user || _role == MockRole.contributor)
      ? _userId
      : null;
  String? get principalId => _userId;
  MockRole? get role => _role;
  bool get initialized => _initialized;
  String? get authError => _authError;
  bool get isAuthenticated =>
      _identity != null ||
      (_role == MockRole.user || _role == MockRole.contributor);
  bool get hasStudentApi => _authentication is StudentContributionApiAdapter;
  bool get hasInstitutionRequestApi =>
      _authentication is InstitutionRequestApiAdapter;
  Set<String> get assignedInstitutes =>
      Set<String>.unmodifiable(_assignedInstitutes);
  bool get isExpired =>
      _expiresAt != null && !DateTime.now().isBefore(_expiresAt!);

  Future<Object?> requestAdminApi(
    String method,
    String path, {
    Map<String, Object?>? body,
  }) async {
    if (_role != MockRole.admin) {
      throw const AuthException('Administrator access is required.');
    }
    if (_authentication case final AdminApiAdapter adapter) {
      return adapter.requestAdminApi(method, path, body: body);
    }
    throw const AuthException(
      'Institute management requires a backend administrator session.',
    );
  }

  Future<Object?> requestContributorApi(
    String method,
    String path, {
    Map<String, Object?>? body,
  }) async {
    if (_role != MockRole.contributor) {
      throw const AuthException('Contributor access is required.');
    }
    if (path != '/institutions' &&
        !path.startsWith('/contributor/institution-access/')) {
      throw const AuthException('Unsupported contributor API path.');
    }
    if (_authentication case final AdminApiAdapter adapter) {
      return adapter.requestAdminApi(method, path, body: body);
    }
    throw const AuthException(
      'Institute access requests require a backend contributor session.',
    );
  }

  Future<Object?> submitInstitutionRequest({
    required String collegeName,
    required String branchName,
    required int semester,
    String? subjectName,
  }) async {
    if (_role != MockRole.user) {
      throw const AuthException(
        'Only authenticated students can submit institution requests.',
      );
    }
    if (_authentication case final InstitutionRequestApiAdapter adapter) {
      return adapter.submitInstitutionRequest(
        collegeName: collegeName,
        branchName: branchName,
        semester: semester,
        subjectName: subjectName,
      );
    }
    throw const AuthException('A backend student session is required.');
  }

  Future<Object?> requestStudentApi(
    String method,
    String path, {
    Map<String, Object?>? body,
  }) async {
    if (_role != MockRole.contributor) {
      throw const AuthException('Contributor access is required.');
    }
    if (_authentication case final StudentContributionApiAdapter adapter) {
      return adapter.requestStudentApi(method, path, body: body);
    }
    throw const AuthException('A backend student session is required.');
  }

  Future<void> uploadStudentFile(
    Uri uploadUrl,
    Stream<List<int>> bytes, {
    required int contentLength,
    void Function(int sent, int total)? onProgress,
  }) async {
    if (_role != MockRole.contributor) {
      throw const AuthException('Contributor access is required.');
    }
    if (_authentication case final StudentContributionApiAdapter adapter) {
      await adapter.uploadStudentFile(
        uploadUrl,
        bytes,
        contentLength: contentLength,
        onProgress: onProgress,
      );
      return;
    }
    throw const AuthException('A backend student session is required.');
  }

  Future<void>? _restoring;
  Future<void> restore() =>
      _restoring ??= _restore().whenComplete(() => _restoring = null);

  Future<void> _restore() async {
    await _preferences;
    try {
      final restored = await _authentication.refresh();
      if (restored != null && DateTime.now().isBefore(restored.expiresAt)) {
        _applyIdentity(restored);
        return;
      }
    } catch (error) {
      _authError = error is AuthException
          ? error.message
          : 'Unable to restore the authentication session.';
    }
    _initialized = true;
    if (hasListeners) notifyListeners();
  }

  @visibleForTesting
  Future<void> signInAsUser() async {
    if (!kDebugMode || _authentication is AdminApiAdapter) {
      throw const AuthException('Use Google to sign in.');
    }
    if (_identity != null) await signOut();
    _refreshTimer?.cancel();
    _identity = null;
    _role = MockRole.user;
    _userId = _demoUser;
    _assignedInstitutes = const <String>{};
    _expiresAt = null;
    _initialized = true;
    notifyListeners();
  }

  Future<void> signInAsAdministrator([String password = 'admin123']) async {
    final authentication = _developmentAuthentication;
    if (authentication == null) {
      throw const AuthException('Administrator sign-in is not enabled here.');
    }
    final identity = await authentication.authenticate(
      identifier: 'admin',
      password: password,
    );
    if (identity.role != MockRole.admin ||
        !DateTime.now().isBefore(identity.expiresAt)) {
      throw const AuthException('This account does not have admin access.');
    }
    _applyIdentity(identity);
  }

  Future<void> signInAsContributor({
    required String identifier,
    required String password,
  }) async {
    await signInWithPassword(
      identifier: identifier,
      password: password,
      role: MockRole.contributor,
    );
  }

  Future<void> signInWithPassword({
    required String identifier,
    required String password,
    required MockRole role,
  }) async {
    final identity = await _authentication.authenticate(
      identifier: identifier,
      password: password,
    );
    if (identity.role != role) {
      throw AuthException('This account does not have $role access.');
    }
    if (!DateTime.now().isBefore(identity.expiresAt)) {
      throw const AuthException('The session has expired.');
    }
    _identity = identity;
    _role = identity.role;
    _userId = identity.id;
    _assignedInstitutes = Set<String>.of(identity.assignedInstitutes);
    _expiresAt = identity.expiresAt;
    _initialized = true;
    _authError = null;
    notifyListeners();
  }

  Future<void> signInWithGoogleIdToken(
    String idToken, {
    String accountIntent = 'user',
  }) async {
    final identity = await _authentication.authenticateGoogle(
      idToken: idToken,
      accountIntent: accountIntent,
    );
    final expectedRole = switch (accountIntent) {
      'user' => MockRole.user,
      'admin' => MockRole.admin,
      'contributor' => MockRole.contributor,
      _ => throw const AuthException('Unsupported Google sign-in role.'),
    };
    if (identity.role != expectedRole &&
        !(expectedRole == MockRole.user &&
            identity.role == MockRole.contributor)) {
      throw AuthException('This Google account is not a ${expectedRole.name}.');
    }
    if (!DateTime.now().isBefore(identity.expiresAt)) {
      throw const AuthException('The session has expired.');
    }
    _applyIdentity(identity);
  }

  Future<void> signInWithGoogleAccount(
    GoogleSignInAccount account, {
    String accountIntent = 'user',
  }) async {
    if (_authentication is! GoogleIdTokenAuthenticationAdapter) {
      throw const AuthException('Google authentication is not configured.');
    }
    final idToken = await _authentication.authenticateGoogleAccount(account);
    await signInWithGoogleIdToken(idToken, accountIntent: accountIntent);
  }

  Future<String> requestGoogleIdToken() async {
    if (_authentication is! GoogleIdTokenAuthenticationAdapter) {
      throw const AuthException('Google authentication is not configured.');
    }
    return _authentication.requestGoogleIdToken();
  }

  Future<void> initializeGoogleSignIn() async {
    if (_authentication is! GoogleIdTokenAuthenticationAdapter) {
      throw const AuthException('Google authentication is not configured.');
    }
    await _authentication.initializeGoogleSignIn();
  }

  void _applyIdentity(AuthenticatedIdentity identity) {
    _refreshTimer?.cancel();
    _identity = identity;
    _role = identity.role;
    _userId = identity.id;
    _assignedInstitutes = Set<String>.of(identity.assignedInstitutes);
    _expiresAt = identity.expiresAt;
    _initialized = true;
    _authError = null;
    final remaining = identity.expiresAt.difference(DateTime.now());
    if (remaining > Duration.zero) {
      _refreshTimer = Timer(
        remaining > const Duration(seconds: 30)
            ? remaining - const Duration(seconds: 30)
            : remaining,
        refreshSession,
      );
    }
    notifyListeners();
  }

  Future<void> switchToStudent() => signOut();

  bool canAccessInstitute(String institute) {
    if (_role == MockRole.admin) return true;
    if (_role != MockRole.contributor) return false;
    return _assignedInstitutes.contains(institute);
  }

  void _clearSession() {
    _refreshTimer?.cancel();
    _identity = null;
    _userId = null;
    _role = null;
    _assignedInstitutes = const <String>{};
    _expiresAt = null;
    _initialized = true;
    notifyListeners();
  }

  Future<void>? _refreshing;
  Future<void> refreshSession() =>
      _refreshing ??= _refreshSession().whenComplete(() => _refreshing = null);

  Future<void> _refreshSession() async {
    final previous = _identity;
    if (previous == null) return;

    try {
      final refreshed = await _authentication.refresh();
      if (_identity != previous) return;
      if (refreshed == null ||
          refreshed.id != previous.id ||
          (refreshed.role == MockRole.admin) !=
              (previous.role == MockRole.admin) ||
          !DateTime.now().isBefore(refreshed.expiresAt)) {
        _clearSession();
        return;
      }
      _applyIdentity(refreshed);
    } catch (error) {
      if (_identity != previous) return;
      _authError = error is AuthException
          ? error.message
          : 'Unable to refresh the authentication session.';
      _clearSession();
    }
  }

  int _studentLogouts = 0;
  int get studentLogouts => _studentLogouts;

  Future<void> signOut({bool expired = false}) async {
    final student =
        !expired && (_role == MockRole.user || _role == MockRole.contributor);
    _refreshTimer?.cancel();
    try {
      // Revoke the latest cookie even if a token rotation is in flight.
      await _restoring;
      await _refreshing;
      _refreshTimer?.cancel();
      await _authentication.logout();
    } finally {
      if (student) _studentLogouts++;
      _clearSession();
    }
  }

  @override
  void dispose() {
    _identity = null;
    _refreshTimer?.cancel();
    unawaited(_authentication.dispose());
    if (_developmentAuthentication != null &&
        !identical(_developmentAuthentication, _authentication)) {
      unawaited(_developmentAuthentication.dispose());
    }
    super.dispose();
  }
}

abstract interface class GoogleIdTokenAuthenticationAdapter
    implements AuthenticationAdapter {
  Future<void> initializeGoogleSignIn();
  Future<String> requestGoogleIdToken();
  Future<String> authenticateGoogleAccount(GoogleSignInAccount account);
}

abstract interface class AdminApiAdapter {
  Future<Object?> requestAdminApi(
    String method,
    String path, {
    Map<String, Object?>? body,
  });
}

abstract interface class InstitutionRequestApiAdapter {
  Future<Object?> submitInstitutionRequest({
    required String collegeName,
    required String branchName,
    required int semester,
    String? subjectName,
  });
}

abstract interface class StudentContributionApiAdapter {
  Future<Object?> requestStudentApi(
    String method,
    String path, {
    Map<String, Object?>? body,
  });

  Future<void> uploadStudentFile(
    Uri uploadUrl,
    Stream<List<int>> bytes, {
    required int contentLength,
    void Function(int sent, int total)? onProgress,
  });
}
