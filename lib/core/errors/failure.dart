import 'package:drivescan/core/exceptions/app_exception.dart';

/// A failure that is safe — and intended — to show to a user.
///
/// The rule this codebase follows: data sources throw [AppException]s,
/// repositories translate them into [Failure]s, and the UI only ever sees a
/// [Failure]. That keeps SDK vocabulary ("PlatformException 10",
/// "network-request-failed") out of the interface entirely.
sealed class Failure {
  const Failure({
    required this.message,
    this.debugDetail,
    this.isRetryable = true,
  });

  /// Plain-language copy rendered directly in the UI.
  final String message;

  /// Technical detail for logs and bug reports. Never rendered.
  final String? debugDetail;

  /// Whether offering the user a "Try again" affordance makes sense.
  final bool isRetryable;

  @override
  String toString() => '$runtimeType($message)${debugDetail ?? ''}';
}

/// The device is offline or the request could not reach Google's servers.
final class NetworkFailure extends Failure {
  const NetworkFailure({
    super.message = "You're offline. Check your connection and try again.",
    super.debugDetail,
  });
}

/// Sign-in did not complete.
final class AuthFailure extends Failure {
  const AuthFailure({
    required super.message,
    super.debugDetail,
    super.isRetryable,
  });
}

/// The user backed out of the Google account picker.
///
/// Carries [isRetryable] `false` and empty copy: the UI is expected to check
/// for this type and stay completely silent.
final class CancelledFailure extends Failure {
  const CancelledFailure() : super(message: '', isRetryable: false);
}

/// Google Play services is missing, disabled, or too old — common on
/// de-Googled ROMs and some emulator images.
final class PlayServicesFailure extends Failure {
  const PlayServicesFailure({
    super.message =
        'Google Play services is unavailable or out of date on this device. '
        'Update it from the Play Store, then try again.',
    super.debugDetail,
  });
}

// -----------------------------------------------------------------------------
// Scanner
// -----------------------------------------------------------------------------

/// A permission the user must grant before scanning can proceed.
final class PermissionFailure extends Failure {
  const PermissionFailure({
    required super.message,
    required this.isPermanentlyDenied,
    super.debugDetail,
  }) : super(isRetryable: !isPermanentlyDenied);

  /// When true the UI must offer "Open settings" rather than "Try again";
  /// re-requesting is a no-op once Android has recorded a permanent denial.
  final bool isPermanentlyDenied;
}

/// The camera is unavailable — in use by another app, absent, or failed to
/// configure.
final class CameraFailure extends Failure {
  const CameraFailure({
    super.message =
        'The camera is unavailable. Close any other app using it and try '
        'again.',
    super.debugDetail,
  });
}

/// No scanning engine can run on this device.
final class ScannerUnavailableFailure extends Failure {
  const ScannerUnavailableFailure({
    super.message =
        'Scanning is not available on this device. Updating Google Play '
        'services may fix it.',
    super.debugDetail,
    super.isRetryable = false,
  });
}

/// An image could not be processed.
final class ImageProcessingFailure extends Failure {
  const ImageProcessingFailure({
    super.message = "That image couldn't be processed. Try scanning it again.",
    super.debugDetail,
  });
}

/// Not enough storage to continue.
final class StorageFailure extends Failure {
  const StorageFailure({
    super.message =
        'Your device is out of storage. Free up some space and try again.',
    super.debugDetail,
    super.isRetryable = false,
  });
}

/// Catch-all. Deliberately vague to the user, precise in [debugDetail].
final class UnexpectedFailure extends Failure {
  const UnexpectedFailure({
    super.message = 'Something went wrong. Please try again.',
    super.debugDetail,
  });
}

/// Translates a data-layer [AppException] into user-facing copy.
///
/// Centralised so that error wording is defined in exactly one place rather
/// than drifting across screens.
Failure mapExceptionToFailure(Object error) {
  return switch (error) {
    SignInCancelledException() => const CancelledFailure(),
    NetworkException(:final message) => NetworkFailure(debugDetail: message),
    GoogleSignInFailedException(:final code, :final message)
        when _isPlayServicesCode(code) =>
      PlayServicesFailure(debugDetail: '[$code] $message'),
    GoogleSignInFailedException(:final code, :final message) => AuthFailure(
      message: _googleSignInCopy(code),
      debugDetail: '[$code] $message',
    ),
    AuthException(:final code, :final message) => AuthFailure(
      message: _firebaseAuthCopy(code),
      debugDetail: '[$code] $message',
    ),
    StorageException(:final code, :final message) => UnexpectedFailure(
      message: _localStorageCopy(code),
      debugDetail: '[$code] $message',
    ),
    CloudStorageException(:final code, :final message) => StorageFailure(
      message: _cloudStorageCopy(code),
      debugDetail: '[$code] $message',
      isRetryable: code == 'drive_unavailable',
    ),

    PermissionDeniedException(:final isPermanentlyDenied, :final message) =>
      PermissionFailure(
        message: isPermanentlyDenied
            ? 'Camera access is turned off for Drive Scan. Enable it in '
                  'Settings to scan documents.'
            : 'Drive Scan needs camera access to scan documents.',
        isPermanentlyDenied: isPermanentlyDenied,
        debugDetail: message,
      ),
    CameraUnavailableException(:final message) => CameraFailure(
      debugDetail: message,
    ),
    ScannerEngineException(:final message) => ScannerUnavailableFailure(
      debugDetail: message,
    ),
    ImageProcessingException(:final message) => ImageProcessingFailure(
      debugDetail: message,
    ),
    StorageFullException(:final message) => StorageFailure(
      debugDetail: message,
    ),
    ImportException(:final message) => ImageProcessingFailure(
      message: "That file couldn't be imported. Try a different image.",
      debugDetail: message,
    ),
    _ => UnexpectedFailure(debugDetail: error.toString()),
  };
}

