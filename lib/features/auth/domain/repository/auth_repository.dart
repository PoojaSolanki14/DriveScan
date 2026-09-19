import 'package:drivescan/features/auth/domain/entities/app_user.dart';

/// The auth contract the presentation layer programs against.
///
/// Implementations throw [AppException]s; the providers translate those into
/// [Failure]s for display.
abstract interface class AuthRepository {
  /// Emits the current user, or `null` when signed out.
  ///
  /// This is the single source of truth for "am I logged in?". Firebase
  /// restores the session from platform-secure storage at startup and replays
  /// it on this stream, which is what makes login survive an app restart
  /// without us persisting anything ourselves.
  Stream<AppUser?> authStateChanges();

  /// The user as of right now, without waiting for the stream.
  AppUser? get currentUser;

  /// Runs the Google Identity Services flow and exchanges the resulting ID
  /// token for a Firebase session.
  ///
  /// Throws [SignInCancelledException] if the user dismisses the picker.
  Future<AppUser> signInWithGoogle();

  /// Attempts to restore a session without showing any UI.
  ///
  /// Returns `null` when no silent session is available — the caller should
  /// then show the login screen rather than treat it as an error.
  Future<AppUser?> restoreSession();

  /// Signs out of both Firebase and Google.
  Future<void> signOut();

  /// Signs out **and** revokes the app's OAuth grant, so the next sign-in
  /// shows the full consent screen again. Used by "remove account", not by
  /// ordinary logout.
  Future<void> revokeAccess();
}
