import 'package:flutter/foundation.dart';

import '../../features/saved/mock_auth.dart';
import '../models/catalog_request.dart';
import '../models/institution_request.dart';
import 'catalog_request_repository.dart';

class InstitutionRequestRepository {
  const InstitutionRequestRepository(this.auth);

  final MockAuth auth;
  static const pageSize = 20;

  Future<InstitutionRequest> submit({
    required String collegeName,
    required String branchName,
    required int semester,
    String? subjectName,
  }) async {
    final cleanedSubject = subjectName?.trim();
    final response = await auth.submitInstitutionRequest(
      collegeName: collegeName.trim(),
      branchName: branchName.trim(),
      semester: semester,
      subjectName:
          cleanedSubject == null || cleanedSubject.isEmpty ? null : cleanedSubject,
    );
    return _request(response);
  }

  Future<InstitutionRequestPage> list({
    String status = 'all',
    String search = '',
    int page = 1,
    int pageSize = InstitutionRequestRepository.pageSize,
  }) async {
    final query = Uri(
      queryParameters: {
        'status': status,
        'search': search,
        'page': '$page',
        'pageSize': '$pageSize',
      },
    ).query;
    final response = await auth.requestAdminApi(
      'GET',
      '/admin/institution-requests?$query',
    );
    if (response is! Map<String, dynamic>) {
      throw const FormatException('Institution requests response is malformed.');
    }
    return InstitutionRequestPage.fromJson(response);
  }

  Future<InstitutionRequest> get(String id) async {
    final response = await auth.requestAdminApi(
      'GET',
      '/admin/institution-requests/${Uri.encodeComponent(id)}',
    );
    return _request(response);
  }

  Future<InstitutionRequest> review(
    String id, {
    required InstitutionRequestStatus status,
    String? reviewNotes,
    String? linkedInstitutionId,
    NewInstitutionFields? newInstitution,
    String? duplicateOfRequestId,
  }) async {
    final body = <String, Object?>{
      'status': status.apiValue,
      if (reviewNotes != null && reviewNotes.trim().isNotEmpty)
        'reviewNotes': reviewNotes.trim(),
      'linkedInstitutionId': ?linkedInstitutionId,
      if (newInstitution != null) 'newInstitution': newInstitution.toJson(),
      if (duplicateOfRequestId != null &&
          duplicateOfRequestId.trim().isNotEmpty)
        'duplicateOfRequestId': duplicateOfRequestId.trim(),
    };
    final response = await auth.requestAdminApi(
      'PATCH',
      '/admin/institution-requests/${Uri.encodeComponent(id)}',
      body: body,
    );
    if (response is! Map<String, dynamic> ||
        response['request'] is! Map<String, dynamic>) {
      throw const FormatException(
        'Institution request review response is malformed.',
      );
    }
    return InstitutionRequest.fromJson(
      response['request'] as Map<String, dynamic>,
    );
  }

  InstitutionRequest _request(Object? response) {
    if (response is! Map<String, dynamic>) {
      throw const FormatException('Institution request response is malformed.');
    }
    return InstitutionRequest.fromJson(response);
  }
}

/// Connects the existing student catalog request dialog to the backend API.
class BackendCatalogRequestRepository extends ChangeNotifier
    implements CatalogRequestRepository {
  BackendCatalogRequestRepository(this._repository);

  final InstitutionRequestRepository _repository;

  @override
  Future<CatalogRequest> submit(
    String userId, {
    required String college,
    required String department,
    required int semester,
    String? subject,
  }) async {
    final created = await _repository.submit(
      collegeName: college,
      branchName: department,
      semester: semester,
      subjectName: subject,
    );
    if (hasListeners) notifyListeners();
    return CatalogRequest(
      id: created.id,
      userId: created.studentUserId,
      college: created.collegeName,
      newCollege: true,
      department: created.branchName,
      newDepartment: true,
      semester: created.semester,
      subject: created.subjectName,
      status: switch (created.status) {
        InstitutionRequestStatus.added => CatalogRequestStatus.approved,
        InstitutionRequestStatus.rejected ||
        InstitutionRequestStatus.duplicate => CatalogRequestStatus.rejected,
        InstitutionRequestStatus.pending ||
        InstitutionRequestStatus.inReview => CatalogRequestStatus.pending,
      },
      createdAt: created.createdAt,
    );
  }

  @override
  Future<List<CatalogRequest>> listMine(String userId) async => const [];
}
