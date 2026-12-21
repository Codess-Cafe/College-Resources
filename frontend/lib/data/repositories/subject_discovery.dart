import '../models/subject_offering.dart';
import 'academic_repository.dart';

// Display aliases for the bundled catalogue. Routing always uses offering IDs.
const institutionNames = {
  'DTU': 'Delhi Technological University',
  'NSUT': 'Netaji Subhas University of Technology',
  'IIIT Delhi': 'Indraprastha Institute of Information Technology Delhi',
  'IGDTUW': 'Indira Gandhi Delhi Technical University for Women',
  'GGSIPU': 'Guru Gobind Singh Indraprastha University',
};

String _normalize(String term) =>
    term.toLowerCase().replaceAll(RegExp('[^a-z0-9]'), '');

bool matchesInstitution(String name, String query) {
  final term = _normalize(query);
  return _normalize(name).startsWith(term) ||
      (name == 'GGSIPU' && 'ipu'.startsWith(term)) ||
      _normalize(institutionNames[name] ?? name).contains(term);
}

List<SubjectOffering> findSubjects(
  AcademicRepository catalogue,
  String query,
  String? institution,
) {
  final term = query.trim().replaceAll('.', '');
  if (term.isEmpty) return [];
  final words = term.toLowerCase().split(RegExp(r'\s+'));
  final matches = <String, SubjectOffering>{};
  final exact = <String, SubjectOffering>{};
  for (final item in catalogue.searchOfferings(
    term,
    institution: institution,
  )) {
    final subject = item.subject;
    final keys = [subject.code, subject.title, ...subject.aliases];
    if (!words.every(keys.join(' ').toLowerCase().contains)) continue;
    matches[item.id] = item;
    if (keys.any((key) => _normalize(key) == _normalize(term))) {
      exact[item.id] = item;
    }
  }
  return (exact.isEmpty ? matches : exact).values.toList();
}
