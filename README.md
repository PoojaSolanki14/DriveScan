# DriveScan 📄➜☁️

**Scan documents to PDF and save them straight to Google Drive.**

DriveScan is a Flutter document scanner for Android (iOS-ready). Scan pages with
automatic edge detection, clean them up, export a compressed PDF, keep it in an
**encrypted** on-device library, and upload it to your Google Drive.

**Status:** Phase 4 complete — sign-in, scanner, PDF engine, document library,
Google Drive upload, encrypted storage, settings.

---

## Download the app

**[`release/drivescan-v1.0.0.apk`](release/drivescan-v1.0.0.apk)** — v1.0.0, Android 6.0+.

1. Download the APK on your Android phone.
2. Open it and allow **Install unknown apps** when asked.
3. Open **Drive Scan** and tap **Continue with Google**.

> **Sign-in note:** while the Google OAuth consent screen is in *Testing* mode,
> only Google accounts added as **test users** can sign in and connect Drive.
> Add testers in Google Cloud Console → *APIs & Services → OAuth consent screen
> → Test users*, or publish the consent screen.

---

## Contents

1. [Features](#features)
2. [How to use](#how-to-use)
3. [Setting up the project](#setting-up-the-project)
4. [Building an APK](#building-an-apk)
5. [Troubleshooting](#troubleshooting)
6. [Command cheat sheet](#command-cheat-sheet)
7. [Architecture](#architecture) and the technical sections after it
   (authentication, scanner, PDF engine, Google Drive, testing, roadmap)

---

## Features

**Scanning**
* Google **ML Kit document scanner** on Android — auto capture, live edge
  detection, automatic perspective correction
* In-app camera fallback with flash, camera switch and **gallery import**
* Manual **crop** with true perspective (homography) correction
* **Multi-page**: add, reorder, rotate, duplicate, delete pages
* **7 filters**: Original, Auto, Black & white, Gray, Photo, Receipt, Sharper text
* Non-destructive editing — the original photo is never changed

**PDF**
* Export with presets: *Best quality / Balanced / Smallest file*, with an
  estimated file size
* Optional **text watermark** and **drawn signature**
* Built-in **PDF viewer**, **print** (AirPrint / Mopria), **share**, **open in
  another app**
* **Page editor** for saved PDFs: reorder, delete, duplicate, extract —
  lossless (text stays selectable)

**Library & Drive**
* **Documents** tab with **folders** and **search**
* Per-document actions: open, share, save to Drive, move, rename, delete
* **Google Drive upload** into `DriveScan/<folder>/` — re-saving updates the
  same Drive file (version history kept)
* Uses only the `drive.file` scope — the app can see **only files it created**

**Privacy & security**
* Documents **encrypted at rest** with AES-256-GCM; the key lives in the
  Android Keystore / iOS Keychain
* Screenshots and the Recents preview are blocked (`FLAG_SECURE`)
* App backup disabled; no tokens stored by the app
* Works **offline** — the device copy is primary, Drive is optional

**Other:** light / dark / system theme, Google sign-in via Firebase.

---

## How to use

1. **Sign in** with *Continue with Google*.
2. Tap the big **Scan** button in the middle of the bottom bar.
3. Point the camera at the document — on Android it captures automatically.
   Add more pages if needed, then tap *Done*/✔.
4. On the page screen: **crop**, **rotate**, choose a **filter**, **reorder**
   or delete pages.
5. Tap **Export**: give it a name, pick a folder and a quality preset
   (optionally add a watermark or signature), then save.
6. From the success screen: **View PDF**, **Share**, **Google Drive** or **Done**.
7. The first time you save to Drive, Google asks for permission — allow it.
   Files appear in your Drive under **DriveScan/**.
8. Find everything later in the **Documents** tab. Open a document's action
   menu to move, rename, share, save to Drive or delete it.
9. **Settings** (tap your avatar): theme, Drive connection, about, log out.

> Deleting a document in the app does **not** delete its Drive copy.

---

## Setting up the project

### 1. Requirements

| Tool | Version |
| --- | --- |
| Flutter | 3.44.8 stable (**Dart 3.12+ required**) |
| JDK | 17 |
| Android | minSdk 23 (Android 6.0) |
| Node.js + Firebase CLI | for `flutterfire configure` and SHA registration |

Dart 3.12 is not optional: `json_serializable` 6.14 and the current
`build_runner` chain require analyzer ≥10, which ships only with 3.12+.

### 2. Clone and install

```bash
git clone https://github.com/PoojaSolanki14/DriveScan.git
cd DriveScan
flutter pub get
```

### 3. Firebase config (not in the repo)

The Firebase config files are **git-ignored** so the project's API keys are not
public. Recreate them once:

```bash
npm install -g firebase-tools
firebase login
dart pub global activate flutterfire_cli
flutterfire configure --project=drivescan-ps-2026 --platforms=android,ios
```

This writes `lib/firebase_options.dart`, `android/app/google-services.json` and
`ios/Runner/GoogleService-Info.plist`. The app will not compile without
`lib/firebase_options.dart`.

### 4. Generate code

```bash
dart run build_runner build --delete-conflicting-outputs
```

Generated `*.freezed.dart` / `*.g.dart` files are git-ignored, so this must run
once after every fresh clone (and after changing a `@freezed` / `@JsonSerializable`
model).

### 5. Register your SHA-1 (or Google sign-in fails)

Google matches the Android app by **package name + signing SHA-1**. On a new
computer, sign-in fails with a misleading *"cancelled"* / `sign_in_failed, 10`
until that machine's debug SHA-1 is registered:

```bash
cd android && ./gradlew signingReport          # copy the SHA1 of "debug" (and "release")
firebase apps:android:sha:create 1:674736211850:android:7077a065c1640343c7aa73 <SHA1> --project drivescan-ps-2026
firebase apps:android:sha:list   1:674736211850:android:7077a065c1640343c7aa73 --project drivescan-ps-2026
```

### 6. Google Cloud — one-time Drive setup

1. Google Cloud Console → enable the **Google Drive API** for project
   `drivescan-ps-2026`.
2. OAuth consent screen → add scope `https://www.googleapis.com/auth/drive.file`.
3. While in *Testing*, add every Google account that should sign in as a
   **test user**.

### 7. Run

```bash
flutter run
```

---

## Building an APK

```bash
flutter build apk --release          # APK → build/app/outputs/flutter-apk/app-release.apk
flutter build appbundle --release    # AAB for the Play Store
```

Release signing comes from `android/key.properties` (git-ignored):

```properties
storeFile=C:/path/to/release.jks
storePassword=…
keyAlias=…
keyPassword=…
```

If that file is missing, the release build falls back to the **debug** key.
Whichever key signs the APK, **its SHA-1 must be registered in Firebase**
(step 5) or Google sign-in will not work in that APK. If you publish through
Google Play, also register the *Play App Signing* SHA-1 from Play Console.

Keep the `.jks` file and its passwords **outside the repo** and backed up —
losing it means you can never update the app on Play.

To release a new version, raise `version:` in `pubspec.yaml` first (e.g.
`1.0.1+2`).

Release builds use R8 (`isMinifyEnabled` + `isShrinkResources`). After
changing dependencies, test sign-in, scanning, Drive upload and PDF viewing on
a real release build.

---

## Troubleshooting

| Problem | Fix |
| --- | --- |
| Build error: `firebase_options.dart` not found | Run `flutterfire configure` (setup step 3). |
| Errors about missing `part` / `.freezed.dart` / `.g.dart` | `dart run build_runner build --delete-conflicting-outputs` |
| Google sign-in says *cancelled* or `sign_in_failed, 10` | The signing SHA-1 is not registered — setup step 5. |
| Sign-in works but Drive says access denied | Account is not a test user, Drive API not enabled, or `drive.file` scope missing — setup step 6. |
| Scanner opens the in-app camera instead of Google's | ML Kit / Google Play services unavailable on that phone; the fallback is expected. |
| "App not installed" when updating | The installed copy was signed with a different key — uninstall it first. |
| Documents unreadable after reinstall | The encryption key is lost with the app's data by design; keep important files in Drive. |
| Watermark shows a validation error | Watermarks support Latin characters only (standard PDF fonts). |
| Odd Gradle errors | `flutter clean`, `flutter pub get`, re-run `build_runner`. |

---

## Command cheat sheet

```bash
flutter pub get
dart run build_runner build --delete-conflicting-outputs
flutter run
flutter analyze
flutter test
flutter build apk --release
flutter test tool/icons/generate_icons.dart     # regenerate launcher icons
cd android && ./gradlew signingReport           # show SHA-1 fingerprints

git add -A
git commit -m "describe the change"
git push
```

**Never commit:** `android/key.properties`, `*.jks`, `lib/firebase_options.dart`,
`google-services.json`, `GoogleService-Info.plist` (all git-ignored).

More detail for developers (and AI assistants): [PROJECT_NOTES.md](PROJECT_NOTES.md).

---

## Architecture

Clean Architecture, one folder per feature, three layers each.

```
lib/
├── app/          MaterialApp, tab shell, router, theme, constants
├── core/         cross-cutting: errors, exceptions, security (AES-GCM vault),
│                 services, storage providers (local + Drive), utils, widgets
├── features/
│   ├── auth/        Google sign-in → Firebase session
│   ├── scanner/     engines, camera, crop, filters, render cache, editor
│   ├── pdf/         generation, page ops, export, viewer, share
│   ├── documents/   library, folders, Drive upload, document actions
│   ├── home/        signed-in landing tab
│   ├── settings/    appearance, Drive, privacy, sign-out
│   └── splash/
│       Each feature that owns data has three layers:
│       ├── data/          datasources + repository implementation
│       ├── domain/        entities, repository interface, use cases
│       └── presentation/  providers, screens, widgets
└── shared/       providers used by more than one feature
```

Dependencies point inward only. `domain/` imports nothing from `data/` or
`presentation/`, which is what lets the auth provider be swapped without
touching a widget.

### Error handling

Two vocabularies, deliberately kept apart:

- **`AppException`** (`core/exceptions/`) — thrown by data sources. Carries SDK
  detail. Never shown to a user.
- **`Failure`** (`core/errors/`) — returned to the UI. Plain language, with a
  `debugDetail` for logs.

`mapExceptionToFailure()` is the single translation point, so error copy is
defined once instead of drifting across screens.

### State

Riverpod 3, providers written by hand.

`riverpod_generator` and `riverpod_lint` are deliberately **not** dependencies:
`riverpod_generator` ≥4.0.4 requires analyzer ^12/^13, which conflicts with
stable `freezed`, and `riverpod_lint` 3.1.6 is currently unresolvable on pub
(declares analyzer ^13 while pinning `riverpod_analyzer_utils` 1.0.0-dev.10,
which needs ^12). Generating model code with a `-dev` freezed was the worse
trade. Revisit when the analyzer 13 migration settles.

Key providers:

| Provider                 | Purpose                                         |
| ------------------------ | ----------------------------------------------- |
| `authStateProvider`      | The live session. Single source of truth.       |
| `currentUserProvider`    | Convenience view of the above.                  |
| `authStatusProvider`     | `unknown` / `authenticated` / `unauthenticated` |
| `appStartupProvider`     | Resolves once the session is known.             |
| `authControllerProvider` | Drives the sign-in / sign-out buttons.          |
| `themeProvider`          | Persisted light/dark/system preference.         |
| `connectivityProvider`   | Network interface state.                        |

### Session persistence

Firebase Auth is authoritative. It persists its own refresh token in the
Android Keystore / iOS Keychain and replays the session on `userChanges()` at
startup — so login survives a restart without this app storing a credential
anywhere. `flutter_secure_storage` holds preferences only.

## Authentication

`google_sign_in` 7.x (Google Identity Services). The 7.x API separates
*authentication* from *authorization*, which matters for Phase 4: Drive scopes
are requested incrementally at first upload via `authorizationClient`, not
bundled into sign-in. That is both better UX and what Google's OAuth
verification expects.

Flow: Google issues an ID token → Firebase exchanges it for a session.

### Firebase project

- Project: `drivescan-ps-2026`
- Android: `com.drivescan.app` — `1:674736211850:android:7077a065c1640343c7aa73`
- iOS: `com.drivescan.app` — `1:674736211850:ios:773c574e97f6b27cc7aa73`

These ids must agree across `firebase.json`, `android/app/google-services.json`,
`ios/Runner/GoogleService-Info.plist` and the generated
`lib/firebase_options.dart`. `flutterfire configure` rewrites all four. Two
values are maintained by hand and must be updated alongside them:
`AppConstants.googleServerClientId` / `googleIosClientId` in
`lib/app/constants.dart`, and the `GIDClientID` + URL scheme in
`ios/Runner/Info.plist`.

### Signing certificates

Google matches an Android OAuth client by **package name + signing SHA-1**. The
debug keystore's SHA-1 is registered:

```
AC:D3:9A:D7:59:A9:FA:7D:48:58:7C:F7:6B:22:84:57:ED:5D:F1:9B
```

This is machine-local. On another developer's machine, or after Android Studio
is reinstalled, sign-in fails with a misleading *"cancelled"* until that
machine's SHA-1 is added:

```bash
cd android && ./gradlew signingReport
firebase apps:android:sha:create 1:674736211850:android:7077a065c1640343c7aa73 <SHA1>
```

A release keystore will have a **different** SHA-1 that must also be
registered, plus the Play App Signing SHA-1 if distributing through Play
Console.

### Release signing

See [Building an APK](#building-an-apk).

## Scanner

### Two engines, one editor

`ScannerEngine` (`features/scanner/services/scanner_engine.dart`) has two
implementations, and the difference between them is real enough that the
interface names it rather than hiding it behind a uniform `scan()`:

| | `MlKitScannerEngine` | `CameraScannerEngine` |
| --- | --- | --- |
| Platform | Android | iOS + fallback |
| `flow` | `native` | `inApp` |
| Auto capture | ✅ | ❌ |
| Live edge detection | ✅ | ❌ |
| Automatic perspective | ✅ | ❌ |
| Manual crop | ✅ (Google's UI) | ✅ (ours) |
| Flash / camera switch | ❌ (Google's UI owns it) | ✅ |

`ScannerFlow.native` means the engine presents its own full-screen UI and
returns finished files. `ScannerFlow.inApp` means it has no UI and the caller
drives `CameraScreen` → `CropScreen`. `startScan()` in
`presentation/scanner_launcher.dart` is the only place that branches on this.

**Why ML Kit owns the whole camera UI on Android.** Its entire Dart API is one
method — `scanDocument()` — which launches a Play services activity. There are
no preview frames, no edge callbacks, no shutter control. So on Android the
hand-built camera screen is not used, and `camera` / `permission_handler` are
not exercised. The trade is deliberate: Google's detector ships behind Play
services, improves without an app update, and costs almost nothing in binary
size.

**Why the fallback has no live detection.** Real document-boundary detection on
a preview stream needs a contour pipeline (OpenCV or equivalent), which adds
15–25 MB per ABI. A weak imitation that mis-detects is worse than none, because
auto-capture that fires on the wrong rectangle destroys trust in the feature.
The fallback leans on manual crop plus a proper perspective warp instead.

### Perspective correction

`CropService` solves a full projective **homography** (8 unknowns from 4 point
correspondences, Gaussian elimination with partial pivoting), then resamples
bilinearly.

This is not the corner-lerp that simple croppers use. Blending the four corners
bilinearly is an affine-per-row approximation of what is genuinely a projective
transform: under it, straight lines inside the document stay bent and text
lines converge. `test/features/scanner/crop_service_test.dart` has a trapezoid
case that passes under a homography and fails under a lerp.

Output is capped at 2400px on the long edge — ~300 DPI across A4, past what any
PDF reader or OCR pass benefits from — because warp cost is linear in output
pixels.

### Non-destructive editing

A `ScanPage` holds `sourcePath` (never modified) plus *instructions*: filter,
rotation, crop quad. Only the perspective warp produces a real derived file,
because it is too expensive to redo per rebuild.

Everything else is recomputed into a **disk-backed render cache** keyed by
`ScanPage.renderSignature`, so a stale render is impossible — changing the
filter changes the signature and therefore the path. The cache is on disk
rather than in memory because fifty preview bitmaps at 1400px is roughly 400 MB
decoded.

Filters run against a downscaled copy (1400px preview, 260px thumbnail). Phase
3 re-runs the same filter at full resolution at export time, where a slower,
better pass is the right call.

### Two `image` package traps worth knowing

Both were caught by tests, and both are easy to reintroduce:

1. **`adjustColor` applies contrast before gamma with no clamp between.**
   Contrast is `0.5 * (1 - c) + v * c`, so `c > 1` drives a black pixel
   negative; gamma is `pow(v, gamma)`, and `pow(negative, fractional)` is NaN.
   The NaN survives the final clamp and lands as pure white — one call turns an
   entire image into a white rectangle. `_adjust()` splits contrast and gamma
   into separate calls, because each call clamps on the way out.
2. **`adjustColor` and `grayscale` mutate their input and return it.** Passing
   a caller's image straight in corrupts it, which matters because the filter
   carousel renders seven filters from one page.

### Storage lifetime

Every file lives under one session directory that is deleted as a unit. The
camera plugin, ML Kit and the photo picker all write somewhere we do not
control and the OS may reclaim, so files are copied in on arrival. Sessions
older than 12 hours are purged when a new scan starts.

## PDF engine

### Storage abstraction

`StorageProvider` (`core/storage/`) is the seam Google Drive plugs
into (see [Google Drive](#google-drive)). Nothing in the PDF feature touches `dart:io` — it holds an opaque
`StoredFile` handle (a path locally, an object id on Drive) and a logical
`StorageFolder` (path segments locally, a folder-id chain on Drive).

`LocalStorageProvider` writes to `<app documents>/DriveScan/YYYY/Month/`.

**Not the user-visible `Documents/` folder**, deliberately. Since Android 10's
scoped storage an app cannot write there freely — it needs MediaStore or a SAF
directory the user picks, and `MANAGE_EXTERNAL_STORAGE` requires a Play policy
exemption a scanner app will not get. Share, Open-with and Drive upload are how
documents leave the app. A "Save to Downloads" action via MediaStore would be a
reasonable addition; it is a different capability, not a fix.

Writes never overwrite silently — they uniquify to `Name (2).pdf` — because a
scan replacing last week's scan of the same name is unrecoverable.

### Generation

`PdfService` uses the **low-level** `PdfDocument`/`PdfPage`/`PdfGraphics` API,
not the widgets layer, since full-page images gain nothing from a layout
engine. Two decisions carry the performance:

- **One isolate for the whole document.** Rendering per page would mean 200
  isolate spawns and 200 temp files for a long scan. Render and write happen
  together, so intermediate images never touch disk.
- **JPEG passthrough.** Pages are encoded once and handed to `PdfImage.jpeg`,
  which stores them as a DCTDecode stream. The writer never decodes them — no
  second generation of loss, no second encode. There is a test asserting
  `/DCTDecode` appears in the output.

Page size is the image's aspect fitted to A4, so receipts and landscape pages
don't get white bands.

### Merge and split are lossless

`pdfrx` (PDFium) via `FPDF_ImportPagesByIndex`, which copies page objects
between documents intact — merging a text PDF keeps its text selectable. The
`pdf` package cannot do this at all: it is a writer, and its
`PdfDocumentParserBase` is abstract with no implementation in any package.

The obvious fallback — rasterise every page and re-emit as images — would
silently convert other people's documents into pictures. That is a bad thing to
do to a user's files.

One method covers everything: `extractPages` with a list of page numbers.
Reordering permutes it, omitting deletes, repeating duplicates.

### Licensing note

`syncfusion_flutter_pdfviewer` is **not** free for commercial use — its
Community License caps at <$1M revenue *and* <5 developers. It was replaced
with `pdfrx` (MIT), which is also strictly more capable. `flutter_pdfview` was
dropped as redundant.

### Known limitations

- **Watermarks are Latin-1 only.** The standard 14 PDF fonts cannot represent
  Devanagari, CJK or Arabic. Embedding a Unicode TTF would fix it but costs
  several MB in the APK, since Phase 3 must work offline. The export screen
  shows a validation error rather than writing boxes into a saved document.
- **No password protection.** No free Flutter library implements PDF
  encryption; `pdf`'s `PdfEncryption` is an abstract hook and `pdfrx` can only
  *read* encrypted files. Deferred to Phase 8, where it belongs as a premium
  feature.
- **"Digital signature" is a drawn mark**, composited onto the page. It carries
  no cryptographic assurance and does not make the document tamper-evident.

## Launcher icon

The mark is drawn in code (`AppMarkPainter` in `lib/core/widgets/app_mark.dart`)
and every launcher asset is generated from it:

```bash
flutter test tool/icons/generate_icons.dart
```

That writes the Android legacy, adaptive-foreground and monochrome PNGs for
all five densities, every size in the iOS `AppIcon.appiconset`, and a 1024 px
preview at `tool/icons/preview_1024.png`. The adaptive background is the brand
gradient as an XML drawable. Change the painter, re-run, commit — there is no
design file to keep in sync.

## Testing

```bash
flutter test
```

Covers the `AppUser` entity, exception→failure mapping (including that raw SDK
text never reaches user-facing copy), the login screen's five states (idle,
in-flight, failed, cancelled, offline), the homography and its degenerate-quad
rejection, page ordering, every filter, and the scanner widgets' touch targets
and disabled states.

## Google Drive

`DriveStorageProvider` (`core/storage/drive_storage_provider.dart`) implements
the same `StorageProvider` interface over the Drive v3 REST API.

- **Least privilege.** Only the `drive.file` scope: the app sees the files it
  created and nothing else. It is a non-sensitive scope, so no restricted-scope
  security assessment is needed.
- **Incremental consent.** Sign-in asks for identity only. Drive access is
  requested the first time the user saves to Drive, or taps *Connect* on the
  home screen, through `google_sign_in`'s `authorizationClient`. Background
  calls never show a consent sheet.
- **No stored tokens.** Access tokens come from the platform on each request
  and are never written to disk. A 401 clears the cached token and retries
  once.
- **Query injection safe.** Every user-supplied name is escaped before it
  enters a Drive query.
- **Layout.** Files go to `DriveScan/YYYY/Month/` in the user's Drive. App
  folders are tagged with an `appProperties` marker, so a user's own folder
  with the same name is never written into. Saving the same document again
  updates the existing Drive file, so Drive's version history is kept.
- **Local first.** The device copy is primary, so scanning works offline.
  Delete on Drive moves files to the trash.

### Setup (once per Google Cloud project)

1. In Google Cloud console, **enable the Google Drive API** for the Firebase
   project.
2. On the OAuth consent screen, add the scope
   `https://www.googleapis.com/auth/drive.file`.
3. While the consent screen is in *Testing*, add your Google account as a test
   user.

## Roadmap

| Phase | Scope                                              |
| ----- | -------------------------------------------------- |
| 1     | Foundation + authentication ✅                     |
| 2     | Scanner: crop, perspective, multi-page, enhance ✅  |
| 3     | PDF engine, editor, storage abstraction ✅          |
| 4     | Google Drive upload + document library ✅          |
| 5     | OCR                                                |
| 6     | Dashboard & history — plus folders, storage manager, search, tags, favourites, recent (moved here from Phase 3, where they duplicated it) |
| 7     | Offline sync                                       |
| 8     | Premium features                                   |
| 9     | Testing & Play Store release                       |
