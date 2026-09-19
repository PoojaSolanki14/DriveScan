import 'dart:convert';

import 'package:freezed_annotation/freezed_annotation.dart';

part 'pdf_overlay.freezed.dart';
part 'pdf_overlay.g.dart';

/// Where a watermark sits on the page.
enum WatermarkPosition { diagonal, centre, topLeft, bottomRight, footer }

/// A text watermark stamped onto every page at export.
///
/// Baked in at generation rather than added as a PDF annotation: an annotation
/// can be deleted in any reader with two clicks, which defeats the purpose of
/// marking a document CONFIDENTIAL.
@freezed
abstract class WatermarkSettings with _$WatermarkSettings {
  const factory WatermarkSettings({
    required String text,

    /// 0–1. The default sits high enough to be unmistakable and low enough to
    /// leave the document readable underneath.
    @Default(0.18) double opacity,

    /// Degrees, anticlockwise. Ignored for [WatermarkPosition.footer].
    @Default(45.0) double rotationDegrees,

    /// Font size in points at A4. Scaled proportionally on other page sizes so
    /// a watermark looks the same relative to the page.
    @Default(56.0) double fontSize,

    /// Packed ARGB. Stored as an int so the model stays JSON-serialisable and
    /// free of any Flutter import.
    @Default(0xFF9E9E9E) int colorValue,

    @Default(WatermarkPosition.diagonal) WatermarkPosition position,
  }) = _WatermarkSettings;

  const WatermarkSettings._();

  factory WatermarkSettings.fromJson(Map<String, dynamic> json) =>
      _$WatermarkSettingsFromJson(json);

  /// Ready-made phrases offered in the UI.
  static const List<String> presets = <String>[
    'CONFIDENTIAL',
    'Scanned with DriveScan',
    'Personal Copy',
    'DRAFT',
    'COPY',
  ];

  bool get isEmpty => text.trim().isEmpty;

  /// Whether the built-in PDF fonts can actually render this text.
  ///
  /// The standard 14 PDF fonts are Latin-1 only, so Devanagari, CJK, Arabic
  /// and even a curly apostrophe come out as garbage rather than failing
  /// loudly. Embedding a Unicode TTF would fix it, but a font with real
  /// Devanagari or CJK coverage is several megabytes and would have to ship in
  /// the APK, since Phase 3 must work entirely offline.
  ///
  /// So the limitation is surfaced in the UI instead of being papered over —
  /// a watermark that silently renders as boxes is worse than one the user was
  /// told to rewrite.
  bool get isRenderable =>
      text.runes.every((int rune) => rune <= 0xFF);

  /// The renderable subset, used as a last line of defence in the writer.
  String get renderableText =>
      String.fromCharCodes(text.runes.where((int rune) => rune <= 0xFF));

  double get red => ((colorValue >> 16) & 0xFF) / 255;
  double get green => ((colorValue >> 8) & 0xFF) / 255;
  double get blue => (colorValue & 0xFF) / 255;
}

/// A drawn signature placed on one page.
///
/// "Digital signature" here means a handwritten mark composited onto the page —
/// not a PKI signature. That distinction matters: this carries no
/// cryptographic assurance of authorship and does not make the document
/// tamper-evident. Real PDF signing needs a certificate and an implemented
/// `PdfSignatureBase`, which the `pdf` package leaves abstract.
@freezed
abstract class SignaturePlacement with _$SignaturePlacement {
  const factory SignaturePlacement({
    /// Index of the page it belongs to, zero-based.
    required int pageIndex,

    /// Position and size in unit page space (0–1), so the placement survives
    /// a change of export quality or page dimensions.
    required double x,
    required double y,
    required double width,
    required double height,
  }) = _SignaturePlacement;

  const SignaturePlacement._();

  factory SignaturePlacement.fromJson(Map<String, dynamic> json) =>
      _$SignaturePlacementFromJson(json);

  /// A sensible default: lower-right, about a third of the page wide, which is
  /// where a signature block sits on most forms.
  static const SignaturePlacement defaultPlacement = SignaturePlacement(
    pageIndex: 0,
    x: 0.58,
    y: 0.78,
    width: 0.34,
    height: 0.12,
  );

  SignaturePlacement clampedToPage() => SignaturePlacement(
    pageIndex: pageIndex,
    width: width.clamp(0.08, 1.0),
    height: height.clamp(0.04, 1.0),
    x: x.clamp(0.0, 1.0 - width.clamp(0.08, 1.0)),
    y: y.clamp(0.0, 1.0 - height.clamp(0.04, 1.0)),
  );
}

/// Everything optional that gets stamped onto a document at export.
@freezed
abstract class PdfExportOptions with _$PdfExportOptions {
  const factory PdfExportOptions({
    WatermarkSettings? watermark,

    /// PNG bytes of the drawn signature, base64 in JSON.
    @Uint8ListConverter() List<int>? signaturePng,

    SignaturePlacement? signaturePlacement,
  }) = _PdfExportOptions;

  const PdfExportOptions._();

  factory PdfExportOptions.fromJson(Map<String, dynamic> json) =>
      _$PdfExportOptionsFromJson(json);

  /// Whether anything will actually be stamped.
  ///
  /// Judged on the *renderable* text, not the raw text: a watermark typed
  /// entirely in Devanagari or CJK is filtered to nothing by the writer, and
  /// recording `hasWatermark: true` for a document with no visible mark would
  /// make the saved metadata lie. The export runner rejects such text before
  /// it gets here; this keeps the flag honest for any other caller.
  bool get hasWatermark =>
      watermark != null && watermark!.renderableText.trim().isNotEmpty;

  bool get hasSignature =>
      signaturePng != null &&
      signaturePng!.isNotEmpty &&
      signaturePlacement != null;
}

/// Stores signature bytes in JSON as base64.
///
/// Earlier builds wrote a comma-separated list of decimal bytes instead —
/// roughly 3.5 characters per byte against base64's 1.33, which for a 3×
/// signature PNG meant hundreds of KB of draft JSON. Writing is base64 only
/// now, but reading still accepts the old form so a draft or document saved
/// by a previous version keeps its signature.
///
/// The two formats cannot be confused: base64 never contains a comma, and a
/// legacy value without one is a single byte — at most three digits, while
/// padded base64 is always a multiple of four characters.
class Uint8ListConverter implements JsonConverter<List<int>?, String?> {
  const Uint8ListConverter();

  @override
  List<int>? fromJson(String? json) => json == null ? null : _decode(json);

  @override
  String? toJson(List<int>? object) =>
      object == null ? null : base64Encode(object);

  static final RegExp _legacyPattern = RegExp(r'^\d{1,3}(,\d{1,3})*$');

  static List<int> _decode(String value) {
    if (value.isEmpty) {
      return <int>[];
    }
    if (value.contains(',') ||
        (value.length < 4 && _legacyPattern.hasMatch(value))) {
      return _decodeLegacy(value);
    }
    return base64Decode(value);
  }

  static List<int> _decodeLegacy(String value) => value
      .split(',')
      .where((String s) => s.isNotEmpty)
      .map(int.parse)
      .toList();
}
