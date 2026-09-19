import 'package:drivescan/app/constants.dart';
import 'package:drivescan/core/exceptions/app_exception.dart';
import 'package:drivescan/core/services/connectivity_service.dart';
import 'package:drivescan/core/storage/secure_storage_service.dart';
import 'package:drivescan/core/utils/app_logger.dart';
import 'package:drivescan/features/auth/data/datasource/firebase_auth_datasource.dart';
import 'package:drivescan/features/auth/data/datasource/google_auth_datasource.dart';
import 'package:drivescan/features/auth/domain/entities/app_user.dart';
import 'package:drivescan/features/auth/domain/repository/auth_repository.dart';

/// Orchestrates the two-step sign-in: Google issues an ID token, Firebase
/// turns it into a session.
class AuthRepositoryImpl implements AuthRepository {
  AuthRepositoryImpl({
    required this._firebaseAuth,
    required this._googleAuth,
    required this._connectivity,
    required this._secureStorage,
    this._userScopedStorageKeys = AppConstants.userScopedStorageKeys,
  });

  final FirebaseAuthDataSource _firebaseAuth;
  final GoogleAuthDataSource _googleAuth;
  final ConnectivityService _connectivity;
  final SecureStorageService _secureStorage;
  final List<String> _userScopedStorageKeys;

  /// Set by an explicit sign-out or revoke. From then on this process never
  /// silently restores a session: if Google's own sign-out failed, its cached
  /// account would otherwise put the user straight back in.
  bool _explicitlySignedOut = false;

  @override
  Stream<AppUser?> authStateChanges() => _firebaseAuth.userChanges();

  @override
  AppUser? get currentUser => _firebaseAuth.currentUser;

  @override
  Future<AppUser> signInWithGoogle() async {
    // Checked up front purely for the error message. Without this the user
    // gets a generic Google Play "sign-in failed" toast when they are simply
    // offline, which sends people to the wrong fix.
    if (!await _connectivity.hasConnection()) {
      throw const NetworkException('No connectivity before Google sign-in');
    }

    final String idToken = await _googleAuth.authenticate();
    return _firebaseAuth.signInWithGoogleIdToken(idToken);
  }

  @override
  Future<AppUser?> restoreSession() async {
    // Firebase is authoritative: if it already restored a user from its own
    // secure storage, the session is valid and no Google round-trip is needed.
    // This is the ordinary warm-start path and it works offline.
    final AppUser? existing = _firebaseAuth.currentUser;
    if (existing != null) {
      AppLogger.d('Session restored from Firebase');
      return existing;
    }

    if (_explicitlySignedOut) {
      return null;
    }

    // Firebase has no user. A silent Google re-auth can still recover the
    // session — but only if we are online, and only if it is genuinely silent.
    if (!await _connectivity.hasConnection()) {
      return null;
    }

    try {
      final String? idToken = await _googleAuth.attemptSilentAuthentication();
      if (idToken == null) {
        return null;
      }
      return await _firebaseAuth.signInWithGoogleIdToken(idToken);
    } on AppException catch (error, stackTrace) {
      // Startup must never dead-end on a failed silent restore; fall through
      // to the login screen instead.
      AppLogger.w('Silent session restore failed', error, stackTrace);
      return null;
    }
  }

  @override
  Future<void> signOut() async {
    _explicitlySignedOut = true;
    // Google first: if Firebase sign-out ran first and Google's failed, the
    // account picker would silently reuse the old account on the next attempt.
    // But the Google step is housekeeping — whatever it does, it must never be
    // able to skip the Firebase sign-out that actually ends the session.
    await _runBestEffort('Google sign-out', _googleAuth.signOut);
    await _endFirebaseSession();
    AppLogger.i('User signed out');
  }

  @override
  Future<void> revokeAccess() async {
    _explicitlySignedOut = true;
    await _runBestEffort('Google disconnect', _googleAuth.disconnect);
    await _endFirebaseSession();
    AppLogger.i('User revoked access');
  }

  Future<void> _runBestEffort(
    String label,
    Future<void> Function() step,
  ) async {
    try {
      await step();
    } on Object catch (error, stackTrace) {
      AppLogger.w('$label failed; continuing sign-out', error, stackTrace);
    }
  }

  Future<void> _endFirebaseSession() async {
    await _firebaseAuth.signOut();
    // Only account-scoped keys. Device preferences such as the theme outlive
    // the session — see [AppConstants.userScopedStorageKeys].
    for (final String key in _userScopedStorageKeys) {
      await _secureStorage.delete(key);
    }
  }
}
