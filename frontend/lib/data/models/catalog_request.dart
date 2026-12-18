enum CatalogRequestStatus { pending, approved, rejected }

/// A student's request to add a college, department or subject that is
/// missing from the catalogue. A moderator reviews it before it goes live.
class CatalogRequest {
  const CatalogRequest({
    required this.id,
    required this.userId,
    required this.college,
    required this.newCollege,
    required this.department,
    required this.newDepartment,
    required this.semester,
    required this.subject,
    required this.status,
    required this.createdAt,
  });

  factory CatalogRequest.fromJson(Map<String, dynamic> json) => CatalogRequest(
    id: json['id'] as String,
    userId: json['userId'] as String,
    college: json['college'] as String,
    newCollege: json['newCollege'] as bool? ?? false,
    department: json['department'] as String,
    newDepartment: json['newDepartment'] as bool? ?? false,
    semester: json['semester'] as int,
    subject: json['subject'] as String?,
    status:
        CatalogRequestStatus.values.asNameMap()[json['status']] ??
        CatalogRequestStatus.pending,
    createdAt: DateTime.parse(json['createdAt'] as String),
  );

  final String id;
  final String userId;
  final String college;
  final bool newCollege;
  final String department;
  final bool newDepartment;
  final int semester;
  final String? subject;
  final CatalogRequestStatus status;
  final DateTime createdAt;

  Map<String, dynamic> toJson() => {
    'id': id,
    'userId': userId,
    'college': college,
    'newCollege': newCollege,
    'department': department,
    'newDepartment': newDepartment,
    'semester': semester,
    'subject': subject,
    'status': status.name,
    'createdAt': createdAt.toIso8601String(),
  };
}
