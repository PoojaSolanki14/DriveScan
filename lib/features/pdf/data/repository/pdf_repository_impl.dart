import 'dart:typed_data';

import 'package:drivescan/core/storage/storage_provider.dart';
import 'package:drivescan/features/pdf/domain/entities/pdf_document_model.dart';
import 'package:drivescan/features/pdf/domain/entities/pdf_overlay.dart';
import 'package:drivescan/features/pdf/domain/entities/pdf_quality.dart';
import 'package:drivescan/features/pdf/domain/repository/pdf_repository.dart';
import 'package:drivescan/features/pdf/services/pdf_page_ops_service.dart';
import 'package:drivescan/features/pdf/services/pdf_service.dart';
import 'package:drivescan/features/scanner/domain/entities/scan_page.dart';
import 'package:uuid/uuid.dart';

/// Turns scan pages into stored PDFs, and edits stored PDFs.
///
/// Everything that touches bytes goes through [StorageProvider], never
/// `dart:io` directly — that is the whole point of the abstraction, and it is
/// why Phase 4 can add Drive without editing this class.
class PdfRepositoryImpl implements PdfRepository {
  PdfRepositoryImpl({
    required PdfService pdfService,
    required this._pageOps,
    required this._storage,
    Uuid? uuid,
  }) : _pdf = pdfService,
       _uuid = uuid ?? const Uuid();

  final PdfService _pdf;
  final PdfPageOpsService _pageOps;
  final StorageProvider _storage;
  final Uuid _uuid;

  @override
  Future<PdfDocumentModel> createFromScan({
    required List<ScanPage> pages,
    required String title,
    ScanQuality quality = ScanQuality.medium,
    CompressionLevel compression = CompressionLevel.balanced,
    PdfExportOptions options = const PdfExportOptions(),
    StorageFolder? folder,
  }) async {
    final DateTime now = DateTime.now();

    final Uint8List bytes = await _pdf.build(
      _requestFor(
        pages: pages,
        title: title,
        quality: quality,
        compression: compression,
        options: options,
      ),
    );

    final StoredFile file = await _storage.write(
      fileName: '$title.pdf',
      bytes: bytes,
      folder: folder ?? StorageFolder.forDate(now),
    );

    return PdfDocumentModel(
      id: _uuid.v4(),
      file: file,
      quality: quality,
      compression: compression,
      hasWatermark: options.hasWatermark,
      hasSignature: options.hasSignature,
      metadata: PdfMetadata(
        title: title,
        createdAt: now,
        modifiedAt: now,
        pageCount: pages.length,
        fileSizeBytes: bytes.length,
      ),
    );
  }

  @override
  Future<Uint8List> renderPreview({
    required List<ScanPage> pages,
    required String title,
    ScanQuality quality = ScanQuality.medium,
    CompressionLevel compression = CompressionLevel.balanced,
    PdfExportOptions options = const PdfExportOptions(),
  }) {
    return _pdf.build(
      _requestFor(
        pages: pages,
        title: title,
        quality: quality,
        compression: compression,
        options: options,
      ),
    );
  }

  @override
  Future<int> estimateSize({
    required List<ScanPage> pages,
    required ScanQuality quality,
    required CompressionLevel compression,
  }) {
    return _pdf.estimateSize(
      pages: pages.map(_toPageInput).toList(),
      quality: quality,
      compression: compression,
    );
  }

  @override
  Future<PdfDocumentModel> merge({
    required List<PdfDocumentModel> documents,
    required String title,
    StorageFolder? folder,
  }) async {
    final List<Uint8List> sources = <Uint8List>[
      for (final PdfDocumentModel document in documents)
        await _storage.read(document.file),
    ];

    final Uint8List merged = await _pageOps.merge(sources);
    final DateTime now = DateTime.now();

    final StoredFile file = await _storage.write(
      fileName: '$title.pdf',
      bytes: merged,
      folder: folder ?? StorageFolder.forDate(now),
    );

    return PdfDocumentModel(
      id: _uuid.v4(),
      file: file,
      metadata: PdfMetadata(
        title: title,
        createdAt: now,
        modifiedAt: now,
        pageCount: await _pageOps.pageCount(merged),
        fileSizeBytes: merged.length,
        source: PdfSource.merged,
      ),
    );
  }

