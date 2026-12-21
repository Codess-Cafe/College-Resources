import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../data/repositories/academic_repository.dart';
import '../../data/models/subject_offering.dart';

/// The college, branch and semester the student last worked in.
///
/// It is saved on the device, so the home page can start from it, and the
/// header search can show subjects from the same college and branch.
class AcademicContext extends ChangeNotifier {
  AcademicContext(this._preferences);

  String _key = 'academic-context';
  static const _catalogue = AcademicRepository();

  final Future<SharedPreferences> _preferences;
  SharedPreferences? _storage;
  String _historyKey(String institution) =>
      'recent-subjects:$_key:$institution';

  List<SubjectOffering> get recent {
    final school = _institution;
    if (school == null) return [];
    try {
      final ids = _storage?.getStringList(_historyKey(school)) ?? [];
      return ids
          .toSet()
          .map(_catalogue.offeringById)
          .whereType<SubjectOffering>()
          .where((item) => item.institution == school)
          .take(2)
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> recordSearch(SubjectOffering item) async {
    if (item.institution != _institution) return;
    final key = _historyKey(item.institution);
    try {
      final storage = _storage ??= await _preferences;
      if (_disposed ||
          key != _historyKey(item.institution) ||
          item.institution != _institution) {
        return;
      }
      final ids = {item.id, ...recent.map((entry) => entry.id)};
      await storage.setStringList(key, ids.take(2).toList());
      if (!_disposed) notifyListeners();
    } catch (_) {
      // History is optional when browser storage is unavailable.
    }
  }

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
      _catalogue.institutions.contains(institution) &&
      (branch == null
          ? semester == null
          : _catalogue.programmes(institution).contains(branch)) &&
      (semester == null || (semester >= 1 && semester <= 8));

  Future<void> restore({String? user}) async {
    final key = user == null ? 'academic-context' : 'academic-context:$user';
    if (_key != key) {
      _key = key;
      _institution = null;
      _branch = null;
      _semester = null;
      _restored = false;
      notifyListeners();
    }
    try {
      _storage = await _preferences;
      final stored = _storage!.getString(key);
      if (stored != null && _institution == null && key == _key) {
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
    if (key != _key || _disposed) return;
    _restored = true;
    notifyListeners();
  }

  /// Remembers a selection. Unknown colleges or branches are ignored.
  Future<void> set({
    required String institution,
    String? branch,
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
    final key = _key;
    notifyListeners();
    try {
      await (await _preferences).setString(
        key,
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
    if (_institution == null) return;
    final key = _key;
    _institution = null;
    _branch = null;
    _semester = null;
    notifyListeners();
    try {
      await (await _preferences).remove(key);
    } catch (_) {}
  }

  bool _disposed = false;
  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
