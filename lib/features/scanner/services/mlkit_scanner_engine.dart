import 'dart:io';

import 'package:drivescan/core/exceptions/app_exception.dart';
import 'package:drivescan/core/utils/app_logger.dart';
import 'package:drivescan/features/scanner/services/scanner_engine.dart';
import 'package:flutter/services.dart';
import 'package:google_mlkit_document_scanner/google_mlkit_document_scanner.dart';

/// Android engine backed by Google's ML Kit Document Scanner.
///
/// This engine presents Google's own full-screen activity. We do not get
/// preview frames, edge callbacks, or control of the shutter — the entire
/// capture experience belongs to Play services, and what comes back is a list
/// of finished, perspective-corrected image files.
///
/// That is a deliberate trade. Google's detector is trained on a corpus no
/// small team can match and ships behind Play services, so it improves without
/// an app update and costs almost nothing in binary size. What it costs is
/// customisation: the toggles and overlays in a hand-built camera UI simply do
/// not exist here.
///
/// Android-only. The plugin's iOS class answers every method with
/// `FlutterMethodNotImplemented`, so [isAvailable] refuses non-Android
/// platforms outright rather than letting a `MissingPluginException` surface
/// as a mystery failure at the moment the user taps Scan.
class MlKitScannerEngine implements ScannerEngine {
  MlKitScannerEngine();

  DocumentScanner? _scanner;

  @override
  ScannerEngineKind get kind => ScannerEngineKind.mlKit;

  @override
  ScannerFlow get flow => ScannerFlow.native;

  @override
  ScannerCapabilities get capabilities => const ScannerCapabilities(
    autoCapture: true,
    liveEdgeDetection: true,
    automaticPerspectiveCorrection: true,
    manualCrop: true, // Inside Google's UI, not ours.
    galleryImport: true,
    // Google's activity has its own flash control; we cannot drive it.
    flashControl: false,
    cameraSwitch: false,
    multiPageInSingleFlow: true,
  );

  @override
  Future<bool> isAvailable() async {
    if (!Platform.isAndroid) {
      return false;
    }
    // Play services can be absent, disabled, or too old on a device that is
    // otherwise fine — de-Googled ROMs and some enterprise images. There is no
    // capability query on the plugin, so availability is only truly known when
    // the flow is invoked; `capture` maps that failure to a clean exception.
    return true;
  }

  @override
  Future<List<String>> capture({
    required int pageLimit,
    required bool allowGalleryImport,
  }) async {
    final DocumentScanner scanner = _scanner = DocumentScanner(
      options: DocumentScannerOptions(
        pageLimit: pageLimit,
        isGalleryImport: allowGalleryImport,
      ),
    );

    try {
      final DocumentScanningResult result = await scanner.scanDocument();
      final List<String> images = result.images ?? const <String>[];

      AppLogger.i('ML Kit returned ${images.length} page(s)');
      return images;
    } on PlatformException catch (error, stackTrace) {
      // The user backing out of Google's activity arrives here rather than as
      // a normal return. Treat it as an empty result, not an error — a banner
      // saying "scan failed" because someone pressed Back is a bug.
      if (_isCancellation(error)) {
        AppLogger.d('ML Kit scan cancelled by user');
        return const <String>[];
      }

      throw ScannerEngineException(
        error.message ?? 'ML Kit document scanner failed',
        code: error.code,
        cause: error,
        stackTrace: stackTrace,
      );
    } on MissingPluginException catch (error, stackTrace) {
      throw ScannerEngineException(
        'ML Kit document scanner is not available on this platform',
        code: 'missing_plugin',
        cause: error,
        stackTrace: stackTrace,
      );
    } finally {
      await dispose();
    }
  }

  bool _isCancellation(PlatformException error) {
    final String code = error.code.toLowerCase();
    final String message = (error.message ?? '').toLowerCase();
    return code.contains('cancel') ||
        message.contains('cancel') ||
        // Android delivers RESULT_CANCELED as an activity result code.
        message.contains('resultcode: 0');
  }

  @override
  Future<void> dispose() async {
    final DocumentScanner? scanner = _scanner;
    _scanner = null;
    if (scanner == null) {
      return;
    }
    try {
      await scanner.close();
    } on Object catch (error, stackTrace) {
      AppLogger.w('Closing ML Kit scanner failed', error, stackTrace);
    }
  }
}
