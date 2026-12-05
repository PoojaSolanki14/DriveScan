import 'dart:io' show Platform;

import 'package:drivescan/app/constants.dart';
import 'package:drivescan/core/exceptions/app_exception.dart';
import 'package:drivescan/core/storage/drive_storage_provider.dart';
import 'package:drivescan/core/utils/app_logger.dart';
import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';

/// Wraps the Google Identity Services flow (`google_sign_in` 7.x).
///
/// The 7.x API is a hard break from 6.x: there is no `signIn()`, the plugin is
/// a singleton that must be `initialize()`d before use, and — importantly —
/// *authentication* (proving who the user is) is now separate from
/// *authorization* (getting scoped access tokens). Phase 1 only needs the
/// former; Drive scopes are requested through `authorizationClient`, on
/// demand, when the user first saves to Drive (see [accessToken]).
class GoogleAuthDataSource implements DriveAccessTokenSource {
  GoogleAuthDataSource({GoogleSignIn? googleSignIn})
    : _googleSignIn = googleSignIn ?? GoogleSignIn.instance;

  final GoogleSignIn _googleSignIn;

  /// `initialize()` must run exactly once before any other call, and it is not
  /// idempotent-safe to race. Holding the Future (rather than a bool) means
  /// concurrent callers await the same initialisation instead of starting a
  /// second one.
  Future<void>? _initialization;

  Future<void> _ensureInitialized() {
    return _initialization ??= _initialize();
  }

  Future<void> _initialize() async {
    // Fail with the actual cause rather than letting the platform return a
    // bare "sign_in_failed, 10", which is the single most misleading error in
    // Google Sign-In and sends people hunting for SHA-1 problems that do not
    // exist.
    if (AppConstants.googleServerClientId.isEmpty) {
      throw const GoogleSignInFailedException(
        'No Web OAuth client id is configured. Enable Google as a sign-in '
        'provider in the Firebase console, re-download '
        'google-services.json, and set AppConstants.googleServerClientId '
        'to the client_type 3 entry.',
        code: 'missing_server_client_id',
      );
    }

    try {
      await _googleSignIn.initialize(
        // Android has no client id of its own — it is matched by package name
        // + SHA-1 — so only iOS supplies one. It is passed explicitly rather
        // than left to the plugin's GoogleService-Info.plist lookup: that plist
        // is not part of the Xcode target, and without either source the iOS
        // SDK aborts on the first sign-in attempt.
        clientId: defaultTargetPlatform == TargetPlatform.iOS
            ? AppConstants.googleIosClientId
            : null,
        // serverClientId is the Web client id. Android needs it to receive an
        // ID token that Firebase will accept; without it `idToken` comes back
        // null and the Firebase exchange fails with a confusing
        // `invalid-credential`. iOS accepts it too and it does no harm there.
        serverClientId: AppConstants.googleServerClientId,
      );
    } on Object catch (error, stackTrace) {
      // Do not cache a failed initialisation — a transient failure should not
      // permanently break sign-in for the rest of the process lifetime.
      _initialization = null;
      throw GoogleSignInFailedException(
        'Google Sign-In failed to initialize',
        cause: error,
        stackTrace: stackTrace,
      );
    }
  }

  /// Shows the Google account picker and returns the resulting ID token.
  ///
  /// Throws [SignInCancelledException] when the user dismisses the sheet.
  Future<String> authenticate() async {
    await _ensureInitialized();

    if (!_supportsInteractiveAuthentication) {
      throw const GoogleSignInFailedException(
        'Interactive Google Sign-In is not supported on this platform',
        code: 'unsupported_platform',
      );
    }

    try {
      final GoogleSignInAccount account = await _googleSignIn.authenticate(
        scopeHint: AppConstants.baseScopes,
      );

      final String? idToken = account.authentication.idToken;
      if (idToken == null || idToken.isEmpty) {
        // Nearly always a configuration problem rather than a runtime one:
        // a missing/incorrect serverClientId, or a SHA-1 that is not
        // registered for this package name in the Google Cloud console.
        throw const GoogleSignInFailedException(
          'Google returned no ID token. Check that the Web client id is '
          'correct and that this build signing certificate SHA-1 is '
          'registered for the package name.',
          code: 'missing_id_token',
        );
      }

      // No email here: logs leave the device in bug reports and, from Phase 9,
      // Crashlytics.
      AppLogger.i('Google authentication succeeded');
      return idToken;
    } on GoogleSignInException catch (error, stackTrace) {
      throw _mapGoogleException(error, stackTrace);
    }
  }

