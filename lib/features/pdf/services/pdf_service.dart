import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:drivescan/core/exceptions/app_exception.dart';
import 'package:drivescan/features/pdf/domain/entities/pdf_overlay.dart';
import 'package:drivescan/features/pdf/domain/entities/pdf_quality.dart';
import 'package:drivescan/features/scanner/domain/entities/scan_filter.dart';
import 'package:drivescan/features/scanner/services/filter_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image/image.dart' as img;
import 'package:pdf/pdf.dart';
import 'package:vector_math/vector_math_64.dart' show Matrix4;

/// One page's worth of input to the PDF writer.
///
/// Deliberately primitives only. This crosses an isolate boundary, and keeping
/// it free of `ScanPage` means the PDF layer does not depend on the scanner's
/// domain model — merge, split and re-export all produce these too.
class PdfPageInput {
  const PdfPageInput({
    required this.sourcePath,
    this.filterIndex = 0,
    this.rotationQuarterTurns = 0,
  });

  final String sourcePath;
  final int filterIndex;
  final int rotationQuarterTurns;
}

/// Everything the writer needs, in one sendable object.
class PdfBuildRequest {
  const PdfBuildRequest({
    required this.pages,
    required this.title,
    required this.longestEdge,
    required this.jpegQuality,
    this.author,
    this.subject,
    this.keywords,
    this.watermarkText,
    this.watermarkOpacity = 0.18,
    this.watermarkRotation = 45,
    this.watermarkFontSize = 56,
    this.watermarkRed = 0.62,
    this.watermarkGreen = 0.62,
    this.watermarkBlue = 0.62,
    this.watermarkPositionIndex = 0,
    this.signaturePng,
    this.signaturePageIndex,
    this.signatureX = 0,
    this.signatureY = 0,
    this.signatureWidth = 0,
    this.signatureHeight = 0,
  });

  final List<PdfPageInput> pages;
  final String title;
  final int longestEdge;
  final int jpegQuality;
  final String? author;
  final String? subject;
  final String? keywords;

  final String? watermarkText;
  final double watermarkOpacity;
  final double watermarkRotation;
  final double watermarkFontSize;
  final double watermarkRed;
  final double watermarkGreen;
  final double watermarkBlue;
  final int watermarkPositionIndex;

  final List<int>? signaturePng;
  final int? signaturePageIndex;
  final double signatureX;
  final double signatureY;
  final double signatureWidth;
  final double signatureHeight;
}

/// Builds PDFs from scanned pages.
///
/// Two decisions carry most of the performance:
///
///  1. **One isolate for the whole document, not one per page.** Rendering
///     pages individually would mean 200 isolate spawns and 200 temporary JPEG
///     files for a long scan. Here the render and the write happen together,
///     so intermediate images never touch the disk and never cross an isolate
///     boundary.
///  2. **JPEG passthrough.** Pages are encoded once, then handed to
///     [PdfImage.jpeg], which stores the JPEG bytes directly as a DCTDecode
///     stream. The PDF writer never decodes them, so there is no second
///     generation of loss and no second encode. Using the widgets layer with
///     a decoded bitmap would roughly double both time and file size.
class PdfService {
  const PdfService();

  /// The most pages one export will write.
  ///
  /// The `pdf` package keeps every embedded JPEG in memory until the document
  /// is saved, and saving produces one more full copy. At the High tier a
  /// page is roughly 0.5–1 MB of JPEG, so 200 pages is already a few hundred
  /// MB at peak — about the ceiling a mid-range Android device tolerates for
  /// a single app. Beyond that the honest answer is "split it", not a crash.
  static const int maxPdfPages = 200;

  /// [AppException.code] used when [maxPdfPages] is exceeded, so the UI can
  /// show a specific message rather than a generic processing failure.
  static const String tooManyPagesCode = 'too_many_pages';

