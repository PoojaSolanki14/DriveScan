# Flutter's own rules are supplied by the Flutter Gradle plugin; this file is
# for app-specific keeps.

# Firebase, Play services and Credential Manager each ship consumer ProGuard
# rules inside their own AARs that keep exactly what they reach reflectively.
# This file used to add blanket `-keep class com.google.firebase.** { *; }`
# and `-keep class com.google.android.gms.** { *; }` on top, which disabled
# shrinking for the two largest libraries in the APK for no gain. Only the
# warning suppressions remain: those libraries reference optional classes
# (Google Tag Manager, Measurement) that are not on the classpath here.
-dontwarn com.google.firebase.**
-dontwarn com.google.android.gms.**
-dontwarn androidx.credentials.**
