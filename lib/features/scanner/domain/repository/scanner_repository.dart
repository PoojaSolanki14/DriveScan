import 'package:drivescan/features/scanner/domain/entities/crop_points.dart';
import 'package:drivescan/features/scanner/domain/entities/scan_page.dart';
import 'package:drivescan/features/scanner/domain/entities/scanner_session.dart';

/// Page acquisition and file lifecycle for a scan session.
///
/// Every method that produces a [ScanPage] is responsible for placing its
/// files inside the session directory. Nothing may reference a path outside it
/// — the camera plugin, ML Kit and the photo picker all write to locations the
/// OS is free to reclaim, so a page pointing at one of those would render as a
/// grey box some minutes later.
abstract interface class ScannerRepository {
  /// Creates a session and its scratch directory.
  Future<ScannerSession> startSession();

  /// Runs the active engine's own UI, if it has one.
  ///
  /// Returns an empty list when the user backs out. Throws
  /// [ScannerEngineException] when the engine cannot run at all.
  Future<List<ScanPage>> captureWithNativeFlow({
    required ScannerSession session,
    required int pageLimit,
    required bool allowGalleryImport,
  });

  /// Adopts an image produced by the in-app camera, copying it into the
  /// session directory.
  Future<ScanPage> addCapture({
    required ScannerSession session,
    required String temporaryImagePath,
  });

  /// Imports images from the photo library.
  ///
  /// HEIC is transcoded on the way in — leaving it as-is would work on iOS and
  /// fail everywhere else.
  Future<List<ScanPage>> importFromGallery({required ScannerSession session});

  /// Applies a crop quad and writes the perspective-corrected result.
  ///
  /// A full-frame or invalid quad clears any existing crop rather than writing
  /// an identity-warped copy.
  Future<ScanPage> applyCrop({
    required ScanPage page,
    required CropPoints points,
  });

  /// Copies a page's files and returns the copy with a fresh id.
  Future<ScanPage> duplicatePage({
    required ScannerSession session,
    required ScanPage page,
  });

  /// Deletes the files belonging to one page.
  Future<void> deletePage(ScanPage page);

  /// Deletes the session directory and everything in it.
  Future<void> discardSession(ScannerSession session);
}