  /// Generates a PDF and returns its bytes.
  ///
  /// Throws [ImageProcessingException] if a page cannot be read or decoded.
  Future<Uint8List> build(PdfBuildRequest request) async {
    if (request.pages.isEmpty) {
      throw const ImageProcessingException(
        'Cannot create a PDF with no pages',
        code: 'no_pages',
      );
    }
    // Backstop for the check the export runner makes up front. The writer
    // holds every page's JPEG until `save()`, and `save()` then produces a
    // second, whole-document buffer — so memory grows linearly with page
    // count and an unbounded document is an out-of-memory kill waiting to
    // happen on a low-end phone. Failing early with a typed code is far
    // better than the OS silently killing the app mid-export.
    if (request.pages.length > maxPdfPages) {
      throw ImageProcessingException(
        'A PDF can have at most $maxPdfPages pages '
        '(got ${request.pages.length})',
        code: tooManyPagesCode,
      );
    }

    try {
      return await Isolate.run(() => _buildInIsolate(request));
    } on AppException {
      rethrow;
    } on Object catch (error, stackTrace) {
      throw ImageProcessingException(
        'Could not create the PDF',
        cause: error,
        stackTrace: stackTrace,
      );
    }
  }

  /// Estimates the finished size without writing the whole document.
  ///
  /// Renders a sample of pages at the target settings and extrapolates. A real
  /// build of a 50-page scan takes seconds, which is far too slow to run on
  /// every tap of a quality chip — but the number has to be honest, so it
  /// measures actual encoded bytes rather than guessing from pixel counts.
  Future<int> estimateSize({
    required List<PdfPageInput> pages,
    required ScanQuality quality,
    required CompressionLevel compression,
    int sampleSize = 2,
  }) async {
    if (pages.isEmpty) {
      return 0;
    }

    final int jpegQuality = compression.effectiveJpegQuality(quality);
    final int samples = math.min(sampleSize, pages.length);

    // Sample from the front: pages of one document are usually similar, and
    // the first page is the one most likely to be a dense text page.
    final List<PdfPageInput> sample = pages.take(samples).toList();

    final int sampleBytes = await Isolate.run(
      () => _measureSample(sample, quality.longestEdge, jpegQuality),
    );

    final double perPage = sampleBytes / samples;
    // ~1.5 KB of object, xref and page-tree overhead per page, plus a small
    // fixed header. Measured against real output; without it the estimate
    // reads low on documents with many small pages.
    const int perPageOverhead = 1500;
    const int documentOverhead = 2200;

    return (perPage * pages.length).round() +
        perPageOverhead * pages.length +
        documentOverhead;
  }
}

// -----------------------------------------------------------------------------
// Isolate bodies
// -----------------------------------------------------------------------------

Future<Uint8List> _buildInIsolate(PdfBuildRequest request) async {
  // Relies on the package defaults: compress: true (Flate on the object
  // streams — the embedded JPEGs are already compressed and are passed
  // through untouched) and version 1.5, which every reader since 2003
  // understands.
  final PdfDocument document = PdfDocument();

  PdfInfo(
    document,
    title: request.title,
    author: request.author,
    subject: request.subject,
    keywords: request.keywords,
    creator: 'Drive Scan',
    producer: 'Drive Scan',
  );

  final PdfFont? watermarkFont =
      request.watermarkText != null && request.watermarkText!.trim().isNotEmpty
      ? PdfFont.helveticaBold(document)
      : null;

  PdfImage? signatureImage;

  for (int index = 0; index < request.pages.length; index++) {
    final PdfPageInput input = request.pages[index];
    final Uint8List jpeg = _renderPageJpeg(
      input,
      request.longestEdge,
      request.jpegQuality,
    );

    final PdfImage image = PdfImage.jpeg(document, image: jpeg);

    // Fit the image inside A4 and make the page exactly that size. Matching
    // the page to the content avoids the white bands a fixed A4 page puts
    // around a receipt or a landscape page, while keeping printed output at a
    // familiar physical scale.
    final PdfPageFormat bounds = pageBoundsFor(image.width, image.height);
    final double scale = math.min(
      bounds.width / image.width,
      bounds.height / image.height,
    );
    final double pageWidth = image.width * scale;
    final double pageHeight = image.height * scale;

    final PdfPage page = PdfPage(
      document,
      pageFormat: PdfPageFormat(pageWidth, pageHeight),
    );
    final PdfGraphics graphics = page.getGraphics();

    graphics.drawImage(image, 0, 0, pageWidth, pageHeight);

    if (watermarkFont != null) {
      _drawWatermark(
        graphics: graphics,
        font: watermarkFont,
        request: request,
        pageWidth: pageWidth,
        pageHeight: pageHeight,
      );
    }

    if (request.signaturePng != null &&
        request.signaturePageIndex == index &&
        request.signatureWidth > 0) {
      signatureImage ??= PdfImage.file(
        document,
        bytes: Uint8List.fromList(request.signaturePng!),
      );

      // Contained, not stretched: see signatureDrawRect for why the box and
      // the ink disagree about aspect ratio.
      final PdfRect rect = signatureDrawRect(
        pageWidth: pageWidth,
        pageHeight: pageHeight,
        boxX: request.signatureX,
        boxY: request.signatureY,
        boxWidth: request.signatureWidth,
        boxHeight: request.signatureHeight,
        imageWidth: signatureImage.width,
        imageHeight: signatureImage.height,
      );

      graphics.drawImage(
        signatureImage,
        rect.left,
        rect.bottom,
        rect.width,
        rect.height,
      );
    }
  }

  return document.save();
}

