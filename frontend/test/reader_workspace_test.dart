import 'dart:async';

import 'package:codess_study_hub/app/router.dart';
import 'package:codess_study_hub/core/theme/app_theme.dart';
import 'package:codess_study_hub/data/repositories/saved_resource_repository.dart';
import 'package:codess_study_hub/data/repositories/resource_repository.dart';
import 'package:codess_study_hub/data/mock/subject_offerings.dart';
import 'package:codess_study_hub/data/models/academic_resource.dart';
import 'package:codess_study_hub/features/reader/pdf_document.dart';
import 'package:codess_study_hub/features/reader/pdf_viewport.dart';
import 'package:codess_study_hub/features/reader/reader_path.dart';
import 'package:codess_study_hub/features/reader/reader_workspace.dart';
import 'package:codess_study_hub/features/saved/saved_session.dart';

import 'student_google_fixture.dart';

import 'package:codess_study_hub/features/subjects/widgets/contextual_assistant.dart';
import 'package:codess_study_hub/shared/widgets/resources/resource_tile.dart';
import 'package:codess_study_hub/shared/widgets/resources/resource_grid.dart';
import 'package:codess_study_hub/shared/widgets/study_states.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _offering = 'dtu-cse-s4-dbms';
const _first = '$_offering-unit-1-notes';
const _second = '$_offering-unit-2-slides';
const _light = ValueKey('active-resource-light');

PdfDocumentRef _sample(String asset) => PdfDocumentRefDirect(
  _TestDocument(),
  key: PdfDocumentRefKey('test-document', [Object()]),
);

class _TestDocument extends Fake implements PdfDocument {
  _TestDocument([this.count = 2]);
  final int count;
  final _events = StreamController<PdfDocumentEvent>.broadcast();
  late List<PdfPage> _pages = [
    for (var page = 1; page <= count; page++) _TestPage(this, page),
  ];

  @override
  List<PdfPage> get pages => _pages;
  @override
  set pages(List<PdfPage> value) {
    _pages = value;
    _events.add(
      PdfDocumentPageStatusChangedEvent(
        this,
        changes: {
          for (final page in value)
            page.pageNumber: PdfPageStatusChange.modified(page: page),
        },
      ),
    );
  }

  @override
  Stream<PdfDocumentEvent> get events => _events.stream;

  @override
  PdfPermissions? get permissions => null;

  @override
  Future<void> loadPagesProgressively<T>({
    PdfPageLoadingCallback<T>? onPageLoadProgress,
    T? data,
    Duration loadUnitDuration = const Duration(milliseconds: 250),
    int? startPageNumber,
  }) async {}

  @override
  Future<void> dispose() => _events.close();
}

class _TestPage extends Fake implements PdfPage {
  _TestPage(this.document, this.pageNumber);

  @override
  final PdfDocument document;
  @override
  final int pageNumber;
  @override
  double get width => 612;
  @override
  double get height => 792;
  @override
  bool get isLoaded => true;
  @override
  PdfPageRotation get rotation => PdfPageRotation.none;

  @override
  PdfPageRenderCancellationToken createCancellationToken() =>
      _TestCancellation();

  @override
  Future<PdfPageRawText?> loadText() async => null;

  @override
  Future<List<PdfLink>> loadLinks({
    bool compact = false,
    bool enableAutoLinkDetection = true,
  }) async => [];

  @override
  Future<PdfImage?> render({
    int x = 0,
    int y = 0,
    int? width,
    int? height,
    double? fullWidth,
    double? fullHeight,
    int? backgroundColor,
    PdfPageRotation? rotationOverride,
    PdfAnnotationRenderingMode annotationRenderingMode =
        PdfAnnotationRenderingMode.annotationAndForms,
    int flags = PdfPageRenderFlags.none,
    PdfPageRenderCancellationToken? cancellationToken,
    PdfPageRenderPriority? priority,
  }) async => PdfImage.createFromBgraData(
    Uint8List.fromList([255, 255, 255, 255]),
    width: 1,
    height: 1,
  );
}

class _TestCancellation implements PdfPageRenderCancellationToken {
  @override
  bool isCanceled = false;
  @override
  void cancel() => isCanceled = true;
}

class _FailingPdf extends PdfDocumentRef {
  _FailingPdf() : super(key: PdfDocumentRefKey('test-document', [Object()]));

