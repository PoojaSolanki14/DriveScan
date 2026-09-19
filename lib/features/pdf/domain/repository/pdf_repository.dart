import 'dart:typed_data';

import 'package:drivescan/core/storage/storage_provider.dart';
import 'package:drivescan/features/pdf/domain/entities/pdf_document_model.dart';
import 'package:drivescan/features/pdf/domain/entities/pdf_overlay.dart';
import 'package:drivescan/features/pdf/domain/entities/pdf_quality.dart';
import 'package:drivescan/features/scanner/domain/entities/scan_page.dart';

/// Creating, editing and storing PDF documents.
abstract interface class PdfRepository {
  /// Builds a PDF from scanned pages and stores it.
  Future<PdfDocumentModel> createFromScan({
    required List<ScanPage> pages,
    required String title,
    ScanQuality quality,
    CompressionLevel compression,
    PdfExportOptions options,
    StorageFolder? folder,
  });

  /// Builds the same bytes but stores nothing — for the pre-save preview.
  Future<Uint8List> renderPreview({
    required List<ScanPage> pages,
    required String title,
    ScanQuality quality,
    CompressionLevel compression,
    PdfExportOptions options,
  });

  /// Approximate finished size, for the quality picker.
  Future<int> estimateSize({
    required List<ScanPage> pages,
    required ScanQuality quality,
    required CompressionLevel compression,
  });

  /// Concatenates documents into a new one.
  Future<PdfDocumentModel> merge({
    required List<PdfDocumentModel> documents,
    required String title,
    StorageFolder? folder,
  });

  /// Writes selected pages (1-based) to a new document.
  Future<PdfDocumentModel> extractPages({
    required PdfDocumentModel document,
    required List<int> pageNumbers,
    required String title,
    StorageFolder? folder,
  });

  /// Rewrites a document with its pages in the given order.
  ///
  /// Omitting a page deletes it and repeating one duplicates it, so this
  /// single call covers reorder, delete and duplicate. Overwrites in place.
  Future<PdfDocumentModel> reorderPages({
    required PdfDocumentModel document,
    required List<int> pageNumbers,
  });

  Future<int> pageCountOf(PdfDocumentModel document);

  Future<Uint8List> bytesOf(PdfDocumentModel document);

  Future<PdfDocumentModel> rename(PdfDocumentModel document, String newTitle);

  Future<void> delete(PdfDocumentModel document);
}
