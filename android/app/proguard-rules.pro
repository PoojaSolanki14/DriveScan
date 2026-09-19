# Flutter's own rules are supplied by the Flutter Gradle plugin; this file is
# for app-specific keeps.

# Firebase Auth + Google Identity Services reach model classes reflectively
# during token parsing, which R8 cannot see.
-keep class com.google.firebase.** { *; }
-keep class com.google.android.gms.** { *; }
-dontwarn com.google.firebase.**
-dontwarn com.google.android.gms.**

# Credential Manager, used by google_sign_in 7.x on Android.
-keep class androidx.credentials.** { *; }
-dontwarn androidx.credentials.**
