import '../models/institution.dart';
import '../../features/saved/mock_auth.dart';

class InstitutionRepository {
  const InstitutionRepository(this.auth);

  final MockAuth auth;
  static const pageSize = 10;

  Future<InstitutionPage> list({String search = '', int page = 1}) async {
    final query = Uri(
      queryParameters: {
        'search': search,
        'page': '$page',
        'pageSize': '$pageSize',
      },
    ).query;
    final response = await auth.requestAdminApi(
      'GET',
      '/admin/institutions?$query',
    );
    if (response is! Map<String, dynamic>) {
      throw const FormatException('Institute list response is malformed.');
    }
    return InstitutionPage.fromJson(response);
  }

  Future<Institution> get(String id) async {
    final response = await auth.requestAdminApi(
      'GET',
      '/admin/institutions/${Uri.encodeComponent(id)}',
    );
    return _institution(response);
  }

  Future<Institution> create({
    required String name,
    required String shortName,
    required String slug,
    required String websiteUrl,
  }) async {
    final response = await auth.requestAdminApi(
      'POST',
      '/admin/institutions',
      body: {
        'name': name,
        'shortName': shortName,
        'slug': slug,
        'websiteUrl': websiteUrl,
      },
    );
    return _institution(response);
  }

  Future<Institution> update(
    String id, {
    required String name,
    required String shortName,
    required String slug,
    required String websiteUrl,
  }) async {
    final response = await auth.requestAdminApi(
      'PATCH',
      '/admin/institutions/${Uri.encodeComponent(id)}',
      body: {
        'name': name,
        'shortName': shortName,
        'slug': slug,
        'websiteUrl': websiteUrl,
      },
    );
    return _institution(response);
  }

  Future<Institution> setActive(String id, bool isActive) async {
    final response = await auth.requestAdminApi(
      'PATCH',
      '/admin/institutions/${Uri.encodeComponent(id)}/status',
      body: {'isActive': isActive},
    );
    return _institution(response);
  }

  Institution _institution(Object? response) {
    if (response is! Map<String, dynamic>) {
      throw const FormatException('Institute response is malformed.');
    }
    return Institution.fromJson(response);
  }
}
