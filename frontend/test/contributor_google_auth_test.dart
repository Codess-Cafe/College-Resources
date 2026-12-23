import 'dart:async';

import 'package:codess_study_hub/app/router.dart';
import 'package:codess_study_hub/data/models/mock_role.dart';
import 'package:codess_study_hub/features/admin/admin_workspace.dart';
import 'package:codess_study_hub/features/saved/mock_auth.dart';
import 'package:codess_study_hub/features/saved/saved_session.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeGoogleAuthenticationAdapter
    implements GoogleIdTokenAuthenticationAdapter {
  _FakeGoogleAuthenticationAdapter({this.restoreGate});

  final Completer<AuthenticatedIdentity?>? restoreGate;
  final Map<String, MockRole> rolesByIntent = {
    'user': MockRole.contributor,
    'admin': MockRole.admin,
  };
  String? receivedIntent;
  var loggedOut = false;

  @override
  Future<void> initializeGoogleSignIn() async {}

  @override
  Future<String> requestGoogleIdToken() async => 'test-google-id-token';

  @override
  Future<String> authenticateGoogleAccount(GoogleSignInAccount account) async =>
      'test-google-id-token';

  @override
  Future<AuthenticatedIdentity> authenticateGoogle({
    required String idToken,
    required String accountIntent,
  }) async {
    receivedIntent = accountIntent;
    return AuthenticatedIdentity(
      id: '$accountIntent-1',
      role: rolesByIntent[accountIntent]!,
      expiresAt: DateTime.now().add(const Duration(minutes: 15)),
    );
  }

  @override
  Future<AuthenticatedIdentity> authenticate({
    required String identifier,
    required String password,
  }) async => throw const AuthException('Password login is disabled.');

  @override
  Future<AuthenticatedIdentity?> refresh() =>
      restoreGate?.future ?? Future.value(null);

  @override
  Future<void> logout() async {
    loggedOut = true;
  }

  @override
  Future<void> dispose() async {}
}

void main() {
  testWidgets('contributor route waits until session restoration completes', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final restoreGate = Completer<AuthenticatedIdentity?>();
    final auth = MockAuth(
      SharedPreferences.getInstance(),
      authentication: _FakeGoogleAuthenticationAdapter(
        restoreGate: restoreGate,
      ),
    );
    final router = createRouter(auth: auth)..go('/contributor');
    addTearDown(router.dispose);
    await tester.pumpWidget(
      SavedSession(
        auth: auth,
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pump();
    expect(find.text('Contributor dashboard'), findsNothing);
    expect(find.text('Continue with Google'), findsNothing);

    restoreGate.complete(null);
    await tester.pumpAndSettle();
    expect(find.text('Contributor dashboard'), findsNothing);
    expect(find.text('Continue with Google'), findsOneWidget);
  });

  testWidgets('contributor login exchanges a Google token and signs out', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final adapter = _FakeGoogleAuthenticationAdapter();
    final auth = MockAuth(
      SharedPreferences.getInstance(),
      authentication: adapter,
    );
    final router = createRouter(auth: auth)
      ..go('/login?from=https%3A%2F%2Fattacker.example');
    addTearDown(router.dispose);
    await tester.pumpWidget(
      SavedSession(
        auth: auth,
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await auth.restore();
    await tester.pumpAndSettle();

    await tester.pumpAndSettle();
    expect(find.text('Contributor'), findsNothing);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue with Google'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    expect(adapter.receivedIntent, 'user');
    expect(auth.role, MockRole.contributor);
    expect(find.byTooltip('Contributions'), findsOneWidget);
    expect(auth.userId, 'user-1');
    await tester.tap(find.byTooltip('Account menu: Contributor'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    await tester.tap(find.text('Sign out'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(adapter.loggedOut, isTrue);
    expect(auth.role, isNull);
    expect(find.text('What are we studying?'), findsOneWidget);
  });

  testWidgets('admin login requests admin authorization from the backend', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final adapter = _FakeGoogleAuthenticationAdapter();
    final auth = MockAuth(
      SharedPreferences.getInstance(),
      authentication: adapter,
    );
    final router = createRouter(auth: auth)..go('/login');
    addTearDown(router.dispose);
    await tester.pumpWidget(
      SavedSession(
        auth: auth,
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await auth.restore();
    await tester.pumpAndSettle();

    await tester.pumpAndSettle();
    await tester.tap(find.text('Admin'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue with Google'));
    await tester.pumpAndSettle();

    expect(adapter.receivedIntent, 'admin');
    expect(auth.role, MockRole.admin);
    expect(find.byType(AdminWorkspace), findsOneWidget);
  });
}
