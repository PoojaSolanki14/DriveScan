import 'package:freezed_annotation/freezed_annotation.dart';

part 'camera_state.freezed.dart';

/// Flash setting, mirrored rather than reused from the `camera` package so the
/// domain layer stays free of plugin types. The mapping lives in the camera
/// provider, which is the only place that talks to the plugin anyway.
enum ScannerFlashMode {
  off,
  auto,

  /// Constant illumination. Better than a flash pulse for documents: it lets
  /// the user see the glare it creates before committing to the shot.
  torch;

  ScannerFlashMode get next => switch (this) {
    ScannerFlashMode.off => ScannerFlashMode.auto,
    ScannerFlashMode.auto => ScannerFlashMode.torch,
    ScannerFlashMode.torch => ScannerFlashMode.off,
  };

  String get label => switch (this) {
    ScannerFlashMode.off => 'Flash off',
    ScannerFlashMode.auto => 'Flash auto',
    ScannerFlashMode.torch => 'Torch on',
  };
}

enum CameraStatus {
  /// Nothing opened yet.
  idle,

  /// Opening the hardware.
  initialising,

  /// Preview is live.
  ready,

  /// A capture is in flight; the shutter must ignore further taps.
  capturing,

  /// Released because the app went to the background.
  suspended,

  /// Could not be opened. The failure itself is on the scanner failure
  /// provider.
  failed,
}

/// Everything the camera screen needs to render its chrome.
@freezed
abstract class CameraState with _$CameraState {
  const factory CameraState({
    @Default(CameraStatus.idle) CameraStatus status,
    @Default(ScannerFlashMode.off) ScannerFlashMode flashMode,
    @Default(false) bool canSwitchCamera,
    @Default(false) bool hasFlash,

    /// Auto-capture preference. Only meaningful on an engine that supports it;
    /// the toggle is hidden otherwise.
    @Default(false) bool autoCaptureEnabled,
  }) = _CameraState;

  const CameraState._();

  bool get isReady => status == CameraStatus.ready;

  bool get isBusy =>
      status == CameraStatus.initialising || status == CameraStatus.capturing;

  /// Whether the shutter should accept a tap.
  bool get canCapture => status == CameraStatus.ready;
}
