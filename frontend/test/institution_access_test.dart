import 'package:codess_study_hub/data/models/mock_role.dart';
import 'package:codess_study_hub/data/repositories/institution_access_repository.dart';
import 'package:codess_study_hub/features/admin/contributor_management_section.dart';
import 'package:codess_study_hub/features/contributions/institute_access_section.dart';
import 'package:codess_study_hub/features/saved/mock_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _AccessApi
    implements GoogleIdTokenAuthenticationAdapter, AdminApiAdapter {
  final Map<String, Map<String, dynamic>> requests = {};
  final Map<String, Map<String, dynamic>> assignments = {};
  var nextRequest = 1;
  var nextAssignment = 1;

  static const _institution = {
    'id': 'institution-1',
    'name': 'Delhi Technical University',
    'shortName': 'DTU',
    'slug': 'dtu',
    'websiteUrl': 'https://dtu.ac.in',
    'isActive': true,
    'createdAt': '2026-01-01T00:00:00.000Z',
    'updatedAt': '2026-01-01T00:00:00.000Z',
  };
  static const _institutionSummary = {
    'id': 'institution-1',
    'name': 'Delhi Technical University',
    'shortName': 'DTU',
    'slug': 'dtu',
  };
  static const _contributor = {
    'id': 'contributor-1',
    'email': 'contributor@example.com',
    'displayName': 'Study Contributor',
    'avatarUrl': null,
    'createdAt': '2026-01-01T00:00:00.000Z',
  };

  @override
  Future<Object?> requestAdminApi(
    String method,
    String path, {
    Map<String, Object?>? body,
  }) async {
    if (path == '/institutions') return [_institution];
    if (method == 'GET' && path == '/contributor/institution-access/requests') {
      return requests.values.toList();
    }
    if (path == '/contributor/institution-access/assignments') {
      return assignments.values
          .where((item) => item['status'] == 'active')
          .toList();
    }
    if (method == 'POST' &&
        path == '/contributor/institution-access/requests') {
      final id = 'request-${nextRequest++}';
      final record = <String, dynamic>{
        'id': id,
        'contributorId': 'contributor-1',
        'contributorName': 'Study Contributor',
        'contributorEmail': 'contributor@example.com',
        'institution': _institutionSummary,
        'status': 'pending',
        'requestedAt': '2026-01-02T00:00:00.000Z',
        'reviewNotes': null,
        'reviewedBy': null,
        'reviewedAt': null,
      };
      requests[id] = record;
      return record;
    }
    if (method == 'GET' &&
        path.startsWith('/admin/institution-access/requests?')) {
      final query = Uri.parse(path).queryParameters;
      final filtered = requests.values
          .where((item) => item['status'] == query['status'])
          .toList();
      return {
        'items': filtered,
        'total': filtered.length,
        'page': 1,
        'pageSize': 20,
      };
    }
    if (method == 'POST' &&
        path.startsWith('/admin/institution-access/requests/')) {
      final id = path.split('/')[4];
      final record = requests[id]!;
      record['status'] = body!['decision'];
      record['reviewNotes'] = body['reviewNotes'];
      record['reviewedBy'] = 'admin-1';
      record['reviewedAt'] = '2026-01-03T00:00:00.000Z';
      Map<String, dynamic>? assignment;
      if (body['decision'] == 'approved') {
        assignment = <String, dynamic>{
          'id': 'assignment-${nextAssignment++}',
          'contributorId': 'contributor-1',
          'institution': _institutionSummary,
          'accessRequestId': id,
          'status': 'active',
          'assignedBy': 'admin-1',
          'assignedAt': '2026-01-03T00:00:00.000Z',
          'revokedBy': null,
          'revokedAt': null,
        };
        assignments[assignment['id'] as String] = assignment;
      }
      return {'request': record, 'assignment': assignment};
    }
    if (method == 'GET' && path.startsWith('/admin/contributors?')) {
      final contributor = _contributorWithAssignments;
      return {
        'items': [contributor],
        'total': 1,
        'page': 1,
        'pageSize': 20,
      };
    }
    if (method == 'GET' && path == '/admin/contributors/contributor-1') {
      return _contributorWithAssignments;
    }
    if (method == 'POST' &&
        path.startsWith('/admin/contributor-institution-assignments/')) {
      final id = path.split('/')[3];
      final assignment = assignments[id]!;
      assignment['status'] = 'revoked';
      assignment['revokedBy'] = 'admin-1';
      assignment['revokedAt'] = '2026-01-04T00:00:00.000Z';
      return assignment;
    }
    throw StateError('Unexpected API request: $method $path');
  }

  Map<String, dynamic> get _contributorWithAssignments => {
    ..._contributor,
    'assignments': assignments.values
        .where((item) => item['status'] == 'active')
        .toList(),
  };

  @override
  Future<void> initializeGoogleSignIn() async {}

  @override
  Future<String> requestGoogleIdToken() async => 'test-token';

  @override
  Future<String> authenticateGoogleAccount(GoogleSignInAccount account) async =>
      'test-token';

  @override
  Future<AuthenticatedIdentity> authenticateGoogle({
    required String idToken,
    required String accountIntent,
  }) async => AuthenticatedIdentity(
    id: accountIntent == 'admin' ? 'admin-1' : 'contributor-1',
    role: accountIntent == 'admin' ? MockRole.admin : MockRole.contributor,
    expiresAt: DateTime.now().add(const Duration(minutes: 15)),
  );

  @override
  Future<AuthenticatedIdentity> authenticate({
    required String identifier,
    required String password,
  }) async => throw const AuthException('Password login is disabled.');

  @override
  Future<AuthenticatedIdentity?> refresh() async => null;

  @override
  Future<void> logout() async {}

  @override
  Future<void> dispose() async {}
}

