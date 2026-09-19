import 'package:drivescan/core/exceptions/app_exception.dart';
import 'package:drivescan/core/utils/app_logger.dart';
import 'package:drivescan/features/auth/domain/entities/app_user.dart';
import 'package:firebase_auth/firebase_auth.dart' as fb;

/// Everything that touches `firebase_auth` lives behind this class.
///
/// It is also the only place that knows the `fb.User` → [AppUser] mapping, so
/// the Firebase type never escapes the data layer.
class FirebaseAuthDataSource {
  FirebaseAuthDataSource({fb.FirebaseAuth? firebaseAuth})
    : _auth = firebaseAuth ?? fb.FirebaseAuth.instance;

  final fb.FirebaseAuth _auth;

  /// Fires on sign-in, sign-out, and once at startup with the restored user.
  ///
  /// `userChanges()` is used instead of `authStateChanges()` so that profile
  /// edits (display name, photo) also propagate — otherwise the home screen
  /// would keep showing a stale avatar until the next cold start.
  Stream<AppUser?> userChanges() =>
      _auth.userChanges().map(_toAppUser).distinct();

  AppUser? get currentUser => _toAppUser(_auth.currentUser);

  /// Exchanges a Google ID token for a Firebase session.
  Future<AppUser> signInWithGoogleIdToken(String idToken) async {
    try {
      final fb.OAuthCredential credential = fb.GoogleAuthProvider.credential(
        idToken: idToken,
      );
      final fb.UserCredential result = await _auth.signInWithCredential(
        credential,
      );

      final AppUser? user = _toAppUser(result.user);
      if (user == null) {
        throw const AuthException(
          'Firebase returned a credential with no user',
          code: 'null-user',
        );
      }

      AppLogger.i('Firebase sign-in complete');
      return user;
    } on fb.FirebaseAuthException catch (error, stackTrace) {
      throw _mapFirebaseException(error, stackTrace);
    }
  }

  Future<void> signOut() async {
    try {
      await _auth.signOut();
    } on fb.FirebaseAuthException catch (error, stackTrace) {
      throw _mapFirebaseException(error, stackTrace);
    }
  }

  AppUser? _toAppUser(fb.User? user) {
    if (user == null) {
      return null;
    }

    // A Google account always carries an email, but `User.email` is nullable
    // because other providers (phone, anonymous) may not. Falling back to the
    // provider profile keeps us from showing an empty string in the UI.
    String? email = user.email;
    if (email == null || email.isEmpty) {
      for (final fb.UserInfo info in user.providerData) {
        final String? candidate = info.email;
        if (candidate != null && candidate.isNotEmpty) {
          email = candidate;
          break;
        }
      }
    }

    return AppUser(
      id: user.uid,
      email: email ?? '',
      displayName: user.displayName,
      photoUrl: user.photoURL,
      isEmailVerified: user.emailVerified,
      createdAt: user.metadata.creationTime,
      lastSignInAt: user.metadata.lastSignInTime,
    );
  }

  AppException _mapFirebaseException(
    fb.FirebaseAuthException error,
    StackTrace stackTrace,
  ) {
    if (error.code == 'network-request-failed') {
      return NetworkException(
        error.message ?? 'Network request failed',
        code: error.code,
        cause: error,
        stackTrace: stackTrace,
      );
    }
    return AuthException(
      error.message ?? 'Firebase authentication failed',
      code: error.code,
      cause: error,
      stackTrace: stackTrace,
    );
  }
}
