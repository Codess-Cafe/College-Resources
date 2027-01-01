import 'package:codess_study_hub/data/models/mock_role.dart';
import 'package:codess_study_hub/data/repositories/institution_request_repository.dart';
import 'package:codess_study_hub/features/admin/institution_requests_section.dart';
import 'package:codess_study_hub/features/saved/mock_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeBackendAdapter
    implements AuthenticationAdapter, AdminApiAdapter, InstitutionRequestApiAdapter {
  _FakeBackendAdapter({required this.role});

  final MockRole role;
  final List<(String, String, Map<String, Object?>?)> adminCalls = [];
  final List<Map<String, Object?>> studentSubmissions = [];
  Map<String, dynamic>? nextDetailOverride;

  Map<String, dynamic> _requestJson({
    String id = '11111111-1111-4111-8111-111111111111',
    String status = 'pending',
    String? reviewNotes,
    String? linkedInstitutionId,
    Map<String, dynamic>? linkedInstitution,
    String? duplicateOfRequestId,
    String? reviewerName,
  }) => {
    'id': id,
    'studentUserId': '22222222-2222-4222-8222-222222222222',
    'studentName': 'Alice Student',
    'studentEmail': 'alice@example.edu',
    'collegeName': 'Example Tech',
    'branchName': 'Computer Science',
    'semester': 3,
    'subjectName': 'Algorithms',
    'status': status,
    'reviewNotes': reviewNotes,
    'linkedInstitutionId': linkedInstitutionId,
    'linkedInstitution': linkedInstitution,
    'duplicateOfRequestId': duplicateOfRequestId,
    'reviewedBy': status == 'pending' ? null : 'admin-1',
    'reviewerName': reviewerName,
    'reviewedAt': status == 'pending' ? null : '2027-01-01T10:00:00.000Z',
    'createdAt': '2027-01-01T09:00:00.000Z',
    'updatedAt': '2027-01-01T09:00:00.000Z',
  };

  @override
  Future<AuthenticatedIdentity> authenticate({
    required String identifier,
    required String password,
  }) async => throw UnimplementedError();

  @override
  Future<AuthenticatedIdentity> authenticateGoogle({
    required String idToken,
    required String accountIntent,
  }) async => AuthenticatedIdentity(
    id: role == MockRole.admin ? 'admin-1' : 'student-1',
    role: role,
    email: role == MockRole.admin ? 'admin@example.com' : 'alice@example.edu',
    displayName: role == MockRole.admin ? 'Platform Admin' : 'Alice Student',
    expiresAt: DateTime.now().add(const Duration(hours: 1)),
  );

  @override
  Future<Object?> submitInstitutionRequest({
    required String collegeName,
    required String branchName,
    required int semester,
    String? subjectName,
  }) async {
    studentSubmissions.add({
      'collegeName': collegeName,
      'branchName': branchName,
      'semester': semester,
      'subjectName': subjectName,
    });
    return _requestJson();
  }

  @override
  Future<Object?> requestAdminApi(
    String method,
    String path, {
    Map<String, Object?>? body,
  }) async {
    adminCalls.add((method, path, body));
    if (method == 'GET' && path == '/institutions') {
      return [
        {
          'id': '33333333-3333-4333-8333-333333333333',
          'name': 'Existing University',
          'shortName': 'EU',
          'slug': 'existing-university',
          'websiteUrl': 'https://eu.example.edu',
          'isActive': true,
          'createdAt': '2027-01-01T08:00:00.000Z',
          'updatedAt': '2027-01-01T08:00:00.000Z',
        },
      ];
    }
    if (method == 'GET' && path.startsWith('/admin/institution-requests?')) {
      return {
        'items': [_requestJson()],
        'total': 1,
        'page': 1,
        'pageSize': 20,
      };
    }
    if (method == 'GET' && path.startsWith('/admin/institution-requests/')) {
      return nextDetailOverride ?? _requestJson();
    }
    if (method == 'PATCH' && path.startsWith('/admin/institution-requests/')) {
      final status = body?['status'] as String? ?? 'in_review';
      return {
        'request': _requestJson(
          status: status,
          reviewNotes: body?['reviewNotes'] as String?,
          linkedInstitutionId: body?['linkedInstitutionId'] as String?,
          duplicateOfRequestId: body?['duplicateOfRequestId'] as String?,
          reviewerName: 'Platform Admin',
        ),
      };
    }
    throw UnimplementedError('$method $path');
  }

  @override
  Future<void> logout() async {}

  @override
  Future<AuthenticatedIdentity?> refresh() async => null;

  @override
  Future<void> dispose() async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('student submits via InstitutionRequestRepository without spoofing identity', () async {
    final adapter = _FakeBackendAdapter(role: MockRole.user);
    final auth = MockAuth(SharedPreferences.getInstance(), authentication: adapter);
    await auth.signInWithGoogleIdToken('tok', accountIntent: 'user');
    final repo = InstitutionRequestRepository(auth);
    final backendCatalog = BackendCatalogRequestRepository(repo);

    final created = await backendCatalog.submit(
      'ignored-client-id',
      college: '  Example Tech ',
      department: ' Computer Science ',
      semester: 3,
      subject: ' Algorithms ',
    );

    expect(created.college, 'Example Tech');
    expect(adapter.studentSubmissions, hasLength(1));
    expect(adapter.studentSubmissions.first.keys.toSet(), {
      'collegeName',
      'branchName',
      'semester',
      'subjectName',
    });
    auth.dispose();
  });

  test('non-student role cannot call submitInstitutionRequest', () async {
    final adapter = _FakeBackendAdapter(role: MockRole.admin);
    final auth = MockAuth(SharedPreferences.getInstance(), authentication: adapter);
    await auth.signInWithGoogleIdToken('tok', accountIntent: 'admin');
    final repo = InstitutionRequestRepository(auth);

    await expectLater(
      repo.submit(collegeName: 'X Univ', branchName: 'CSE', semester: 1),
      throwsA(isA<AuthException>()),
    );
    auth.dispose();
  });

  testWidgets('admin table renders student name/email on wide screens and supports review', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final adapter = _FakeBackendAdapter(role: MockRole.admin);
    final auth = MockAuth(SharedPreferences.getInstance(), authentication: adapter);
    await auth.signInWithGoogleIdToken('tok', accountIntent: 'admin');
    final repo = InstitutionRequestRepository(auth);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: InstitutionRequestsSection(repository: repo)),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(DataTable), findsOneWidget);
    expect(find.text('Example Tech'), findsOneWidget);
    expect(find.text('Alice Student'), findsOneWidget);
    expect(find.text('alice@example.edu'), findsOneWidget);
    expect(find.text('Algorithms'), findsOneWidget);

    await tester.ensureVisible(find.text('Review'));
    await tester.tap(find.text('Review'));
    await tester.pumpAndSettle();

    expect(find.text('REQUEST INFORMATION'), findsOneWidget);
    expect(find.text('STUDENT INFORMATION'), findsOneWidget);
    expect(find.text('Mark In Review'), findsOneWidget);
    expect(find.text('Mark as Added'), findsOneWidget);

    await tester.tap(find.text('Mark In Review'));
    await tester.pumpAndSettle();

    final patchCall = adapter.adminCalls.where((c) => c.$1 == 'PATCH').single;
    expect(patchCall.$3?['status'], 'in_review');
    await tester.pumpWidget(const SizedBox.shrink());
    auth.dispose();
  });

  testWidgets('admin section switches to cards on narrow viewports', (tester) async {
    tester.view.physicalSize = const Size(600, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final adapter = _FakeBackendAdapter(role: MockRole.admin);
    final auth = MockAuth(SharedPreferences.getInstance(), authentication: adapter);
    await auth.signInWithGoogleIdToken('tok', accountIntent: 'admin');
    final repo = InstitutionRequestRepository(auth);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: InstitutionRequestsSection(repository: repo)),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(DataTable), findsNothing);
    expect(find.byType(Card), findsOneWidget);
    expect(find.textContaining('Alice Student'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    auth.dispose();
  });
}