void main() {
  Future<({MockAuth auth, _AccessApi api})> signedIn(String role) async {
    SharedPreferences.setMockInitialValues({});
    final api = _AccessApi();
    final auth = MockAuth(SharedPreferences.getInstance(), authentication: api);
    await auth.restore();
    await auth.signInWithGoogleIdToken('test-token', accountIntent: role);
    return (auth: auth, api: api);
  }

  testWidgets('contributors request access and see pending status', (
    tester,
  ) async {
    final (:auth, :api) = await signedIn('user');

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: ContributorInstituteAccessSection(auth: auth)),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Delhi Technical University'), findsWidgets);
    expect(find.text('Request access'), findsOneWidget);

    await tester.tap(find.text('Request access'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Submit request'));
    await tester.pumpAndSettle();

    expect(api.requests.values.single['status'], 'pending');
    await tester.ensureVisible(find.text('Institute access requests'));
    await tester.pumpAndSettle();
    expect(find.text('Pending'), findsWidgets);
    await tester.pumpWidget(const SizedBox.shrink());
    auth.dispose();
    expect(tester.takeException(), isNull);
  });

  testWidgets('admins approve requests and revoke contributor assignments', (
    tester,
  ) async {
    final (:auth, :api) = await signedIn('admin');

    api.requests['request-1'] = {
      'id': 'request-1',
      'contributorId': 'contributor-1',
      'contributorName': 'Study Contributor',
      'contributorEmail': 'contributor@example.com',
      'institution': _AccessApi._institutionSummary,
      'status': 'pending',
      'requestedAt': '2026-01-02T00:00:00.000Z',
      'reviewNotes': null,
      'reviewedBy': null,
      'reviewedAt': null,
    };
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ContributorManagementSection(
            repository: InstitutionAccessRepository(auth),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Approve request'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Approved'));
    await tester.pumpAndSettle();
    expect(api.requests['request-1']!['status'], 'approved');
    expect(api.assignments.values.single['status'], 'active');

    await tester.tap(find.text('Contributors'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Study Contributor'));
    await tester.pumpAndSettle();
    expect(find.text('Delhi Technical University'), findsOneWidget);
    await tester.tap(find.byTooltip('Revoke institute access'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Revoke access'));
    await tester.pumpAndSettle();

    expect(api.assignments.values.single['status'], 'revoked');
    await tester.pumpWidget(const SizedBox.shrink());
    auth.dispose();
    expect(tester.takeException(), isNull);
  });
}