/// Renders one page to JPEG bytes, applying rotation and filter.
///
/// Mirrors `ImageRenderService` deliberately rather than calling it: that
/// service writes to a disk cache sized for on-screen previews, and an export
/// wants full-resolution bytes in memory exactly once.
Uint8List _renderPageJpeg(
  PdfPageInput input,
  int longestEdge,
  int jpegQuality,
) {
  final File file = File(input.sourcePath);
  if (!file.existsSync()) {
    throw ImageProcessingException(
      'Page image is missing: ${input.sourcePath}',
      code: 'source_missing',
    );
  }

  final img.Image? decoded = img.decodeImage(file.readAsBytesSync());
  if (decoded == null) {
    throw ImageProcessingException(
      'Could not decode ${input.sourcePath}',
      code: 'decode_failed',
    );
  }

  img.Image working = img.bakeOrientation(decoded);

  // Resize before filtering: every filter is linear in pixel count.
  final int longest = math.max(working.width, working.height);
  if (longest > longestEdge) {
    final bool landscape = working.width >= working.height;
    working = img.copyResize(
      working,
      width: landscape ? longestEdge : null,
      height: landscape ? null : longestEdge,
      interpolation: img.Interpolation.average,
    );
  }

  if (input.rotationQuarterTurns % 4 != 0) {
    working = img.copyRotate(
      working,
      angle: (input.rotationQuarterTurns % 4) * 90,
    );
  }

  working = applyScanFilter(working, ScanFilter.values[input.filterIndex]);

  // encodeJpg already returns a fresh Uint8List. Wrapping it in
  // Uint8List.fromList, as this used to, copied every page once more for
  // nothing — on a long document that is a whole extra document's worth of
  // transient garbage inside an isolate that is already the memory peak.
  return img.encodeJpg(working, quality: jpegQuality);
}

/// The box a page image is fitted into: A4, turned to match the image.
///
/// Fitting a landscape image into *portrait* A4 pins its width to A4's short
/// edge, so a landscape scan came out about 30% smaller than the same content
/// scanned upright, and printed at a visibly shrunken scale. Choosing the
/// orientation from the image keeps both at A4's physical size. Square images
/// stay portrait, which is what a printer defaults to anyway.
PdfPageFormat pageBoundsFor(int imageWidth, int imageHeight) =>
    imageWidth > imageHeight ? PdfPageFormat.a4.landscape : PdfPageFormat.a4;

/// Where to draw a signature image, in PDF points (origin bottom-left).
///
/// The placement box arrives in unit page space — x scaled by page *width*,
/// y by page *height*. The UI sizes that box from the ink's aspect ratio, but
/// because the page is not square the box's aspect in points is not the
/// ink's aspect, and drawing the image straight into the box stretched every
/// signature (on portrait A4, visibly taller than it was drawn).
///
/// So the image is *contained* in the box instead: scaled uniformly to the
/// largest size that fits, preserving the PNG's own aspect ratio, then
/// centred along whichever axis has slack. Centring rather than pinning to a
/// corner keeps the mark where the user expects inside the box they placed,
/// whichever axis happens to have room to spare.
///
/// Pure and top-level so it can be unit-tested without building a PDF.
PdfRect signatureDrawRect({
  required double pageWidth,
  required double pageHeight,
  required double boxX,
  required double boxY,
  required double boxWidth,
  required double boxHeight,
  required int imageWidth,
  required int imageHeight,
}) {
  final double boxW = boxWidth * pageWidth;
  final double boxH = boxHeight * pageHeight;
  final double boxLeft = boxX * pageWidth;
  // Placement is top-left-origin, matching how the UI positions it; PDF's
  // origin is bottom-left, hence the flip.
  final double boxBottom = pageHeight - (boxY * pageHeight) - boxH;

  if (imageWidth <= 0 || imageHeight <= 0 || boxW <= 0 || boxH <= 0) {
    // No aspect ratio to preserve; fall back to the box rather than dividing
    // by zero.
    return PdfRect(
      boxLeft,
      boxBottom,
      math.max(0.0, boxW),
      math.max(0.0, boxH),
    );
  }

  final double scale = math.min(boxW / imageWidth, boxH / imageHeight);
  final double drawW = imageWidth * scale;
  final double drawH = imageHeight * scale;

  return PdfRect(
    boxLeft + (boxW - drawW) / 2,
    boxBottom + (boxH - drawH) / 2,
    drawW,
    drawH,
  );
}

