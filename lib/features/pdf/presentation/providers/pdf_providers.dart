import 'dart:async';
import 'dart:typed_data';

import 'package:drivescan/core/errors/failure.dart';
import 'package:drivescan/core/exceptions/app_exception.dart';
import 'package:drivescan/core/storage/local_storage_provider.dart';
import 'package:drivescan/core/storage/storage_provider.dart';
import 'package:drivescan/core/utils/app_logger.dart';
import 'package:drivescan/features/pdf/data/repository/pdf_repository_impl.dart';
import 'package:drivescan/features/pdf/domain/entities/pdf_document_model.dart';
import 'package:drivescan/features/pdf/domain/entities/pdf_overlay.dart';
import 'package:drivescan/features/pdf/domain/entities/pdf_quality.dart';
import 'package:drivescan/features/pdf/domain/repository/pdf_repository.dart';
import 'package:drivescan/features/pdf/services/pdf_page_ops_service.dart';
import 'package:drivescan/features/pdf/services/pdf_service.dart';
import 'package:drivescan/features/scanner/domain/entities/scan_page.dart';
import 'package:drivescan/features/scanner/presentation/providers/scanner_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

final Provider<PdfRepository> pdfRepositoryProvider = Provider<PdfRepository>(
  (Ref ref) => PdfRepositoryImpl(
    pdfService: ref.watch(pdfServiceProvider),
    pageOps: ref.watch(pdfPageOpsServiceProvider),
    storage: ref.watch(activeStorageProvider),
  ),
);

/// Everything the export screen lets the user change.
class PdfExportSettings {
  const PdfExportSettings({
    this.title = '',
    this.quality = ScanQuality.medium,
    this.compression = CompressionLevel.balanced,
    this.watermark,
    this.signaturePng,
    this.signaturePlacement,
    this.folder = StorageFolder.root,
  });

  final String title;
  final ScanQuality quality;
  final CompressionLevel compression;
  final WatermarkSettings? watermark;
  final List<int>? signaturePng;
  final SignaturePlacement? signaturePlacement;

  /// Where the PDF is saved — and, since uploads keep the folder, where it
  /// lands in Google Drive. Root means "not in a folder".
  final StorageFolder folder;

  PdfExportOptions get options => PdfExportOptions(
    watermark: watermark,
    signaturePng: signaturePng,
    signaturePlacement: signaturePlacement,
  );

  PdfExportSettings copyWith({
    String? title,
    ScanQuality? quality,
    CompressionLevel? compression,
    WatermarkSettings? watermark,
    bool clearWatermark = false,
    List<int>? signaturePng,
    SignaturePlacement? signaturePlacement,
    bool clearSignature = false,
    StorageFolder? folder,
  }) {
    return PdfExportSettings(
      title: title ?? this.title,
      quality: quality ?? this.quality,
      compression: compression ?? this.compression,
      watermark: clearWatermark ? null : (watermark ?? this.watermark),
      signaturePng: clearSignature ? null : (signaturePng ?? this.signaturePng),
      signaturePlacement: clearSignature
          ? null
          : (signaturePlacement ?? this.signaturePlacement),
      folder: folder ?? this.folder,
    );
  }
}

/// Drives the export screen.
class PdfExportController extends Notifier<PdfExportSettings> {
  @override
  PdfExportSettings build() => _fresh();

  PdfExportSettings _fresh() => PdfExportSettings(
    title: suggestDocumentName(DateTime.now()),
    folder: ref.read(scanTargetFolderProvider),
  );

  void setFolder(StorageFolder folder) =>
      state = state.copyWith(folder: folder);

  void setTitle(String title) => state = state.copyWith(title: title);

  void setQuality(ScanQuality quality) =>
      state = state.copyWith(quality: quality);

  void setCompression(CompressionLevel compression) =>
      state = state.copyWith(compression: compression);

  /// Sets quality and compression together from one of the three choices
  /// the save screen offers.
  void setPreset(SavePreset preset) => state = state.copyWith(
    quality: preset.quality,
    compression: preset.compression,
  );

  void setWatermark(WatermarkSettings? watermark) => state = watermark == null
      ? state.copyWith(clearWatermark: true)
      : state.copyWith(watermark: watermark);

  void setSignature({
    required List<int>? png,
    required SignaturePlacement? placement,
  }) => png == null
      ? state = state.copyWith(clearSignature: true)
      : state = state.copyWith(
          signaturePng: png,
          signaturePlacement: placement,
        );

  /// Resets for a new document.
  void reset() => state = _fresh();
}

/// The folder a scan should be saved into, set by whoever starts the scan:
/// a folder's own screen presets that folder, Home presets none. The export
/// screen still lets the user change it.
class ScanTargetFolder extends Notifier<StorageFolder> {
  @override
  StorageFolder build() => StorageFolder.root;

  void set(StorageFolder folder) => state = folder;
}

final NotifierProvider<ScanTargetFolder, StorageFolder>
scanTargetFolderProvider = NotifierProvider<ScanTargetFolder, StorageFolder>(
  ScanTargetFolder.new,
);

final NotifierProvider<PdfExportController, PdfExportSettings>
pdfExportProvider = NotifierProvider<PdfExportController, PdfExportSettings>(
  PdfExportController.new,
);

/// Estimated output size for the current pages and settings.
///
/// Keyed on quality and compression only — retitling a document must not throw
/// away a measurement that took a second to produce.
typedef EstimateKey = ({ScanQuality quality, CompressionLevel compression});

