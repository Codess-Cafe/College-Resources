import 'package:codess_study_hub/data/models/subject_offering.dart';
import 'package:codess_study_hub/data/repositories/academic_repository.dart';
import 'package:codess_study_hub/data/repositories/subject_discovery.dart';
import 'package:codess_study_hub/features/saved/academic_context.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'university abbreviations and aliases resolve against the catalogue',
    () {
      for (final pair in {
        'IPU': 'GGSIPU',
        'GGSIPU': 'GGSIPU',
        'IGDTU': 'IGDTUW',
        'd.t.u.': 'DTU',
      }.entries) {
        expect(
          const AcademicRepository().institutions.where(
            (school) => matchesInstitution(school, pair.key),
          ),
          [pair.value],
        );
      }
    },
  );

  test(
    'recent offerings persist per account and university, newest first',
    () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = SharedPreferences.getInstance();
      final session = AcademicContext(prefs);
      await session.restore(user: 'a');
      await session.set(institution: 'DTU');
      const catalogue = AcademicRepository();
      final daa = catalogue.offeringById('dtu-cse-s4-daa')!;
      final dbms = catalogue.offeringById('dtu-cse-s4-dbms')!;
      await session.recordSearch(daa);
      await session.recordSearch(dbms);
      expect(session.recent, [dbms, daa]);
      await session.recordSearch(daa);
      final next = AcademicContext(prefs);
      await next.restore(user: 'a');
      expect(next.recent, [daa, dbms]);
      await next.set(institution: 'NSUT');
      expect(next.recent, isEmpty);
      for (final user in ['b', null]) {
        await next.restore(user: user);
        await next.set(institution: 'DTU');
        expect(next.recent, isEmpty);
      }
      await next.restore(user: 'a');
      await next.set(institution: 'DTU');
      expect(next.recent, [daa, dbms]);
      // DTU currently only has two offerings. Simulate a third distinct course.
      await next.recordSearch(
        SubjectOffering(
          id: 'third-course',
          institution: 'DTU',
          branch: 'Information Technology',
          semester: 5,
          subject: daa.subject,
          syllabus: const [],
        ),
      );
      expect(
        (await prefs).getStringList('recent-subjects:academic-context:a:DTU'),
        ['third-course', daa.id],
      );
    },
  );

  test(
    'institution-only choices stay separate for guests and accounts',
    () async {
      SharedPreferences.setMockInitialValues({});
      final context = AcademicContext(SharedPreferences.getInstance());
      await context.set(institution: 'NSUT');
      await context.restore(user: 'student');
      expect(context.institution, isNull);
      await context.set(institution: 'DTU');
      await context.restore();
      expect(context.institution, 'NSUT');
      expect(context.isSet, isFalse);
      await context.restore(user: 'student');
      expect(context.institution, 'DTU');
      await context.clear();
      expect(context.institution, isNull);
    },
  );

  test(
    'remembers a selection, tells listeners and restores it later',
    () async {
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
    },
  );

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