  @override
  bool get firstAttemptByEmptyPassword => true;
  @override
  PdfPasswordProvider? get passwordProvider => null;
  @override
  Future<PdfDocument> loadDocument(
    PdfDocumentLoaderProgressCallback progressCallback,
  ) => Future.error(const FormatException());
}

Future<GoRouter> _launch(
  WidgetTester tester,
  String location, {
  Size size = const Size(1200, 850),
  PdfSource pdfSource = _sample,
  double textScale = 1,
  bool reducedMotion = false,
  bool waitForLoad = true,
}) async {
  await tester.binding.setSurfaceSize(size);
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final auth = studentAuth();
  final router = createRouter(pdfSource: pdfSource, auth: auth)..go(location);
  addTearDown(router.dispose);
  await tester.pumpWidget(
    SavedSession(
      auth: auth,
      child: MaterialApp.router(
        theme: appTheme,
        routerConfig: router,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            disableAnimations: reducedMotion,
            textScaler: TextScaler.linear(textScale),
          ),
          child: child!,
        ),
      ),
    ),
  );
  await auth.restore();
  if (waitForLoad) await tester.pumpAndSettle();
  return router;
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Finder _star(String id) => find.byKey(ValueKey('star-$id'));
Finder _row(String id) => find.byKey(ValueKey('reader-row-$id'));
String? _title(WidgetTester tester) =>
    tester.widget<Text>(find.byKey(const ValueKey('reader-title'))).data;

