import 'package:drivescan/features/scanner/domain/entities/crop_points.dart';
import 'package:drivescan/features/scanner/domain/entities/scan_filter.dart';
import 'package:freezed_annotation/freezed_annotation.dart';

part 'scan_page.freezed.dart';
part 'scan_page.g.dart';

/// Where a page came from. Kept for diagnostics and because gallery imports
/// skip the crop step that camera captures go through.
enum PageSource { camera, mlKit, gallery }

/// One page of a scan session.
///
/// The model is *non-destructive*: [sourcePath] always points at the pixels as
/// captured, and [filter] / [rotationQuarterTurns] / [cropPoints] are
/// instructions applied on top. Only [croppedPath] is a real derived file,
/// because a perspective warp is too expensive to redo on every rebuild.
/// Everything else is recomputed into a disk-backed render cache on demand.
///
/// The payoff is that undo is free, filter switching never touches the
/// original, and Phase 3 can render the PDF at full resolution from
/// [sourcePath] regardless of what the on-screen preview was sized to.
@freezed
abstract class ScanPage with _$ScanPage {
  const factory ScanPage({
    required String id,

    /// The capture or import, never modified.
    required String sourcePath,

    required DateTime capturedAt,

    /// Perspective-corrected result, when a crop has been applied.
    ///
    /// `null` means "no warp needed" — either the user kept the full frame, or
    /// the engine (ML Kit) already returned a corrected image.
    String? croppedPath,

    @Default(ScanFilter.original) ScanFilter filter,

    /// Clockwise quarter turns, `0..3`. Applied after crop, before filter.
    @Default(0) int rotationQuarterTurns,

    /// The quad used to produce [croppedPath]. Retained so the crop screen can
    /// reopen with the user's previous handles rather than resetting.
    CropPoints? cropPoints,

    @Default(PageSource.camera) PageSource source,
  }) = _ScanPage;

  const ScanPage._();

  factory ScanPage.fromJson(Map<String, dynamic> json) =>
      _$ScanPageFromJson(json);

  /// The file that rendering should start from: the warped image if there is
  /// one, otherwise the original.
  String get renderSourcePath => croppedPath ?? sourcePath;

  /// Whether a perspective correction has been applied.
  bool get isCropped => croppedPath != null;

  /// Identifies a unique visual result, so the render cache can key on it.
  ///
  /// Any change to crop, rotation or filter changes this string and therefore
  /// invalidates the cached render without an explicit eviction call.
  ///
  /// The crop component is the *identity* of the warped file, not merely
  /// whether one exists. An earlier version encoded only `c`/`o`, so cropping
  /// a page a second time produced the same signature as the first crop: the
  /// render service found the old file on disk and served it, and even had it
  /// re-rendered, `FileImage` caches decoded bitmaps by path and would have
  /// kept painting the first crop. Every crop is written to a freshly stamped
  /// file (see `ScannerSessionService.writeDerivedFile`), so folding that
  /// file's name in guarantees a new crop means a new render path.
  String get renderSignature =>
      '$id-$_cropToken-$rotationQuarterTurns-${filter.name}';

  /// `o` for "original", otherwise a filename-safe token naming the warped
  /// file.
  ///
  /// The page id is stripped from the file's base name because it is already
  /// the signature's prefix — keeping it would double the length of every
  /// cache filename for no extra uniqueness. Anything outside `[A-Za-z0-9_]`
  /// is replaced so the token can never introduce a path separator or the `-`
  /// that separates signature fields (and that `evictPage` matches on).
  String get _cropToken {
    final String? path = croppedPath;
    if (path == null) {
      return 'o';
    }
    String name = path.split(RegExp(r'[\\/]')).last;
    final int dot = name.lastIndexOf('.');
    if (dot > 0) {
      name = name.substring(0, dot);
    }
    if (name.startsWith('${id}_')) {
      name = name.substring(id.length + 1);
    }
    return 'c${name.replaceAll(RegExp('[^A-Za-z0-9_]'), '_')}';
  }

  /// Adds quarter turns, wrapping. Accepts negatives for anticlockwise.
  ScanPage rotatedBy(int quarterTurns) => copyWith(
    rotationQuarterTurns: (rotationQuarterTurns + quarterTurns) % 4,
  );
}
