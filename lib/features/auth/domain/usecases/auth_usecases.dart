import 'package:drivescan/features/auth/domain/entities/app_user.dart';
import 'package:drivescan/features/auth/domain/repository/auth_repository.dart';

/// Use cases for the auth feature.
///
/// They are deliberately thin — each one names a single intent and does no
/// work beyond delegating. The value is not indirection for its own sake: it
/// gives the presentation layer a vocabulary of *actions* rather than a
/// repository surface, and it is where cross-cutting rules (analytics events,
/// rate limiting, Drive-scope checks in Phase 4) will attach without touching
/// widgets.
///
/// Grouped in one file because splitting four ~8-line classes across four
/// files costs more to navigate than it saves.

/// Runs the interactive Google sign-in flow.
class SignInWithGoogle {
  const SignInWithGoogle(this._repository);

  final AuthRepository _repository;

  Future<AppUser> call() => _repository.signInWithGoogle();
}

/// Restores an existing session at startup, if there is one.
class RestoreSession {
  const RestoreSession(this._repository);

  final AuthRepository _repository;

  Future<AppUser?> call() => _repository.restoreSession();
}

/// Ends the session on this device.
class SignOut {
  const SignOut(this._repository);

  final AuthRepository _repository;

  Future<void> call() => _repository.signOut();
}

/// Observes the session for the lifetime of the app.
class WatchAuthState {
  const WatchAuthState(this._repository);

  final AuthRepository _repository;

  Stream<AppUser?> call() => _repository.authStateChanges();
}