void main() {
  setUpAll(() async {
    Pdfrx.cacheDirectoryPath = '.';
    await pdfrxFlutterInitialize();
  });
  setUp(() => SharedPreferences.setMockInitialValues({}));

  final back = find.byTooltip('Back to first page');
  final rotate = find.byTooltip('Rotate clockwise');
  PdfViewerController viewer(WidgetTester tester) =>
      tester.widget<PdfViewport>(find.byType(PdfViewport)).controller;

  testWidgets(
    'rotation cycles rendered geometry and keeps page and navigation',
    (tester) async {
      await _launch(tester, readerPath(_first));
      await _tap(tester, find.byTooltip('Next page'));
      await _tap(tester, find.byTooltip('Show page thumbnails'));
      for (final turn in [1, 2, 3, 0]) {
        await _tap(tester, rotate);
        final controller = viewer(tester);
        expect(controller.document.pages.last.rotation.index, turn);
        expect(
          controller.layout.pageLayouts.last.width,
          turn.isOdd ? 792 : 612,
        );
        expect(controller.pageNumber, 2);
        expect(find.text('2 / 2'), findsOneWidget);
        expect(back, findsOneWidget);
      }
      await _tap(tester, rotate);
      await _tap(tester, find.byTooltip('Fit width'));
      await _tap(tester, find.byTooltip('Zoom in'));
      final zoom = viewer(tester).currentZoom;
      await _tap(tester, back);
      await tester.pump(const Duration(milliseconds: 500));
      expect(viewer(tester).currentZoom, closeTo(zoom, .01));
      expect(viewer(tester).document.pages.first.rotation.index, 1);
      expect(back, findsNothing);
      expect(
        (await SharedPreferences.getInstance()).getInt('reader.page.$_first'),
        1,
      );
      expect(
        tester
            .widget<ContextualAssistant>(find.byType(ContextualAssistant))
            .pageNumber,
        1,
      );
      await _tap(tester, find.byKey(const ValueKey('thumbnail-2')));
      expect(back, findsOneWidget);
    },
  );

  testWidgets('next restores saved page and resets rotation', (tester) async {
    SharedPreferences.setMockInitialValues({'reader.page.$_second': 2});
    final router = await _launch(tester, readerPath(_first));
    expect(back, findsNothing);
    await _tap(tester, rotate);
    await _tap(tester, find.byTooltip('Next page'));
    expect(find.byTooltip('Open previous PDF'), findsNothing);
    await _tap(tester, find.byTooltip('Open next PDF'));
    expect(router.routeInformationProvider.value.uri.path, readerPath(_second));
    expect(viewer(tester).document.pages.first.rotation.index, 0);
    expect(find.text('2 / 2'), findsOneWidget);
    await _tap(tester, find.byTooltip('Open previous PDF'));
    expect(router.routeInformationProvider.value.uri.path, readerPath(_first));
    expect(find.text('2 / 2'), findsOneWidget);
    expect(find.byTooltip('Open previous PDF'), findsNothing);
    final last = const ResourceRepository()
        .approvedForOffering(_offering, AcademicResourceType.notes)
        .last;
    router.go(readerPath(last.id));
    await tester.pumpAndSettle();
    if (back.evaluate().isEmpty) {
      await _tap(tester, find.byTooltip('Next page'));
    }
    expect(find.byTooltip('No more PDFs'), findsOneWidget);
    expect(
      tester
          .widget<IconButton>(
            find.widgetWithIcon(IconButton, Icons.arrow_forward_rounded).last,
          )
          .onPressed,
      isNull,
    );
  });

  testWidgets('loading and intermediate pages hide end navigation', (
    tester,
  ) async {
    final loading = Completer<PdfDocument>();
    await _launch(
      tester,
      readerPath(_first),
      pdfSource: (_) => PdfDocumentRefByLoader(
        (_) => loading.future,
        key: PdfDocumentRefKey('loading', [Object()]),
      ),
      waitForLoad: false,
    );
    expect(back, findsNothing);
    loading.complete(_TestDocument(3));
    await tester.pumpAndSettle();
    await _tap(tester, find.byTooltip('Next page'));
    expect(find.text('2 / 3'), findsOneWidget);
    expect(back, findsNothing);
    await _tap(tester, find.byTooltip('Next page'));
    expect(back, findsOneWidget);
    await _tap(tester, find.byTooltip('Previous page'));
    expect(back, findsNothing);
  });

  for (final size in [const Size(320, 640), const Size(640, 320)]) {
    testWidgets('single-page capsule fits $size with reduced motion', (
      tester,
    ) async {
      await _launch(
        tester,
        readerPath(_first),
        size: size,
        reducedMotion: true,
        pdfSource: (_) => PdfDocumentRefDirect(
          _TestDocument(1),
          key: PdfDocumentRefKey('single', [Object()]),
        ),
      );
      await _tap(tester, find.byTooltip('Show page thumbnails'));
      expect(back, findsOneWidget);
      expect(
        tester
            .widget<AnimatedSwitcher>(
              find
                  .ancestor(of: back, matching: find.byType(AnimatedSwitcher))
                  .first,
            )
            .duration,
        Duration.zero,
      );
      final viewport = tester.getRect(find.byType(PdfViewport));
      final arrow = tester.getRect(find.byTooltip('Open next PDF'));
      expect(viewport.intersect(arrow), arrow);
      expect(arrow.height, greaterThanOrEqualTo(40));
      final assistant = find.byTooltip('Open mock AI assistant');
      if (viewport.height >= 64) {
        expect(arrow.overlaps(tester.getRect(assistant)), isFalse);
      } else {
        expect(assistant, findsNothing);
      }
      await _tap(tester, back);
      expect(find.text('1 / 1'), findsOneWidget);
    });
  }

  for (final count in [1, 4]) {
    testWidgets('loaded $count page bounds, thumbnails and jump', (
      tester,
    ) async {
      await _launch(
        tester,
        readerPath(_first),
        pdfSource: (_) => PdfDocumentRefDirect(
          _TestDocument(count),
          key: PdfDocumentRefKey('dynamic', [Object()]),
        ),
      );
      expect(find.text('1 / $count'), findsOneWidget);
      await _tap(tester, find.byTooltip('Show page thumbnails'));
      await _tap(tester, find.byKey(ValueKey('thumbnail-$count')));
      expect(find.text('$count / $count'), findsOneWidget);
      expect(
        tester
            .widget<IconButton>(
              find.byWidgetPredicate(
                (w) => w is IconButton && w.tooltip == 'Next page',
              ),
            )
            .onPressed,
        isNull,
      );
      await _tap(tester, find.byTooltip('Jump to page'));
      for (final invalid in [0, count + 1]) {
        await tester.enterText(find.byType(TextFormField), '$invalid');
        await _tap(tester, find.widgetWithText(FilledButton, 'Go'));
        expect(find.text('Enter a page between 1 and $count.'), findsOneWidget);
      }
    });
  }

  for (final invalid in ['2', 0, -1, 3]) {
    testWidgets('invalid stored page $invalid falls back to first', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({'reader.page.$_first': invalid});
      await _launch(tester, readerPath(_first));
      expect(find.text('1 / 2'), findsOneWidget);
    });
  }

  testWidgets('guest progress survives switching shared PDFs and reopening', (
    tester,
  ) async {
    final router = await _launch(tester, readerPath(_first));
    expect(find.text('1 / 2'), findsOneWidget);
    await _tap(tester, find.byTooltip('Next page'));
    router.go(readerPath(_second));
    await tester.pumpAndSettle();
    expect(find.text('1 / 2'), findsOneWidget);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getInt('reader.page.$_first'), 2);
    expect(prefs.get('reader.page.$_second'), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await _launch(tester, readerPath(_first));
    expect(find.text('2 / 2'), findsOneWidget);
    await _tap(tester, find.byTooltip('Previous page'));
    await tester.pump(const Duration(milliseconds: 500));
    expect(prefs.getInt('reader.page.$_first'), 1);
  });

  test('Drive contributions use the published PDF endpoint in pdfrx', () {
    final source = publishedPdf('resource-123');
    expect(source.uri.path, endsWith('/resources/resource-123/pdf'));
    expect(source.uri.host, isNot('drive.google.com'));
    expect(source.withCredentials, isFalse);
  });

  testWidgets('Drive availability, opacity and tooltip', (tester) async {
    for (final url in [
      null,
      'bad',
      'https://drive.google.com.invalid/file/d/x',
      'https://drive.google.com/file/d/example/view',
    ]) {
      final enabled = url?.endsWith('/view') ?? false;
      await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: DriveButton(url))),
      );
      expect(
        find.byTooltip(
          enabled ? 'Open in Google Drive' : 'Not available on Google Drive',
        ),
        findsOneWidget,
      );
      expect(
        tester.widget<IconButton>(find.byType(IconButton)).onPressed != null,
        enabled,
      );
      expect(
        tester
            .widget<Opacity>(
              find
                  .descendant(
                    of: find.byType(DriveButton),
                    matching: find.byType(Opacity),
                  )
                  .last,
            )
            .opacity,
        enabled ? 1 : .27,
      );
    }
  });

  testWidgets('wheel and touch scroll update page, thumbnail and AI context', (
    tester,
  ) async {
    await _launch(tester, readerPath(_first));
    await _tap(tester, find.byTooltip('Show page thumbnails'));
    final viewer = find.byType(PdfViewport);
    final controller = tester.widget<PdfViewport>(viewer).controller;
    final start = controller.currentZoom;
    for (var index = 0; index < 8; index++) {
      tester.binding.handlePointerEvent(
        PointerScrollEvent(
          kind: PointerDeviceKind.mouse,
          position: tester.getCenter(viewer),
          scrollDelta: const Offset(0, 420),
        ),
      );
      await tester.pump();
    }
    await tester.pumpAndSettle();
    expect(find.text('2 / 2'), findsOneWidget);
    final thumbnailSemantics = tester.widgetList<Semantics>(
      find.ancestor(
        of: find.byKey(const ValueKey('thumbnail-2')),
        matching: find.byType(Semantics),
      ),
    );
    expect(
      thumbnailSemantics.any((node) => node.properties.selected == true),
      isTrue,
    );
    expect(controller.currentZoom, closeTo(start, .01));
    expect(
      tester
          .widget<ContextualAssistant>(find.byType(ContextualAssistant))
          .pageNumber,
      2,
    );
    await _tap(tester, find.byKey(const ValueKey('thumbnail-1')));
    expect(find.text('1 / 2'), findsOneWidget);
    await tester.drag(viewer, const Offset(0, -465));
    await tester.pumpAndSettle();
    expect(find.text('2 / 2'), findsOneWidget);
    await _tap(tester, find.byTooltip('Jump to page'));
    await tester.enterText(find.byType(TextFormField), '1');
    await _tap(tester, find.widgetWithText(FilledButton, 'Go'));
    expect(find.text('1 / 2'), findsOneWidget);
  });

  test('every resource shares one renderable multipage PDF', () async {
    const asset = 'assets/pdfs/mock-example.pdf';
    const repository = ResourceRepository();
    final resources = [
      for (final offering in subjectOfferings)
        for (final type in AcademicResourceType.values)
          ...repository.approvedForOffering(offering.id, type),
    ];
    expect(resources, hasLength(41));
    expect(resources.map((resource) => resource.id).toSet(), hasLength(41));
    expect(resources.map((resource) => resource.documentReference).toSet(), {
      asset,
    });

    final document = await PdfDocument.openAsset(asset);
    try {
      expect(document.pages.length, greaterThan(1));
      for (final page in document.pages) {
        final image = await page.render(
          width: 64,
          height: 82,
          fullWidth: 64,
          fullHeight: 82,
        );
        expect(image, isNotNull);
        image!.dispose();
      }
      final original = document.pages.first;
      for (var turn = 1; turn <= 4; turn++) {
        document.pages = [
          for (final page in document.pages) page.rotatedCW90(),
        ];
        final page = document.pages.first;
        expect(page.rotation.index, (original.rotation.index + turn) % 4);
        expect(page.width, turn.isOdd ? original.height : original.width);
        final rendered = await page.render(
          fullWidth: page.width / 8,
          fullHeight: page.height / 8,
        );
        expect(rendered, isNotNull);
        rendered!.dispose();
      }
    } finally {
      await document.dispose();
    }
  });

  testWidgets(
    'fit and zoom controls resize the page independently of the viewer',
    (tester) async {
      await _launch(tester, readerPath(_first));
      final viewer = find.byType(PdfViewport);
      final controller = tester.widget<PdfViewport>(viewer).controller;
      final size = tester.getSize(viewer);
      final fit = controller.currentZoom;
      expect(792 * fit, lessThanOrEqualTo(size.height + 1));
      await _tap(tester, find.byTooltip('Zoom out'));
      expect(controller.currentZoom, lessThan(fit));
      expect(controller.currentZoom * 612, lessThan(size.width * .8));
      expect(tester.getSize(viewer), size);
      expect(
        find.text('${(controller.currentZoom * 100).round()}%'),
        findsOneWidget,
      );
      await _tap(tester, find.byTooltip('Fit width'));
      expect(controller.currentZoom * 644, closeTo(size.width, 2));
      await _tap(tester, find.byTooltip('Fit page'));
      expect(controller.currentZoom, closeTo(fit, .03));
    },
  );

  testWidgets(
    'a subject tile opens its PDF and the breadcrumb returns to its category',
    (tester) async {
      final assets = <String>[];
      final router = await _launch(
        tester,
        '/subjects/$_offering?tab=notes',
        pdfSource: (asset) {
          assets.add(asset);
          return _sample(asset);
        },
      );
      await _tap(
        tester,
        find.descendant(
          of: find.byType(ResourceTile).first,
          matching: find.text('Unit 1 Complete'),
        ),
      );
      expect(
        router.routeInformationProvider.value.uri.path,
        readerPath(_first),
      );
      expect(assets, ['assets/pdfs/mock-example.pdf']);
      expect(_title(tester), 'Unit 1 Complete');
      expect(find.text('1 / 2'), findsOneWidget);
      await _tap(tester, find.widgetWithText(TextButton, 'DBMS'));
      expect(find.byType(ResourceTile), findsWidgets);
      expect(
        router.routeInformationProvider.value.uri.queryParameters['tab'],
        'notes',
      );
    },
  );

  testWidgets(
    'document switching moves the active light and updates assistant context',
    (tester) async {
      final router = await _launch(tester, readerPath(_first));
      final initial = tester.getTopLeft(find.byKey(_light)).dy;
      await _tap(tester, find.byTooltip('Open mock AI assistant'));
      await _tap(tester, find.byTooltip('Next page'));
      var assistant = tester.widget<ContextualAssistant>(
        find.byType(ContextualAssistant),
      );
      expect(assistant.pageNumber, 2);
      expect(assistant.resourceId, _first);
      await _tap(
        tester,
        find.descendant(
          of: _row(_second),
          matching: find.text('Normalization and SQL Queries'),
        ),
      );
      expect(
        router.routeInformationProvider.value.uri.path,
        readerPath(_second),
      );
      expect(_title(tester), 'Normalization and SQL Queries');
      expect(tester.getTopLeft(find.byKey(_light)).dy, greaterThan(initial));
      expect(
        tester.getTopLeft(find.byKey(_light)).dy,
        tester.getTopLeft(_row(_second)).dy + 12,
      );
      assistant = tester.widget<ContextualAssistant>(
        find.byType(ContextualAssistant),
      );
      expect(assistant.resourceId, _second);
      expect(assistant.documentTitle, _title(tester));
      expect(assistant.subject, 'Database Management Systems');
      expect(assistant.pageNumber, 1);
      expect(find.text('Explain this page'), findsOneWidget);
    },
  );

  testWidgets(
    'panel collapse releases width and fullscreen keeps the current page',
    (tester) async {
      await _launch(tester, readerPath(_first));
      final viewer = find.byType(PdfViewport);
      await _tap(tester, find.byTooltip('Show page thumbnails'));
      final thumbnails = find.byKey(const ValueKey('pdf-thumbnail-panel'));
      expect(thumbnails, findsOneWidget);
      final opened = tester.getSize(viewer).width;
      await _tap(tester, find.byTooltip('Hide resources'));
      expect(_row(_first), findsNothing);
      expect(tester.getSize(viewer).width, greaterThan(opened));
      await _tap(tester, find.byTooltip('Show resources'));
      expect(_row(_first), findsOneWidget);
      expect(tester.getSize(viewer).width, opened);
      expect(thumbnails, findsOneWidget);
      await _tap(tester, find.byTooltip('Hide page thumbnails'));
      expect(thumbnails, findsNothing);
      expect(_row(_first), findsOneWidget);
      await _tap(tester, find.byTooltip('Next page'));
      await _tap(tester, find.byTooltip('Fullscreen'));
      expect(find.byTooltip('Saved Resources'), findsNothing);
      expect(find.text('2 / 2'), findsOneWidget);
      await _tap(tester, find.byTooltip('Exit fullscreen'));
      expect(find.text('2 / 2'), findsOneWidget);
      expect(_row(_first), findsOneWidget);
    },
  );

  testWidgets(
    'guest cancellation and Google sign-in preserve document, page and zoom',
    (tester) async {
      final router = await _launch(tester, readerPath(_first));
      await _tap(tester, find.byTooltip('Next page'));
      final controller = tester
          .widget<PdfViewport>(find.byType(PdfViewport))
          .controller;
      final initialZoom = controller.currentZoom;
      await _tap(tester, find.byTooltip('Zoom in'));
      final zoom = controller.currentZoom;
      expect(zoom, greaterThan(initialZoom));
      await _tap(tester, _star(_second));
      expect(find.text('Student'), findsOneWidget);
      await _tap(tester, find.text('Continue as guest'));
      expect(tester.widget<IconButton>(_star(_second)).isSelected, false);
      final session = tester.state<SavedSessionState>(
        find.byType(SavedSession),
      );
      var writes = 0;
      session.repository.addListener(() => writes++);
      await _tap(tester, _star(_second));
      await _tap(tester, find.text('Continue with Google'));
      expect(writes, 1);
      expect(
        router.routeInformationProvider.value.uri.path,
        readerPath(_first),
      );
      expect(_title(tester), 'Unit 1 Complete');
      expect(find.text('2 / 2'), findsOneWidget);
      expect(controller.currentZoom, zoom);
      expect(tester.widget<IconButton>(_star(_second)).isSelected, true);
      await _tap(tester, _star(_first));
      expect(tester.widget<IconButton>(_star(_first)).isSelected, true);
      expect(_title(tester), 'Unit 1 Complete');
    },
  );

  testWidgets('guest save keeps a previously saved PDF saved', (tester) async {
    SharedPreferences.setMockInitialValues({
      'saved-pdfs:codess-demo-student': <String>[_first],
    });
    await _launch(tester, readerPath(_first));
    final session = tester.state<SavedSessionState>(find.byType(SavedSession));
    expect(session.auth.userId, isNull);
    var writes = 0;
    session.repository.addListener(() => writes++);
    await _tap(tester, _star(_first));
    await _tap(tester, find.text('Continue with Google'));
    expect(session.savedIds, contains(_first));
    expect(writes, 0);
  });

  testWidgets(
    'Saved Resources gates guests, shares star state, restores and removes PDFs',
    (tester) async {
      final router = await _launch(tester, '/saved', reducedMotion: true);
      expect(find.text('Continue with Google'), findsOneWidget);
      await _tap(tester, find.text('Continue with Google'));
      expect(find.text('No saved resources yet.'), findsOneWidget);
      expect(find.text('Your saved resources'), findsNothing);
      router.go(readerPath(_first));
      await tester.pumpAndSettle();
      await _tap(tester, _star(_second));
      await _tap(tester, find.byTooltip('Saved Resources'));
      expect(find.text('Your saved resources'), findsOneWidget);
      expect(find.byType(ResourceGrid), findsOneWidget);
      expect(find.byType(ResourceTile), findsOneWidget);
      expect(
        find.textContaining('Database Management Systems · DTU'),
        findsOneWidget,
      );
      await _tap(tester, find.text('Normalization and SQL Queries'));
      expect(_title(tester), 'Normalization and SQL Queries');
      expect(tester.widget<IconButton>(_star(_second)).isSelected, true);

      final session = tester.state<SavedSessionState>(
        find.byType(SavedSession),
      );
      await session.auth.signOut();
      await tester.pumpAndSettle();
      expect(router.routeInformationProvider.value.uri.path, '/');
      expect(session.auth.identity, isNull);
      expect(session.savedIds, isEmpty);
      expect(find.text('Continue with Google'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
      await _launch(tester, '/saved');
      await _tap(tester, find.text('Continue with Google'));
      expect(find.byType(ResourceTile), findsOneWidget);
      await _tap(tester, _star(_second));
      expect(find.text('No saved resources yet.'), findsOneWidget);
      expect(find.text('Your saved resources'), findsNothing);
    },
  );

  for (final size in [const Size(320, 640), const Size(640, 320)]) {
    testWidgets('reader and dismissible drawer fit $size with enlarged text', (
      tester,
    ) async {
      final router = await _launch(
        tester,
        readerPath(_first),
        size: size,
        textScale: 1.5,
      );
      expect(_row(_first), findsNothing);
      await _tap(tester, find.byTooltip('Show resources'));
      expect(_row(_first), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(_row(_first), findsNothing);
      await _tap(tester, find.byTooltip('Show resources'));
      await _tap(
        tester,
        find.descendant(
          of: _row(_second),
          matching: find.text('Normalization and SQL Queries'),
        ),
      );
      expect(
        router.routeInformationProvider.value.uri.path,
        readerPath(_second),
      );
      expect(_row(_first), findsNothing);
    });
  }

  testWidgets(
    'missing local bytes keep reader context and sibling navigation',
    (tester) async {
      final router = await _launch(tester, '/saved');
      await const ResourceRepository().addApprovedContribution(
        const AcademicResource(
          id: 'local',
          subjectOfferingId: _offering,
          title: 'Local notes',
          type: AcademicResourceType.notes,
          documentReference: 'contribution:local',
          approvalStatus: ResourceApprovalStatus.approved,
        ),
      );
      router.go(readerPath('local'));
      await tester.pumpAndSettle();
      expect(back, findsNothing);
      expect(_title(tester), 'Local notes');
      expect(find.widgetWithText(TextButton, 'DBMS'), findsOneWidget);
      expect(_row('local'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(PdfViewport),
          matching: find.byType(StudyEmptyState),
        ),
        findsOneWidget,
      );
      await _tap(
        tester,
        find.descendant(
          of: _row(_second),
          matching: find.text('Normalization and SQL Queries'),
        ),
      );
      expect(_title(tester), 'Normalization and SQL Queries');
      expect(find.text('1 / 2'), findsOneWidget);
      expect(find.byType(StudyEmptyState), findsNothing);
    },
  );

  testWidgets('missing resource and rendering failure provide recovery', (
    tester,
  ) async {
    var fail = true;
    final router = await _launch(
      tester,
      '/reader/missing',
      pdfSource: (asset) => fail ? _FailingPdf() : _sample(asset),
    );
    expect(find.text('404'), findsOneWidget);
    router.go(readerPath(_first));
    await tester.pumpAndSettle();
    expect(back, findsNothing);
    expect(find.text('This PDF could not be loaded.'), findsOneWidget);
    expect(find.byType(StudyErrorState), findsOneWidget);
    fail = false;
    await _tap(tester, find.text('Try again'));
    expect(find.text('1 / 2'), findsOneWidget);
  });

  test(
    'saved resource writes are serialized and isolated per mock identity',
    () async {
      final preferences = SharedPreferences.getInstance();
      final repo = MockSavedResourceRepository(preferences);
      addTearDown(repo.dispose);
      await Future.wait([
        repo.save('a', _first),
        repo.save('a', _second),
        repo.save('a', _first),
      ]);
      final reopened = MockSavedResourceRepository(preferences);
      addTearDown(reopened.dispose);
      expect(await reopened.read('a'), {_first, _second});
      expect(await reopened.read('b'), isEmpty);
    },
  );
}
