import 'dart:async';
import 'dart:math' as math;

import 'package:file_saver/file_saver.dart';
import 'package:http/http.dart' as http;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
import '../../data/models/academic_resource.dart';
import '../../data/models/subject_offering.dart';
import '../../data/repositories/resource_repository.dart';
import '../subjects/widgets/contextual_assistant.dart';
import 'pdf_document.dart';
import 'pdf_end_navigation.dart';
import 'pdf_viewport.dart';
import 'pdf_thumbnails.dart';
import 'reader_path.dart';
import 'reader_resources.dart';
import '../saved/saved_session.dart';
import '../saved/backend_auth.dart';
import '../search/screens/search_screen.dart';

class ReaderWorkspace extends StatefulWidget {
  const ReaderWorkspace({
    super.key,
    required this.resource,
    required this.offering,
    required this.fullscreen,
    this.pdfSource = bundledPdf,
  });

  final AcademicResource resource;
  final SubjectOffering offering;
  final bool fullscreen;
  // A published contribution can outlive its device-local PDF bytes.
  final PdfSource? pdfSource;

  @override
  State<ReaderWorkspace> createState() => _ReaderWorkspaceState();
}

class _ReaderWorkspaceState extends State<ReaderWorkspace> {
  late PdfViewerController _controller;
  PdfDocumentRef? _source;
  PdfDocument? _document;
  int _viewerGeneration = 0;
  bool _resourcesOpen = true;
  bool _thumbnailsOpen = false;
  bool _rotating = false;
  Timer? _saveTimer;
  SharedPreferences? _preferences;
  late String _progressKey;
  int _page = 1;

  void _flushProgress() {
    if (_saveTimer == null) return;
    _saveTimer!.cancel();
    _saveTimer = null;
    final preferences = _preferences;
    if (preferences == null || preferences.get(_progressKey) == _page) return;
    unawaited(
      preferences.setInt(_progressKey, _page).catchError((Object _) => false),
    );
  }

  Future<void> _restore(PdfDocument document, int generation) async {
    SharedPreferences? preferences;
    try {
      preferences = await SharedPreferences.getInstance();
    } catch (_) {
      // Reading remains available if local storage is unavailable.
    }
    if (!mounted || generation != _viewerGeneration || !_controller.isReady) {
      return;
    }
    _preferences = preferences;
    final saved = preferences?.get(_progressKey);
    final target = saved is int && saved >= 1 && saved <= document.pages.length
        ? saved
        : 1;
    if (target != (_controller.pageNumber ?? 1)) {
      await _controller.goToPage(
        pageNumber: target,
        anchor: PdfPageAnchor.topCenter,
        duration: Duration.zero,
      );
    }
    if (!mounted || generation != _viewerGeneration || !_controller.isReady) {
      return;
    }
    setState(() {
      _document = document;
      _page = _controller.pageNumber ?? target;
      _zoomPercent = (_controller.currentZoom * 100).round();
    });
  }

  int _zoomPercent = 0;