// Codes below are `GoogleSignInExceptionCode` names from google_sign_in 7.x
// (the data source passes `code.name` through), plus the data source's own
// pre-flight codes. 6.x PlatformException strings such as `SIGN_IN_REQUIRED`
// or `network_error` can no longer occur and are deliberately not matched.

/// On Android `providerConfigurationError` means Credential Manager / Play
/// services could not run the flow — missing, disabled, or too old.
bool _isPlayServicesCode(String? code) => code == 'providerConfigurationError';

String _googleSignInCopy(String? code) => switch (code) {
  // A build/console mismatch (SHA-1, OAuth client, bundle id). Nothing on the
  // device fixes it — reinstalling the same build fails the same way — so the
  // copy points at the only real remedies.
  'clientConfigurationError' ||
  'missing_server_client_id' ||
  'missing_id_token' =>
    "Google sign-in isn't set up correctly for this version of Drive Scan. "
        'Check for an app update, or contact support if this keeps happening.',
  'uiUnavailable' =>
    "Google sign-in couldn't open. Return to Drive Scan and try again.",
  'userMismatch' =>
    'A different Google account is already signed in. Sign out and try '
        'again.',
  'unsupported_platform' => "Google sign-in isn't supported on this device.",
  _ => "Google sign-in didn't complete. Please try again.",
};

/// Codes come from the document vault and the folder operations; no code
/// means the secure preferences store, which is what this used to assume for
/// every storage error.
String _localStorageCopy(String? code) => switch (code) {
  'decrypt_failed' =>
    "This document can't be opened. It may be damaged, or it was saved "
        'before the app data was reset.',
  'key_unavailable' =>
    'Your documents are locked right now. Restart the app and try again.',
  'folder_exists' => 'A folder with that name already exists.',
  'folder_not_empty' => 'Move or delete the documents in this folder first.',
  // Filesystem failures from LocalStorageProvider, one code per operation so
  // the copy can say what did not happen.
  'save_failed' =>
    "The document couldn't be saved on this device. Please try again.",
  'open_failed' =>
    "The document couldn't be opened. It may have been moved or deleted.",
  'rename_failed' => "The document couldn't be renamed. Please try again.",
  'move_failed' => "The document couldn't be moved. Please try again.",
  'delete_failed' => "The document couldn't be deleted. Please try again.",
  'folder_create_failed' => "The folder couldn't be created. Please try again.",
  'folder_delete_failed' => "The folder couldn't be deleted. Please try again.",
  _ => 'Could not save your settings on this device.',
};

String _cloudStorageCopy(String? code) => switch (code) {
  'drive_not_connected' || 'drive_unauthorized' =>
    'Drive Scan needs permission to save to your Google Drive. Connect Drive '
        'and try again.',
  'drive_quota' =>
    'Your Google Drive is full. Free up space in Drive and try again.',
  'drive_not_found' => 'That file is no longer in your Google Drive.',
  'drive_unavailable' =>
    'Google Drive is busy right now. Please try again in a moment.',
  _ => "Couldn't reach Google Drive. Please try again.",
};

String _firebaseAuthCopy(String? code) => switch (code) {
  'network-request-failed' =>
    "Couldn't reach our servers. Check your connection and try again.",
  'account-exists-with-different-credential' =>
    'This email is already linked to a different sign-in method.',
  'invalid-credential' ||
  'invalid-user-token' ||
  'user-token-expired' => 'Your session expired. Please sign in again.',
  'user-disabled' => 'This account has been disabled. Contact support.',
  'operation-not-allowed' =>
    'Google sign-in is not enabled for this app. Please contact support.',
  'too-many-requests' => 'Too many attempts. Wait a moment and try again.',
  _ => "We couldn't sign you in. Please try again.",
};
