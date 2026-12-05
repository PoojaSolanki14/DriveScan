# DriveScan — Project Handoff Notes

Written 2026-12-05 for a future AI assistant with no other context. Everything here was checked against the files in `D:\FlutterProjects\drivescan`. `README.md` in the same folder is long and accurate. Read it too, especially the sections on the scanner, the PDF engine and Google Drive.

---

## 1. Overview

**What it does:** "Scan documents to PDF and save them straight to Google Drive." The user signs in with Google and scans pages. Pages come from the Google ML Kit document scanner on Android, or from an in-app camera or the gallery as a fallback. The user can crop, apply a perspective fix, filter, rotate, reorder, duplicate and delete pages, then export them as a PDF. PDFs are stored **encrypted on the device** in a simple folder library. From there a user can view, share, print, open in another app, rename, move, edit pages and upload to Google Drive.

**Target users:** People scanning personal paperwork such as IDs, bills, receipts, contracts and bank statements, mainly on Android phones. The code comments say the app is built for privacy: it uses FLAG_SECURE, encrypts files at rest and asks for the smallest Drive scope.

**Status / maturity:** The README says "**Phase 4 complete**".

| Phase | Scope | State |
|---|---|---|
| 1 | Foundation + Google/Firebase auth | Done |
| 2 | Scanner: crop, perspective, multi-page, filters | Done |
| 3 | PDF engine, page editor, storage abstraction | Done |
| 4 | Google Drive upload + document library (folders, search) | Done |
| 5 | OCR | Not started |
| 6 | Dashboard & history (tags, favourites, recent, storage manager) | Not started (basic folders and name search already exist) |
| 7 | Offline sync | Not started |
| 8 | Premium features (e.g. PDF password protection) | Not started. No billing code exists. |
| 9 | Testing & Play Store release (Crashlytics planned) | Not started |

- No `TODO`/`FIXME` markers exist. Future work appears only as "Phase N" comments:
  - `lib/core/utils/app_logger.dart:34`: "Phase 9: forward to Crashlytics here."
  - `lib/main.dart:17`: zone and error handlers will point at Crashlytics in Phase 9.
  - `lib/features/scanner/domain/entities/scan_filter.dart:17`: B&W filter "destined for OCR in Phase 5".
- **Git state:** there is one commit, `2496b71` "DriveScan: document scanner with PDF export and Google Drive upload". About 130 working-tree changes are **uncommitted**. Several of them are whole features or files that git does not track yet:
  - `lib/app/app_shell.dart`
  - `lib/core/security/` (encryption)
  - `lib/features/settings/`
  - `lib/features/documents/presentation/widgets/`
  - `document_actions.dart`
  - `folder_screen.dart`
  - `save_success_screen.dart`
  - `tool/`
  - new launcher icons
  - several tests

  **Commit these before doing anything else.** Do not commit `android/key.properties`; `.gitignore` already excludes it.

---

## 2. Tech stack

- **Flutter** 3.44.8 stable according to the README (`.metadata` revision `66dd93f9…`, channel stable). **Dart SDK `^3.12.0`**, and this is a hard floor because `json_serializable` 6.14 and `build_runner` need analyzer ≥10. **JDK 17.**
- **Platforms:** Android is the main one. iOS is configured: `ios/Runner/GoogleService-Info.plist` and `Info.plist` exist, and the iOS client id is in constants. No web or desktop work was found.
- **State management:** **Riverpod 3 (`flutter_riverpod ^3.3.2`)**, with providers **written by hand**. There is **no** `riverpod_generator` and **no** `riverpod_lint`; they were left out on purpose because of analyzer version conflicts. `pubspec.yaml` and the README explain why.
- **Navigation:** `go_router ^17.3.0` handles top-level routes. Full-screen flows use plain `Navigator.push(MaterialPageRoute)` on the root navigator.
- **Models:** `freezed` **pinned at exactly `3.2.5`** (do not caret it) + `freezed_annotation`, `json_serializable`/`json_annotation`, and `build_runner`.
- **Backend:**
  - **Firebase Auth only**, via `firebase_core` and `firebase_auth`.
  - **No Firestore, no Firebase Storage use, no Cloud Functions.** `storageBucket` appears only because `firebase_options.dart` is generated.
  - **No Crashlytics or Analytics yet.**
  - **No ads and no in-app billing.**
