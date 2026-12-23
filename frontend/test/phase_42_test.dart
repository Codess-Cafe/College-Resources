import 'dart:convert';

import 'package:codess_study_hub/app/router.dart';
import 'package:codess_study_hub/core/theme/app_theme.dart';
import 'package:codess_study_hub/data/models/academic_resource.dart';
import 'package:codess_study_hub/data/models/contribution.dart';
import 'package:codess_study_hub/data/models/mock_role.dart';
import 'package:codess_study_hub/data/repositories/ai_repository.dart';
import 'package:codess_study_hub/data/repositories/contribution_repository.dart';
import 'package:codess_study_hub/features/saved/saved_session.dart';

import 'student_google_fixture.dart';

import 'package:codess_study_hub/shared/widgets/student_page.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<GoRouter> _launch(
  WidgetTester tester,
  String path, {
  bool signedIn = false,
  Size size = const Size(1100, 850),
}) async {
  SharedPreferences.setMockInitialValues({});
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  final dispatcher = tester.binding.platformDispatcher;
  dispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(
    disableAnimations: true,
  );
  addTearDown(dispatcher.clearAccessibilityFeaturesTestValue);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  final auth = studentAuth(contributor: signedIn && path == '/contributions');
  final router = createRouter(auth: auth)..go(path);
  await tester.pumpWidget(
    SavedSession(
      auth: auth,
      child: MaterialApp.router(routerConfig: router, theme: appTheme),
    ),
  );
  await auth.restore();
  if (signedIn) {
    await auth.signInWithGoogleIdToken('fixture', accountIntent: 'user');
  }
  await tester.pumpAndSettle();
  addTearDown(router.dispose);
  return router;
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<void> _pick(WidgetTester tester, String label, String value) async {
  final field = find.byWidgetPredicate(
    (widget) => widget is StudySelect && widget.label == label,
  );
  await _tap(tester, field);
  await _tap(tester, find.text(value).last);
}

Finder _field(String label) => find.byWidgetPredicate(
  (widget) => widget is TextField && widget.decoration?.labelText == label,
);

class _PdfPicker extends FilePicker {
  _PdfPicker(this.contents);
  String contents;

  @override
  Future<FilePickerResult?> pickFiles({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    bool allowCompression = true,
    int compressionQuality = 30,
    bool allowMultiple = false,
    bool withData = false,
    bool withReadStream = false,
    bool lockParentWindow = false,
    bool readSequential = false,
  }) async {
    expect(withReadStream, true);
    expect(allowedExtensions, ['pdf']);
    final bytes = utf8.encode(contents);
    return FilePickerResult([
      PlatformFile(
        name: 'study-notes.pdf',
        size: bytes.length,
        readStream: Stream.value(bytes),
      ),
    ]);
  }
}

void main() {
  testWidgets('admin login offers Google instead of demo password fields', (
    tester,
  ) async {
    await _launch(tester, '/', size: const Size(320, 740));
    await _tap(tester, find.text('Sign in'));
    expect(find.text('Continue with Google'), findsOneWidget);
    await _tap(tester, find.text('Admin'));
    expect(find.text('Continue with Google'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(Dialog),
        matching: find.byType(TextField),
      ),
      findsNothing,
    );
    expect(find.text('Continue as admin'), findsNothing);
  });

  testWidgets('guest exit, role switching and close keep public access', (
    tester,
  ) async {
    final router = await _launch(tester, '/saved', size: const Size(320, 640));
    expect(
      find.text('Access your saved PDFs and personal profile.'),
      findsOneWidget,
    );
    expect(find.text('Contributor'), findsNothing);
    await _tap(tester, find.text('Admin'));
    expect(
      find.text('Use an authorized administrator account.'),
      findsOneWidget,
    );
    await _tap(tester, find.text('Continue as guest'));
    expect(router.routeInformationProvider.value.uri.path, '/');
    await _tap(tester, find.text('Sign in'));
    expect(
      find.text('Access your saved PDFs and personal profile.'),
      findsOneWidget,
    );
    await _tap(tester, find.byTooltip('Close'));
    expect(find.text('Continue with Google'), findsNothing);
    expect(router.routeInformationProvider.value.uri.path, '/');
  });

  testWidgets('student destinations require the shared Google session', (
    tester,
  ) async {
    final router = await _launch(tester, '/contributions');
    expect(find.text('Submit for review'), findsNothing);
    expect(find.text('Continue with Google'), findsOneWidget);
    router.go('/profile');
    await tester.pumpAndSettle();
    expect(find.text('Edit profile'), findsNothing);
    await _tap(tester, find.text('Continue with Google'));
    expect(find.text('Edit profile'), findsOneWidget);
    expect(find.text('Study Student'), findsOneWidget);
    expect(find.text('student@example.com'), findsOneWidget);
    expect(find.text('SS'), findsOneWidget);
    router.go('/contributions');
    await tester.pumpAndSettle();
    expect(find.text('Resource title'), findsNothing);
    expect(find.byTooltip('Contributions'), findsNothing);
  });

  testWidgets(
    'guest AI sidebar auth preserves page and resumes on desktop/mobile',
    (tester) async {
      for (final size in [const Size(1100, 850), const Size(390, 780)]) {
        final router = await _launch(tester, '/', size: size);
        await _tap(tester, find.byTooltip('AI Assistant'));
        expect(find.text('Welcome back.'), findsOneWidget);
        expect(router.routeInformationProvider.value.uri.path, '/');

        await _tap(tester, find.text('Continue as guest'));
        expect(router.routeInformationProvider.value.uri.path, '/');
        expect(find.text('What are we studying?'), findsOneWidget);

        await _tap(tester, find.byTooltip('AI Assistant'));
        await _tap(tester, find.text('Continue with Google'));
        expect(router.routeInformationProvider.value.uri.path, '/ai-assistant');
        if (size.width < 820) {
          await _tap(tester, find.byTooltip('Show conversation history'));
        }
        expect(find.text('Recent conversations'), findsOneWidget);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
      }
    },
  );

  testWidgets('direct guest AI links wait for authentication', (tester) async {
    final router = await _launch(tester, '/ai-assistant');
    expect(router.routeInformationProvider.value.uri.path, '/login');
    expect(find.text('Welcome back.'), findsOneWidget);
    expect(find.text('Recent conversations'), findsNothing);

    await _tap(tester, find.text('Continue with Google'));
    expect(router.routeInformationProvider.value.uri.path, '/ai-assistant');
    expect(find.text('Recent conversations'), findsOneWidget);
  });

  testWidgets('validated PDF submission flows through to profile on mobile', (
    tester,
  ) async {
    final picker = _PdfPicker('not a PDF');
    FilePicker.platform = picker;
    final router = await _launch(
      tester,
      '/contributions',
      signedIn: true,
      size: const Size(390, 780),
    );
    await _tap(tester, find.text('Upload PDF'));
    await _tap(tester, find.text('Submit for review'));
    expect(find.text('Select a PDF before submitting.'), findsOneWidget);
    expect(
      find.text('Confirm the rights declaration before submitting.'),
      findsOneWidget,
    );
    await _tap(tester, find.text('Browse files'));
    expect(find.text('The selected file is not a valid PDF.'), findsOneWidget);
    picker.contents = '%PDF-1.4\nmock sample';
    await _tap(tester, find.text('Browse files'));
    expect(find.text('study-notes.pdf'), findsOneWidget);
    await tester.ensureVisible(_field('Resource title'));
    await tester.enterText(_field('Resource title'), 'Database study notes');
    expect(find.text('DTU'), findsWidgets);
    await _pick(tester, 'Programme / branch', 'Computer Science');
    await _pick(tester, 'Semester', 'Semester 4');
    await _pick(tester, 'Course', 'Database Management Systems');
    await _pick(tester, 'Resource type', 'PYQ');
    expect(_field('Exam year'), findsOneWidget);
    await _pick(tester, 'Resource type', 'Notes');
    expect(_field('Exam year'), findsNothing);
    await _pick(tester, 'Content format', 'Typed');
    await _pick(tester, 'Syllabus unit (optional)', 'Unit 1');
    await tester.ensureVisible(_field('Rights basis'));
    await tester.enterText(_field('Rights basis'), 'I wrote these notes.');
    await _tap(tester, find.text('I have the right to share this PDF.'));
    final submit = find.text('Submit for review');
    await tester.ensureVisible(submit);
    await tester.tap(submit);
    await tester.pump();
    expect(find.text('Uploading PDF: 100%'), findsOneWidget);
    expect(submit, findsNothing);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(find.text('Submitted for moderation'), findsOneWidget);
    await _tap(tester, find.text('View my contributions'));
    expect(find.text('Database study notes'), findsOneWidget);
    expect(find.text('Pending review'), findsOneWidget);
    expect(find.text('0'), findsNWidgets(2));

    final session = tester.state<SavedSessionState>(find.byType(SavedSession));
    final entry = (await session.contributions.listMine()).single;
    final id = entry.contribution.id;
    final pdf = session.contributions.pdfBytesForContribution(id);
    expect(pdf, utf8.encode(picker.contents));

    router.go('/');
    await tester.pumpAndSettle();
    final account = find.byTooltip('Account menu: Study Student');
    await _tap(tester, account);
    await _tap(tester, find.text('Switch account'));
    await _tap(tester, find.text('Admin'));
    expect(find.text('Continue with Google'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(Dialog),
        matching: find.byType(TextField),
      ),
      findsNothing,
    );
    await _tap(tester, find.text('Continue as guest'));
    await session.auth.signInAsAdministrator();
    router.go('/admin');
    await tester.pumpAndSettle();
    expect(session.auth.role, MockRole.admin);
    expect(session.contributions.pdfBytesForContribution(id), same(pdf));
    expect(
      (await session.admin.listContributions()).single.contribution.status,
      ContributionStatus.pending,
    );

    await _tap(tester, find.byTooltip('Return to student platform').first);
    await _tap(tester, find.text('Sign in'));
    await _tap(tester, find.text('Continue with Google'));
    await _tap(tester, account);
    await _tap(tester, find.text('Profile'));
    expect(find.text('Pending review'), findsOneWidget);

    router.go('/');
    await tester.pumpAndSettle();
    await _tap(tester, account);
    await _tap(tester, find.text('Sign out'));
    expect(session.auth.role, isNull);
    await _tap(tester, find.text('Sign in'));
    await _tap(tester, find.text('Continue with Google'));
    expect(session.auth.role, MockRole.contributor);
    expect(tester.takeException(), isNull);
  });

  testWidgets('profile edits persist across logout and sign-in', (
    tester,
  ) async {
    final router = await _launch(
      tester,
      '/profile',
      signedIn: true,
      size: const Size(390, 780),
    );
    await _tap(tester, find.text('Edit profile'));
    await tester.enterText(_field('Display name'), 'Asha Sharma');
    await _pick(tester, 'Institution', 'NSUT');
    await _tap(tester, find.text('Save changes'));
    expect(find.text('Asha Sharma'), findsOneWidget);
    expect(find.text('NSUT'), findsOneWidget);
    await _tap(tester, find.text('Log out'));
    expect(find.text('Asha Sharma'), findsNothing);
    expect(router.routeInformationProvider.value.uri.path, '/');
    expect(find.text('Sign in'), findsOneWidget);
    expect(find.text('Continue with Google'), findsNothing);
    router.go('/profile');
    await tester.pumpAndSettle();
    expect(find.text('Asha Sharma'), findsNothing);
    await _tap(tester, find.text('Continue with Google'));
    expect(find.text('Asha Sharma'), findsOneWidget);
    expect(find.text('NSUT'), findsOneWidget);
  });

  testWidgets('AI suggestions, academic context and conversation switching', (
    tester,
  ) async {
    await _launch(tester, '/ai-assistant', signedIn: true);
    await _tap(tester, find.text('Add academic context'));
    await _pick(tester, 'Institution', 'DTU');
    await _pick(tester, 'Programme / branch', 'Computer Science');
    await _pick(tester, 'Semester', 'Semester 4');
    await _pick(tester, 'Course', 'Database Management Systems');
    await _pick(tester, 'Syllabus unit (optional)', 'Unit 1');
    await _pick(tester, 'PDF (optional)', 'Unit 1 Complete');
    await _pick(tester, 'Page (optional)', 'Page 2');
    await _tap(tester, find.text('Apply context'));
    expect(find.textContaining('Unit 1 Complete · Page 2'), findsOneWidget);
    await _tap(tester, find.text('Create a revision plan'));
    await tester.pump(const Duration(milliseconds: 650));
    await tester.pumpAndSettle();
    expect(
      find.textContaining(
        'Mock reply · Pick one topic from Database Management Systems',
      ),
      findsOneWidget,
    );
    await _tap(tester, find.text('New conversation'));
    await _tap(tester, find.text('Quiz me on a subject'));
    await tester.pump(const Duration(milliseconds: 650));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Mock reply · Try this practice format'),
      findsOneWidget,
    );
    await _tap(tester, find.widgetWithText(ListTile, 'Create a revision plan'));
    expect(find.textContaining('Mock reply · Pick one topic'), findsOneWidget);
    await _tap(tester, find.byTooltip('Delete conversation').last);
    await _tap(tester, find.text('Delete'));
    expect(
      find.widgetWithText(ListTile, 'Create a revision plan'),
      findsNothing,
    );
  });

  testWidgets('AI drawer and composer fit with a mobile keyboard', (
    tester,
  ) async {
    await _launch(
      tester,
      '/ai-assistant',
      signedIn: true,
      size: const Size(320, 600),
    );
    await _tap(tester, find.byTooltip('Show conversation history'));
    expect(find.text('Recent conversations'), findsOneWidget);
    await _tap(tester, find.text('New conversation'));
    await tester.enterText(_field('Message'), 'Explain memory paging.');
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpAndSettle();
    expect(tester.getBottomLeft(_field('Message')).dy, lessThanOrEqualTo(300));
    expect(tester.takeException(), isNull);
    await _tap(tester, find.byTooltip('Send message'));
    await tester.pump(const Duration(milliseconds: 650));
    await tester.pumpAndSettle();
    expect(find.textContaining('Mock reply'), findsOneWidget);
  });

  testWidgets('floating assistant uses the signed-in AI job service', (
    tester,
  ) async {
    await _launch(tester, '/subjects/dtu-cse-s4-dbms', signedIn: true);
    final input = find.byWidgetPredicate(
      (widget) =>
          widget is TextField &&
          widget.decoration?.hintText == 'Enter a mock message',
    );
    await tester.enterText(input, 'How does indexing work?');
    await _tap(tester, find.byTooltip('Send mock message'));
    await tester.pump(const Duration(milliseconds: 650));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Mock reply · Try breaking your question'),
      findsOneWidget,
    );
  });

  testWidgets(
    'duplicate submission returns the stored record and is scoped to the session',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      String? user = 'student-a';
      final repository = MockContributionRepository(
        SharedPreferences.getInstance(),
        () => user,
      );
      final bytes = utf8.encode('%PDF-1.4');
      final ticket = await repository.createUpload(
        UploadRequest(fileName: 'notes.pdf', sizeBytes: bytes.length),
      );
      final uploading = repository.uploadPdf(ticket, Stream.value(bytes));
      await tester.pump(const Duration(milliseconds: 1));
      await tester.pump(const Duration(milliseconds: 400));
      await uploading;
      final request = SubmissionRequest(
        uploadId: ticket.uploadId,
        title: 'Fixture notes',
        courseId: 'dtu-cse-s4-dbms',
        type: AcademicResourceType.notes,
        format: ResourceFormat.typed,
        rightsDeclaration: true,
        rightsBasis: 'Original work',
      );
      final results = await Future.wait([
        repository.submit(request),
        repository.submit(request),
      ]);
      expect(results.first.contribution.id, results.last.contribution.id);
      expect(
        (await repository.listMine()).single.contribution.status,
        ContributionStatus.pending,
      );
      expect(
        await repository.getMine(results.first.contribution.id),
        isNotNull,
      );
      user = 'student-b';
      expect(await repository.getMine(results.first.contribution.id), isNull);
      user = null;
      expect(repository.listMine(), throwsStateError);
      expect(
        () => MockAIRepository(() => user)
            .request(const AIRequest(prompt: 'Hello', action: AIAction.ask)),
        throwsStateError,
      );
    },
  );
}
