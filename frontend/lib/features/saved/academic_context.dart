import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../data/repositories/academic_repository.dart';

/// The college, branch and semester the student last worked in.
///
/// It is saved on the device, so the home page can start from it, and the
/// header search can show subjects from the same college and branch.
class AcademicContext extends ChangeNotifier {
  AcademicContext(this._preferences);

  static const _key = 'academic-context';
  static const _catalogue = AcademicRepository();

  final Future<SharedPreferences> _preferences;
  String? _institution;
  String? _branch;
  int? _semester;
  bool _restored = false;

  String? get institution => _institution;
  String? get branch => _branch;
  int? get semester => _semester;
  bool get restored => _restored;
  bool get isSet => _institution != null && _branch != null;

  /// Short text such as "DTU · Computer Science · Semester 4".
  String get label => [
    ?_institution,
    ?_branch,
    if (_semester != null) 'Semester $_semester',
  ].join(' · ');

  static bool _valid(String? institution, String? branch, int? semester) =>
      institution != null &&
      branch != null &&
      _catalogue.institutions.contains(institution) &&
      _catalogue.programmes(institution).contains(branch) &&
      (semester == null || (semester >= 1 && semester <= 8));

  Future<void> restore() async {
    try {
      final stored = (await _preferences).getString(_key);
      if (stored != null && !isSet) {
        final data = jsonDecode(stored) as Map<String, dynamic>;
        final institution = data['institution'] as String?;
        final branch = data['branch'] as String?;
        final semester = data['semester'] as int?;
        if (_valid(institution, branch, semester)) {
          _institution = institution;
          _branch = branch;
          _semester = semester;
        }
      }
    } catch (_) {
      // Saved data is only a convenience. Start empty when it is unreadable.
    }
    _restored = true;
    notifyListeners();
  }

  /// Remembers a selection. Unknown colleges or branches are ignored.
  Future<void> set({
    required String institution,
    required String branch,
    int? semester,
  }) async {
    if (!_valid(institution, branch, semester)) return;
    if (_institution == institution &&
        _branch == branch &&
        _semester == semester) {
      return;
    }
    _institution = institution;
    _branch = branch;
    _semester = semester;
    notifyListeners();
    try {
      await (await _preferences).setString(
        _key,
        jsonEncode({
          'institution': institution,
          'branch': branch,
          'semester': semester,
        }),
      );
    } catch (_) {
      // Keep working in memory when the device cannot save.
    }
  }

  Future<void> clear() async {
    if (!isSet) return;
    _institution = null;
    _branch = null;
    _semester = null;
    notifyListeners();
    try {
      await (await _preferences).remove(_key);
    } catch (_) {}
  }
}
