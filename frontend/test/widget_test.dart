import 'package:codess_study_hub/app/app.dart';
import 'package:codess_study_hub/features/subjects/screens/subject_workspace.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _openHome(WidgetTester tester, Size size) async {
  await tester.binding.setSurfaceSize(size);
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final dispatcher = tester.binding.platformDispatcher;
  dispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(
    disableAnimations: true,
  );
  addTearDown(dispatcher.clearAccessibilityFeaturesTestValue);
  await tester.pumpWidget(const StudyHubApp());
  await tester.pumpAndSettle();
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('cancel keeps the query, switching and clearing reset scope', (
    tester,
  ) async {
    await _openHome(tester, const Size(1366, 900));
    await tester.enterText(find.byType(TextField), 'DAA');
    await tester.tap(find.byTooltip('Search subjects'));
    await tester.pumpAndSettle();
    expect(find.text('Where do you study?'), findsOneWidget);
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    expect(find.text('DAA'), findsOneWidget);
    expect(find.text('Recently searched'), findsNothing);
    await tester.tap(find.byTooltip('Search subjects'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('DTU'));
    await tester.pumpAndSettle();
    GoRouter.of(tester.element(find.byType(SubjectWorkspace))).pop();
    await tester.pumpAndSettle();
    expect(find.text('Recently searched'), findsOneWidget);
    await tester.tap(find.text('DTU'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('NSUT'));
    await tester.pumpAndSettle();
    expect(find.text('Recently searched'), findsNothing);
    await tester.tap(find.text('NSUT'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Clear remembered institution'));
    await tester.pumpAndSettle();
    expect(find.text('Searching in'), findsNothing);
    expect(
      (await SharedPreferences.getInstance()).containsKey('academic-context'),
      isFalse,
    );
  });

  testWidgets(
    'ambiguous search needs a selection and recent cards reopen the offering',
    (tester) async {
      SharedPreferences.setMockInitialValues({
        'academic-context': '{"institution":"DTU"}',
      });
      await _openHome(tester, const Size(1366, 900));
      await tester.enterText(find.byType(TextField), 'a');
      await tester.tap(find.byTooltip('Search subjects'));
      await tester.pumpAndSettle();
      expect(find.text('Choose a subject'), findsOneWidget);
      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();
      expect(find.text('Recently searched'), findsNothing);
      await tester.tap(find.byTooltip('Search subjects'));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('DBMS · Database'));
      await tester.pumpAndSettle();
      final router = GoRouter.of(tester.element(find.byType(SubjectWorkspace)));
      router.pop();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Database Management Systems'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Semester 4 · DBMS'), findsWidgets);
    },
  );

  testWidgets('guest searches by alias then chooses institution by full name', (
    tester,
  ) async {
    await _openHome(tester, const Size(1366, 900));
    await tester.enterText(find.byType(TextField), 'sql');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byType(TextField).last,
      'Delhi Technological University',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('DTU'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Semester 4 · DBMS'), findsWidgets);
  });

  testWidgets(
    'remembered institution scopes searches without seeding history',
    (tester) async {
      SharedPreferences.setMockInitialValues({
        'academic-context':
            '{"institution":"DTU","branch":"Computer Science","semester":4}',
      });
      await _openHome(tester, const Size(1366, 900));
      expect(find.text('Recently searched'), findsNothing);
      await tester.enterText(find.byType(TextField), 'CN');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      expect(find.textContaining('Try another name'), findsOneWidget);
      await tester.enterText(
        find.byType(TextField),
        'Design and Analysis of Algorithms',
      );
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      expect(find.textContaining('Semester 4 · DAA'), findsWidgets);
    },
  );

  testWidgets('Homepage starts with subject search', (tester) async {
    await _openHome(tester, const Size(1366, 800));
    expect(find.text('What are we studying?'), findsOneWidget);
    expect(find.text('Explore subjects'), findsNothing);
    expect(find.byType(TextField), findsOneWidget);
    await tester.tap(find.text('Browse by semester'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(ActionChip, 'DBMS'), findsNothing);
    expect(find.text('OR BROWSE BY COLLEGE'), findsNothing);
    expect(find.text('Find your subject.'), findsNothing);
    expect(find.text("Can't find yours? Request it here."), findsOneWidget);
  });

  testWidgets('Homepage college browser fits a 320 px phone', (tester) async {
    SharedPreferences.setMockInitialValues({
      'academic-context':
          '{"institution":"DTU","branch":"Computer Science","semester":4}',
      'recent-subjects:academic-context:DTU': <String>[
        'dtu-cse-s4-dbms',
        'dtu-cse-s4-daa',
      ],
    });
    await _openHome(tester, const Size(320, 740));
    expect(find.text('What are we studying?'), findsOneWidget);
    expect(find.text('Recently searched'), findsOneWidget);
    await tester.ensureVisible(find.text('Browse by semester'));
    await tester.tap(find.text('Browse by semester'));
    await tester.pumpAndSettle();
    expect(find.text('Computer Science'), findsWidgets);
    expect(find.text('4'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'College filters reset the branch and show offerings directly on the homepage',
    (tester) async {
      await _openHome(tester, const Size(850, 900));
      await tester.ensureVisible(find.text('Browse by semester'));
      await tester.tap(find.text('Browse by semester'));
      await tester.pumpAndSettle();

      Future<void> choose(int fieldIndex, String option) async {
        final field = find.byIcon(Icons.expand_more_rounded).at(fieldIndex);
        await tester.ensureVisible(field);
        await tester.tap(field);
        await tester.pumpAndSettle();
        await tester.tap(find.text(option).last);
        await tester.pumpAndSettle();
      }

      await choose(0, 'DTU');
      await choose(1, 'Mechanical');
      await choose(0, 'IIIT Delhi');
      expect(find.text('Select branch'), findsOneWidget);
      final explore = find.widgetWithText(OutlinedButton, 'Explore subjects');
      await tester.ensureVisible(explore);
      await tester.tap(explore);
      await tester.pumpAndSettle();
      expect(find.text('Required'), findsNWidgets(2));
      await choose(1, 'Computer Science');
      await choose(2, '5');
      expect(find.text('Required'), findsNothing);
      expect(find.text('CN · IIIT Delhi').hitTestable(), findsOneWidget);
      expect(find.text('Browse subjects'), findsNothing);
      await tester.tap(find.text('CN · IIIT Delhi'));
      await tester.pumpAndSettle();
      expect(
        find.text('IIIT Delhi · Computer Science · Semester 5 · CN'),
        findsWidgets,
      );
    },
  );
}
