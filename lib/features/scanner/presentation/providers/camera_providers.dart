import 'dart:async';

import 'package:camera/camera.dart' as cam;
import 'package:drivescan/core/errors/failure.dart';
import 'package:drivescan/core/exceptions/app_exception.dart';
import 'package:drivescan/core/utils/app_logger.dart';
import 'package:drivescan/features/scanner/domain/entities/camera_state.dart';
import 'package:drivescan/features/scanner/presentation/providers/scanner_providers.dart';
import 'package:drivescan/features/scanner/services/camera_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:permission_handler/permission_handler.dart';

// -----------------------------------------------------------------------------
// Permission
// -----------------------------------------------------------------------------

/// Camera permission, as three states the UI can act on.
enum CameraPermission {
  unknown,
  granted,

  /// Refused, but asking again is allowed.
  denied,

  /// Refused for good. Android silently returns denied to any further
  /// request, so the only path forward is system settings — showing "Allow"
  /// again here would be a button that provably does nothing.
  permanentlyDenied,
}

class CameraPermissionController extends AsyncNotifier<CameraPermission> {
  @override
  FutureOr<CameraPermission> build() => _read();

  /// Whether a system permission dialog is currently showing.
  bool _requesting = false;

  Future<CameraPermission> _read() async {
    final PermissionStatus status = await Permission.camera.status;
    return _map(status);
  }

  /// Asks for permission, or re-reads it if there is nothing left to ask.
  Future<CameraPermission> request() async {
    state = const AsyncValue<CameraPermission>.loading();
    _requesting = true;
    try {
      final PermissionStatus status = await Permission.camera.request();
      final CameraPermission result = _map(status);
      state = AsyncValue<CameraPermission>.data(result);
      return result;
    } on Object catch (error, stackTrace) {
      AppLogger.e('Camera permission request failed', error, stackTrace);
      state = AsyncValue<CameraPermission>.data(CameraPermission.denied);
      return CameraPermission.denied;
    } finally {
      _requesting = false;
    }
  }

  /// Opens the app's settings page so a permanent denial can be reversed.
  Future<void> openSettings() => openAppSettings();

  /// Re-reads permission, typically on returning to the foreground — the
  /// only way to notice that the user granted it in system settings.
  ///
  /// Returns `null` without reading while [request] is in flight: the system
  /// dialog itself sends the app through inactive → resumed, and reading the
  /// status at that moment would race the answer the dialog is about to
  /// deliver.
  Future<CameraPermission?> refresh() async {
    if (_requesting) {
      return null;
    }
    final CameraPermission value = await _read();
    if (ref.mounted && !_requesting) {
      state = AsyncValue<CameraPermission>.data(value);
    }
    return value;
  }

  CameraPermission _map(PermissionStatus status) => switch (status) {
    PermissionStatus.granted ||
    PermissionStatus.limited ||
    PermissionStatus.provisional => CameraPermission.granted,
    PermissionStatus.permanentlyDenied ||
    // iOS "restricted" (parental controls / MDM) is equally unrecoverable
    // from inside the app.
    PermissionStatus.restricted => CameraPermission.permanentlyDenied,
    PermissionStatus.denied => CameraPermission.denied,
  };
}

final AsyncNotifierProvider<CameraPermissionController, CameraPermission>
cameraPermissionProvider =
    AsyncNotifierProvider<CameraPermissionController, CameraPermission>(
      CameraPermissionController.new,
    );

// -----------------------------------------------------------------------------
// Camera session
// -----------------------------------------------------------------------------

/// Drives [CameraService] and exposes the chrome state for the camera screen.
///
/// Auto-disposing (see [cameraSessionProvider]): its lifetime is the camera
/// screen's, so the hardware is released when the screen goes and a later
/// visit starts from a clean `idle` rather than a stale `ready`.
class CameraSessionController extends Notifier<CameraState> {
  late CameraService _service;

  /// Lifecycle token, bumped by [suspend] and on disposal.
  ///
  /// `start()` and `capture()` await the hardware and then write a status.
  /// Without this, a start that finished after the app had been backgrounded
  /// wrote `ready` over `suspended`, and a capture that finished during a
  /// suspend did the same — leaving a screen that claimed a live preview with
  /// no camera behind it, and a `resume()` that ignored it because nothing
  /// looked suspended.
  int _lifecycle = 0;

  @override
  CameraState build() {
    // Watched, not read: that is what keeps the auto-disposing service alive
    // exactly as long as this controller. The service's own onDispose
    // releases the camera.
    _service = ref.watch(cameraServiceProvider);
    ref.onDispose(() => _lifecycle++);
    return const CameraState();
  }

  /// Whether an await that began under [token] may still write state.
  bool _isCurrent(int token) => ref.mounted && token == _lifecycle;

