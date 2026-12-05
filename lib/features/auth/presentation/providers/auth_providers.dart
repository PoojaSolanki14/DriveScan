import 'dart:async';

import 'package:drivescan/core/errors/failure.dart';
import 'package:drivescan/core/services/connectivity_service.dart';
import 'package:drivescan/core/storage/secure_storage_service.dart';
import 'package:drivescan/core/utils/app_logger.dart';
import 'package:drivescan/features/auth/data/datasource/firebase_auth_datasource.dart';
import 'package:drivescan/features/auth/data/datasource/google_auth_datasource.dart';
import 'package:drivescan/features/auth/data/repository/auth_repository_impl.dart';
import 'package:drivescan/features/auth/domain/entities/app_user.dart';
import 'package:drivescan/features/auth/domain/repository/auth_repository.dart';
import 'package:drivescan/features/auth/domain/usecases/auth_usecases.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

// -----------------------------------------------------------------------------
// Data layer wiring
// -----------------------------------------------------------------------------

final Provider<FirebaseAuthDataSource> firebaseAuthDataSourceProvider =
    Provider<FirebaseAuthDataSource>((Ref ref) => FirebaseAuthDataSource());

final Provider<GoogleAuthDataSource> googleAuthDataSourceProvider =
    Provider<GoogleAuthDataSource>((Ref ref) => GoogleAuthDataSource());

final Provider<AuthRepository> authRepositoryProvider =
    Provider<AuthRepository>(
      (Ref ref) => AuthRepositoryImpl(
        firebaseAuth: ref.watch(firebaseAuthDataSourceProvider),
        googleAuth: ref.watch(googleAuthDataSourceProvider),
        connectivity: ref.watch(connectivityServiceProvider),
        secureStorage: ref.watch(secureStorageServiceProvider),
      ),
    );

// -----------------------------------------------------------------------------
// Use cases
// -----------------------------------------------------------------------------

final Provider<SignInWithGoogle> signInWithGoogleProvider =
    Provider<SignInWithGoogle>(
      (Ref ref) => SignInWithGoogle(ref.watch(authRepositoryProvider)),
    );

final Provider<SignOut> signOutProvider = Provider<SignOut>(
  (Ref ref) => SignOut(ref.watch(authRepositoryProvider)),
);

final Provider<RestoreSession> restoreSessionProvider =
    Provider<RestoreSession>(
      (Ref ref) => RestoreSession(ref.watch(authRepositoryProvider)),
    );

final Provider<WatchAuthState> watchAuthStateProvider =
    Provider<WatchAuthState>(
      (Ref ref) => WatchAuthState(ref.watch(authRepositoryProvider)),
    );

// -----------------------------------------------------------------------------
// Session state
// -----------------------------------------------------------------------------

/// The live session. `null` data means signed out; `loading` means Firebase
/// has not yet reported its restored state.
///
/// Everything that needs to know "who is signed in" reads this, directly or
/// through [currentUserProvider]. Nothing else in the app calls
/// `FirebaseAuth.instance`.
final StreamProvider<AppUser?> authStateProvider = StreamProvider<AppUser?>(
  (Ref ref) => ref.watch(watchAuthStateProvider)(),
);

/// The current user, or `null`.
///
/// Convenience over [authStateProvider] for widgets that render *after* the
/// router has already guaranteed a session exists.
final Provider<AppUser?> currentUserProvider = Provider<AppUser?>(
  (Ref ref) => ref.watch(authStateProvider).value,
);

enum AuthStatus {
  /// Firebase has not reported yet. Show the splash, not the login screen —
  /// flashing "Continue with Google" at an already-signed-in user is the most
  /// visible way to get session handling wrong.
  unknown,
  authenticated,
  unauthenticated,
}

final Provider<AuthStatus> authStatusProvider = Provider<AuthStatus>((Ref ref) {
  final AsyncValue<AppUser?> state = ref.watch(authStateProvider);
  return switch (state) {
    AsyncData<AppUser?>(:final AppUser? value) =>
      value == null ? AuthStatus.unauthenticated : AuthStatus.authenticated,
    // A stream error means we could not determine a session. Treating that as
    // signed-out is the safe direction: worst case the user signs in again.
    AsyncError<AppUser?>() => AuthStatus.unauthenticated,
    _ => AuthStatus.unknown,
  };
});

