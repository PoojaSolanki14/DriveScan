/// Application-wide constant values.
///
/// Anything that is a compile-time literal and shared across features belongs
/// here. Values that vary per environment (API keys, project ids) live in the
/// generated `firebase_options.dart` or are injected at build time instead.
library;

abstract final class AppConstants {
  const AppConstants._();

  // ---------------------------------------------------------------------------
  // Identity
  // ---------------------------------------------------------------------------

  static const String appName = 'DriveScan';
  static const String appTagline = 'Scan PDFs & Save to Google Drive';

  // ---------------------------------------------------------------------------
  // Legal
  // ---------------------------------------------------------------------------

  static const String termsUrl = 'https://drivescan.app/terms';
  static const String privacyUrl = 'https://drivescan.app/privacy';

  // ---------------------------------------------------------------------------
  // Google OAuth
  // ---------------------------------------------------------------------------

  /// The **Web** OAuth client id from the Google Cloud project backing
  /// Firebase. On Android this is passed as `serverClientId` so that Google
  /// Identity Services returns an ID token Firebase can verify — Android
  /// clients alone cannot mint one.
  ///
  /// Safe to keep in source: a client id is public by design, it is not a
  /// secret. Access is gated by the package name + SHA-1 registered in the
  /// Google Cloud console.
  ///
  /// Belongs to Firebase project `drivescan-app-2026`. Firebase mints this
  /// client only once Google is enabled as a sign-in provider in the console —
  /// before that, `google-services.json` carries an empty `oauth_client`
  /// array, which is the real cause of the misleading `sign_in_failed, 10`.
  static const String googleServerClientId =
      '886904998382-5nafhd36e4mfkga08pklj96dac55vscb.apps.googleusercontent.com';

  /// The **iOS** OAuth client id — `CLIENT_ID` in
  /// `ios/Runner/GoogleService-Info.plist`. Passed to `initialize()` on iOS
  /// because that plist is not bundled into the app target, and the generated
  /// `DefaultFirebaseOptions.ios` does not carry an `iosClientId` to read it
  /// from. Its reversed form must match the URL scheme and `GIDClientID` in
  /// `ios/Runner/Info.plist`; if the plist is ever re-downloaded, update all
  /// three together.
  static const String googleIosClientId =
      '886904998382-9enr1hg7rqbb5m9uo8ue4mao8tshc57t.apps.googleusercontent.com';

  /// Scopes requested at sign-in time.
  ///
  /// Deliberately minimal: Phase 1 only needs identity. Drive scopes are
  /// requested incrementally in Phase 4, at the moment the user first uploads,
  /// which is both better UX and required for Google's OAuth verification.
  static const List<String> baseScopes = <String>['email', 'profile'];

  // ---------------------------------------------------------------------------
  // Storage keys
  // ---------------------------------------------------------------------------

  /// Key for the persisted [ThemeMode] preference.
  /// This is a *device* preference, not a user one, so sign-out keeps it.
  static const String kThemeModeKey = 'pref.theme_mode';

  /// Secure-storage keys that belong to the signed-in account and are deleted
  /// on sign-out. Opt-in rather than wiping everything: a blanket clear also
  /// took device preferences like [kThemeModeKey] with it, while the live
  /// theme stayed cached in memory until the next cold start. Empty until a
  /// feature stores per-account data (e.g. the Drive folder in Phase 4).
  static const List<String> userScopedStorageKeys = <String>[];

  // ---------------------------------------------------------------------------
  // Layout
  // ---------------------------------------------------------------------------

  /// Widest a single column of content is allowed to grow. Beyond this,
  /// content is centred rather than stretched — keeps tablets and unfolded
  /// foldables readable instead of letterboxed.
  static const double maxContentWidth = 480;

  /// Breakpoint above which we treat the window as a tablet-class layout.
  static const double tabletBreakpoint = 600;

  static const double screenPadding = 24;
  static const double cardRadius = 20;
}
