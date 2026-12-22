import 'dart:convert';

import 'package:codess_study_hub/app/router.dart';
import 'package:codess_study_hub/core/theme/app_theme.dart';
import 'package:codess_study_hub/features/home/screens/home_screen.dart';
import 'package:codess_study_hub/features/saved/academic_context.dart';

import 'student_google_fixture.dart';

import 'package:codess_study_hub/features/saved/saved_session.dart';
import 'package:codess_study_hub/shared/widgets/not_found_page.dart';
import 'package:codess_study_hub/shared/widgets/study_states.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<GoRouter> launch(
  WidgetTester tester,
  String path, {
  bool signedIn = false,
  Map<String, Object> values = const {},
}) async {
  SharedPreferences.setMockInitialValues(values);
  final dispatcher = tester.binding.platformDispatcher;
  dispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(
    disableAnimations: true,
  );
  addTearDown(dispatcher.clearAccessibilityFeaturesTestValue);
  final auth = studentAuth();
  await auth.restore();
  if (signedIn) await auth.signInAsUser();
  final router = createRouter(auth: auth)..go(path);
  addTearDown(router.dispose);
  await tester.pumpWidget(
    SavedSession(
      auth: auth,
      child: MaterialApp.router(theme: appTheme, routerConfig: router),
    ),
  );
  await tester.pumpAndSettle(
    const Duration(milliseconds: 50),
    EnginePhase.sendSemanticsUpdate,
    const Duration(seconds: 3),
  );
  return router;
}

Widget preview(Widget child, {bool reduced = true, double scale = 1}) =>
    MaterialApp(
      theme: appTheme,
      home: Builder(
        builder: (context) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            disableAnimations: reduced,
            textScaler: TextScaler.linear(scale),
          ),
          child: Scaffold(body: child),
        ),
      ),
    );