// -----------------------------------------------------------------------------
// Startup
// -----------------------------------------------------------------------------

/// Resolves once the app knows whether somebody is signed in.
///
/// Two things happen here, in order:
///  1. Wait for Firebase's first auth event — this is the restored session.
///  2. If there is none, try a silent Google re-auth before giving up.
///
/// A floor is put under the total duration so the splash does not flash for
/// two frames on a warm start; sub-perceptual splashes read as a glitch.
///
/// Runs exactly once per process, which is why every dependency is `read`
/// rather than `watch`ed. Watching the auth stream here re-ran startup on
/// every sign-in and sign-out: the router fell back to the splash mid-flow,
/// and a sign-out immediately triggered a silent Google re-auth. Reacting to
/// later auth changes is [authStatusProvider]'s job, not this one's.
final FutureProvider<void> appStartupProvider = FutureProvider<void>((
  Ref ref,
) async {
  const Duration minimumSplashDuration = Duration(milliseconds: 700);
  final Stopwatch clock = Stopwatch()..start();

  try {
    // `listen`, not `read`: during the splash nothing else subscribes to the
    // auth stream (the router short-circuits on `starting`), and Riverpod
    // pauses an unlistened provider — so a plain `read(...future)` never
    // completed and the app sat on the splash forever. `listen` keeps the
    // stream live without rebuilding startup on later auth changes.
    final AppUser? user = await ref
        .listen<Future<AppUser?>>(authStateProvider.future, (_, _) {})
        .read();
    if (user == null) {
      await ref.read(restoreSessionProvider)();
    }
  } on Object catch (error, stackTrace) {
    // Startup must always complete. A failure here just means "show login".
    AppLogger.w('Startup session check failed', error, stackTrace);
  }

  final Duration remaining = minimumSplashDuration - clock.elapsed;
  if (remaining > Duration.zero) {
    await Future<void>.delayed(remaining);
  }
});

// -----------------------------------------------------------------------------
// Actions
// -----------------------------------------------------------------------------

/// Drives the sign-in / sign-out buttons.
///
/// The state is `AsyncValue<void>`: `loading` disables the button, `error`
/// carries a [Failure] the UI can render as-is. The session itself is *not*
/// stored here — that lives in [authStateProvider], so there is exactly one
/// source of truth and no chance of the two disagreeing.
class AuthController extends AsyncNotifier<void> {
  @override
  FutureOr<void> build() {}

  Future<void> signInWithGoogle() async {
    if (state.isLoading) {
      return;
    }
    state = const AsyncValue<void>.loading();

    try {
      await ref.read(signInWithGoogleProvider)();
      state = const AsyncValue<void>.data(null);
    } on Object catch (error, stackTrace) {
      final Failure failure = mapExceptionToFailure(error);

      if (failure is CancelledFailure) {
        // The user chose to back out. Returning to idle keeps the screen
        // silent instead of accusing them of an error.
        AppLogger.d('Sign-in cancelled by user');
        state = const AsyncValue<void>.data(null);
        return;
      }

      // debugDetail is built from SDK codes and messages only — never from
      // the account's email or uid — so it is safe at error level.
      AppLogger.e('Sign-in failed: ${failure.debugDetail}', error, stackTrace);
      state = AsyncValue<void>.error(failure, stackTrace);
    }
  }

  Future<void> signOut() async {
    if (state.isLoading) {
      return;
    }
    state = const AsyncValue<void>.loading();

    try {
      await ref.read(signOutProvider)();
      state = const AsyncValue<void>.data(null);
    } on Object catch (error, stackTrace) {
      AppLogger.e('Sign-out failed', error, stackTrace);
      state = AsyncValue<void>.error(mapExceptionToFailure(error), stackTrace);
    }
  }

  /// Clears a displayed error without retrying.
  void dismissError() {
    if (state.hasError) {
      state = const AsyncValue<void>.data(null);
    }
  }
}

final AsyncNotifierProvider<AuthController, void> authControllerProvider =
    AsyncNotifierProvider<AuthController, void>(AuthController.new);
