enum InstitutionRequestStatus {
  pending('pending', 'Pending'),
  inReview('in_review', 'In Review'),
  added('added', 'Added'),
  rejected('rejected', 'Rejected'),
  duplicate('duplicate', 'Duplicate');

  const InstitutionRequestStatus(this.apiValue, this.label);
  final String apiValue;
  final String label;

  static InstitutionRequestStatus fromApi(String? value) =>
      InstitutionRequestStatus.values
          .where((item) => item.apiValue == value)
          .firstOrNull ??
      InstitutionRequestStatus.pending;
}

class LinkedInstitutionSummary {
  const LinkedInstitutionSummary({
    required this.id,
    required this.name,
    required this.shortName,
    required this.slug,
    required this.isActive,
  });

  factory LinkedInstitutionSummary.fromJson(Map<String, dynamic> json) =>
      LinkedInstitutionSummary(
        id: json['id'] as String,
        name: json['name'] as String,
        shortName: json['shortName'] as String,
        slug: json['slug'] as String,
        isActive: json['isActive'] as bool? ?? true,
      );

  final String id;
  final String name;
  final String shortName;
  final String slug;
  final bool isActive;
}

class InstitutionRequest {
  const InstitutionRequest({
    required this.id,
    required this.studentUserId,
    required this.studentName,
    required this.studentEmail,
    required this.collegeName,
    required this.branchName,
    required this.semester,
    required this.subjectName,
    required this.status,
    required this.reviewNotes,
    required this.linkedInstitutionId,
    required this.linkedInstitution,
    required this.duplicateOfRequestId,
    required this.reviewedBy,
    required this.reviewerName,
    required this.reviewedAt,
    required this.createdAt,
    required this.updatedAt,
  });

  factory InstitutionRequest.fromJson(Map<String, dynamic> json) {
    final linked = json['linkedInstitution'];
    return InstitutionRequest(
      id: json['id'] as String,
      studentUserId: json['studentUserId'] as String,
      studentName: json['studentName'] as String,
      studentEmail: json['studentEmail'] as String,
      collegeName: json['collegeName'] as String,
      branchName: json['branchName'] as String,
      semester: (json['semester'] as num).toInt(),
      subjectName: json['subjectName'] as String?,
      status: InstitutionRequestStatus.fromApi(json['status'] as String?),
      reviewNotes: json['reviewNotes'] as String?,
      linkedInstitutionId: json['linkedInstitutionId'] as String?,
      linkedInstitution: linked is Map<String, dynamic>
          ? LinkedInstitutionSummary.fromJson(linked)
          : null,
      duplicateOfRequestId: json['duplicateOfRequestId'] as String?,
      reviewedBy: json['reviewedBy'] as String?,
      reviewerName: json['reviewerName'] as String?,
      reviewedAt: json['reviewedAt'] is String
          ? DateTime.parse(json['reviewedAt'] as String)
          : null,
      createdAt: DateTime.parse(json['createdAt'] as String),
      updatedAt: DateTime.parse(json['updatedAt'] as String),
    );
  }

  final String id;
  final String studentUserId;
  final String studentName;
  final String studentEmail;
  final String collegeName;
  final String branchName;
  final int semester;
  final String? subjectName;
  final InstitutionRequestStatus status;
  final String? reviewNotes;
  final String? linkedInstitutionId;
  final LinkedInstitutionSummary? linkedInstitution;
  final String? duplicateOfRequestId;
  final String? reviewedBy;
  final String? reviewerName;
  final DateTime? reviewedAt;
  final DateTime createdAt;
  final DateTime updatedAt;
}

class InstitutionRequestPage {
  const InstitutionRequestPage({
    required this.items,
    required this.total,
    required this.page,
    required this.pageSize,
  });

  factory InstitutionRequestPage.fromJson(Map<String, dynamic> json) =>
      InstitutionRequestPage(
        items: [
          for (final item in json['items'] as List<dynamic>)
            InstitutionRequest.fromJson(item as Map<String, dynamic>),
        ],
        total: (json['total'] as num).toInt(),
        page: (json['page'] as num).toInt(),
        pageSize: (json['pageSize'] as num).toInt(),
      );

  final List<InstitutionRequest> items;
  final int total;
  final int page;
  final int pageSize;
}

class NewInstitutionFields {
  const NewInstitutionFields({
    required this.name,
    required this.shortName,
    required this.slug,
    required this.websiteUrl,
  });

  final String name;
  final String shortName;
  final String slug;
  final String websiteUrl;

  Map<String, Object?> toJson() => {
    'name': name,
    'shortName': shortName,
    'slug': slug,
    'websiteUrl': websiteUrl,
  };
}
