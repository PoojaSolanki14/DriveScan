/// Exceptions thrown by the data layer.
///
/// These are *technical* failures — they carry SDK detail useful for logs but
/// are never shown to a user. The repository layer catches them and maps them
/// to a [Failure], which is what the UI renders.
library;

/// Base class for every exception this app raises deliberately.
sealed class AppException implements Exception {
  const AppException(this.message, {this.code, this.cause, this.stackTrace});

  /// Developer-facing description. Not user-facing copy.
  final String message;

  /// Provider-specific error code, when one is available
  /// (e.g. `network-request-failed` from FirebaseAuth).
  final String? code;

  /// The original error, retained so logs keep the real root cause.
  final Object? cause;

  final StackTrace? stackTrace;

  @override
  String toString() =>
      '$runtimeType(code: $code, message: $message'
      '${cause != null ? ', cause: $cause' : ''})';
}

/// Firebase Authentication rejected the request.
final class AuthException extends AppException {
  const AuthException(
    super.message, {
    super.code,
    super.cause,
    super.stackTrace,
  });
}

/// The Google Identity Services flow failed, was cancelled, or the device
/// lacks working Google Play services.
final class GoogleSignInFailedException extends AppException {
  const GoogleSignInFailedException(
    super.message, {
    super.code,
    super.cause,
    super.stackTrace,
  });
}

/// The user dismissed the Google account picker.
///
/// Modelled separately because it is not an error condition: the UI must stay
/// silent rather than show a red banner for something the user chose to do.
final class SignInCancelledException extends AppException {
  const SignInCancelledException([
    super.message = 'Sign-in was cancelled by the user',
  ]);
}

/// No usable network connection.
final class NetworkException extends AppException {
  const NetworkException(
    super.message, {
    super.code,
    super.cause,
    super.stackTrace,
  });
}

/// Local storage failed: secure preferences, the document vault's key, or a
/// filesystem operation on a saved document or folder.
///
/// [code] names what did not happen (`save_failed`, `open_failed`,
/// `folder_exists`, `decrypt_failed`, …) and selects the user copy; a null
/// code means the secure preferences store.
final class StorageException extends AppException {
  const StorageException(
    super.message, {
    super.code,
    super.cause,
    super.stackTrace,
  });
}

/// A cloud storage request (Google Drive) was rejected or could not run.
///
/// [code] is one of `drive_not_connected`, `drive_unauthorized`,
/// `drive_quota`, `drive_not_found`, `drive_unavailable`, `drive_error`.
final class CloudStorageException extends AppException {
  const CloudStorageException(
    super.message, {
    super.code,
    super.cause,
    super.stackTrace,
  });
}

// -----------------------------------------------------------------------------
// Scanner
// -----------------------------------------------------------------------------

/// The camera could not be opened, configured, or has been disconnected.
///
/// Named to avoid colliding with `CameraException` from the `camera` package,
/// which this wraps.
final class CameraUnavailableException extends AppException {
  const CameraUnavailableException(
    super.message, {
    super.code,
    super.cause,
    super.stackTrace,
  });
}

/// A required runtime permission was refused.
///
/// [isPermanentlyDenied] drives the difference between offering a retry and
/// sending the user to system settings — on Android a second request after a
/// permanent denial silently returns denied, so asking again would look broken.
final class PermissionDeniedException extends AppException {
  const PermissionDeniedException(
    super.message, {
    this.isPermanentlyDenied = false,
    super.code,
    super.cause,
    super.stackTrace,
  });

  final bool isPermanentlyDenied;
}

/// The scanning engine itself failed — ML Kit unavailable, Play services too
/// old, or the native flow returned nothing usable.
final class ScannerEngineException extends AppException {
  const ScannerEngineException(
    super.message, {
    super.code,
    super.cause,
    super.stackTrace,
  });
}

/// Decoding, warping, filtering or encoding an image failed.
final class ImageProcessingException extends AppException {
  const ImageProcessingException(
    super.message, {
    super.code,
    super.cause,
    super.stackTrace,
  });
}

/// The device has no room left to write a capture.
final class StorageFullException extends AppException {
  const StorageFullException([super.message = 'No space left on device'])
    : super(code: 'ENOSPC');
}

/// Importing from the gallery failed or produced an unreadable file.
final class ImportException extends AppException {
  const ImportException(
    super.message, {
    super.code,
    super.cause,
    super.stackTrace,
  });
}
