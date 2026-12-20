import '../models/institution.dart';
import '../models/institution_access.dart';
import '../../features/saved/mock_auth.dart';

class InstitutionAccessRepository {
  const InstitutionAccessRepository(this.auth);

  final MockAuth auth;
  static const pageSize = 20;

  Future<List<Institution>> listAvailableInstitutions() async {
    final response = await auth.requestContributorApi('GET', '/institutions');
    if (response is! List) {
      throw const FormatException(
        'Available institutes response is malformed.',
      );
    }
    return response
        .map((item) => Institution.fromJson(item as Map<String, dynamic>))
        .toList(growable: false);
  }

  Future<List<InstitutionAccessRequest>> listOwnRequests() async => _decodeList(
    await auth.requestContributorApi(
      'GET',
      '/contributor/institution-access/requests',
    ),
    InstitutionAccessRequest.fromJson,
    'Access request',
  );

  Future<List<ContributorInstitutionAssignment>> listOwnAssignments() async =>
      _decodeList(
        await auth.requestContributorApi(
          'GET',
          '/contributor/institution-access/assignments',
        ),
        ContributorInstitutionAssignment.fromJson,
        'Institute assignments',
      );

  Future<InstitutionAccessRequest> submitRequest(String institutionId) async {
    final response = await auth.requestContributorApi(
      'POST',
      '/contributor/institution-access/requests',
      body: {'institutionId': institutionId},
    );
    return InstitutionAccessRequest.fromJson(
      _object(response, 'Access request'),
    );
  }

  Future<InstitutionAccessPage<InstitutionAccessRequest>> listRequests({
    String status = 'pending',
    String search = '',
    int page = 1,
  }) async {
    final query = Uri(
      queryParameters: {
        'status': status,
        'search': search,
        'page': '$page',
        'pageSize': '$pageSize',
      },
    ).query;
    return _page(
      await auth.requestAdminApi(
        'GET',
        '/admin/institution-access/requests?$query',
      ),
      InstitutionAccessRequest.fromJson,
      'Access requests',
    );
  }

  Future<InstitutionAccessPage<ContributorSummary>> listContributors({
    String search = '',
    int page = 1,
  }) async {
    final query = Uri(
      queryParameters: {
        'search': search,
        'page': '$page',
        'pageSize': '$pageSize',
      },
    ).query;
    return _page(
      await auth.requestAdminApi('GET', '/admin/contributors?$query'),
      ContributorSummary.fromJson,
      'Contributors',
    );
  }

  Future<ContributorSummary> getContributor(String id) async =>
      ContributorSummary.fromJson(
        _object(
          await auth.requestAdminApi('GET', '/admin/contributors/$id'),
          'Contributor',
        ),
      );

  Future<
    ({
      InstitutionAccessRequest request,
      ContributorInstitutionAssignment? assignment,
    })
  >
  decideRequest(
    String id, {
    required String decision,
    String? reviewNotes,
  }) async {
    final result = _object(
      await auth.requestAdminApi(
        'POST',
        '/admin/institution-access/requests/$id/decision',
        body: {'decision': decision, 'reviewNotes': reviewNotes},
      ),
      'Request decision',
    );
    final assignment = result['assignment'];
    return (
      request: InstitutionAccessRequest.fromJson(
        result['request'] as Map<String, dynamic>,
      ),
      assignment: assignment == null
          ? null
          : ContributorInstitutionAssignment.fromJson(
              assignment as Map<String, dynamic>,
            ),
    );
  }

  Future<ContributorInstitutionAssignment> revokeAssignment(
    String assignmentId,
  ) async => ContributorInstitutionAssignment.fromJson(
    _object(
      await auth.requestAdminApi(
        'POST',
        '/admin/contributor-institution-assignments/$assignmentId/revoke',
      ),
      'Assignment',
    ),
  );

  List<T> _decodeList<T>(
    Object? response,
    T Function(Map<String, dynamic>) decode,
    String label,
  ) {
    if (response is! List) {
      throw FormatException('$label response is malformed.');
    }
    return response
        .map((item) => decode(item as Map<String, dynamic>))
        .toList(growable: false);
  }

  InstitutionAccessPage<T> _page<T>(
    Object? response,
    T Function(Map<String, dynamic>) decode,
    String label,
  ) {
    final data = _object(response, label);
    final items = data['items'];
    if (items is! List) throw FormatException('$label response is malformed.');
    return InstitutionAccessPage(
      items: items
          .map((item) => decode(item as Map<String, dynamic>))
          .toList(growable: false),
      total: data['total'] as int,
      page: data['page'] as int,
      pageSize: data['pageSize'] as int,
    );
  }

  Map<String, dynamic> _object(Object? response, String label) {
    if (response is! Map<String, dynamic>) {
      throw FormatException('$label response is malformed.');
    }
    return response;
  }
}