  int get _pageCount => _document?.pages.length ?? 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant ReaderWorkspace oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.resource.id != widget.resource.id ||
        (oldWidget.pdfSource == null) != (widget.pdfSource == null)) {
      _reload();
    }
  }

  void _reload() {
    _flushProgress();
    _controller.removeListener(_syncZoom);
    _load();
  }

  void _load() {
    _progressKey = 'reader.page.${widget.resource.id}';
    _preferences = null;
    _rotating = false;
    final source = widget.pdfSource?.call(widget.resource.documentReference);
    // Rotation changes the in-memory page list. Never share it by asset name.
    _source = source == null
        ? null
        : PdfDocumentRefByLoader(
            source.loadDocument,
            key: PdfDocumentRefKey(widget.resource.id, [Object()]),
            autoDispose: source.autoDispose,
          );
    _controller = PdfViewerController()..addListener(_syncZoom);
    _document = null;
    _page = 1;
    _zoomPercent = 0;
    _viewerGeneration++;
  }

  void _syncZoom() {
    if (_document == null || !_controller.isReady) return;
    final percent = (_controller.currentZoom * 100).round();
    if (_zoomPercent == percent) return;
    final generation = _viewerGeneration;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted &&
          generation == _viewerGeneration &&
          _zoomPercent != percent) {
        setState(() => _zoomPercent = percent);
      }
    });
  }

  @override
  void dispose() {
    _flushProgress();
    _controller.removeListener(_syncZoom);
    super.dispose();
  }

  String get _subjectPath {
    final tab = switch (widget.resource.type) {
      AcademicResourceType.notes => ResourceTab.notes,
      AcademicResourceType.pyq => ResourceTab.pyqs,
      AcademicResourceType.lab => ResourceTab.lab,
    };
    return '/subjects/${widget.offering.id}?tab=${tab.name}';
  }

  void _open(AcademicResource resource) => context.go(readerPath(resource.id));

  void _fullscreen() => context.replace(
    readerPath(widget.resource.id, fullscreen: !widget.fullscreen),
  );

  Duration get _motion => MediaQuery.disableAnimationsOf(context)
      ? Duration.zero
      : const Duration(milliseconds: 180);

  Future<void> _rotate() async {
    final document = _document;
    if (document == null || _rotating || !_controller.isReady) return;
    final generation = _viewerGeneration;
    setState(() => _rotating = true);
    try {
      // Progressive measurement can replace placeholder pages with originals.
      if (document.pages.any((page) => !page.isLoaded)) {
        await document.loadPagesProgressively<void>();
      }
      if (!mounted || generation != _viewerGeneration) return;
      document.pages = [for (final page in document.pages) page.rotatedCW90()];
      // pdfrx invalidates its layout on the page status change event.
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted || generation != _viewerGeneration) return;
      _fit(widthOnly: false, duration: Duration.zero);
    } catch (_) {
      if (mounted && generation == _viewerGeneration) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Could not rotate PDF.')));
      }
    } finally {
      if (mounted && generation == _viewerGeneration) {
        setState(() => _rotating = false);
      }
    }
  }

  void _fit({required bool widthOnly, Duration? duration}) {
    if (!_controller.isReady || _pageCount == 0) return;
    final view = _controller.viewSize;
    final page = _controller.layout.pageLayouts[_page - 1];
    final padded = page.inflate(_controller.layout.margin);
    final scale = widthOnly
        ? view.width / padded.width
        : math.min(view.width / padded.width, view.height / padded.height);
    final position = widthOnly
        ? Offset(page.center.dx, _controller.centerPosition.dy)
        : page.center;
    _controller.goTo(
      _controller.calcMatrixFor(position, zoom: scale),
      duration: duration ?? _motion,
    );
  }

  void _zoom(double multiplier) {
    if (!_controller.isReady) return;
    _controller.setZoom(
      _controller.centerPosition,
      (_controller.currentZoom * multiplier).clamp(.12, 8.0),
      duration: _motion,
    );
  }

  void _goToPage(int page) {
    if (!_controller.isReady || page < 1 || page > _pageCount) return;
    _controller.goToPage(
      pageNumber: page,
      anchor: PdfPageAnchor.topCenter,
      duration: _motion,
    );
  }

  Future<void> _jump() async {
    final generation = _viewerGeneration;
    final page = await showDialog<int>(
      context: context,
      builder: (context) => _PageJumpDialog(page: _page, count: _pageCount),
    );
    if (mounted && generation == _viewerGeneration && page != null) {
      _goToPage(page);
    }
  }

  Future<void> _download() async {
    final resource = widget.resource;
    try {
      late final Uint8List bytes;
      if (resource.documentReference.startsWith('contribution:') &&
          SavedSession.maybeOf(context)?.auth.hasStudentApi == true) {
        final response = await http
            .get(resourcePdfUri(resource.id))
            .timeout(const Duration(seconds: 30));
        if (response.statusCode != 200 ||
            response.headers['content-type'] != 'application/pdf') {
          throw StateError('PDF unavailable');
        }
        bytes = response.bodyBytes;
      } else if (resource.documentReference.startsWith('contribution:')) {
        final contributionId = resource.documentReference.substring(
          'contribution:'.length,
        );
        final uploaded = SavedSession.maybeOf(context)?.contributions
            .pdfBytesForContribution(contributionId);
        if (uploaded == null) {
          throw StateError('The submitted PDF is unavailable on this device.');
        }
        bytes = uploaded;
      } else {
        final data = await rootBundle.load(resource.documentReference);
        bytes = Uint8List.sublistView(data);
      }
      await FileSaver.instance.saveAs(
        name: resource.id,
        fileExtension: 'pdf',
        mimeType: MimeType.pdf,
        bytes: bytes,
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not export this PDF.')),
        );
      }
    }
  }

  Future<void> _reportResource() async {
    var reason = 'other';
    final description = TextEditingController();
    final form = GlobalKey<FormState>();
    final session = SavedSession.maybeOf(context);
    final messenger = ScaffoldMessenger.of(context);
    final submitted = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
          title: const Text('Report this resource'),
          content: Form(
            key: form,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  initialValue: reason,
                  decoration: const InputDecoration(labelText: 'Reason'),
                  items: const [
                    DropdownMenuItem(
                      value: 'copyright',
                      child: Text('Copyright concern'),
                    ),
                    DropdownMenuItem(
                      value: 'incorrect_mapping',
                      child: Text('Incorrect course mapping'),
                    ),
                    DropdownMenuItem(
                      value: 'duplicate',
                      child: Text('Duplicate resource'),
                    ),
                    DropdownMenuItem(value: 'other', child: Text('Other')),
                  ],
                  onChanged: (value) {
                    if (value != null) update(() => reason = value);
                  },
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: description,
                  autofocus: true,
                  maxLines: 4,
                  decoration: const InputDecoration(
                    labelText: 'Describe the issue',
                  ),
                  validator: (value) => (value ?? '').trim().isEmpty
                      ? 'Enter a short description.'
                      : null,
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                if (form.currentState!.validate()) {
                  Navigator.pop(context, true);
                }
              },
              child: const Text('Submit report'),
            ),
          ],
        ),
      ),
    );
    if (submitted == true && mounted) {
      try {
        final repository = session?.admin;
        if (repository == null) {
          throw StateError('The report service is unavailable.');
        }
        await repository.reportResource(
          widget.resource.id,
          reason: reason,
          description: description.text,
        );
        messenger.showSnackBar(
          const SnackBar(content: Text('Report submitted for review.')),
        );
      } catch (error) {
        messenger.showSnackBar(
          SnackBar(content: Text('Could not submit report: $error')),
        );
      }
    }
    description.dispose();
  }

  List<AcademicResource> get _resources => const ResourceRepository()
      .approvedForOffering(widget.offering.id, widget.resource.type);

  AcademicResource? _adjacentResource({required bool previous}) {
    final resources = _resources;
    final index = resources.indexWhere((item) => item.id == widget.resource.id);
    if (index < 0) return null;
    final step = previous ? -1 : 1;
    for (var i = index + step; i >= 0 && i < resources.length; i += step) {
      final item = resources[i];
      final reference = item.documentReference;
      if (reference.isEmpty) continue;
      if (reference.startsWith('contribution:') &&
          SavedSession.maybeOf(context)?.auth.hasStudentApi != true &&
          SavedSession.maybeOf(context)?.contributions.pdfBytesForContribution(
                reference.substring('contribution:'.length),
              ) ==
              null) {
        continue;
      }
      return item;
    }
    return null;
  }

  Future<void> _openDrawer() async {
    final selected = await showGeneralDialog<AcademicResource>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Dismiss resources',
      barrierColor: Colors.black54,
      transitionDuration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 220),
      transitionBuilder: (context, animation, secondaryAnimation, child) =>
          SlideTransition(
            position: Tween(
              begin: const Offset(-1, 0),
              end: Offset.zero,
            ).animate(animation.drive(CurveTween(curve: Curves.easeOutCubic))),
            child: child,
          ),
      pageBuilder: (context, animation, secondaryAnimation) => SafeArea(
        child: Align(
          alignment: Alignment.centerLeft,
          child: FractionallySizedBox(
            heightFactor: .94,
            child: SizedBox(
              width: math.min(310, MediaQuery.sizeOf(context).width - 28),
              child: ReaderResources(
                resources: _resources,
                activeId: widget.resource.id,
                onOpen: (resource) => Navigator.of(context).pop(resource),
                onClose: () => Navigator.of(context).pop(),
              ),
            ),
          ),
        ),
      ),
    );
    if (mounted && selected != null) _open(selected);
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final desktop =
          constraints.maxWidth >= 680 && constraints.maxHeight >= 350;
      final panelVisible = desktop && _resourcesOpen && !widget.fullscreen;
      final duration = MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 220);
      return CallbackShortcuts(
        bindings: {
          if (widget.fullscreen)
            const SingleActivator(LogicalKeyboardKey.escape): _fullscreen,
        },
        child: Focus(
          autofocus: true,
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              desktop ? 16 : 10,
              0,
              desktop ? 22 : 10,
              8,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (!widget.fullscreen)
                  Row(
                    children: [
                      if (!panelVisible)
                        _control(
                          'Show resources',
                          Icons.menu_book_outlined,
                          desktop
                              ? () => setState(() => _resourcesOpen = true)
                              : _openDrawer,
                        ),
                      Expanded(child: _breadcrumbs()),
                    ],
                  ),
                if (!widget.fullscreen && constraints.maxHeight >= 150)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
                    child: Text(
                      widget.resource.title,
                      key: const ValueKey('reader-title'),
                      maxLines: constraints.maxHeight < 350 ? 1 : 2,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.display.copyWith(
                        fontSize: desktop ? 48 : 34,
                        height: 1.02,
                      ),
                    ),
                  ),
                Expanded(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      AnimatedContainer(
                        duration: duration,
                        curve: Curves.easeOutCubic,
                        width: panelVisible ? 266 : 0,
                        child: ClipRect(
                          child: OverflowBox(
                            alignment: Alignment.centerLeft,
                            minWidth: 266,
                            maxWidth: 266,
                            child: panelVisible
                                ? Padding(
                                    padding: const EdgeInsets.only(right: 14),
                                    child: ReaderResources(
                                      resources: _resources,
                                      activeId: widget.resource.id,
                                      onOpen: _open,
                                      onClose: () => setState(
                                        () => _resourcesOpen = false,
                                      ),
                                      closeLabel: 'Hide resources',
                                    ),
                                  )
                                : null,
                          ),
                        ),
                      ),
                      Expanded(child: _viewer(desktop, constraints.maxHeight)),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );

  Widget _breadcrumbs() => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    child: Row(
      children: [
        TextButton(onPressed: () => context.go('/'), child: const Text('Home')),
        const Icon(Icons.chevron_right_rounded, size: 15),
        TextButton(
          onPressed: () => context.go(
            browsePath(
              widget.offering.institution,
              widget.offering.branch,
              widget.offering.semester,
            ),
          ),
          child: Text('Sem ${widget.offering.semester}'),
        ),
        const Icon(Icons.chevron_right_rounded, size: 15),
        TextButton(
          onPressed: () => context.go(_subjectPath),
          child: Text(widget.offering.subject.code),
        ),
        const Icon(Icons.chevron_right_rounded, size: 15),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Text(
            widget.resource.title,
            style: const TextStyle(color: AppColors.muted, fontSize: 13),
          ),
        ),
      ],
    ),
  );

  Widget _viewer(bool desktop, double height) {
    final generation = _viewerGeneration;
    final document = _document;
    final atEnd = document != null && _page == _pageCount;
    final previous = atEnd ? _adjacentResource(previous: true) : null;
    final next = atEnd ? _adjacentResource(previous: false) : null;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: AppColors.surface,
        border: Border.all(color: AppColors.border),
        borderRadius: BorderRadius.circular(14),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: Column(
          children: [
            _toolbar(height),
            const Divider(height: 1, color: AppColors.border),
            Expanded(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_thumbnailsOpen && document != null) ...[
                    SizedBox(
                      key: const ValueKey('pdf-thumbnail-panel'),
                      width: desktop ? 116 : 82,
                      child: PdfThumbnails(
                        document: document,
                        page: _page,
                        onSelect: _goToPage,
                      ),
                    ),
                    const VerticalDivider(width: 1, color: AppColors.border),
                  ],
                  Expanded(
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        PdfViewport(
                          key: ValueKey(generation),
                          source: _source,
                          controller: _controller,
                          onReady: (document) => _restore(document, generation),
                          onPageChanged: (page) {
                            if (!mounted ||
                                generation != _viewerGeneration ||
                                _rotating ||
                                page == null ||
                                page < 1 ||
                                page > _pageCount ||
                                page == _page) {
                              return;
                            }
                            setState(() => _page = page);
                            _saveTimer?.cancel();
                            _saveTimer = Timer(
                              const Duration(milliseconds: 400),
                              _flushProgress,
                            );
                          },
                          onRetry: () => setState(_reload),
                        ),
                        if (document != null)
                          PdfEndNavigation(
                            visible: atEnd,
                            duration: _motion,
                            onFirst: () => _controller.goToPage(
                              pageNumber: 1,
                              anchor: PdfPageAnchor.center,
                              duration: _motion,
                            ),
                            onPrevious: previous == null
                                ? null
                                : () => _open(previous),
                            onNext: next == null ? null : () => _open(next),
                          ),
                        if (!widget.fullscreen)
                          ContextualAssistant(
                            desktop: desktop,
                            initiallyOpen: false,
                            subject: widget.offering.subject.title,
                            academicContext: widget.offering.institution,
                            section: 'this PDF',
                            documentTitle: widget.resource.title,
                            resourceId: widget.resource.id,
                            courseId: widget.offering.id,
                            resourceFileId: widget.resource.fixtureFileId,
                            pageNumber: _page,
                            prompts: const [
                              'Summarize this document',
                              'Explain this page',
                              'Generate practice questions',
                              'Create short revision notes',
                            ],
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _toolbar(double height) {
    final count = _pageCount;
    final ready = count > 0;
    final controls = [
      _control(
        _thumbnailsOpen ? 'Hide page thumbnails' : 'Show page thumbnails',
        Icons.view_sidebar_outlined,
        () => setState(() => _thumbnailsOpen = !_thumbnailsOpen),
      ),
      _control(
        'Previous page',
        Icons.chevron_left_rounded,
        ready && _page > 1 ? () => _goToPage(_page - 1) : null,
      ),
      TextButton(
        onPressed: ready ? _jump : null,
        style: TextButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          foregroundColor: AppColors.text,
        ),
        child: Tooltip(
          message: 'Jump to page',
          child: Text(
            ready ? '$_page / $count' : '- / -',
            semanticsLabel: ready
                ? 'Page $_page of $count. Jump to page'
                : 'Page count unavailable',
          ),
        ),
      ),
      _control(
        'Next page',
        Icons.chevron_right_rounded,
        _page < count ? () => _goToPage(_page + 1) : null,
      ),
      _control(
        'Zoom out',
        Icons.remove_rounded,
        ready ? () => _zoom(.8) : null,
      ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Text(
          ready ? '$_zoomPercent%' : '-',
          semanticsLabel: ready
              ? 'Zoom $_zoomPercent percent'
              : 'Zoom unavailable',
        ),
      ),
      _control('Zoom in', Icons.add_rounded, ready ? () => _zoom(1.25) : null),
      _control(
        'Fit page',
        Icons.fit_screen_outlined,
        ready ? () => _fit(widthOnly: false) : null,
      ),
      _control(
        'Fit width',
        Icons.width_wide_outlined,
        ready ? () => _fit(widthOnly: true) : null,
      ),
      _control(
        'Rotate clockwise',
        Icons.rotate_right_rounded,
        ready && !_rotating ? _rotate : null,
      ),
      _control(
        'Download PDF',
        Icons.download_outlined,
        ready ? _download : null,
      ),
      DriveButton(widget.resource.driveUrl),
      _control('Report resource', Icons.flag_outlined, _reportResource),
      _control(
        widget.fullscreen ? 'Exit fullscreen' : 'Fullscreen',
        widget.fullscreen
            ? Icons.fullscreen_exit_rounded
            : Icons.fullscreen_rounded,
        _fullscreen,
      ),
    ];
    return height < 260
        ? SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(children: controls),
          )
        : Wrap(
            alignment: WrapAlignment.center,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: controls,
          );
  }

  Widget _control(String label, IconData icon, VoidCallback? action) =>
      IconButton(
        tooltip: label,
        icon: Icon(icon, size: 20),
        onPressed: action,
        constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
        padding: const EdgeInsets.all(8),
        style: IconButton.styleFrom(
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
      );
}

class _PageJumpDialog extends StatefulWidget {
  const _PageJumpDialog({required this.page, required this.count});

  final int page;
  final int count;

  @override
  State<_PageJumpDialog> createState() => _PageJumpDialogState();
}

class _PageJumpDialogState extends State<_PageJumpDialog> {
  final _form = GlobalKey<FormState>();
  late int _page = widget.page;

  void _submit() {
    if (_form.currentState!.validate()) {
      _form.currentState!.save();
      Navigator.of(context).pop(_page);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Jump to page'),
    content: Form(
      key: _form,
      child: TextFormField(
        initialValue: '${widget.page}',
        autofocus: true,
        keyboardType: TextInputType.number,
        textInputAction: TextInputAction.go,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        decoration: InputDecoration(
          labelText: 'Page number (1-${widget.count})',
        ),
        validator: (value) {
          final number = int.tryParse(value ?? '');
          return number == null || number < 1 || number > widget.count
              ? 'Enter a page between 1 and ${widget.count}.'
              : null;
        },
        onSaved: (value) => _page = int.parse(value!),
        onFieldSubmitted: (_) => _submit(),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Cancel'),
      ),
      FilledButton(onPressed: _submit, child: const Text('Go')),
    ],
  );
}

class DriveButton extends StatelessWidget {
  const DriveButton(this.url, {super.key});
  final String? url;

  Uri? get _link {
    final uri = Uri.tryParse(url?.trim() ?? '');
    if (uri == null ||
        uri.scheme != 'https' ||
        uri.host != 'drive.google.com' ||
        uri.userInfo.isNotEmpty ||
        uri.port != 443 ||
        !uri.pathSegments.any((part) => part.trim().isNotEmpty)) {
      return null;
    }
    return uri;
  }

  @override
  Widget build(BuildContext context) {
    final link = _link;
    return Tooltip(
      message: link == null
          ? 'Not available on Google Drive'
          : 'Open in Google Drive',
      child: IconButton(
        constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
        padding: const EdgeInsets.all(8),
        style: IconButton.styleFrom(
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
        onPressed: link == null
            ? null
            : () async {
                try {
                  if (await launchUrl(
                    link,
                    webOnlyWindowName: '_blank',
                    mode: LaunchMode.externalApplication,
                  )) {
                    return;
                  }
                } catch (_) {
                  // The device may have no external handler.
                }
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Could not open Google Drive.'),
                    ),
                  );
                }
              },
        icon: Opacity(
          opacity: link == null ? .27 : 1,
          child: const CustomPaint(
            size: Size.square(20),
            painter: _DriveLogo(),
          ),
        ),
      ),
    );
  }
}

class _DriveLogo extends CustomPainter {
  const _DriveLogo();

  @override
  void paint(Canvas canvas, Size size) {
    void facet(int color, List<Offset> points) {
      canvas.drawPath(
        Path()..addPolygon(points, true),
        Paint()..color = Color(color),
      );
    }

    const a = Offset(6.67, 1.34),
        b = Offset(13.33, 1.34),
        c = Offset(20, 12.89),
        d = Offset(16.67, 18.66),
        e = Offset(3.33, 18.66),
        f = Offset(0, 12.89),
        top = Offset(10, 7.11),
        left = Offset(6.67, 12.89),
        right = Offset(13.33, 12.89);
    facet(0xff34a853, [a, top, left, f]);
    facet(0xfffbbc04, [b, c, right, top]);
    facet(0xff4285f4, [left, right, d, e]);
    facet(0xff188038, [a, b, top]);
    facet(0xff1967d2, [f, left, e]);
    facet(0xffea4335, [right, c, d]);
  }

  @override
  bool shouldRepaint(_DriveLogo oldDelegate) => false;
}
