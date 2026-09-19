/// The abstraction that keeps the rest of the app independent of *how* pages
/// are captured.
///
/// Two implementations exist, and they differ in a way that cannot be hidden
/// behind a single `scan()` method, so the interface names the difference
/// instead of pretending it away:
///
///  * [MlKitScannerEngine] launches a self-contained Google activity that owns
///    the camera, edge detection, auto-capture and perspective correction, and
///    hands back finished image files. We never see a preview frame.
///  * [CameraScannerEngine] has no native UI at all. It needs our own camera
///    and crop screens to drive it.
///
/// A previous design had both behind `Future<List<String>> scan()`, with the
/// camera engine internally pushing routes. That put navigation inside a
/// service and made the camera flow untestable without a widget tree. The
/// [flow] discriminator moves that decision to the caller, where it belongs.
library;

/// Which implementation is in use. Surfaced in diagnostics and used by the UI
/// to explain capability differences to the user.
enum ScannerEngineKind {
  mlKit('Google ML Kit'),
  camera('Built-in camera');

  const ScannerEngineKind(this.label);

  final String label;
}

/// How pages are acquired from this engine.
enum ScannerFlow {
  /// The engine presents its own full-screen UI. Call [ScannerEngine.capture].
  native,

  /// The engine has no UI. The caller must drive our in-app camera screens and
  /// build pages itself.
  inApp,
}

/// What an engine can actually do.
///
/// The UI reads this rather than checking the platform, so a screen never has
/// to know which engine is behind it — it just hides the auto-capture toggle
/// when [autoCapture] is false.
class ScannerCapabilities {
  const ScannerCapabilities({
    required this.autoCapture,
    required this.liveEdgeDetection,
    required this.automaticPerspectiveCorrection,
    required this.manualCrop,
    required this.galleryImport,
    required this.flashControl,
    required this.cameraSwitch,
    required this.multiPageInSingleFlow,
  });

  /// Captures on its own once a document is detected and steady.
  final bool autoCapture;

  /// Draws document edges over the live preview.
  final bool liveEdgeDetection;

  /// Straightens a photographed trapezoid without user input.
  final bool automaticPerspectiveCorrection;

  /// Offers draggable corner handles after capture.
  final bool manualCrop;

  final bool galleryImport;
  final bool flashControl;
  final bool cameraSwitch;

  /// Returns several pages from one invocation, rather than one per call.
  final bool multiPageInSingleFlow;
}

/// Captures document images. Implementations are selected per platform.
abstract interface class ScannerEngine {
  ScannerEngineKind get kind;

  ScannerFlow get flow;

  ScannerCapabilities get capabilities;

  /// Whether this engine can run here and now.
  ///
  /// Not a pure platform check: the ML Kit engine also needs a current Google
  /// Play services, which can be missing or disabled on the same Android
  /// device that would otherwise support it.
  Future<bool> isAvailable();

  /// Runs the engine's own UI and returns absolute paths to captured images.
  ///
  /// Only meaningful when [flow] is [ScannerFlow.native]; the in-app engine
  /// throws [UnsupportedError]. Returns an empty list when the user cancels —
  /// cancellation is a normal outcome, not an error.
  Future<List<String>> capture({
    required int pageLimit,
    required bool allowGalleryImport,
  });

  /// Releases native resources. Safe to call more than once.
  Future<void> dispose();
}
