import 'package:codess_study_hub/app/app.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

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
  testWidgets('Homepage shows only the college browser', (tester) async {
    await _openHome(tester, const Size(1366, 800));
    expect(find.text('Find your subjects.'), findsOneWidget);
    expect(find.text('Explore subjects'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    expect(find.widgetWithText(ActionChip, 'DBMS'), findsNothing);
    expect(find.text('OR BROWSE BY COLLEGE'), findsNothing);
    expect(find.text('Find your subject.'), findsNothing);
    expect(find.text("Can't find yours? Request it here."), findsOneWidget);
  });

  testWidgets('Homepage college browser fits a 320 px phone', (tester) async {
    await _openHome(tester, const Size(320, 740));
    expect(find.text('Find your subjects.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'College filters reset the branch and show offerings directly on the homepage',
    (tester) async {
      await _openHome(tester, const Size(850, 900));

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
