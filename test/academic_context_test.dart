import 'package:codess_study_hub/data/repositories/academic_repository.dart';
import 'package:codess_study_hub/features/saved/academic_context.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('remembers a selection, tells listeners and restores it later', () async {
    SharedPreferences.setMockInitialValues({});
    final first = AcademicContext(SharedPreferences.getInstance());
    var notified = 0;
    first.addListener(() => notified++);
    await first.set(
      institution: 'DTU',
      branch: 'Computer Science',
      semester: 4,
    );
    expect(first.isSet, isTrue);
    expect(first.label, 'DTU · Computer Science · Semester 4');
    expect(notified, 1);
    // Same values again do nothing.
    await first.set(
      institution: 'DTU',
      branch: 'Computer Science',
      semester: 4,
    );
    expect(notified, 1);

    final second = AcademicContext(SharedPreferences.getInstance());
    await second.restore();
    expect(second.institution, 'DTU');
    expect(second.branch, 'Computer Science');
    expect(second.semester, 4);
  });

  test('ignores a college or branch that is not in the catalogue', () async {
    SharedPreferences.setMockInitialValues({});
    final context = AcademicContext(SharedPreferences.getInstance());
    await context.set(institution: 'Nowhere', branch: 'Computer Science');
    expect(context.isSet, isFalse);
  });

  test('ignores unreadable or invalid saved data', () async {
    SharedPreferences.setMockInitialValues({
      'academic-context':
          '{"institution":"Nowhere","branch":"X","semester":99}',
    });
    final context = AcademicContext(SharedPreferences.getInstance());
    await context.restore();
    expect(context.isSet, isFalse);
    expect(context.restored, isTrue);

    SharedPreferences.setMockInitialValues({'academic-context': 'not json'});
    final broken = AcademicContext(SharedPreferences.getInstance());
    await broken.restore();
    expect(broken.isSet, isFalse);
  });

  test('searching can be limited to a college, branch and semester', () {
    const catalogue = AcademicRepository();
    final everywhere = catalogue.searchOfferings('DAA');
    final scoped = catalogue.searchOfferings(
      'DAA',
      institution: 'DTU',
      branch: 'Computer Science',
      semester: 4,
    );
    expect(scoped, isNotEmpty);
    expect(scoped.every((item) => item.institution == 'DTU'), isTrue);
    expect(scoped.length, lessThanOrEqualTo(everywhere.length));
    expect(
      catalogue.searchOfferings(
        'DAA',
        institution: 'DTU',
        branch: 'Computer Science',
        semester: 8,
      ),
      isEmpty,
    );
  });
}
