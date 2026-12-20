import 'package:codess_study_hub/data/models/academic_resource.dart';
import 'package:codess_study_hub/data/repositories/resource_repository.dart';
import 'package:codess_study_hub/features/saved/saved_resources_page.dart';
import 'package:codess_study_hub/features/saved/saved_session.dart';
import 'package:codess_study_hub/shared/widgets/resources/resource_tile.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const dtu = 'dtu-cse-s4-daa';
const nsut = 'nsut-cse-s4-daa';
const subjects = 'All subjects';
const types = 'All types';

String firstId(String offering, AcademicResourceType type) =>
    const ResourceRepository().approvedForOffering(offering, type).first.id;

Future<SavedSessionState> launch(
  WidgetTester tester, {
  bool guest = false,
  double width = 1280,
}) async {
  await tester.binding.setSurfaceSize(Size(width, 1000));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  SharedPreferences.setMockInitialValues({});
  await tester.pumpWidget(
    const MaterialApp(
      home: SavedSession(child: Scaffold(body: SavedResourcesPage())),
    ),
  );
  await tester.pumpAndSettle();
  final session = tester.state<SavedSessionState>(find.byType(SavedSession));
  if (!guest) {
    await session.auth.signInAsUser();
    for (final id in [
      firstId(dtu, AcademicResourceType.notes),
      firstId(nsut, AcademicResourceType.notes),
      firstId(nsut, AcademicResourceType.pyq),
    ]) {
      await session.repository.save(session.auth.userId!, id);
    }
    await tester.pumpAndSettle();
  }
  return session;
}

Future<void> choose(WidgetTester tester, String menu, String prefix) async {
  await tester.tap(find.byTooltip(menu));
  await tester.pumpAndSettle();
  await tester.tap(find.textContaining(RegExp('^$prefix')).last);
  await tester.pumpAndSettle();
}

void checkCount(int n) {
  expect(find.text('$n ${n == 1 ? "resource" : "resources"}'), findsOneWidget);
  expect(find.byType(ResourceTile), findsNWidgets(n));
}

void main() {
  testWidgets('guest cannot view saved resources or filters', (tester) async {
    await launch(tester, guest: true);
    expect(find.text('Sign in or sign up'), findsOneWidget);
    expect(find.byType(ResourceTile), findsNothing);
    expect(find.byTooltip(subjects), findsNothing);
  });

  testWidgets('defaults, independent filters and identical subject titles', (
    tester,
  ) async {
    await launch(tester);
    expect(find.text(subjects), findsOneWidget);
    expect(find.text(types), findsOneWidget);
    checkCount(3);
    await choose(tester, subjects, 'DTU');
    checkCount(1);
    expect(
      tester
          .widget<ResourceTile>(find.byType(ResourceTile))
          .resource
          .subjectOfferingId,
      dtu,
    );
    await choose(tester, subjects, 'NSUT');
    checkCount(2);
    await choose(tester, subjects, subjects);
    await choose(tester, types, 'Notes');
    checkCount(2);
    await choose(tester, subjects, 'NSUT');
    checkCount(1);
  });

  testWidgets('clearing an empty intersection preserves all saves', (
    tester,
  ) async {
    final session = await launch(tester);
    final before = Set.of(session.savedIds);
    await choose(tester, subjects, 'DTU');
    await choose(tester, types, 'Question paper');
    checkCount(0);
    expect(find.text('No matching resources'), findsOneWidget);
    await tester.tap(find.text('Clear filters'));
    await tester.pumpAndSettle();
    checkCount(3);
    expect(await session.repository.read(session.auth.userId!), before);
  });

  testWidgets(
    'unstar stays on page and external changes refresh options and counts',
    (tester) async {
      final session = await launch(tester);
      final user = session.auth.userId!;
      final notes = firstId(nsut, AcademicResourceType.notes);
      await choose(tester, subjects, 'NSUT');
      await choose(tester, types, 'Notes');
      await tester.tap(find.byKey(ValueKey('star-$notes')));
      await tester.pumpAndSettle();
      checkCount(0);
      await session.repository.save(user, notes);
      await tester.pumpAndSettle();
      checkCount(1);
      await session.repository.remove(user, notes);
      await session.repository.remove(
        user,
        firstId(nsut, AcademicResourceType.pyq),
      );
      await tester.pumpAndSettle();
      checkCount(1);
      expect(find.text(subjects), findsOneWidget);
      await tester.tap(find.byTooltip(types));
      await tester.pumpAndSettle();
      expect(find.text('Question paper'), findsNothing);
      await tester.tapAt(const Offset(4, 4));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Remove from saved resources'));
      await tester.pumpAndSettle();
      expect(find.text('No saved resources yet.'), findsOneWidget);
      expect(find.byTooltip(subjects), findsNothing);
      expect(find.byTooltip(types), findsNothing);
    },
  );

  for (final width in [1280.0, 768.0, 375.0, 320.0]) {
    testWidgets('compact controls fit at $width', (tester) async {
      await launch(tester, width: width);
      final left = tester.getRect(find.byTooltip(subjects));
      final right = tester.getRect(find.byTooltip(types));
      final count = tester.getRect(find.text('3 resources'));
      expect(right.left - left.right, closeTo(12, .1));
      expect(left.center.dy, right.center.dy);
      if (width >= 375) expect(count.center.dy, closeTo(left.center.dy, 1));
      expect(
        count.right,
        tester.getRect(find.text('Your saved resources')).right,
      );
      if (width >= 768) expect(right.right, lessThan(count.left - 50));
      await choose(tester, subjects, 'NSUT');
      await choose(tester, types, 'Question paper');
      checkCount(1);
      expect(tester.takeException(), isNull);
    });
  }
}
