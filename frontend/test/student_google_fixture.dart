import 'package:codess_study_hub/data/models/mock_role.dart';
import 'package:codess_study_hub/features/saved/mock_auth.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:shared_preferences/shared_preferences.dart';

MockAuth studentAuth() => MockAuth(
  SharedPreferences.getInstance(),
  authentication: StudentGoogleFixture(),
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
      role: MockRole.user,
      displayName: 'Study Student',
      email: 'student@example.com',
      expiresAt: DateTime.now().add(const Duration(minutes: 15)),
    );
  }
}
