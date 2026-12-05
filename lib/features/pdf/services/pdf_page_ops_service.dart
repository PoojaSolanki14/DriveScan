import 'dart:typed_data';

import 'package:drivescan/core/exceptions/app_exception.dart';
import 'package:drivescan/core/utils/app_logger.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pdfrx/pdfrx.dart';

/// Page-level operations on existing PDFs: merge, split, extract, reorder,
/// delete and duplicate.
///
/// Built on pdfrx (PDFium) rather than the `pdf` package, because `pdf` is a
/// writer only — its `PdfDocumentParserBase` is abstract and no package
/// implements it, so it cannot read an existing document at all.
///
/// The important consequence is that these operations are **lossless**.
/// PDFium's `FPDF_ImportPagesByIndex` copies page objects between documents
/// intact, so merging a text PDF keeps its text selectable and searchable. The
/// obvious alternative — rasterising every page and re-emitting it as an image
/// — would silently convert other people's documents into pictures, destroying
/// text, links and accessibility. That is a bad thing to do to a user's files.
class PdfPageOpsService {
  const PdfPageOpsService();

  /// Concatenates [documents] in the order given.
  ///
  /// Each entry is the raw bytes of a PDF. Returns the combined document.
  Future<Uint8List> merge(List<Uint8List> documents) async {
    if (documents.isEmpty) {
      throw const ImageProcessingException(
        'Nothing to merge',
        code: 'no_documents',
      );
    }
    if (documents.length == 1) {
      return documents.first;
    }

    final List<PdfDocument> opened = <PdfDocument>[];
    PdfDocument? target;

    try {
      target = await PdfDocument.createNew(sourceName: 'drivescan-merge');

      final List<PdfPage> combined = <PdfPage>[];
      for (int index = 0; index < documents.length; index++) {
        final PdfDocument source = await PdfDocument.openData(
          documents[index],
          sourceName: 'merge-source-$index',
        );
        opened.add(source);
        combined.addAll(source.pages);
      }

      target.pages = combined;
      if (!await target.assemble()) {
        throw const ImageProcessingException(
          'Could not assemble the merged document',
          code: 'assemble_failed',
        );
      }

      final Uint8List bytes = await target.encodePdf();
      AppLogger.i(
        'Merged ${documents.length} documents into ${bytes.length} bytes',
      );
      return bytes;
    } on AppException {
      rethrow;
    } on Object catch (error, stackTrace) {
      throw ImageProcessingException(
        'Could not merge the documents',
        cause: error,
        stackTrace: stackTrace,
      );
    } finally {
      // Sources must outlive assemble() — their page objects are read during
      // it — so everything is disposed together at the end.
      for (final PdfDocument document in opened) {
        await document.dispose();
      }
      await target?.dispose();
    }
  }

  /// Builds a new PDF containing only [pageNumbers] (1-based), in that order.
  ///
  /// Duplicating a number duplicates the page, and reordering the list
  /// reorders the output — so this one method covers extract, split, reorder,
  /// delete and duplicate.
  Future<Uint8List> extractPages({
    required Uint8List document,
    required List<int> pageNumbers,
  }) async {
    if (pageNumbers.isEmpty) {
      throw const ImageProcessingException(
        'Select at least one page',
        code: 'no_pages_selected',
      );
    }

    PdfDocument? source;
    PdfDocument? target;

    try {
      source = await PdfDocument.openData(
        document,
        sourceName: 'drivescan-split-source',
      );

      final int pageCount = source.pages.length;
      for (final int number in pageNumbers) {
        if (number < 1 || number > pageCount) {
          throw ImageProcessingException(
            'Page $number does not exist in a $pageCount-page document',
            code: 'page_out_of_range',
          );
        }
      }

      target = await PdfDocument.createNew(sourceName: 'drivescan-split');
      target.pages = <PdfPage>[
        for (final int number in pageNumbers) source.pages[number - 1],
      ];

      if (!await target.assemble()) {
        throw const ImageProcessingException(
          'Could not assemble the extracted pages',
          code: 'assemble_failed',
        );
      }

      return await target.encodePdf();
    } on AppException {
      rethrow;
    } on Object catch (error, stackTrace) {
      throw ImageProcessingException(
        'Could not extract those pages',
        cause: error,
        stackTrace: stackTrace,
      );
    } finally {
      await source?.dispose();
      await target?.dispose();
    }
  }

  /// Splits into one document per page.
  Future<List<Uint8List>> splitIntoPages(Uint8List document) async {
    final int count = await pageCount(document);
    return <Uint8List>[
      for (int page = 1; page <= count; page++)
        await extractPages(document: document, pageNumbers: <int>[page]),
    ];
  }

  Future<int> pageCount(Uint8List document) async {
    PdfDocument? opened;
    try {
      opened = await PdfDocument.openData(
        document,
        sourceName: 'drivescan-count',
      );
      return opened.pages.length;
    } on Object catch (error, stackTrace) {
      throw ImageProcessingException(
        'Could not read the document',
        cause: error,
        stackTrace: stackTrace,
      );
    } finally {
      await opened?.dispose();
    }
  }

  /// Whether the bytes are a PDF this app can open.
  ///
  /// Used before merge so an unreadable or password-protected file produces a
  /// clear message rather than a failure halfway through combining.
  Future<bool> canOpen(Uint8List document) async {
    PdfDocument? opened;
    try {
      opened = await PdfDocument.openData(
        document,
        sourceName: 'drivescan-probe',
      );
      return opened.pages.isNotEmpty;
    } on Object {
      return false;
    } finally {
      await opened?.dispose();
    }
  }
}

final Provider<PdfPageOpsService> pdfPageOpsServiceProvider =
    Provider<PdfPageOpsService>((Ref ref) => const PdfPageOpsService());
