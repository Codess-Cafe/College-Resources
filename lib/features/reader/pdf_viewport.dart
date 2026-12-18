import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:pdfrx/pdfrx.dart';

import '../../core/theme/app_colors.dart';
import '../../shared/widgets/study_states.dart';

class PdfViewport extends StatelessWidget {
  const PdfViewport({
    super.key,
    required this.source,
    required this.controller,
    required this.onReady,
    required this.onPageChanged,
    required this.onRetry,
  });

  final PdfDocumentRef? source;
  final PdfViewerController controller;
  final ValueChanged<PdfDocument> onReady;
  final ValueChanged<int?> onPageChanged;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => source == null
      ? const StudyEmptyState(
          heading: 'PDF',
          emphasis: 'unavailable.',
          description: 'The submitted PDF is unavailable on this device.',
        )
      : PdfViewer(
          source!,
          controller: controller,
          params: PdfViewerParams(
            backgroundColor: AppColors.elevated,
            layoutStrategy: const SequentialPagesLayout(
              spacing: 14,
              margin: 16,
            ),
            sizeDelegateProvider: PdfViewerSizeDelegateProviderLegacy(
              minScale: .12,
              useAlternativeFitScaleAsMinScale: false,
              calculateInitialZoom: (document, controller, fit, cover) {
                final page = controller.layout.pageLayouts.first.inflate(
                  controller.layout.margin,
                );
                final view = controller.viewSize;
                return math.min(
                  view.width / page.width,
                  view.height / page.height,
                );
              },
            ),
            pageAnchor: PdfPageAnchor.topCenter,
            underflowAnchor: PdfPageAnchor.topCenter,
            maxImageBytesCachedOnMemory: 32 * 1024 * 1024,
            onViewerReady: (document, _) => onReady(document),
            onPageChanged: onPageChanged,
            loadingBannerBuilder: (context, received, total) => const Center(
              child: CircularProgressIndicator(semanticsLabel: 'Loading PDF'),
            ),
            errorBannerBuilder: (context, error, stack, source) =>
                StudyErrorState(
                  description: 'This PDF could not be loaded.',
                  onRetry: onRetry,
                ),
          ),
        );
}
