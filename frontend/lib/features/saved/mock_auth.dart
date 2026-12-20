import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../data/models/mock_role.dart';
import 'contributor_google_button.dart';

class AuthException implements Exception {
  const AuthException(this.message);
  final String message;
  @override
  String toString() => message;
}

class AuthenticatedIdentity {
  const AuthenticatedIdentity({
    required this.id,
    required this.role,
    this.assignedInstitutes = const <String>{},
    required this.expiresAt,
  });

  final String id;
  final MockRole role;
  final Set<String> assignedInstitutes;
  final DateTime expiresAt;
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

  String? get userId => _role == MockRole.user ? _userId : null;
  String? get principalId => _userId;
  MockRole? get role => _role;
  bool get initialized => _initialized;
  String? get authError => _authError;
  bool get isAuthenticated => _identity != null || _role == MockRole.user;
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

  Future<void> restore() async {
    await _preferences;
    try {
      final restored = await _authentication.refresh();
      if (restored != null && DateTime.now().isBefore(restored.expiresAt)) {
        _applyIdentity(restored);
      }
    } catch (error) {
      _authError = error is AuthException
          ? error.message
          : 'Unable to restore the authentication session.';
    }
    _initialized = true;
    if (hasListeners) notifyListeners();
  }

  Future<void> signIn() async => _setUserRole();

  Future<void> signInAsUser() async => _setUserRole();

  Future<void> _setUserRole() async {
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
    String accountIntent = 'contributor',
  }) async {
    final identity = await _authentication.authenticateGoogle(
      idToken: idToken,
      accountIntent: accountIntent,
    );
    final expectedRole = switch (accountIntent) {
      'admin' => MockRole.admin,
      'contributor' => MockRole.contributor,
      _ => throw const AuthException('Unsupported Google sign-in role.'),
    };
    if (identity.role != expectedRole) {
      throw AuthException('This Google account is not a ${expectedRole.name}.');
    }
    if (!DateTime.now().isBefore(identity.expiresAt)) {
      throw const AuthException('The session has expired.');
    }
    _applyIdentity(identity);
  }

  Future<void> signInWithGoogleAccount(
    GoogleSignInAccount account, {
    String accountIntent = 'contributor',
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
    if (remaining > const Duration(seconds: 30)) {
      _refreshTimer = Timer(
        remaining - const Duration(seconds: 30),
        refreshSession,
      );
    }
    notifyListeners();
  }

  Future<void> switchToStudent() async => _setUserRole();

  bool canAccessInstitute(String institute) {
    if (_role == MockRole.admin) return true;
    if (_role != MockRole.contributor) return false;
    return _assignedInstitutes.contains(institute);
  }

  Future<void> refreshSession() async {
    if (_identity == null) return;
    if (isExpired) {
      await signOut();
      return;
    }
    try {
      final refreshed = await _authentication.refresh();
      if (refreshed == null || !DateTime.now().isBefore(refreshed.expiresAt)) {
        await signOut();
        return;
      }
      _applyIdentity(refreshed);
    } catch (error) {
      _authError = error is AuthException
          ? error.message
          : 'Unable to refresh the authentication session.';
      await signOut();
    }
  }

  Future<void> signOut() async {
    _refreshTimer?.cancel();
    try {
      await _authentication.logout();
    } finally {
      _identity = null;
      _userId = null;
      _role = null;
      _assignedInstitutes = const <String>{};
      _expiresAt = null;
      _initialized = true;
      notifyListeners();
    }
  }

  @override
  void dispose() {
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

/// Returns true when the caller resumes a student-facing action.
Future<bool> showMockLogin(BuildContext context, MockAuth auth) async {
  final role = await showDialog<MockRole>(
    context: context,
    barrierDismissible: false,
    builder: (context) => _LoginDialog(auth: auth),
  );
  if (!context.mounted) return false;
  if (role == MockRole.admin) context.go('/admin');
  if (role == MockRole.contributor) context.go('/contributor');
  return role == MockRole.user;
}

class _LoginDialog extends StatefulWidget {
  const _LoginDialog({required this.auth});
  final MockAuth auth;

  @override
  State<_LoginDialog> createState() => _LoginDialogState();
}

class _LoginDialogState extends State<_LoginDialog> {
  MockRole _role = MockRole.user;
  bool _working = false;
  String _errorText = '';

  Future<void> _continueAsUser() async {
    if (_role != MockRole.user) return;
    setState(() {
      _working = true;
      _errorText = '';
    });
    try {
      await widget.auth.signInAsUser();
      if (mounted) Navigator.of(context).pop(MockRole.user);
    } catch (error) {
      if (mounted) {
        setState(() {
          _working = false;
          _errorText = error is AuthException
              ? error.message
              : 'Sign-in failed. Try again.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_working,
    child: AlertDialog(
      title: const Text('Sign in'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Students can browse without an account. Contributors and administrators sign in with Google.',
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 8,
            children: [
              for (final role in [
                MockRole.user,
                MockRole.contributor,
                MockRole.admin,
              ])
                ChoiceChip(
                  label: Text(switch (role) {
                    MockRole.user => 'User',
                    MockRole.contributor => 'Contributor',
                    MockRole.admin => 'Admin',
                  }),
                  selected: _role == role,
                  onSelected: _working
                      ? null
                      : (_) => setState(() {
                          _role = role;
                          _errorText = '';
                        }),
                ),
            ],
          ),
          if (_role != MockRole.user) ...[
            const SizedBox(height: 12),
            if (_role != MockRole.user)
              ContributorGoogleButton(
                auth: widget.auth,
                accountIntent: _role.name,
                enabled: !_working,
                onStarted: () => setState(() {
                  _working = true;
                  _errorText = '';
                }),
                onCompleted: () {
                  if (mounted) Navigator.of(context).pop(_role);
                },
                onFailed: (error) {
                  if (mounted) {
                    setState(() {
                      _working = false;
                      _errorText = error is AuthException
                          ? error.message
                          : 'Google sign-in failed. Try again.';
                    });
                  }
                },
              ),
          ],
          if (_errorText.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(_errorText),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: _working ? null : () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        if (_role == MockRole.user)
          FilledButton(
            onPressed: _working ? null : _continueAsUser,
            child: const Text('Continue as user'),
          ),
      ],
    ),
  );
}

class AuthLoginScreen extends StatelessWidget {
  const AuthLoginScreen({super.key, required this.auth, this.destination});

  final MockAuth auth;
  final String? destination;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Card(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Sign in',
                      style: Theme.of(context).textTheme.headlineMedium,
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      'Students can browse without an account. Contributors and administrators sign in with Google.',
                    ),
                    const SizedBox(height: 20),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        onPressed: () async {
                          final role = await showDialog<MockRole>(
                            context: context,
                            barrierDismissible: false,
                            builder: (_) => _LoginDialog(auth: auth),
                          );
                          if (!context.mounted || role == null) return;
                          final returnDestination = destination;
                          final loginLocation = returnDestination == null
                              ? '/login'
                              : '/login?from=${Uri.encodeComponent(returnDestination)}';
                          context.go(loginLocation);
                        },
                        child: const Text('Choose account and continue'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