final estimatedSizeProvider = FutureProvider.family<int, EstimateKey>((
  Ref ref,
  EstimateKey key,
) async {
  final List<ScanPage> pages = ref.watch(scanPagesProvider);
  if (pages.isEmpty) {
    return 0;
  }

  // Never compete with a real export. Each estimate decodes and re-encodes
  // full-size pages in its own isolate; running three of them (one per
  // quality tile) alongside the export's isolate roughly doubles peak memory
  // at exactly the moment it is highest. While exporting, the tiles just
  // show their spinner; when the export ends this rebuilds on its own.
  final bool exporting = ref.watch(
    pdfExportRunnerProvider.select((ExportState s) => s is ExportInProgress),
  );
  if (exporting) {
    return Completer<int>().future;
  }

  // Debounce. Flicking through compression levels rebuilds every tile's key,
  // and an isolate cannot be cancelled once started — without this pause
  // each tap would queue three full-page renders that are obsolete before
  // they finish. If the key changes (or the screen closes) during the pause,
  // this instance is disposed and never starts its isolate.
  // (Watched before the await: dependencies must be registered synchronously.)
  final PdfRepository repository = ref.watch(pdfRepositoryProvider);
  bool disposed = false;
  ref.onDispose(() => disposed = true);
  await Future<void>.delayed(const Duration(milliseconds: 400));
  if (disposed) {
    return 0;
  }

  return repository.estimateSize(
    pages: pages,
    quality: key.quality,
    compression: key.compression,
  );
}, isAutoDispose: true);

/// The result of an export.
sealed class ExportState {
  const ExportState();
}

class ExportIdle extends ExportState {
  const ExportIdle();
}

class ExportInProgress extends ExportState {
  const ExportInProgress();
}

class ExportSucceeded extends ExportState {
  const ExportSucceeded(this.document);

  final PdfDocumentModel document;
}

class ExportFailed extends ExportState {
  const ExportFailed(this.failure);

  final Failure failure;
}

/// Runs the export and holds its outcome.
class PdfExportRunner extends Notifier<ExportState> {
  @override
  ExportState build() => const ExportIdle();

  Future<PdfDocumentModel?> export() async {
    if (state is ExportInProgress) {
      return null;
    }

    final List<ScanPage> pages = ref.read(scanPagesProvider);
    if (pages.isEmpty) {
      state = const ExportFailed(
        UnexpectedFailure(message: 'There are no pages to save.'),
      );
      return null;
    }

    // Checked here, before any work, so the message is specific. The writer
    // enforces the same cap as a backstop, but by then the failure would be
    // mapped to generic "couldn't process that image" copy.
    if (pages.length > PdfService.maxPdfPages) {
      state = const ExportFailed(tooManyPagesFailure);
      return null;
    }

    final PdfExportSettings settings = ref.read(pdfExportProvider);

    // A watermark the built-in fonts cannot draw would be filtered to
    // nothing (or to a fragment) in the writer, saving a document that looks
    // unmarked while the user believes it says CONFIDENTIAL. Refuse instead;
    // the text field already shows the same error inline.
    final String? watermarkProblem = watermarkError(settings.watermark);
    if (watermarkProblem != null) {
      state = ExportFailed(UnexpectedFailure(message: watermarkProblem));
      return null;
    }

    state = const ExportInProgress();

    try {
      final PdfDocumentModel document = await ref
          .read(pdfRepositoryProvider)
          .createFromScan(
            pages: pages,
            title: settings.title.trim().isEmpty
                ? suggestDocumentName(DateTime.now())
                : settings.title.trim(),
            quality: settings.quality,
            compression: settings.compression,
            options: settings.options,
            folder: settings.folder,
          );

      AppLogger.i(
        'Exported ${document.name} '
        '(${document.metadata.pageCount} pages, ${document.displaySize})',
      );
      state = ExportSucceeded(document);
      return document;
    } on Object catch (error, stackTrace) {
      final Failure failure = switch (error) {
        ImageProcessingException(code: PdfService.tooManyPagesCode) =>
          tooManyPagesFailure,
        _ => mapExceptionToFailure(error),
      };
      AppLogger.e('Export failed: ${failure.debugDetail}', error, stackTrace);
      state = ExportFailed(failure);
      return null;
    }
  }

  void reset() => state = const ExportIdle();
}

final NotifierProvider<PdfExportRunner, ExportState> pdfExportRunnerProvider =
    NotifierProvider<PdfExportRunner, ExportState>(PdfExportRunner.new);

/// Shown when a scan exceeds [PdfService.maxPdfPages].
const Failure tooManyPagesFailure = ImageProcessingFailure(
  message:
      'That is too many pages for one PDF (the limit is '
      '${PdfService.maxPdfPages}). Remove some pages, or save them as two '
      'documents.',
  debugDetail: PdfService.tooManyPagesCode,
);

/// Why [watermark] cannot be exported, or null if it can.
///
/// Shared by the export screen (inline field error) and the runner (hard
/// stop), so the rule and its wording live in one place.
String? watermarkError(WatermarkSettings? watermark) {
  if (watermark == null || watermark.isEmpty) {
    return null;
  }
  if (!watermark.isRenderable) {
    return 'The watermark can only use Latin characters. Remove the other '
        'characters, or turn the watermark off.';
  }
  return null;
}

/// Bytes of a stored document, for the viewer.
final documentBytesProvider =
    FutureProvider.family<Uint8List, PdfDocumentModel>(
      (Ref ref, PdfDocumentModel document) =>
          ref.watch(pdfRepositoryProvider).bytesOf(document),
      isAutoDispose: true,
    );

/// A filename the user will usually accept unchanged.
///
/// `Scan 2026-07-27 14.32` sorts chronologically in any file listing, is
/// unambiguous across locales, and contains no character that needs escaping.
/// A localised or 12-hour format would break at least one of those.
String suggestDocumentName(DateTime timestamp) =>
    'Scan ${DateFormat('yyyy-MM-dd HH.mm').format(timestamp)}';
