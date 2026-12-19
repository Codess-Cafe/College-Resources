class Institution {
  const Institution({
    required this.id,
    required this.name,
    required this.shortName,
    required this.slug,
    required this.websiteUrl,
    required this.isActive,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String name;
  final String shortName;
  final String slug;
  final String websiteUrl;
  final bool isActive;
  final DateTime createdAt;
  final DateTime updatedAt;

  factory Institution.fromJson(Map<String, dynamic> json) => Institution(
    id: json['id'] as String,
    name: json['name'] as String,
    shortName: json['shortName'] as String,
    slug: json['slug'] as String,
    websiteUrl: json['websiteUrl'] as String,
    isActive: json['isActive'] as bool,
    createdAt: DateTime.parse(json['createdAt'] as String),
    updatedAt: DateTime.parse(json['updatedAt'] as String),
  );
}

class InstitutionPage {
  const InstitutionPage({
    required this.items,
    required this.total,
    required this.page,
    required this.pageSize,
  });

  final List<Institution> items;
  final int total;
  final int page;
  final int pageSize;

  factory InstitutionPage.fromJson(Map<String, dynamic> json) {
    final items = json['items'];
    if (items is! List) {
      throw const FormatException('Institute list response is malformed.');
    }
    return InstitutionPage(
      items: items
          .map((item) => Institution.fromJson(item as Map<String, dynamic>))
          .toList(growable: false),
      total: json['total'] as int,
      page: json['page'] as int,
      pageSize: json['pageSize'] as int,
    );
  }
}
