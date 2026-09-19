import 'package:drivescan/features/scanner/services/scanner_engine.dart';

/// The fallback engine, used on iOS and anywhere ML Kit cannot run.
///
/// It has no native UI of its own. [flow] is [ScannerFlow.inApp], which tells
/// the caller to drive our own `CameraScreen` and `CropScreen` instead of
/// invoking [capture].
///
/// The honest capability gap versus ML Kit is live automatic detection. Real
/// document-boundary detection on a preview stream needs a contour pipeline
/// (OpenCV or an equivalent), which would add tens of megabytes per ABI and a
/// meaningful maintenance burden. Rather than ship a weak imitation that
/// mis-detects and erodes trust in auto-capture, this engine declares
/// [autoCapture] and [liveEdgeDetection] false and leans on a good manual crop
/// with a proper perspective warp — a capability ML Kit users get too.
///
/// If live detection is added later, only this class and the camera screen's
/// overlay change; nothing above the engine interface knows the difference.
class CameraScannerEngine implements ScannerEngine {
  const CameraScannerEngine();

  @override
  ScannerEngineKind get kind => ScannerEngineKind.camera;

  @override
  ScannerFlow get flow => ScannerFlow.inApp;

  @override
  ScannerCapabilities get capabilities => const ScannerCapabilities(
    autoCapture: false,
    liveEdgeDetection: false,
    automaticPerspectiveCorrection: false,
    manualCrop: true,
    galleryImport: true,
    flashControl: true,
    cameraSwitch: true,
    // One capture per trip through the camera screen; the session accumulates
    // them.
    multiPageInSingleFlow: false,
  );

  @override
  Future<bool> isAvailable() async => true;

  @override
  Future<List<String>> capture({
    required int pageLimit,
    required bool allowGalleryImport,
  }) {
    throw UnsupportedError(
      'CameraScannerEngine has no native flow. Check ScannerEngine.flow and '
      'drive the in-app camera screens instead.',
    );
  }

  @override
  Future<void> dispose() async {}
}
