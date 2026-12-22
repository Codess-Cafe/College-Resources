import 'package:pdfrx/pdfrx.dart';

import '../saved/backend_auth.dart';

/// Resolve a published contribution by resource ID. The external sharing URL
/// is reserved for the Drive button and never passed to the PDF decoder.
PdfDocumentRefUri publishedPdf(String resourceId) => PdfDocumentRefUri(
  resourcePdfUri(resourceId),
  timeout: const Duration(seconds: 30),
);

typedef PdfSource = PdfDocumentRef Function(String asset);

PdfDocumentRef bundledPdf(String asset) => PdfDocumentRefAsset(asset);
