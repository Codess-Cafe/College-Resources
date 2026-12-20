import 'package:codess_study_hub/data/models/contribution.dart';
import 'package:codess_study_hub/data/models/academic_resource.dart';
import 'package:codess_study_hub/data/repositories/contribution_repository.dart';
import 'package:codess_study_hub/data/models/mock_role.dart';
import 'package:codess_study_hub/features/saved/mock_auth.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _StudentApi
    implements AuthenticationAdapter, StudentContributionApiAdapter {
  final requests = <(String, String, Map<String, Object?>?)>[];
  bool failSubmission = false;
  var uploadedBytes = 0;

  @override
  Future<AuthenticatedIdentity> authenticate({
    required String identifier,
    required String password,
  }) async => throw const AuthException('Not used.');

  @override
  Future<AuthenticatedIdentity> authenticateGoogle({
    required String idToken,
    required String accountIntent,
  }) async => AuthenticatedIdentity(
    id: 'student-id',
    role: MockRole.user,
    expiresAt: DateTime.now().add(const Duration(minutes: 15)),
  );

  @override
  Future<void> dispose() async {}

  @override
  Future<void> logout() async {}

  @override
  Future<AuthenticatedIdentity?> refresh() async => null;

  @override
  Future<Object?> requestStudentApi(
    String method,
    String path, {
    Map<String, Object?>? body,
  }) async {
    requests.add((method, path, body));
    if (path == '/uploads') {
      return {
        'uploadId': 'upload-id',
        'uploadUrl': '/api/v1/uploads/upload-id/content',
        'expiresAt': DateTime.now()
            .add(const Duration(minutes: 10))
            .toIso8601String(),
      };
    }
    if (path == '/contributions') {
      if (failSubmission) {
        throw const AuthException(
          'Academic catalogue is unavailable.',
          statusCode: 503,
        );
      }
      return _contribution;
    }
    if (path == '/me/contributions') return [_contribution];
    throw AuthException('Unexpected API request: $path');
  }

  @override
  Future<void> uploadStudentFile(
    Uri uploadUrl,
    Stream<List<int>> bytes, {
    required int contentLength,
    void Function(int sent, int total)? onProgress,
  }) async {
    expect(uploadUrl.path, '/api/v1/uploads/upload-id/content');
    await for (final chunk in bytes) {
      uploadedBytes += chunk.length;
      onProgress?.call(uploadedBytes, contentLength);
    }
    expect(uploadedBytes, contentLength);
  }

  static final _contribution = <String, dynamic>{
    'id': 'contribution-id',
    'resourceId': 'resource-id',
    'status': 'pending',
    'reviewNotes': null,
    'submittedAt': '2026-12-20T12:00:00.000Z',
    'uploadId': 'upload-id',
    'title': 'Backend notes',
    'courseId': 'course-id',
    'type': 'notes',
    'format': 'typed',
    'rightsDeclaration': true,
    'rightsBasis': 'I created these notes.',
    'unitIds': <String>[],
    'sourceUrl': null,
    'fileName': 'notes.pdf',
    'sizeBytes': 8,
    'pointsAwarded': 0,
  };
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test(
    'uses the authenticated API for ticket, upload progress and history',
    () async {
      final api = _StudentApi();
      final auth = MockAuth(
        SharedPreferences.getInstance(),
        authentication: api,
      );
      addTearDown(auth.dispose);
      await auth.signInWithGoogleIdToken('fixture', accountIntent: 'user');
      expect(auth.hasStudentApi, isTrue);

      final repository = BackendContributionRepository(auth);
      final ticket = await repository.createUpload(
        const UploadRequest(fileName: 'notes.pdf', sizeBytes: 8),
      );
      final progress = <(int, int)>[];
      await repository.uploadPdf(
        ticket,
        Stream<List<int>>.fromIterable([
          [1, 2, 3, 4],
          [5, 6, 7, 8],
        ]),
        onProgress: (sent, total) => progress.add((sent, total)),
      );
      final entry = await repository.submit(
        SubmissionRequest(
          uploadId: ticket.uploadId,
          title: 'Backend notes',
          courseId: 'course-id',
          type: AcademicResourceType.notes,
          format: ResourceFormat.typed,
          rightsDeclaration: true,
          rightsBasis: 'I created these notes.',
        ),
      );

      expect(entry.contribution.status, ContributionStatus.pending);
      expect(progress, [(4, 8), (8, 8)]);
      expect(
        (await repository.listMine()).single.request.title,
        'Backend notes',
      );
      expect(api.requests.map((request) => request.$2), [
        '/uploads',
        '/contributions',
        '/me/contributions',
      ]);
    },
  );

  test(
    'surfaces backend submission failures without writing a mock entry',
    () async {
      final api = _StudentApi()..failSubmission = true;
      final auth = MockAuth(
        SharedPreferences.getInstance(),
        authentication: api,
      );
      addTearDown(auth.dispose);
      await auth.signInWithGoogleIdToken('fixture', accountIntent: 'user');
      final repository = BackendContributionRepository(auth);
      await expectLater(
        repository.submit(
          const SubmissionRequest(
            uploadId: 'upload-id',
            title: 'Backend notes',
            courseId: 'course-id',
            type: AcademicResourceType.notes,
            format: ResourceFormat.typed,
            rightsDeclaration: true,
            rightsBasis: 'I created these notes.',
          ),
        ),
        throwsA(
          isA<AuthException>()
              .having((error) => error.statusCode, 'statusCode', 503)
              .having(
                (error) => error.message,
                'message',
                contains('catalogue'),
              ),
        ),
      );
      expect(api.requests, hasLength(1));
    },
  );

  test('refuses student API calls without a student session', () async {
    final auth = MockAuth(
      SharedPreferences.getInstance(),
      authentication: _StudentApi(),
    );
    addTearDown(auth.dispose);
    await expectLater(
      auth.requestStudentApi('POST', '/uploads'),
      throwsA(isA<AuthException>()),
    );
  });
}