  @override
  Future<PdfDocumentModel> extractPages({
    required PdfDocumentModel document,
    required List<int> pageNumbers,
    required String title,
    StorageFolder? folder,
  }) async {
    final Uint8List source = await _storage.read(document.file);
    final Uint8List extracted = await _pageOps.extractPages(
      document: source,
      pageNumbers: pageNumbers,
    );

    final DateTime now = DateTime.now();
    final StoredFile file = await _storage.write(
      fileName: '$title.pdf',
      bytes: extracted,
      folder: folder ?? document.file.folder,
    );

    return PdfDocumentModel(
      id: _uuid.v4(),
      file: file,
      metadata: PdfMetadata(
        title: title,
        createdAt: now,
        modifiedAt: now,
        pageCount: pageNumbers.length,
        fileSizeBytes: extracted.length,
        source: PdfSource.split,
      ),
    );
  }

  @override
  Future<PdfDocumentModel> reorderPages({
    required PdfDocumentModel document,
    required List<int> pageNumbers,
  }) async {
    // Snapshot first: everything below awaits, and a caller that passed a
    // list it keeps editing would otherwise change what gets written — or
    // make the page count recorded below disagree with the file.
    final List<int> pages = List<int>.unmodifiable(pageNumbers);
    final Uint8List source = await _storage.read(document.file);
    final Uint8List rebuilt = await _pageOps.extractPages(
      document: source,
      pageNumbers: pages,
    );

    // Overwrite in place: the user edited *this* document, and leaving a
    // second copy behind under a "(2)" suffix is not what "delete page" means.
    final StoredFile file = await _storage.write(
      fileName: document.file.name,
      bytes: rebuilt,
      folder: document.file.folder,
      mode: StorageWriteMode.overwrite,
    );

    return document.copyWith(
      file: file,
      metadata: document.metadata.copyWith(
        modifiedAt: DateTime.now(),
        pageCount: pages.length,
        fileSizeBytes: rebuilt.length,
      ),
    );
  }

  @override
  Future<int> pageCountOf(PdfDocumentModel document) async =>
      _pageOps.pageCount(await _storage.read(document.file));

  @override
  Future<Uint8List> bytesOf(PdfDocumentModel document) =>
      _storage.read(document.file);

  @override
  Future<PdfDocumentModel> rename(
    PdfDocumentModel document,
    String newTitle,
  ) async {
    final StoredFile renamed = await _storage.rename(
      document.file,
      '$newTitle.pdf',
    );
    return document.copyWith(
      file: renamed,
      metadata: document.metadata.copyWith(
        title: newTitle,
        modifiedAt: DateTime.now(),
      ),
    );
  }

  @override
  Future<void> delete(PdfDocumentModel document) =>
      _storage.delete(document.file);

  PdfBuildRequest _requestFor({
    required List<ScanPage> pages,
    required String title,
    required ScanQuality quality,
    required CompressionLevel compression,
    required PdfExportOptions options,
  }) {
    final WatermarkSettings? watermark = options.watermark;
    final SignaturePlacement? placement = options.signaturePlacement;

    return PdfBuildRequest(
      pages: pages.map(_toPageInput).toList(),
      title: title,
      longestEdge: quality.longestEdge,
      jpegQuality: compression.effectiveJpegQuality(quality),
      subject: 'Scanned with Drive Scan',
      watermarkText: options.hasWatermark ? watermark!.text : null,
      watermarkOpacity: watermark?.opacity ?? 0.18,
      watermarkRotation: watermark?.rotationDegrees ?? 45,
      watermarkFontSize: watermark?.fontSize ?? 56,
      watermarkRed: watermark?.red ?? 0.62,
      watermarkGreen: watermark?.green ?? 0.62,
      watermarkBlue: watermark?.blue ?? 0.62,
      watermarkPositionIndex: watermark?.position.index ?? 0,
      signaturePng: options.hasSignature ? options.signaturePng : null,
      signaturePageIndex: placement?.pageIndex,
      signatureX: placement?.x ?? 0,
      signatureY: placement?.y ?? 0,
      signatureWidth: placement?.width ?? 0,
      signatureHeight: placement?.height ?? 0,
    );
  }

  /// The scanner's page model maps onto the writer's input; the writer never
  /// sees a `ScanPage`.
  PdfPageInput _toPageInput(ScanPage page) => PdfPageInput(
    sourcePath: page.renderSourcePath,
    filterIndex: page.filter.index,
    rotationQuarterTurns: page.rotationQuarterTurns,
  );
}
