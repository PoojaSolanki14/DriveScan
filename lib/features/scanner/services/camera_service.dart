import 'dart:async';

import 'package:camera/camera.dart';
import 'package:drivescan/core/exceptions/app_exception.dart';
import 'package:drivescan/core/utils/app_logger.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Owns the [CameraController] lifecycle.
///
/// The controller is deliberately not exposed as a Riverpod value that widgets
/// rebuild against — it is a mutable native resource, and a rebuild that
/// disposed and recreated it mid-preview is the usual cause of the black
/// preview / "camera already in use" class of bugs. Widgets read it once and
/// listen to [CameraService] for state changes instead.
class CameraService {
  CameraService();

  CameraController? _controller;
  List<CameraDescription> _cameras = const <CameraDescription>[];
  int _activeCameraIndex = 0;

  /// Bumped by every [dispose].
  ///
  /// Opening a camera takes hundreds of milliseconds, and the app can be
  /// backgrounded — or the screen closed — in the middle of it. `dispose()`
  /// then found no controller to release, the open completed afterwards, and
  /// the camera (and torch) stayed held by a screen that no longer existed.
  /// An open that finishes under a newer epoch releases what it opened
  /// instead of installing it.
  int _epoch = 0;

  CameraController? get controller => _controller;

  bool get isInitialised => _controller?.value.isInitialized ?? false;

  /// Whether a second camera exists to switch to.
  bool get canSwitchCamera => _cameras.length > 1;

  bool get hasFlash =>
      _cameras.isNotEmpty &&
      _cameras[_activeCameraIndex].lensDirection == CameraLensDirection.back;

  FlashMode get flashMode => _controller?.value.flashMode ?? FlashMode.off;

  /// Opens the camera at the highest resolution the device will give us.
  ///
  /// Resolution matters more here than in a typical camera feature: detail
  /// lost at capture cannot be recovered, and the perspective warp resamples
  /// afterwards, so starting from a soft image compounds. `veryHigh` rather
  /// than `max` because `max` is unreliable on low-end Android — several OEMs
  /// report a mode the encoder then fails on.
  Future<void> initialise({CameraLensDirection? preferred}) async {
    await dispose();

    try {
      _cameras = await availableCameras();
    } on CameraException catch (error, stackTrace) {
      throw CameraUnavailableException(
        error.description ?? 'Could not list cameras',
        code: error.code,
        cause: error,
        stackTrace: stackTrace,
      );
    }

    if (_cameras.isEmpty) {
      throw const CameraUnavailableException(
        'This device reports no cameras',
        code: 'no_cameras',
      );
    }

    final int index = _cameras.indexWhere(
      (CameraDescription camera) =>
          camera.lensDirection == (preferred ?? CameraLensDirection.back),
    );
    _activeCameraIndex = index == -1 ? 0 : index;

    await _openAt(_activeCameraIndex);
  }

  Future<void> _openAt(int index) async {
    final int epoch = _epoch;
    final CameraController controller = CameraController(
      _cameras[index],
      ResolutionPreset.veryHigh,
      enableAudio: false,
      imageFormatGroup: ImageFormatGroup.jpeg,
    );

    try {
      await controller.initialize();
      // Documents are flat and close; continuous autofocus keeps the page
      // sharp as the user settles the phone rather than locking on whatever
      // was in frame at open.
      await controller.setFocusMode(FocusMode.auto);
      await controller.setExposureMode(ExposureMode.auto);
    } on CameraException catch (error, stackTrace) {
      await controller.dispose();
      throw CameraUnavailableException(
        error.description ?? 'Could not open the camera',
        code: error.code,
        cause: error,
        stackTrace: stackTrace,
      );
    }

    if (epoch != _epoch) {
      // Released while opening; see [_epoch].
      await controller.dispose();
      throw const CameraUnavailableException(
        'Camera was released while opening',
        code: 'superseded',
      );
    }

    _controller = controller;
    _activeCameraIndex = index;
  }

  /// Cycles to the next camera.
  Future<void> switchCamera() async {
    if (!canSwitchCamera) {
      return;
    }
    final int next = (_activeCameraIndex + 1) % _cameras.length;
    final CameraController? previous = _controller;
    _controller = null;
    await previous?.dispose();
    await _openAt(next);
  }

  Future<void> setFlashMode(FlashMode mode) async {
    final CameraController? controller = _controller;
    if (controller == null || !controller.value.isInitialized) {
      return;
    }
    try {
      await controller.setFlashMode(mode);
    } on CameraException catch (error, stackTrace) {
      // Some devices advertise torch and then refuse it. Not worth failing a
      // capture over.
      AppLogger.w('Could not set flash mode', error, stackTrace);
    }
  }

  /// Takes a photo and returns its temporary path.
  Future<String> capture() async {
    final CameraController? controller = _controller;
    if (controller == null || !controller.value.isInitialized) {
      throw const CameraUnavailableException(
        'Camera is not ready',
        code: 'not_initialised',
      );
    }
    if (controller.value.isTakingPicture) {
      throw const CameraUnavailableException(
        'A capture is already in progress',
        code: 'busy',
      );
    }

    try {
      final XFile file = await controller.takePicture();
      return file.path;
    } on CameraException catch (error, stackTrace) {
      if (error.code == 'cameraNotReadyForCapture') {
        throw CameraUnavailableException(
          'Camera was not ready',
          code: error.code,
          cause: error,
          stackTrace: stackTrace,
        );
      }
      throw CameraUnavailableException(
        error.description ?? 'Capture failed',
        code: error.code,
        cause: error,
        stackTrace: stackTrace,
      );
    }
  }

  /// Releases the camera. Safe to call repeatedly.
  ///
  /// Must be called when the app backgrounds: Android revokes the camera from
  /// a paused app, and a controller that outlives that revocation throws on
  /// the next frame instead of recovering.
  Future<void> dispose() async {
    _epoch++;
    final CameraController? controller = _controller;
    _controller = null;
    if (controller == null) {
      return;
    }
    try {
      await controller.dispose();
    } on Object catch (error, stackTrace) {
      AppLogger.w('Camera dispose failed', error, stackTrace);
    }
  }
}

/// Auto-disposing so the hardware is released when the camera screen goes
/// away. It used to live for the whole process: leaving the camera screen
/// left the controller open, the torch on if it had been switched on, and
/// the camera unavailable to other apps until the process died.
///
/// Kept alive by [cameraSessionProvider], which watches it; widgets read it
/// only while that provider is alive.
final Provider<CameraService> cameraServiceProvider = Provider<CameraService>(
  (Ref ref) {
    final CameraService service = CameraService();
    ref.onDispose(() => unawaited(service.dispose()));
    return service;
  },
  isAutoDispose: true,
);
