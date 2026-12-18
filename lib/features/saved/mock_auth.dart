import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../data/models/mock_role.dart';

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
  Future<void> logout();
  Future<AuthenticatedIdentity?> refresh();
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
  Future<void> logout() async {}

  @override
  Future<AuthenticatedIdentity?> refresh() async => null;
}

class MockAuth extends ChangeNotifier {
  MockAuth(
    this._preferences, {
    AuthenticationAdapter authentication =
        const DevelopmentOnlyAuthenticationAdapter(),
  }) : _authentication = authentication;

  static const _demoUser = 'codess-demo-student';
  final Future<SharedPreferences> _preferences;
  final AuthenticationAdapter _authentication;
  String? _userId;
  MockRole? _role;
  Set<String> _assignedInstitutes = const <String>{};
  DateTime? _expiresAt;
  bool _initialized = false;
  AuthenticatedIdentity? _identity;

  String? get userId => _role == MockRole.user ? _userId : null;
  String? get principalId => _userId;
  MockRole? get role => _role;
  bool get initialized => _initialized;
  bool get isAuthenticated => _identity != null || _role == MockRole.user;
  Set<String> get assignedInstitutes =>
      Set<String>.unmodifiable(_assignedInstitutes);
  bool get isExpired =>
      _expiresAt != null && !DateTime.now().isBefore(_expiresAt!);

  Future<void> restore() async {
    await _preferences;
    _initialized = true;
    if (hasListeners) notifyListeners();
  }

  Future<void> signIn() async => _setUserRole();

  Future<void> signInAsUser() async => _setUserRole();

  Future<void> _setUserRole() async {
    _identity = null;
    _role = MockRole.user;
    _userId = _demoUser;
    _assignedInstitutes = const <String>{};
    _expiresAt = null;
    _initialized = true;
    notifyListeners();
  }

  Future<void> signInAsAdministrator([String password = 'admin123']) async {
    await signInWithPassword(
      identifier: 'admin',
      password: password,
      role: MockRole.admin,
    );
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
    final refreshed = await _authentication.refresh();
    if (refreshed == null) return;
    if (!DateTime.now().isBefore(refreshed.expiresAt)) {
      await signOut();
      return;
    }
    _identity = refreshed;
    _role = refreshed.role;
    _userId = refreshed.id;
    _assignedInstitutes = Set<String>.of(refreshed.assignedInstitutes);
    _expiresAt = refreshed.expiresAt;
    notifyListeners();
  }

  Future<void> signOut() async {
    await _authentication.logout();
    _identity = null;
    _userId = null;
    _role = null;
    _assignedInstitutes = const <String>{};
    _expiresAt = null;
    _initialized = true;
    notifyListeners();
  }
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
  final _identifier = TextEditingController(text: 'admin');
  final _password = TextEditingController();
  bool _working = false;
  String _errorText = '';

  @override
  void dispose() {
    _identifier.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _continue() async {
    setState(() {
      _working = true;
      _errorText = '';
    });
    try {
      switch (_role) {
        case MockRole.admin:
          await widget.auth.signInAsAdministrator(_password.text);
        case MockRole.contributor:
          await widget.auth.signInAsContributor(
            identifier: _identifier.text,
            password: _password.text,
          );
        case MockRole.user:
          await widget.auth.signInAsUser();
      }
      if (mounted) Navigator.of(context).pop(_role);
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
          const Text('Development authentication is simulated on this device.'),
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
                          if (role == MockRole.admin) {
                            _identifier.text = 'admin';
                          } else if (role == MockRole.contributor) {
                            _identifier.text = 'contributor';
                          }
                        }),
                ),
            ],
          ),
          if (_role != MockRole.user) ...[
            const SizedBox(height: 12),
            TextField(
              controller: _identifier,
              enabled: !_working,
              decoration: const InputDecoration(labelText: 'Username'),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _password,
              enabled: !_working,
              obscureText: true,
              decoration: const InputDecoration(labelText: 'Password'),
              onSubmitted: (_) => _continue(),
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
        FilledButton(
          onPressed: _working ? null : _continue,
          child: Text(switch (_role) {
            MockRole.user => 'Continue as user',
            MockRole.contributor => 'Continue as contributor',
            MockRole.admin => 'Continue as admin',
          }),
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
                      'Development-only role authentication. Production must use a backend-issued secure session.',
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
                          final target = destination;
                          context.go(
                            target != null && target.isNotEmpty
                                ? target
                                : switch (role) {
                                    MockRole.admin => '/admin',
                                    MockRole.contributor => '/contributor',
                                    MockRole.user => '/',
                                  },
                          );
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
