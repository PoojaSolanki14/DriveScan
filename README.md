<div align="center">

<img src="screenshots/app_icon.webp" width="110" alt="DriveScan icon" />

# DriveScan 📄➜☁️

**Scan documents to PDF and save them straight to Google Drive.**

Scan pages with automatic edge detection, clean them up, export a compressed PDF, keep it in an **encrypted** library on your phone, and upload it to your Google Drive.

![Flutter](https://img.shields.io/badge/Flutter-3.44-02569B?logo=flutter&logoColor=white)
![Dart](https://img.shields.io/badge/Dart-3.12-0175C2?logo=dart&logoColor=white)
![Riverpod](https://img.shields.io/badge/State-Riverpod%203-0B7285)
![ML Kit](https://img.shields.io/badge/Scanner-ML%20Kit-4285F4?logo=google&logoColor=white)
![Google Drive](https://img.shields.io/badge/Google%20Drive-upload-1FA463?logo=googledrive&logoColor=white)
![Encryption](https://img.shields.io/badge/Storage-AES--256--GCM-E91E63)
![Platform](https://img.shields.io/badge/Platform-Android-3DDC84?logo=android&logoColor=white)
![Version](https://img.shields.io/badge/version-1.0.0-blue)
![License](https://img.shields.io/badge/license-All%20rights%20reserved-red)

### [⬇️ Download the APK](apk/drivescan-v1.0.0.apk)

</div>

---

## 📑 Contents

1. [About screenshots](#-about-screenshots)
2. [Features](#-features)
3. [Download & install the APK](#-download--install-the-apk)
4. [How to use the app](#-how-to-use-the-app)
5. [Tech stack](#-tech-stack)
6. [Build it from source](#-build-it-from-source)
7. [Project structure](#-project-structure)
8. [FAQ & troubleshooting](#-faq--troubleshooting)

---

## 🔒 About screenshots

There are no screenshots here **on purpose**: DriveScan blocks screenshots and the Recent-apps preview (`FLAG_SECURE`) so your scanned documents can't be captured by other apps. Install the APK to see it in action.

---

## ✨ Features

### 📷 Scanning
| Feature | What it does |
|---|---|
| **Smart scanner** | Google **ML Kit** document scanner — auto capture, live edge detection and perspective correction |
| **Camera fallback** | In-app camera with flash, camera switch and **gallery import** |
| **Manual crop** | Drag the corners — true perspective correction |
| **Multi-page** | Add, reorder, rotate, duplicate and delete pages |
| **7 filters** | Original, Auto, Black & white, Gray, Photo, Receipt, Sharper text |
| **Non-destructive** | Your original photo is never changed |

### 📄 PDF
| Feature | What it does |
|---|---|
| **Export presets** | *Best quality*, *Balanced* or *Smallest file*, with an estimated size |
| **Watermark & signature** | Add a text watermark or your drawn signature |
| **View, print, share** | Built-in PDF viewer, printing, share or open in another app |
| **Page editor** | Reorder, delete, duplicate or extract pages of a saved PDF — text stays selectable |

### 📁 Library & Google Drive
| Feature | What it does |
|---|---|
| **Documents** | Your scans in **folders**, with **search** |
| **Quick actions** | Open, share, save to Drive, move, rename, delete |
| **Drive upload** | Saves into `DriveScan/<folder>/` in your Drive; saving again updates the same file (with version history) |
| **Limited access** | Uses only the `drive.file` permission — the app can see **only the files it created**, nothing else in your Drive |

### 🛡 Privacy & security
- Documents are **encrypted** on the phone with **AES-256-GCM**; the key is kept in the Android Keystore
- Screenshots and the Recent-apps preview are blocked
- App backup is turned off, and the app stores no sign-in tokens
- Works **offline** — the phone copy comes first, Drive is optional

**Also:** light / dark / system theme, Google sign-in.

---

## 📲 Download & install the APK

> **Requirements:** an Android phone running **Android 7.0 (Nougat) or newer** and a **Google account**.

> **Important — sign-in is limited for now.** DriveScan's Google sign-in is in *testing* mode, so **only Google accounts added as test users** can sign in and connect Drive. If sign-in says *cancelled* or *access denied*, your account isn't on the test list yet.

### Step 1 — Download

- Open this repository on your phone and tap **[`apk/drivescan-v1.0.0.apk`](apk/drivescan-v1.0.0.apk)**, then tap **Download** (the ⬇️ "Download raw file" button on the right).
- Or download it on a computer and send it to your phone (USB cable, Google Drive, WhatsApp to yourself, etc.).

### Step 2 — Allow installs from your browser / file manager

Android blocks apps that don't come from the Play Store until you allow it once:

1. Open the downloaded file (from your **notifications** or the **Downloads** folder).
2. If you see *"For your security, your phone is not allowed to install unknown apps from this source"*, tap **Settings**.
3. Turn on **Allow from this source**, then press **Back**.

> On Xiaomi / Redmi / POCO phones this is under **Settings → Privacy protection → Special permissions → Install unknown apps**.
> On Samsung phones: **Settings → Apps → ⋮ → Special access → Install unknown apps**.

### Step 3 — Install

1. Tap **Install**.
2. If **Google Play Protect** shows *"App scanned / unknown developer"*, tap **More details → Install anyway**. This appears for any app that isn't on the Play Store.
3. Tap **Open** — DriveScan is ready. 📄

---

## 🧭 How to use the app

### 1. Sign in
Tap **Continue with Google** and choose your account.

### 2. Scan a document
Tap the big **Scan** button in the middle of the bottom bar and point the camera at the page. On most Android phones it **captures automatically** when the edges are found. Add more pages if you need them, then tap **Done / ✔**.

### 3. Tidy up the pages
On the page screen you can **crop**, **rotate**, choose a **filter** (Black & white is great for text, Receipt for till slips), **reorder** or **delete** pages.

### 4. Export as PDF
Tap **Export**, give the document a **name**, pick a **folder** and a quality preset. Optionally add a **watermark** or your **signature**, then save.

### 5. Share or upload
From the success screen choose **View PDF**, **Share**, **Google Drive** or **Done**.
The first time you save to Drive, Google asks for permission — allow it. Your files appear in Google Drive under **DriveScan/**.

### 6. Find your documents
Open the **Documents** tab to browse folders or **search**. Each document's menu lets you **open**, **share**, **save to Drive**, **move**, **rename** or **delete** it.

> Deleting a document in the app does **not** delete its copy in Google Drive.

### 7. Settings
Tap your **profile picture** for the theme, your Drive connection, about and **Log out**.

---

## 🛠 Tech stack

| Layer | Technology |
|---|---|
| UI | **Flutter 3.44** (Material 3) |
| State management | **Riverpod 3** |
| Navigation | **go_router** with an app shell |
| Models | `freezed` + `json_serializable` (code generation) |
| Scanner | **Google ML Kit** document scanner + in-app camera fallback, custom perspective (homography) crop |
| PDF | PDF generation, viewer, printing and lossless page editing |
| Storage | **AES-256-GCM** encrypted files, key in Android Keystore / iOS Keychain |
| Authentication | **Firebase Auth** with **Google Sign-In** |
| Cloud | **Google Drive API** with the `drive.file` scope |
| Testing | 20 test files covering the scanner, PDF engine, storage and Drive logic |

---

## 🧑‍💻 Build it from source

### Prerequisites
- [Flutter SDK](https://docs.flutter.dev/get-started/install) **3.44+ (Dart 3.12 required)**
- Android Studio with the Android SDK, JDK 17
- Node.js + Firebase CLI (for `flutterfire configure`)
- An Android phone with Google Play services

### Run

```bash
git clone https://github.com/PoojaSolanki14/DriveScan.git
cd DriveScan
flutter pub get
flutterfire configure                                   # creates the Firebase config files (not in the repo)
dart run build_runner build --delete-conflicting-outputs   # generates the freezed / json code
flutter run
```

> **The Firebase config files are not in this repository** (to keep the project's keys private), so `flutterfire configure` is required — the app will not compile without `lib/firebase_options.dart`.
> Google sign-in also needs your computer's **SHA-1** registered in Firebase, and Drive needs the **Google Drive API** enabled with the `drive.file` scope on the OAuth consent screen.

### Useful commands

```bash
flutter analyze               # static analysis
flutter test                  # run the tests
flutter build apk --release   # installable APK
```

The APK is created at `build/app/outputs/flutter-apk/app-release.apk`. Release signing is read from `android/key.properties` (git-ignored).

The full step-by-step setup (Firebase, SHA-1, Drive API, consent screen), the architecture and the roadmap are in **[docs/DEVELOPER_GUIDE.md](docs/DEVELOPER_GUIDE.md)**.

---

## 📁 Project structure

```
DriveScan/
├── apk/                      # Ready-to-install APK
├── lib/
│   ├── main.dart             # Entry point
│   ├── app/                  # App setup, router, shell
│   ├── core/                 # Theme, encryption, storage, utilities
│   ├── shared/               # Shared widgets
│   └── features/
│       ├── splash/   auth/   home/
│       ├── scanner/          # Capture, crop, filters, pages
│       ├── pdf/              # Export, viewer, page editor
│       ├── documents/        # Library, folders, search
│       ├── drive/            # Google Drive upload
│       ├── history/
│       └── settings/
├── test/                     # Unit and widget tests
├── tool/icons/               # Launcher icon generator
└── docs/                     # Developer guide
```

---

## ❓ FAQ & troubleshooting

**"App not installed" error**
An older copy signed with a different key may already be installed. Uninstall the old DriveScan first, then install again.

**Play Protect warns about the app**
This is normal for apps installed outside the Play Store. Tap **More details → Install anyway**.

**Sign-in says "cancelled", or Drive says "access denied"**
Sign-in is in testing mode — only approved test accounts can sign in for now.

**The scanner opens a plain camera instead of Google's scanner**
Google's ML Kit scanner isn't available on that phone; the built-in camera is used instead and works the same way.

**My documents can't be opened after reinstalling**
The encryption key is removed together with the app's data — that's how the protection works. Keep important files in Google Drive.

**The watermark shows an error**
Watermarks support Latin (English) letters only.

**Why can't I take a screenshot?**
Screenshots are blocked on purpose to protect your documents.

---

## 📜 License

**Copyright © 2026 Pooja Solanki. All rights reserved.**

You are welcome to **view** this code and **install the app** for personal use. You may **not** copy, modify, reuse, publish, sell or submit this project (or any part of it) as your own without written permission. See [LICENSE](LICENSE) for the full terms.

---

<div align="center">

Made with ❤️ using Flutter by **[Pooja Solanki](https://github.com/PoojaSolanki14)**

</div>