  /// Restores a previous session without showing UI, if the platform can.
  ///
  /// Returns `null` when there is nothing to restore. Note the platform method
  /// returns a *nullable Future* — `null` there means "this platform cannot
  /// answer synchronously", which we also treat as "no session".
  Future<String?> attemptSilentAuthentication() async {
    await _ensureInitialized();

    try {
      final Future<GoogleSignInAccount?>? attempt = _googleSignIn
          .attemptLightweightAuthentication();
      if (attempt == null) {
        return null;
      }
      final GoogleSignInAccount? account = await attempt;
      return account?.authentication.idToken;
    } on GoogleSignInException catch (error, stackTrace) {
      // Silent restore is best-effort by definition. Anything other than a
      // real configuration error should fall through to the login screen
      // quietly rather than surfacing a scary message on a cold start.
      if (error.code == GoogleSignInExceptionCode.clientConfigurationError ||
          error.code == GoogleSignInExceptionCode.providerConfigurationError) {
        throw _mapGoogleException(error, stackTrace);
      }
      AppLogger.d('Silent Google authentication unavailable: ${error.code}');
      return null;
    }
  }

  /// Never throws. Initialisation sits inside the `try` too: a plugin that
  /// cannot even initialise has no cached account to clear, and must not stop
  /// the caller from ending the Firebase session.
  Future<void> signOut() async {
    try {
      await _ensureInitialized();
      await _googleSignIn.signOut();
    } on Object catch (error, stackTrace) {
      // Never block logout on this. The Firebase sign-out is what actually
      // ends the session; failing to clear Google's account cache only means
      // the picker pre-selects the last account next time.
      AppLogger.w('Google signOut failed', error, stackTrace);
    }
  }

  /// Never throws, for the same reason as [signOut].
  Future<void> disconnect() async {
    try {
      await _ensureInitialized();
      await _googleSignIn.disconnect();
    } on Object catch (error, stackTrace) {
      AppLogger.w('Google disconnect failed', error, stackTrace);
    }
  }

  /// Access token for the Drive scope, requested incrementally.
  ///
  /// Asking for Drive at sign-in would put a "see your files" consent in
  /// front of someone who only wanted to scan; asking at the first upload
  /// makes the reason obvious.
  @override
  Future<String?> accessToken({required bool interactive}) async {
    await _ensureInitialized();
    final GoogleSignInAuthorizationClient client =
        _googleSignIn.authorizationClient;
    try {
      final GoogleSignInClientAuthorization? existing = await client
          .authorizationForScopes(DriveStorageProvider.scopes);
      if (existing != null || !interactive) {
        return existing?.accessToken;
      }
      final GoogleSignInClientAuthorization granted = await client
          .authorizeScopes(DriveStorageProvider.scopes);
      return granted.accessToken;
    } on GoogleSignInException catch (error, stackTrace) {
      throw _mapGoogleException(error, stackTrace);
    }
  }

  @override
  Future<void> invalidate(String token) async {
    try {
      await _googleSignIn.authorizationClient.clearAuthorizationToken(
        accessToken: token,
      );
    } on Object catch (error, stackTrace) {
      // Worst case the retry replays the stale token and the request fails
      // with a normal auth error — nothing to escalate here.
      AppLogger.w('Clearing Drive token failed', error, stackTrace);
    }
  }

  bool get _supportsInteractiveAuthentication {
    if (kIsWeb) {
      // On web, GIS uses a rendered button rather than a programmatic call.
      return false;
    }
    return Platform.isAndroid || Platform.isIOS || Platform.isMacOS;
  }

  AppException _mapGoogleException(
    GoogleSignInException error,
    StackTrace stackTrace,
  ) {
    final String detail = error.description ?? error.toString();

    // Credential Manager reports a misconfigured OAuth client (unregistered
    // SHA-1, wrong package) as `canceled`, indistinguishable from the user
    // closing the sheet. The description is the only clue — e.g.
    // "[16] Account reauth failed" — so it is always logged. It carries SDK
    // codes, not account details.
    AppLogger.d('Google sign-in ended: ${error.code.name} — $detail');

    // The 7.x enum name *is* the code. Mapping it straight through keeps
    // failure.dart matching on the vocabulary the plugin actually emits, not
    // on 6.x PlatformException strings that can no longer occur.
    return switch (error.code) {
      // "[16] Account reauth failed" arrives as `canceled`, but the user
      // picked an account — Google rejected the app's OAuth setup. Surfacing
      // it as a config error shows a message instead of silently doing
      // nothing, which is what a real cancel does.
      GoogleSignInExceptionCode.canceled when detail.contains('[16]') =>
        GoogleSignInFailedException(
          detail,
          code: GoogleSignInExceptionCode.clientConfigurationError.name,
          cause: error,
          stackTrace: stackTrace,
        ),
      GoogleSignInExceptionCode.canceled => const SignInCancelledException(),

      // "Interrupted" covers the user swiping the Credential Manager sheet
      // away as well as the activity being destroyed mid-flow. Neither is
      // worth an error banner.
      GoogleSignInExceptionCode.interrupted => const SignInCancelledException(
        'Sign-in was interrupted',
      ),

      GoogleSignInExceptionCode.providerConfigurationError ||
      GoogleSignInExceptionCode.clientConfigurationError ||
      GoogleSignInExceptionCode.uiUnavailable ||
      GoogleSignInExceptionCode.userMismatch ||
      GoogleSignInExceptionCode.unknownError => GoogleSignInFailedException(
        detail,
        code: error.code.name,
        cause: error,
        stackTrace: stackTrace,
      ),
    };
  }
}
