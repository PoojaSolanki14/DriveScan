import 'package:drivescan/core/storage/storage_provider.dart';
import 'package:drivescan/features/pdf/domain/entities/pdf_quality.dart';
import 'package:freezed_annotation/freezed_annotation.dart';

part 'pdf_document_model.freezed.dart';
part 'pdf_document_model.g.dart';

/// How a document came to exist. Kept because it changes what the app can
/// offer: a scan can be re-exported at a different quality from its source
/// pages, while an imported or merged PDF cannot.
enum PdfSource { scan, imported, merged, split }

/// Descriptive information about a generated PDF.
///
/// Separate from [PdfDocumentModel] because these fields are written *into*
/// the PDF's own Info dictionary as well as stored alongside it — they are the
/// document's self-description, not the app's bookkeeping.
@freezed
abstract class PdfMetadata with _$PdfMetadata {
  const factory PdfMetadata({
    required String title,
    required DateTime createdAt,
    required DateTime modifiedAt,
    required int pageCount,
    required int fileSizeBytes,
    @Default(PdfSource.scan) PdfSource source,

    /// Schema version for this record, so a future release can migrate stored
    /// metadata rather than discarding documents it does not recognise.
    @Default(1) int version,

    String? author,
    String? subject,
    @Default(<String>[]) List<String> keywords,
  }) = _PdfMetadata;

  const PdfMetadata._();

  factory PdfMetadata.fromJson(Map<String, dynamic> json) =>
      _$PdfMetadataFromJson(json);

  /// Human-readable size, e.g. `1.4 MB`.
  String get displaySize => formatBytes(fileSizeBytes);
}

/// A PDF the app has produced or imported.
@freezed
abstract class PdfDocumentModel with _$PdfDocumentModel {
  const factory PdfDocumentModel({
    required String id,
    required PdfMetadata metadata,

    /// Where the bytes live. Holding the handle rather than a path is what
    /// lets a Drive-backed document behave identically to a local one.
    required StoredFile file,

    /// The settings used to produce it, so "export again, smaller" does not
    /// require the user to re-pick everything.
    @Default(ScanQuality.medium) ScanQuality quality,
    @Default(CompressionLevel.balanced) CompressionLevel compression,

    @Default(false) bool hasWatermark,
    @Default(false) bool hasSignature,
  }) = _PdfDocumentModel;

  const PdfDocumentModel._();

  factory PdfDocumentModel.fromJson(Map<String, dynamic> json) =>
      _$PdfDocumentModelFromJson(json);

  String get name => metadata.title;

  String get displaySize => metadata.displaySize;
}

/// Formats a byte count for display.
///
/// Uses binary units with decimal-style labels (KB = 1024 bytes), matching
/// what Android and Windows show, so the number here agrees with the number in
/// the system file manager.
String formatBytes(int bytes, {int decimals = 1}) {
  if (bytes < 1024) {
    return '$bytes B';
  }
  const List<String> units = <String>['KB', 'MB', 'GB', 'TB'];
  double value = bytes / 1024;
  int unitIndex = 0;

  while (value >= 1024 && unitIndex < units.length - 1) {
    value /= 1024;
    unitIndex++;
  }

  // Whole numbers read better without a trailing .0, and sizes above 100 do
  // not benefit from a decimal at all.
  final int places = value >= 100 ? 0 : decimals;
  return '${value.toStringAsFixed(places)} ${units[unitIndex]}';
}