void main() {
  testWidgets(
    'guest subject context survives an invalid offering and restores',
    (tester) async {
      final router = await launch(tester, '/subjects/dtu-cse-s4-dbms');
      final session = tester.state<SavedSessionState>(
        find.byType(SavedSession),
      );
      expect(session.auth.role, isNull);
      expect(
        session.academicContext.label,
        'DTU · Computer Science · Semester 4',
      );
      router.go('/subjects/missing');
      await tester.pumpAndSettle();
      expect(find.byType(NotFoundPage), findsOneWidget);
      final restored = AcademicContext(SharedPreferences.getInstance());
      addTearDown(restored.dispose);
      await restored.restore();
      expect(restored.label, 'DTU · Computer Science · Semester 4');
    },
  );

  testWidgets('guest can return from 404 and sign in to request a college', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1366, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await launch(tester, '/missing');
    Future<void> tap(String label) async {
      final target = find.text(label).last;
      await tester.ensureVisible(target);
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    await tap('Back to home');
    await tap('Browse by semester');
    await tap("Can't find yours? Request it here.");
    await tap('Continue with Google');
    expect(find.text('Request your college'), findsOneWidget);
    final fields = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.byType(TextFormField),
    );
    await tester.enterText(fields.at(0), 'Walchand College');
    await tester.enterText(fields.at(1), 'Computer Science');
    final semester = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.byType(DropdownButtonFormField<int>),
    );
    await tester.ensureVisible(semester);
    await tester.tap(semester);
    await tester.pumpAndSettle();
    await tap('Semester 3');
    await tap('Send request');
    final session = tester.state<SavedSessionState>(find.byType(SavedSession));
    final requests = await session.catalogRequests.listMine(
      session.auth.userId!,
    );
    expect(requests.single.college, 'Walchand College');
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
  });

  testWidgets('contributor routes stay protected across role changes', (
    tester,
  ) async {
    final router = await launch(tester, '/contributor');
    expect(find.text('Continue with Google'), findsOneWidget);
    final auth = tester
        .state<SavedSessionState>(find.byType(SavedSession))
        .auth;
    await auth.signInAsContributor(
      identifier: 'contributor',
      password: 'contributor123',
    );
    await tester.pumpAndSettle();
    expect(find.text('Contributor dashboard'), findsNothing);
    expect(find.byTooltip('Contributions'), findsOneWidget);
    router.go('/saved');
    await tester.pumpAndSettle();
    expect(find.text('Contributor dashboard'), findsNothing);
    expect(find.byTooltip('Contributions'), findsOneWidget);
    await auth.signInAsUser();
    await tester.pumpAndSettle();
    expect(find.byTooltip('Contributions'), findsNothing);
    router.go('/contributions');
    await tester.pumpAndSettle();
    expect(find.byType(HomeScreen), findsOneWidget);
  });

  testWidgets('loader moves, stops for reduced motion, resumes and disposes', (
    tester,
  ) async {
    const loader = StudyLoading(message: 'Preparing notes.');
    await tester.pumpWidget(preview(loader, reduced: false));
    expect(
      find.bySemanticsLabel('Getting things ready. Preparing notes.'),
      findsOneWidget,
    );
    final bar = find
        .descendant(of: find.byType(StudyLoading), matching: find.byType(Align))
        .last;
    double position() => (tester.widget<Align>(bar).alignment as Alignment).x;
    final start = position();
    await tester.pump(const Duration(milliseconds: 900));
    expect(position(), greaterThan(start));
    await tester.pumpWidget(preview(loader));
    await tester.pump(const Duration(seconds: 2));
    expect(position(), 0);
    expect(tester.binding.transientCallbackCount, 0);
    await tester.pumpWidget(preview(loader, reduced: false));
    await tester.pump(const Duration(milliseconds: 400));
    expect(position(), greaterThan(0));
    await tester.pumpWidget(const SizedBox.shrink());
    expect(tester.binding.transientCallbackCount, 0);
  });

  testWidgets('optional actions and error announcements', (tester) async {
    var taps = 0;
    await tester.pumpWidget(
      preview(
        StudyEmptyState(
          decorated: false,
          eyebrow: 'SHELF',
          heading: 'No',
          emphasis: 'books.',
          description: 'Choose a book.',
          actionLabel: 'Browse',
          onAction: () => taps++,
          secondaryAction: TextButton(
            onPressed: () => taps++,
            child: const Text('Later'),
          ),
        ),
      ),
    );
    expect(find.text('No books.'), findsOneWidget);
    await tester.tap(find.text('Browse'));
    await tester.tap(find.text('Later'));
    expect(taps, 2);
    await tester.pumpWidget(preview(const StudyErrorState()));
    expect(find.byType(FilledButton), findsNothing);
    expect(
      find.byWidgetPredicate(
        (w) => w is Semantics && w.properties.liveRegion == true,
      ),
      findsWidgets,
    );
    await tester.pumpWidget(preview(StudyErrorState(onRetry: () => taps++)));
    await tester.tap(find.text('Try again'));
    expect(taps, 3);
  });

  for (final size in [
    const Size(320, 640),
    const Size(360, 740),
    const Size(390, 844),
    const Size(600, 900),
    const Size(768, 1024),
    const Size(1280, 800),
    const Size(1440, 900),
    const Size(640, 320),
  ]) {
    testWidgets('states fit $size at native and enlarged scales', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(size);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      for (final scale in [1.0, 1.3, 2.0]) {
        for (final state in <Widget>[
          const StudyLoading(),
          StudyEmptyState(onAction: () {}),
          StudyErrorState(onRetry: () {}),
          const NotFoundPage(),
        ]) {
          await tester.pumpWidget(preview(state, scale: scale));
          if (state is! StudyLoading) {
            final button = find.byType(FilledButton);
            await tester.ensureVisible(button);
            expect(button.hitTestable(), findsOneWidget);
            expect(tester.getSize(button).height, greaterThanOrEqualTo(48));
          }
          expect(tester.takeException(), isNull);
        }
      }
    });
  }

  testWidgets('unknown URL has decorative 404 and recovers to home', (
    tester,
  ) async {
    await launch(tester, '/unknown/path?q=1');
    expect(find.text('404'), findsOneWidget);
    expect(find.bySemanticsLabel('404'), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.byType(HomeScreen), findsOneWidget);
  });

  for (final path in [
    '/subjects/missing',
    '/reader/missing',
    '/reader/missing?fullscreen=1',
  ]) {
    testWidgets('$path uses the branded 404 and recovers to home', (
      tester,
    ) async {
      await launch(tester, path);
      expect(find.byType(NotFoundPage), findsOneWidget);
      expect(find.text('404'), findsOneWidget);
      expect(find.textContaining('Coming in'), findsNothing);
      await tester.ensureVisible(find.byType(FilledButton));
      await tester.tap(find.text('Back to home'));
      await tester.pumpAndSettle();
      expect(find.byType(HomeScreen), findsOneWidget);
    });
  }

  testWidgets('restored unpublished PDF hides its metadata', (tester) async {
    await launch(
      tester,
      '/reader/dtu-cse-s4-dbms-unit-1-notes',
      values: {
        'study-admin-resource-state': jsonEncode([
          {
            'id': 'dtu-cse-s4-dbms-unit-1-notes',
            'subjectOfferingId': 'dtu-cse-s4-dbms',
            'title': 'Private notes',
            'type': 'notes',
            'documentReference': 'contribution:private',
            'approvalStatus': 'approved',
            'publicationStatus': 'unpublished',
          },
        ]),
      },
    );
    expect(find.byType(NotFoundPage), findsOneWidget);
    expect(find.textContaining('Private notes'), findsNothing);
    expect(find.byKey(const ValueKey('reader-title')), findsNothing);
  });

  testWidgets('local PDF bytes unavailable after restart', (tester) async {
    await launch(
      tester,
      '/reader/local?fullscreen=1',
      values: {
        'study-admin-resource-state': jsonEncode([
          {
            'id': 'local',
            'subjectOfferingId': 'dtu-cse-s4-dbms',
            'title': 'Notes',
            'type': 'notes',
            'documentReference': 'contribution:local',
            'approvalStatus': 'approved',
            'publicationStatus': 'published',
          },
        ]),
      },
    );
    expect(find.textContaining('unavailable on this device'), findsOneWidget);
    expect(find.byTooltip('Exit fullscreen'), findsOneWidget);
    expect(find.text('Try again'), findsNothing);
    expect(find.text('404'), findsNothing);
  });

  testWidgets('saved empty collection offers browsing', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1440, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await launch(tester, '/saved', signedIn: true);
    expect(find.text('Your saved resources'), findsNothing);
    expect(find.text('No saved resources yet.'), findsOneWidget);
    expect(
      find.text("Liked a resource? Star it and it'll show up here."),
      findsOneWidget,
    );
    final state = find.byType(StudyEmptyState);
    final scroll = find.descendant(
      of: state,
      matching: find.byType(Scrollable),
    );
    expect(tester.state<ScrollableState>(scroll).position.maxScrollExtent, 0);
    final top = tester.getTopLeft(find.text('YOUR COLLECTION')).dy;
    final bottom = tester.getBottomLeft(find.byType(FilledButton)).dy;
    expect((top + bottom) / 2, closeTo(tester.getCenter(state).dy, 1));
    expect(
      tester.getCenter(find.byType(FilledButton)).dx,
      tester.getCenter(state).dx,
    );
    await tester.tap(find.text('Browse subjects'));
    await tester.pumpAndSettle();
    expect(find.byType(HomeScreen), findsOneWidget);
  });

  testWidgets('unavailable saved session has no fake retry', (tester) async {
    await launch(
      tester,
      '/saved',
      signedIn: true,
      values: {'study-admin-resource-state': 'invalid'},
    );
    expect(find.byType(StudyErrorState), findsOneWidget);
    expect(find.text('Try again'), findsNothing);
  });

  testWidgets(
    'profile retrieval fails, retries and hides student contribution history',
    (tester) async {
      const key = 'student-profile:codess-demo-student';
      await launch(
        tester,
        '/profile',
        signedIn: true,
        values: {key: 'invalid'},
      );
      expect(find.byType(StudyErrorState), findsOneWidget);
      await (await SharedPreferences.getInstance()).remove(key);
      await tester.tap(find.text('Try again'));
      await tester.pump();
      expect(find.byType(StudyLoading), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('No contributions yet.'), findsNothing);
      expect(find.text('Contribute a resource'), findsNothing);
    },
  );
}
