import 'package:codess_study_hub/data/models/institution.dart';
import 'package:codess_study_hub/data/models/mock_role.dart';
import 'package:codess_study_hub/data/repositories/institution_repository.dart';
import 'package:codess_study_hub/features/admin/institution_management_section.dart';
import 'package:codess_study_hub/features/saved/mock_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _InstituteApi
    implements GoogleIdTokenAuthenticationAdapter, AdminApiAdapter {
  final Map<String, Institution> records = {};
  var failList = false;
  var nextId = 1;

  Map<String, Object?> _json(Institution institution) => {
    'id': institution.id,
    'name': institution.name,
    'shortName': institution.shortName,
    'slug': institution.slug,
    'websiteUrl': institution.websiteUrl,
    'isActive': institution.isActive,
    'createdAt': institution.createdAt.toIso8601String(),
    'updatedAt': institution.updatedAt.toIso8601String(),
  };

  @override
  Future<Object?> requestAdminApi(
    String method,
    String path, {
    Map<String, Object?>? body,
  }) async {
    if (failList &&
        method == 'GET' &&
        path.startsWith('/admin/institutions?')) {
      throw const AuthException('Test API error');
    }
    if (method == 'GET' && path.startsWith('/admin/institutions?')) {
      final query = Uri.parse(path).queryParameters;
      final matches = records.values
          .where(
            (item) =>
                query['search']!.isEmpty ||
                '${item.name} ${item.shortName} ${item.slug}'
                    .toLowerCase()
                    .contains(query['search']!.toLowerCase()),
          )
          .toList();
      return {
        'items': matches.map(_json).toList(),
        'total': matches.length,
        'page': int.parse(query['page']!),
        'pageSize': int.parse(query['pageSize']!),
      };
    }
    if (method == 'GET' && path.startsWith('/admin/institutions/')) {
      final id = path.split('/').last;
      return _json(records[id]!);
    }
    if (method == 'POST') {
      final now = DateTime.now().toUtc();
      final institution = Institution(
        id: 'test-${nextId++}',
        name: body!['name']! as String,
        shortName: body['shortName']! as String,
        slug: body['slug']! as String,
        websiteUrl: Uri.parse(body['websiteUrl']! as String).toString(),
        isActive: true,
        createdAt: now,
        updatedAt: now,
      );
      records[institution.id] = institution;
      return _json(institution);
    }
    if (method == 'PATCH' && path.endsWith('/status')) {
      final id = path.split('/')[3];
      final old = records[id]!;
      final updated = Institution(
        id: old.id,
        name: old.name,
        shortName: old.shortName,
        slug: old.slug,
        websiteUrl: old.websiteUrl,
        isActive: body!['isActive']! as bool,
        createdAt: old.createdAt,
        updatedAt: DateTime.now().toUtc(),
      );
      records[id] = updated;
      return _json(updated);
    }
    throw StateError('Unexpected API request: $method $path');
  }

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
    id: 'admin-1',
    role: MockRole.admin,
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
  Future<({MockAuth auth, _InstituteApi api})> createAuth() async {
    SharedPreferences.setMockInitialValues({});
    final api = _InstituteApi();
    final auth = MockAuth(SharedPreferences.getInstance(), authentication: api);
    await auth.restore();
    await auth.signInWithGoogleIdToken('test-token', accountIntent: 'admin');
    return (auth: auth, api: api);
  }

  testWidgets('lists institutes and creates through the authenticated API', (
    tester,
  ) async {
    final (:auth, :api) = await createAuth();
    addTearDown(auth.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: InstitutionManagementSection(
            repository: InstitutionRepository(auth),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('No institutes yet.'), findsOneWidget);

    await tester.tap(find.text('Add the first institute'));
    await tester.pumpAndSettle();
    Future<void> enter(String label, String value) async {
      const indices = {
        'Institute name': 0,
        'Short name': 1,
        'Identifier': 2,
        'Website URL': 3,
      };
      await tester.enterText(
        find.byType(TextFormField).at(indices[label]!),
        value,
      );
    }

    await enter('Institute name', 'Delhi Technological University');
    await enter('Short name', 'DTU');
    await enter('Identifier', 'dtu');
    await enter('Website URL', 'https://dtu.ac.in');
    await tester.tap(find.text('Create'));
    await tester.pumpAndSettle();

    expect(api.records, hasLength(1));
    expect(find.text('Delhi Technological University'), findsOneWidget);
    expect(find.text('Active'), findsOneWidget);

    await tester.tap(find.byTooltip('Institute actions'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Deactivate'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Deactivate').last);
    await tester.pumpAndSettle();
    expect(api.records.values.single.isActive, isFalse);
    expect(find.text('Inactive'), findsOneWidget);

    await tester.tap(find.text('Delhi Technological University').first);
    await tester.pumpAndSettle();
    expect(find.text('dtu'), findsOneWidget);
    expect(find.text('https://dtu.ac.in'), findsOneWidget);
  });

  testWidgets('shows institute API errors with a retry action', (tester) async {
    final (:auth, :api) = await createAuth();
    addTearDown(auth.dispose);
    api.failList = true;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: InstitutionManagementSection(
            repository: InstitutionRepository(auth),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Could not load institutes'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);
  });
}
