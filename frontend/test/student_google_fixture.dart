import 'package:codess_study_hub/data/models/mock_role.dart';
import 'package:codess_study_hub/features/saved/mock_auth.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:shared_preferences/shared_preferences.dart';

MockAuth studentAuth({bool contributor = false}) => MockAuth(
  SharedPreferences.getInstance(),
  authentication: contributor ? _AssignedFixture() : StudentGoogleFixture(),
  developmentAuthentication: const DevelopmentOnlyAuthenticationAdapter(),
);

class StudentGoogleFixture extends DevelopmentOnlyAuthenticationAdapter
    implements GoogleIdTokenAuthenticationAdapter {
  @override
  Future<void> initializeGoogleSignIn() async {}
  @override
  Future<String> requestGoogleIdToken() async => 'fixture';
  @override
  Future<String> authenticateGoogleAccount(GoogleSignInAccount account) async =>
      'fixture';
  @override
  Future<AuthenticatedIdentity> authenticateGoogle({
    required String idToken,
    required String accountIntent,
  }) async {
    if (accountIntent != 'user' || idToken != 'fixture') {
      throw const AuthException('Unexpected login');
    }
    return AuthenticatedIdentity(
      id: 'codess-demo-student',
      role: this is _AssignedFixture ? MockRole.contributor : MockRole.user,
      displayName: 'Study Student',
      email: 'student@example.com',
      expiresAt: DateTime.now().add(const Duration(minutes: 15)),
    );
  }
}

class _AssignedFixture extends StudentGoogleFixture implements AdminApiAdapter {
  @override
  Future<Object?> requestAdminApi(
    String method,
    String path, {
    Map<String, Object?>? body,
  }) async {
    if (path != '/contributor/institution-access/assignments') {
      throw StateError(path);
    }
    return [
      {
        'id': 'a',
        'contributorId': 'codess-demo-student',
        'institution': {
          'id': 'DTU',
          'name': 'DTU',
          'shortName': 'DTU',
          'slug': 'dtu',
        },
        'status': 'active',
        'assignedBy': 'admin',
        'assignedAt': '2026-01-01',
        'accessRequestId': 'r',
      },
    ];
  }
}