int _measureSample(List<PdfPageInput> pages, int longestEdge, int jpegQuality) {
  int total = 0;
  for (final PdfPageInput page in pages) {
    total += _renderPageJpeg(page, longestEdge, jpegQuality).length;
  }
  return total;
}

void _drawWatermark({
  required PdfGraphics graphics,
  required PdfFont font,
  required PdfBuildRequest request,
  required double pageWidth,
  required double pageHeight,
}) {
  // Latin-1 only: the built-in fonts cannot represent anything above U+00FF,
  // and drawString would emit boxes. The UI warns before it gets here; this is
  // the backstop for text arriving from a restored draft or a preset.
  final String text = String.fromCharCodes(
    request.watermarkText!.trim().runes.where((int rune) => rune <= 0xFF),
  );
  if (text.isEmpty) {
    return;
  }

  // Scale the type to the page so a watermark reads the same on a receipt as
  // on A4, rather than overflowing the narrow one.
  final double sizeScale = pageWidth / PdfPageFormat.a4.width;
  final double fontSize = math.max(8, request.watermarkFontSize * sizeScale);

  final PdfFontMetrics metrics = font.stringMetrics(text) * fontSize;

  graphics
    ..saveContext()
    ..setGraphicState(PdfGraphicState(opacity: request.watermarkOpacity))
    ..setFillColor(
      PdfColor(
        request.watermarkRed,
        request.watermarkGreen,
        request.watermarkBlue,
      ),
    );

  final WatermarkPosition position =
      WatermarkPosition.values[request.watermarkPositionIndex.clamp(
        0,
        WatermarkPosition.values.length - 1,
      )];

  switch (position) {
    case WatermarkPosition.diagonal:
    case WatermarkPosition.centre:
      final double radians = position == WatermarkPosition.diagonal
          ? request.watermarkRotation * math.pi / 180
          : 0;

      // Rotate about the page centre, then draw the string centred on the
      // origin. Doing it the other way round shifts long text off the page.
      graphics
        ..setTransform(
          Matrix4.identity()
            ..translateByDouble(pageWidth / 2, pageHeight / 2, 0, 1)
            ..rotateZ(radians),
        )
        ..drawString(
          font,
          fontSize,
          text,
          -metrics.width / 2,
          -metrics.height / 2,
        );

    case WatermarkPosition.topLeft:
      graphics.drawString(
        font,
        fontSize,
        text,
        pageWidth * 0.06,
        pageHeight - pageHeight * 0.06 - metrics.height,
      );

    case WatermarkPosition.bottomRight:
      graphics.drawString(
        font,
        fontSize,
        text,
        pageWidth * 0.94 - metrics.width,
        pageHeight * 0.06,
      );

    case WatermarkPosition.footer:
      // The footer is a small line of type, not a stamp. Centre it using the
      // metrics of the size actually drawn: scaling the stamp's metrics by
      // the same 0.28 is wrong whenever the 7pt floor kicks in (narrow
      // pages), which pushed the text right of centre — on a receipt, partly
      // off the page.
      final double footerSize = math.max(7, fontSize * 0.28);
      final PdfFontMetrics footerMetrics =
          font.stringMetrics(text) * footerSize;
      graphics.drawString(
        font,
        footerSize,
        text,
        (pageWidth - footerMetrics.width) / 2,
        pageHeight * 0.025,
      );
  }

  graphics.restoreContext();
}

final Provider<PdfService> pdfServiceProvider = Provider<PdfService>(
  (Ref ref) => const PdfService(),
);
