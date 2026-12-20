class InstitutionSummary {
  const InstitutionSummary({
    required this.id,
    required this.name,
    required this.shortName,
    required this.slug,
  });

  final String id;
  final String name;
  final String shortName;
  final String slug;

  factory InstitutionSummary.fromJson(Map<String, dynamic> json) =>
      InstitutionSummary(
        id: json['id'] as String,
        name: json['name'] as String,
        shortName: json['shortName'] as String,
        slug: json['slug'] as String,
      );
}

class InstitutionAccessRequest {
  const InstitutionAccessRequest({
    required this.id,
    required this.contributorId,
    required this.contributorName,
    required this.contributorEmail,
    required this.institution,
    required this.status,
    required this.requestedAt,
    required this.reviewNotes,
    required this.reviewedBy,
    required this.reviewedAt,
  });

  final String id;
  final String contributorId;
  final String contributorName;
  final String contributorEmail;
  final InstitutionSummary institution;
  final String status;
  final DateTime requestedAt;
  final String? reviewNotes;
  final String? reviewedBy;
  final DateTime? reviewedAt;

  factory InstitutionAccessRequest.fromJson(Map<String, dynamic> json) =>
      InstitutionAccessRequest(
        id: json['id'] as String,
        contributorId: json['contributorId'] as String,
        contributorName: json['contributorName'] as String,
        contributorEmail: json['contributorEmail'] as String,
        institution: InstitutionSummary.fromJson(
          json['institution'] as Map<String, dynamic>,
        ),
        status: json['status'] as String,
        requestedAt: DateTime.parse(json['requestedAt'] as String),
        reviewNotes: json['reviewNotes'] as String?,
        reviewedBy: json['reviewedBy'] as String?,
        reviewedAt: (json['reviewedAt'] as String?) == null
            ? null
            : DateTime.parse(json['reviewedAt'] as String),
      );
}

class ContributorInstitutionAssignment {
  const ContributorInstitutionAssignment({
    required this.id,
    required this.contributorId,
    required this.institution,
    required this.accessRequestId,
    required this.status,
    required this.assignedBy,
    required this.assignedAt,
    required this.revokedBy,
    required this.revokedAt,
  });

  final String id;
  final String contributorId;
  final InstitutionSummary institution;
  final String accessRequestId;
  final String status;
  final String assignedBy;
  final DateTime assignedAt;
  final String? revokedBy;
  final DateTime? revokedAt;

  factory ContributorInstitutionAssignment.fromJson(
    Map<String, dynamic> json,
  ) => ContributorInstitutionAssignment(
    id: json['id'] as String,
    contributorId: json['contributorId'] as String,
    institution: InstitutionSummary.fromJson(
      json['institution'] as Map<String, dynamic>,
    ),
    accessRequestId: json['accessRequestId'] as String,
    status: json['status'] as String,
    assignedBy: json['assignedBy'] as String,
    assignedAt: DateTime.parse(json['assignedAt'] as String),
    revokedBy: json['revokedBy'] as String?,
    revokedAt: (json['revokedAt'] as String?) == null
        ? null
        : DateTime.parse(json['revokedAt'] as String),
  );
}

class ContributorSummary {
  const ContributorSummary({
    required this.id,
    required this.email,
    required this.displayName,
    required this.avatarUrl,
    required this.createdAt,
    required this.assignments,
  });

  final String id;
  final String email;
  final String displayName;
  final String? avatarUrl;
  final DateTime createdAt;
  final List<ContributorInstitutionAssignment> assignments;

  factory ContributorSummary.fromJson(Map<String, dynamic> json) {
    final assignments = json['assignments'];
    if (assignments is! List) {
      throw const FormatException('Contributor assignments are malformed.');
    }
    return ContributorSummary(
      id: json['id'] as String,
      email: json['email'] as String,
      displayName: json['displayName'] as String,
      avatarUrl: json['avatarUrl'] as String?,
      createdAt: DateTime.parse(json['createdAt'] as String),
      assignments: assignments
          .map(
            (item) => ContributorInstitutionAssignment.fromJson(
              item as Map<String, dynamic>,
            ),
          )
          .toList(growable: false),
    );
  }
}

class InstitutionAccessPage<T> {
  const InstitutionAccessPage({
    required this.items,
    required this.total,
    required this.page,
    required this.pageSize,
  });

  final List<T> items;
  final int total;
  final int page;
  final int pageSize;
}