- **Google APIs:** `google_sign_in ^7.2.0` (the Google Identity Services API, with authentication separate from authorization). Drive v3 is reached through `googleapis ^17.0.0` and `http`, using only the `drive.file` scope.

| Package | Purpose |
|---|---|
| `flutter_secure_storage` | Preferences (theme) and the AES document key, held in the Keystore or Keychain |
| `cryptography`, `cryptography_flutter` | AES-256-GCM encryption of stored PDFs |
| `connectivity_plus` | Online check before silent re-auth and Drive upload |
| `package_info_plus` | Version string on the login and settings screens |
| `url_launcher` | Terms and privacy links |
| `google_fonts` | Plus Jakarta Sans text theme |
| `flutter_svg` | Official Google "G" logo |
| `google_mlkit_document_scanner` | Android scanner engine (Google's full-screen UI) |
| `camera`, `permission_handler`, `image_picker` | Fallback in-app camera engine and gallery import |
| `image` | Pure-Dart perspective warp, rotation and filters, run in isolates |
| `path_provider`, `uuid` | File paths and ids |
| `photo_view` | Zoomable page preview |
| `pdf` (+ `vector_math`) | PDF **writer**: JPEG passthrough, watermark |
| `pdfrx` | PDF **viewer** and lossless merge/split (PDFium, MIT). Replaced Syncfusion, which has licence limits. |
| `printing`, `share_plus`, `open_filex` | Print, share, open-with |
| `logger` | `AppLogger` |
| `intl` | Date formatting |

Lints: `flutter_lints` plus a strict set in `analysis_options.yaml`:
- strict-casts, strict-inference and strict-raw-types are on
- `unawaited_futures` is an **error**
- `prefer_single_quotes`, `require_trailing_commas`, `always_declare_return_types` and `directives_ordering` are on
- generated `*.g.dart` and `*.freezed.dart` files are excluded

---

## 3. Identifiers

| Item | Value |
|---|---|
| App display name | `Drive Scan` (`AndroidManifest android:label`, `AppConstants.appName`) |
| Pub package name | `drivescan` (imports use `package:drivescan/...`) |
| Android applicationId / namespace | `com.drivescan.app` |
| iOS bundle id | `com.drivescan.app` (per README) |
| Version | `1.0.0+1` (pubspec) |
| minSdk | `maxOf(flutter.minSdkVersion, 23)`, so **23** at minimum |
| targetSdk / compileSdk | `flutter.targetSdkVersion` / `flutter.compileSdkVersion` (Flutter defaults) |
| Firebase project id | `drivescan-ps-2026` (project number 674736211850) |
| Firebase Android app id | `1:674736211850:android:7077a065c1640343c7aa73` (also in `firebase.json`) |
| Firebase iOS app id | `1:674736211850:ios:773c574e97f6b27cc7aa73` |
| API keys | present in `android/app/google-services.json`, `lib/firebase_options.dart`, `ios/Runner/GoogleService-Info.plist` |
| OAuth client ids (Web serverClientId + iOS) | present in `lib/app/constants.dart` (`googleServerClientId`, `googleIosClientId`); the iOS one is also in `ios/Runner/Info.plist` |
| Debug SHA-1 registered in Firebase | listed in README (machine-local) |
| Legal URLs | `https://drivescan.app/terms`, `https://drivescan.app/privacy` (constants) |
| Gradle plugins | AGP 8.11.1, Kotlin 2.2.20, google-services 4.4.4 (`android/settings.gradle.kts`) |

---

## 4. Architecture & folder structure

The app follows Clean Architecture with one folder per feature. Each feature has `data/` (datasources and repository implementation), `domain/` (entities, repository interface, use cases) and `presentation/` (providers, screens, widgets), plus `services/` where heavy work happens. Dependencies only point inward, so `domain/` never imports `data/` or `presentation/`. Generated `*.freezed.dart` and `*.g.dart` files sit next to their sources and are git-ignored.

```
lib/
├── main.dart                     Entry: runZonedGuarded, error hooks, portrait lock, edge-to-edge,
│                                 Firebase.initializeApp (falls back to _StartupFailureApp), ProviderScope
├── firebase_options.dart         Generated by flutterfire (do not hand-edit)
├── app/
│   ├── app.dart                  DriveScanApp: MaterialApp.router, light/dark theme, textScaler clamp 0.85–1.4, PrivacyShield
│   ├── router.dart               AppRoute enum, AppFlowState, routerProvider (GoRouter + redirect), not-found screen
│   ├── app_shell.dart            Custom bottom bar: Home | raised gradient Scan button | Documents; fade-through tab stack
│   ├── theme.dart                AppTheme.light()/dark(), hand-tuned ColorSchemes (indigo seed 0xFF4F46E5), AppPalette ThemeExtension
│   └── constants.dart            AppConstants: name, URLs, OAuth client ids, scopes, storage keys, layout sizes
├── core/
│   ├── errors/failure.dart       Sealed-style Failure classes (user-facing) + mapExceptionToFailure()
│   ├── exceptions/app_exception.dart  AppException hierarchy thrown by data layer
│   ├── security/document_cipher.dart  AES-256-GCM DocumentCipher ("DSX1" header) + DocumentKeyStore (separate secure-storage namespace)
│   ├── services/connectivity_service.dart  hasConnection(), connectivityProvider
│   ├── storage/
│   │   ├── storage_provider.dart       StorageProvider interface; freezed StorageFolder, StoredFile, StorageQuota; StorageWriteMode
│   │   ├── local_storage_provider.dart Encrypted local files under <app docs>/DriveScan/…; folders; atomic writes; legacy-file encryption
│   │   ├── drive_storage_provider.dart Drive v3 REST impl of StorageProvider; DriveAccessTokenSource interface; moveByName
│   │   └── secure_storage_service.dart flutter_secure_storage wrapper for prefs
│   ├── utils/app_logger.dart     AppLogger.d/i/w/e (logger package)
│   ├── utils/friendly_date.dart  Human date strings
│   └── widgets/                  Shared UI: action_sheet (also showToast, confirmAction), adaptive_page_body,
│                                 animated_check, app_mark (AppMarkPainter = app logo), empty_state, google_logo,
│                                 inline_error_banner, motion (Motion durations/curves, FadeSlideIn, PressScale),
│                                 privacy_shield (iOS app-switcher cover), section_header, user_avatar
├── features/
│   ├── auth/
│   │   ├── data/datasource/firebase_auth_datasource.dart   Firebase sign-in with Google ID token
│   │   ├── data/datasource/google_auth_datasource.dart     google_sign_in 7.x; also implements DriveAccessTokenSource
│   │   ├── data/repository/auth_repository_impl.dart       signIn, silent restore, signOut, revokeAccess
│   │   ├── domain/entities/app_user.dart                   freezed AppUser (id, email, displayName, photoUrl…)
│   │   ├── domain/repository/auth_repository.dart
│   │   ├── domain/usecases/auth_usecases.dart              SignInWithGoogle, RestoreSession, SignOut, WatchAuthState
│   │   └── presentation/ providers/auth_providers.dart, screens/login_screen.dart, widgets/google_sign_in_button.dart
│   ├── scanner/
│   │   ├── domain/entities/      ScanPage, ScannerSession, CropPoints, CameraState (freezed), ScanFilter enum
│   │   ├── domain/repository/scanner_repository.dart; data/repository/scanner_repository_impl.dart
│   │   ├── services/             scanner_engine (interface), mlkit_scanner_engine, camera_scanner_engine, camera_service,
│   │   │                         crop_service (homography), filter_service, image_render_service (disk render cache),
│   │   │                         scanner_session_service (session dirs, 12h stale purge)
│   │   └── presentation/         scanner_launcher.dart (startScan), providers/scanner_providers.dart, camera_providers.dart,
│   │                             screens/ camera, crop, multi_page (editor), page_preview; widgets/ (overlay, toolbar,
│   │                             filter_selector, thumbnail_strip, edge_painter, capture_button, permission_card…)
│   ├── pdf/
│   │   ├── domain/entities/      PdfDocumentModel + PdfMetadata, WatermarkSettings/SignaturePlacement/PdfExportOptions,
│   │   │                         pdf_quality.dart (ScanQuality, CompressionLevel, SavePreset enums)
│   │   ├── domain/repository/pdf_repository.dart; data/repository/pdf_repository_impl.dart
│   │   ├── services/             pdf_service (writer, isolate, max 200 pages), pdf_page_ops_service (pdfrx merge/extract),
│   │   │                         share_service (share/print/open), local_file_resolver (decrypted temp copies + purge)
│   │   └── presentation/         providers/pdf_providers.dart; screens/ export, save_success, pdf_preview, pdf_page_editor;
│   │                             widgets/ quality_selector, signature_pad
│   ├── documents/presentation/   providers/documents_providers.dart (library, Drive connection + upload),
│   │                             document_actions.dart (open/share/upload/rename/move/delete/scanInto/deleteFolder),
│   │                             screens/ documents_screen, folder_screen; widgets/ document_card, folder_card, folder_picker
│   ├── home/presentation/screens/home_screen.dart       Greeting, scan card, Drive connect card, recent documents
│   ├── settings/presentation/screens/settings_screen.dart  Profile, appearance, Drive, privacy info, about, log out
│   └── splash/presentation/screens/splash_screen.dart
└── shared/providers/
    ├── theme_provider.dart       ThemeController (AsyncNotifier<ThemeMode>), themeModeProvider
    └── app_info_provider.dart    packageInfoProvider, appVersionProvider
```

### Startup flow
1. `main()` sets up error handlers, initializes Firebase and runs `ProviderScope(DriveScanApp)`.
2. `routerProvider` starts at `/splash`.
3. `appStartupProvider` (a FutureProvider) waits for the first Firebase auth event. If there is no user, it tries a silent Google re-auth (only when online and not explicitly signed out). The splash stays up for at least 700 ms.
4. `appFlowStateProvider` → `starting | signedIn | signedOut`. A `_RouterRefreshNotifier` listens to it, and `redirect` sends the user to `/splash`, `/login` or `/` (home).

### Routes (go_router, `AppRoute` enum in `lib/app/router.dart`)
- `/splash` → SplashScreen
- `/login` → LoginScreen
- `/settings` → SettingsScreen. Uses the root navigator and is not a tab. Opened from the avatar on Home with `context.pushNamed(AppRoute.settings.name)`.
- `StatefulShellRoute` (rendered by `AppShell`):
  - branch 0 `/` → HomeScreen
  - branch 1 `/documents` → DocumentsScreen
- `errorBuilder` → `_NotFoundScreen`
- **Everything else is imperative**, using `Navigator.of(context, rootNavigator: true).push(MaterialPageRoute(...))`:
  - CameraScreen, CropScreen, MultiPageScreen, PagePreviewScreen
  - ExportScreen, SaveSuccessScreen
  - PdfPreviewScreen, PdfPageEditorScreen
  - FolderScreen

### Key providers
- **auth:** `authStateProvider` (StreamProvider<AppUser?>), `currentUserProvider`, `authStatusProvider`, `appStartupProvider`, `authControllerProvider`
- **app:** `routerProvider`, `appFlowStateProvider`, `themeProvider`/`themeModeProvider`
- **scanner:**
  - engine and capabilities: `scannerEngineProvider`, `scannerCapabilitiesProvider`, `mlKitAvailabilityProvider`
  - session: `scannerRepositoryProvider`, `scannerSessionProvider` (ScannerSessionController, serialised operations), `scanPagesProvider`, `selectedPageIndex…`
  - errors and rendering: `scannerFailureProvider`, `pageRenderProvider` (family)
  - camera: `cameraPermission…`, `cameraSession…`
- **pdf:** `pdfRepositoryProvider`, `pdfExportProvider` (PdfExportSettings), `scanTargetFolderProvider`, `estimatedSizeProvider` (family), `pdfExportRunnerProvider` (ExportIdle/InProgress/Succeeded/Failed), `documentBytesProvider`
- **documents:**
  - library: `documentsProvider`, `documentLibraryProvider` (both autoDispose), `vaultMaintenanceProvider`
  - Drive: `driveStorageProvider`, `driveConnectionProvider`, `driveUploadProvider`
- **core:** `localStorageProvider`, `secureStorageServiceProvider`, `documentCipherProvider`, `connectivityServiceProvider`/`connectivityProvider`, `localFileResolverProvider`, `shareServiceProvider`

### Error handling
- Data sources throw `AppException` subclasses, which carry SDK detail and are never shown to the user.
- `mapExceptionToFailure()` in `core/errors/failure.dart` is the **only** place that translates them into `Failure` subclasses, which carry a plain-language `message` plus a `debugDetail`.
- The UI shows `failure.message`.
- `CancelledFailure` is always handled quietly: the state goes back to idle and no error is shown.

---

## 5. Features

- **Login:** a single "Continue with Google" button. The login screen handles five states: idle, in-flight, failed, cancelled and offline. The flow goes from the GIS ID token to Firebase `signInWithCredential`. Sign-in asks only for `email` and `profile`.
- **Splash:** a gradient screen shown while the session is resolved.
- **Home tab:** a greeting, the Scan card, a "Connect" card for Drive when Drive is not connected, and recent documents. The avatar opens Settings.
- **Bottom bar (AppShell):** Home and Documents tabs with a raised Scan button in the middle. The Scan button calls `scanInto(context, ref, StorageFolder.root)`. Switching tabs invalidates `documentsProvider`.
- **Scanning** (`startScan` in `scanner_launcher.dart`):
  - On Android, **ML Kit** shows Google's own UI and returns finished pages (auto capture, edge detection, perspective).
  - If ML Kit is unavailable, or on iOS, the app uses its own `CameraScreen`. It has flash, camera switching and gallery import, but no live edge detection. Manual crop happens in `CropScreen` (four corners stored in normalised coordinates, then a homography warp capped at 2400px).
  - Both paths end at **MultiPageScreen**, which lets the user:
    - add pages, reorder, rotate, duplicate and delete
    - crop a page and set a filter per page or for all pages
    - open a zoomable full-screen preview
  - Filters: Original, Auto (magicColor), Black & white, Gray, Photo, Receipt, Sharper text.
  - Editing is non-destructive: the source file stays untouched and renders go to a disk cache keyed by `renderSignature`.
  - Session files live in one directory per session. Sessions older than 12 hours are purged when a new scan starts.
- **Export** (`ExportScreen`):
  - Title (with a suggested default) and folder.
  - Presets: Best quality, Balanced, Smallest file.
  - ScanQuality: High (2400px, q92), Medium (1700px, q82), Low (1100px, q68).
  - CompressionLevel: None, Balanced, Maximum.
  - Estimated size.
  - "More options": a text watermark (**Latin-1 only**, validated) and a drawn signature (`SignaturePad`, placed on a page).
  - Writes the PDF with `PdfService` in one isolate, using JPEG passthrough, A4-fitted pages and a 200-page maximum. The result is saved to encrypted local storage.
  - Then **SaveSuccessScreen** offers View PDF, Share, Google Drive and Done.
- **PDF viewer** (`PdfPreviewScreen`, pdfrx):
  - Bottom actions: Share, Drive (shows "Saving…" while uploading, then "In Drive"), Print and More.
  - More menu: Edit pages, Open in another app.
- **Page editor** (`PdfPageEditorScreen`):
  - Reorder, delete, duplicate and extract pages. Every change is a list of page numbers, applied with `PdfRepository.reorderPages`/`extractPages` (lossless, through pdfrx).
  - Nothing is written until the user commits.
- **Documents tab:**
  - Folders come first, sorted alphabetically and including empty ones, then unfiled documents.
  - A search bar searches by name.
  - Tapping a folder opens `FolderScreen`, and scanning from there saves into that folder.
  - Per-document action sheet: Open, Share, Save to Google Drive, Move to folder, Rename, Delete.
  - `folder_picker.dart` can create new folders.
  - An empty folder can be deleted. A folder that still has documents cannot.
- **Google Drive** (`DriveStorageProvider`):
  - Scope is `drive.file` only, with incremental consent requested on first upload or on "Connect".
  - Files go under `DriveScan/<same folder segments>`, and app folders carry the `appProperties` marker `drivescan`.
  - Upload uses overwrite mode, so saving again updates the same Drive file.
  - A 401 response clears the cached token and retries once. Query strings are escaped.
  - Moving a document locally also tries to move the Drive copy, in the background (`moveByName`).
  - **Deleting a document locally does not delete the Drive copy**; the UI says so.
- **Settings:**
  - Profile card.
  - Appearance: System, Light or Dark, saved in secure storage under `pref.theme_mode`.
  - Google Drive: Connected or Not connected, plus a Connect button.
  - Privacy & security: information tiles for "Encrypted storage" and "Offline first".
  - About: terms, privacy and version.
  - Log out, with a confirmation dialog.
- **Privacy:**
  - Android: `FLAG_SECURE` is set in `MainActivity.kt`, which blocks screenshots and blanks the Recents thumbnail.
  - iOS: `PrivacyShield` covers the app while it is in the background.
  - `android:allowBackup="false"`.
  - Encryption at rest is described in section 6.
- **Launcher icon:** drawn in code by `AppMarkPainter` and generated with `tool/icons/generate_icons.dart`.

---

## 6. Data

- **Firestore:** **not used.** The project has no `cloud_firestore` dependency, no collections and no `firestore.rules`. `firebase.json` only holds the flutterfire platform config, with no rules or hosting. `AppUser.id` (the Firebase UID) is noted in comments as "safe to use as a Firestore document id in later phases".
- **Local document storage:** `LocalStorageProvider` writes to `<getApplicationDocumentsDirectory()>/DriveScan/<folder segments>/<name>.pdf`.
  - Older folders are named by year and month, for example `2026/September`. Users can also create named folders.
  - Files are **AES-256-GCM encrypted**. The layout is the `DSX1` magic, a 12-byte nonce, the ciphertext and a 16-byte tag.
  - The key is 32 random bytes in flutter_secure_storage, kept apart from other prefs:
    - Android: namespace `drivescan_vault`, `resetOnError: false`
    - iOS: account `drivescan_vault`, `first_unlock_this_device`
    - key name: `documents.aes256`
  - **Losing this key makes every document unreadable.** Never change it or wipe it casually.
  - Writes are atomic: the data goes to a temp file with the `.drivescan-tmp` suffix, which is then renamed into place.
  - Names are made unique, for example `Name (2).pdf`, unless overwrite mode is used.
  - `encryptLegacyFiles()` encrypts plaintext files left by older builds.
  - `LocalFileResolver` makes decrypted temp copies for share and open-with, and `purgeSharedCopies()` deletes them on the next launch. Both run in `vaultMaintenanceProvider`.
- **Scanner temp files:** each session has its own directory (`ScannerSession.directoryPath`) and is purged after 12 hours.
- **Secure prefs** (`SecureStorageService`): only `pref.theme_mode`. `AppConstants.userScopedStorageKeys` is empty; it lists the keys to delete on sign-out. Auth tokens are **not** stored by the app; Firebase keeps its own.
- **No document metadata database.** The library is built by listing the filesystem. `PdfMetadata` has `keywords`, `version` and `source` fields, but no store exists for them yet.
- **Security rules:** none, because there is no Firestore or Firebase Storage.

---

## 7. Build & run

```bash
flutter pub get
dart run build_runner build --delete-conflicting-outputs   # REQUIRED: *.freezed.dart / *.g.dart are git-ignored
flutter run
flutter test                                               # unit + widget tests in test/
flutter analyze

flutter build apk --release
flutter build appbundle --release                          # AAB for Play
```

- **Signing:** `android/app/build.gradle.kts` reads `android/key.properties`, which is git-ignored and holds `storeFile`, `storePassword`, `keyAlias` and `keyPassword`. If that file is missing, the release build falls back to the **debug** keystore.
- **Warning about the keystore path:** the current `key.properties` `storeFile` points to `D:/FlutterPortfolioWebsite/keys/portfolio-release.jks`. That is a keystore in a *different project*, not the `../keystore/drivescan-release.jks` the README describes, and `android/keystore/` does not exist. Decide on a dedicated DriveScan release keystore before the first Play upload, because the upload key cannot be changed casually afterwards.
- Register the release SHA-1 (and later the Play App Signing SHA-1) in Firebase, or Google sign-in fails with a misleading "cancelled" or `sign_in_failed, 10`:
  ```bash
  cd android && ./gradlew signingReport
  firebase apps:android:sha:create 1:674736211850:android:7077a065c1640343c7aa73 <SHA1>
  ```
- **Release build settings:** `isMinifyEnabled = true` and `isShrinkResources = true`. `proguard-rules.pro` contains only `-dontwarn` lines for firebase, gms and androidx.credentials.
- `android/gradle.properties` sets `-Xmx8G`, `android.builtInKotlin=false` and `android.newDsl=false` (both added by the Flutter migrator).
- **Firebase reconfiguration:** `flutterfire configure` rewrites `firebase.json`, `google-services.json`, `GoogleService-Info.plist` and `firebase_options.dart`. **You must update by hand** `AppConstants.googleServerClientId`/`googleIosClientId` and `GIDClientID` + the URL scheme in `ios/Runner/Info.plist`.
- **One-time Google Cloud setup:** enable the Drive API, add the `drive.file` scope on the OAuth consent screen, and add test users while the app is in Testing mode.
- **Scripts in `tool/`:** `flutter test tool/icons/generate_icons.dart` regenerates every Android mipmap (legacy, adaptive foreground, monochrome), every iOS AppIcon size, and `tool/icons/preview_1024.png` from `AppMarkPainter`.
- `android/.kotlin/errors/` holds 25 old "Daemon compilation failed" logs. They are noise from Kotlin daemon crashes and can be deleted.

---

## 8. Known issues, TODOs, next steps

**Known limitations (documented in the README or code):**
- Watermarks are Latin-1 only, because the standard PDF fonts are used. Devanagari, CJK and Arabic would need an embedded TTF, which adds several MB.
- PDF password protection is not possible with the current libraries. It is deferred to Phase 8.
- The "signature" is a drawn image only. It is not a cryptographic signature.
- The in-app camera fallback has no live edge detection or auto-capture.
- Documents are stored in app-private storage, not the user-visible Documents folder. A "Save to Downloads" option through MediaStore is a suggested addition.
- Deleting a document locally does not delete the Drive copy. Moving does try to sync, but in the background and on a best-effort basis.
- Only local documents are listed. The app cannot browse Drive or pull files back down; that is Phase 7 offline sync.
- The debug SHA-1 is machine-local, so sign-in breaks on a new machine until that machine's SHA-1 is registered.

**Code that exists but is not wired to UI:**
- `PdfRepository.merge` / `PdfPageOpsService.merge`: there is no merge screen.
- `AuthRepository.revokeAccess()`: there is no "remove account" button.
- `StorageProvider.quota()`: there is no storage manager UI.

**Housekeeping:**
- Commit the ~130 uncommitted changes.
- Choose a proper DriveScan release keystore.
- Delete the `android/.kotlin/errors` logs.
- The legal URLs (`drivescan.app/terms`, `/privacy`) must actually be live before Play release.

**Suggested next steps (from the roadmap):**
1. Phase 5, OCR: for example `google_mlkit_text_recognition`. The Black & white filter is already meant for this.
2. Phase 6: tags, favourites, recents and a storage manager, which can use `quota()` and `PdfMetadata.keywords`.
3. Phase 7: sync and Drive browsing.
4. Phase 8: premium features (billing, password-protected PDFs).
5. Phase 9: Crashlytics at the `AppLogger.e` hook and in `main.dart`, a release keystore, Play listing and policies.
6. Optional: a merge-PDFs UI and a "Save to Downloads" action.

---

## 9. Instructions for the AI assistant

Follow the existing conventions exactly. The analyzer is strict, so run `flutter analyze` and `flutter test` after every change.

1. **Architecture:** put new code inside `lib/features/<feature>/{data,domain,presentation,services}`. `domain/` must not import `data/`, `presentation/` or any Firebase or SDK types; for example, `AppUser` is used instead of `firebase_auth.User`. Cross-feature code goes in `core/` (infrastructure) or `shared/providers/`.
2. **Riverpod 3, hand-written providers.** Do not add `riverpod_generator`, `riverpod_lint` or `@riverpod` annotations. Use explicitly typed top-level `final` providers, for example:
   ```dart
   final Provider<Foo> fooProvider = Provider<Foo>((Ref ref) => Foo(ref.watch(barProvider)));
   final AsyncNotifierProvider<FooController, Bar> fooControllerProvider =
       AsyncNotifierProvider<FooController, Bar>(FooController.new);
   ```
   - Controllers extend `Notifier`/`AsyncNotifier`.
   - Use `ref.watch` inside `build`, and `ref.read` inside action methods and callbacks.
   - Use `FutureProvider.autoDispose` for data that should re-read the disk, such as `documentsProvider`.
   - After any mutation, refresh lists with `ref.invalidate(documentsProvider)` or the `_refreshLibrary` helper.
   - Widgets are `ConsumerWidget`/`ConsumerStatefulWidget`.
3. **Explicit types everywhere:**
   - Lambda parameters are typed, as in `(BuildContext context)` and `(StoredFile f) => …`.
   - Collection literals are typed, as in `<Widget>[…]`.
   - Use `final` locals, single quotes and trailing commas, and put constructors first.
   - Use super parameters (`super.key`) and the newer private-field constructor form (`this._tokens`), which already appears in the code.
4. **Async discipline:** `unawaited_futures` is an error, so wrap fire-and-forget calls in `unawaited(...)`. Always check `context.mounted` after an `await` before using `context`.
5. **Errors:** throw `AppException` subclasses in the data and service layers, and convert them **only** with `mapExceptionToFailure()`. Show `failure.message` to users, and handle `CancelledFailure` quietly. Never put emails, UIDs or raw SDK text in user-facing copy or in error-level logs.
6. **Logging:** use `AppLogger.d/i/w/e`, never `print`.
7. **Models:** use `@freezed abstract class X with _$X` with `const factory`, add `const X._();` when the class has getters, and add `fromJson` where it is serialised. After editing a model, run `dart run build_runner build --delete-conflicting-outputs`. Keep `freezed` pinned at `3.2.5`.
8. **Storage:** never use `dart:io` `File` directly in features. Go through `StorageProvider` (`localStorageProvider`, `driveStorageProvider`), using `StoredFile` and `StorageFolder`. When a path is needed for share, print or open, use `localFileResolverProvider.pathFor(file)`, because files are encrypted. Never regenerate or wipe the document key.
9. **Navigation:**
   - Add top-level destinations to the `AppRoute` enum and to `router.dart`, then navigate by name with `context.goNamed`/`pushNamed`.
   - Push full-screen flows on the **root** navigator: `Navigator.of(context, rootNavigator: true).push(MaterialPageRoute<T>(...))`.
   - Start scans only through `startScan`/`scanInto`.
10. **Theming:**
    - Use `Theme.of(context).colorScheme` and `textTheme`. Do not hard-code colours.
    - Brand gradient, success colours and PDF red come from `AppPalette.of(context)`.
    - The font is Plus Jakarta Sans, set through `AppTheme._textTheme`.
    - Spacing and radius come from `AppConstants`: `screenPadding` 24, `cardRadius` 20, `maxContentWidth` 480 and `tabletBreakpoint` 600.
    - Animation timing comes from `Motion`: `short`, `medium` and `long`, the `emphasized` curve, and `Motion.reduced(context)` for reduced motion.
    - Use the shared widgets `SectionHeader`, `EmptyState`, `InlineErrorBanner`, `showToast`, `confirmAction`, `FadeSlideIn` and `PressScale`.
    - Both light and dark themes must keep working.
11. **UX tone:** keep copy short and plain. The comments explain each design choice ("why"); keep writing comments that way when you add code. Add `Semantics` labels to custom controls, give haptics on main actions (`HapticFeedback.lightImpact`), and ask for confirmation before destructive actions.
12. **Privacy constraints:** keep `FLAG_SECURE`, `allowBackup=false`, the `drive.file`-only scope, and asking for Drive access only when it is first needed.
13. **Licences:** prefer MIT or BSD packages. Syncfusion was removed because of its commercial licence limits.
14. **Tests:** they live in `test/` and mirror `lib/`. Add a test next to any new service or logic. The image-filter tests guard two known traps in the `image` package, both documented in the README: `adjustColor` must have contrast and gamma split, and inputs must be copied because the call mutates them.