  /// Opens the camera. Idempotent — a second call while ready is ignored.
  Future<void> start() async {
    if (state.status == CameraStatus.initialising || state.isReady) {
      return;
    }
    final int token = _lifecycle;
    state = state.copyWith(status: CameraStatus.initialising);

    try {
      await _service.initialise();
      if (!_isCurrent(token)) {
        return;
      }
      state = state.copyWith(
        status: CameraStatus.ready,
        canSwitchCamera: _service.canSwitchCamera,
        hasFlash: _service.hasFlash,
        flashMode: ScannerFlashMode.off,
      );
    } on AppException catch (error, stackTrace) {
      if (!_isCurrent(token)) {
        // Released mid-open by a suspend or by leaving the screen — the
        // expected way for an open to be cut short, not a failure to report.
        return;
      }
      AppLogger.e('Camera start failed', error, stackTrace);
      state = state.copyWith(status: CameraStatus.failed);
      ref.read(scannerFailureProvider.notifier).set(
            mapExceptionToFailure(error),
          );
    }
  }

  /// Releases the camera when the app leaves the foreground.
  Future<void> suspend() async {
    if (state.status == CameraStatus.idle ||
        state.status == CameraStatus.suspended) {
      return;
    }
    _lifecycle++;
    // Written before the await so a start() or capture() finishing during
    // the release sees a newer token and leaves `suspended` alone.
    state = state.copyWith(status: CameraStatus.suspended);
    await _service.dispose();
  }

  /// Reopens after [suspend], after a failure, or for the first time once
  /// permission has been granted.
  ///
  /// `idle` is accepted because a camera that never started — permission was
  /// granted in system settings while the app was in the background — has
  /// nothing to "resume" but still needs opening when the user comes back.
  /// Callers must only invoke this with permission granted.
  Future<void> resume() async {
    if (state.status != CameraStatus.suspended &&
        state.status != CameraStatus.failed &&
        state.status != CameraStatus.idle) {
      return;
    }
    state = state.copyWith(status: CameraStatus.idle);
    await start();
  }

  Future<void> cycleFlash() async {
    if (!state.hasFlash || !state.isReady) {
      return;
    }
    final ScannerFlashMode next = state.flashMode.next;
    await _service.setFlashMode(_toPluginFlashMode(next));
    if (ref.mounted) {
      state = state.copyWith(flashMode: next);
    }
  }

  Future<void> switchCamera() async {
    if (!state.canSwitchCamera || !state.isReady) {
      return;
    }
    final int token = _lifecycle;
    state = state.copyWith(status: CameraStatus.initialising);
    try {
      await _service.switchCamera();
      if (!_isCurrent(token)) {
        return;
      }
      state = state.copyWith(
        status: CameraStatus.ready,
        hasFlash: _service.hasFlash,
        flashMode: ScannerFlashMode.off,
      );
    } on AppException catch (error, stackTrace) {
      if (!_isCurrent(token)) {
        return;
      }
      AppLogger.e('Camera switch failed', error, stackTrace);
      state = state.copyWith(status: CameraStatus.failed);
      ref.read(scannerFailureProvider.notifier).set(
            mapExceptionToFailure(error),
          );
    }
  }

  void setAutoCapture({required bool enabled}) {
    state = state.copyWith(autoCaptureEnabled: enabled);
  }

  /// Takes a photo, returning its temporary path or `null` on failure.
  Future<String?> capture() async {
    if (!state.canCapture) {
      return null;
    }
    final int token = _lifecycle;
    state = state.copyWith(status: CameraStatus.capturing);

    try {
      final String path = await _service.capture();
      // The photo exists either way; only the status write is conditional,
      // so a suspend that landed mid-capture stays `suspended`.
      if (_isCurrent(token)) {
        state = state.copyWith(status: CameraStatus.ready);
      }
      return path;
    } on AppException catch (error, stackTrace) {
      if (!_isCurrent(token)) {
        return null;
      }
      AppLogger.e('Capture failed', error, stackTrace);
      state = state.copyWith(status: CameraStatus.ready);
      ref.read(scannerFailureProvider.notifier).set(
            mapExceptionToFailure(error),
          );
      return null;
    }
  }

  cam.FlashMode _toPluginFlashMode(ScannerFlashMode mode) => switch (mode) {
    ScannerFlashMode.off => cam.FlashMode.off,
    ScannerFlashMode.auto => cam.FlashMode.auto,
    ScannerFlashMode.torch => cam.FlashMode.torch,
  };
}

/// Auto-disposing: when the camera screen stops listening, the controller
/// goes, the service it watches goes with it, and the service's dispose
/// releases the camera and switches off the torch. The next visit gets a
/// fresh controller in `idle`, which `start()` accepts.
///
/// It used to live for the whole process, so leaving the camera screen left
/// the camera open (and the torch lit) until the app was killed, and a
/// second visit found a controller that believed it was already `ready`.
final NotifierProvider<CameraSessionController, CameraState>
cameraSessionProvider =
    NotifierProvider<CameraSessionController, CameraState>(
      CameraSessionController.new,
      isAutoDispose: true,
    );
