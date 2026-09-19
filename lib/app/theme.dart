import 'package:drivescan/app/constants.dart';
import 'package:flutter/cupertino.dart' show CupertinoPageTransitionsBuilder;
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// Material 3 theming for DriveScan.
///
/// [build] takes an optional [ColorScheme] so the caller can hand in the
/// wallpaper-derived scheme from `dynamic_color` on Android 12+. When that is
/// unavailable — older Android, iOS, or a user who has not set a wallpaper
/// accent — we fall back to a seeded scheme so the app still looks intentional
/// rather than defaulting to stock Material blue.
abstract final class AppTheme {
  const AppTheme._();

  /// Brand seed. A deep indigo: reads as "documents and trust" rather than
  /// "photo app", and stays legible when Material 3 tones it for dark mode.
  static const Color seedColor = Color(0xFF3D5AFE);

  static ThemeData light([ColorScheme? dynamicScheme]) =>
      _build(dynamicScheme ?? _fallbackScheme(Brightness.light));

  static ThemeData dark([ColorScheme? dynamicScheme]) =>
      _build(dynamicScheme ?? _fallbackScheme(Brightness.dark));

  static ColorScheme _fallbackScheme(Brightness brightness) =>
      ColorScheme.fromSeed(seedColor: seedColor, brightness: brightness);

  static ThemeData _build(ColorScheme scheme) {
    final TextTheme textTheme = _textTheme(scheme);

    return ThemeData(
      colorScheme: scheme,
      textTheme: textTheme,
      scaffoldBackgroundColor: scheme.surface,
      splashFactory: InkSparkle.splashFactory,
      visualDensity: VisualDensity.adaptivePlatformDensity,

      appBarTheme: AppBarTheme(
        backgroundColor: scheme.surface,
        foregroundColor: scheme.onSurface,
        surfaceTintColor: scheme.surfaceTint,
        elevation: 0,
        scrolledUnderElevation: 3,
        centerTitle: false,
        titleTextStyle: textTheme.titleLarge,
      ),

      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size.fromHeight(56),
          textStyle: textTheme.labelLarge,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
        ),
      ),

      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size.fromHeight(56),
          textStyle: textTheme.labelLarge,
          side: BorderSide(color: scheme.outlineVariant),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
        ),
      ),

      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          textStyle: textTheme.labelLarge,
          foregroundColor: scheme.onSurfaceVariant,
        ),
      ),

      cardTheme: CardThemeData(
        elevation: 0,
        color: scheme.surfaceContainerLow,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppConstants.cardRadius),
        ),
      ),

      listTileTheme: ListTileThemeData(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppConstants.cardRadius),
        ),
        contentPadding: const EdgeInsets.symmetric(horizontal: 20,
            vertical: 4),
      ),

      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        insetPadding: const EdgeInsets.all(16),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
        ),
      ),

      dividerTheme: DividerThemeData(
        color: scheme.outlineVariant,
        space: 1,
        thickness: 1,
      ),

      pageTransitionsTheme: const PageTransitionsTheme(
        builders: <TargetPlatform, PageTransitionsBuilder>{
          TargetPlatform.android: FadeForwardsPageTransitionsBuilder(),
          TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
        },
      ),
    );
  }

  /// Inter for UI text — a neutral, highly legible grotesque that keeps long
  /// email addresses and file names readable at small sizes.
  ///
  /// `google_fonts` fetches at first run and caches; if the request fails it
  /// falls back to the platform font rather than blocking the frame.
  static TextTheme _textTheme(ColorScheme scheme) {
    final TextTheme base = GoogleFonts.interTextTheme(
      ThemeData(brightness: scheme.brightness).textTheme,
    );

    return base
        .copyWith(
          displaySmall: base.displaySmall?.copyWith(
            fontWeight: FontWeight.w700,
            letterSpacing: -0.5,
          ),
          headlineMedium: base.headlineMedium?.copyWith(
            fontWeight: FontWeight.w700,
            letterSpacing: -0.5,
          ),
          headlineSmall: base.headlineSmall?.copyWith(
            fontWeight: FontWeight.w600,
          ),
          titleLarge: base.titleLarge?.copyWith(fontWeight: FontWeight.w600),
          labelLarge: base.labelLarge?.copyWith(
            fontWeight: FontWeight.w600,
            letterSpacing: 0.1,
          ),
        )
        .apply(bodyColor: scheme.onSurface, displayColor: scheme.onSurface);
  }
}
