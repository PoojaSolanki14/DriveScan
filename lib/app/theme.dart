import 'package:drivescan/app/constants.dart';
import 'package:flutter/cupertino.dart' show CupertinoPageTransitionsBuilder;
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// Material 3 theming for DriveScan.
///
/// A fixed brand palette rather than the wallpaper-derived one: the app's
/// identity (the indigo→violet gradient on the scan button, the splash and
/// the login hero) only holds together if the colours are ours. Surfaces are
/// tuned by hand — a cool off-white canvas with white cards in light mode, a
/// near-black canvas with lifted cards in dark — because the seeded defaults
/// put cards and background too close together to read as layers.
abstract final class AppTheme {
  const AppTheme._();

  /// Brand seed: indigo. Reads as "documents and trust" rather than
  /// "photo app".
  static const Color seedColor = Color(0xFF4F46E5);

  static ThemeData light() => _build(_lightScheme, AppPalette.light);

  static ThemeData dark() => _build(_darkScheme, AppPalette.dark);

  static final ColorScheme _lightScheme =
      ColorScheme.fromSeed(seedColor: seedColor).copyWith(
        primary: const Color(0xFF4F46E5),
        onPrimary: Colors.white,
        primaryContainer: const Color(0xFFE4E6FF),
        onPrimaryContainer: const Color(0xFF1E1B5E),
        secondary: const Color(0xFF7C3AED),
        secondaryContainer: const Color(0xFFEDE4FF),
        onSecondaryContainer: const Color(0xFF2E1065),
        tertiary: const Color(0xFF0EA5E9),
        surface: const Color(0xFFF5F6FB),
        onSurface: const Color(0xFF12131A),
        onSurfaceVariant: const Color(0xFF5B5F72),
        surfaceContainerLowest: Colors.white,
        surfaceContainerLow: Colors.white,
        surfaceContainer: const Color(0xFFEFF0F7),
        surfaceContainerHigh: const Color(0xFFE9EAF3),
        surfaceContainerHighest: const Color(0xFFE3E5EF),
        outline: const Color(0xFF8D91A5),
        outlineVariant: const Color(0xFFE2E4EE),
      );

  static final ColorScheme _darkScheme =
      ColorScheme.fromSeed(
        seedColor: seedColor,
        brightness: Brightness.dark,
      ).copyWith(
        primary: const Color(0xFF8B8DFF),
        onPrimary: const Color(0xFF0E0B3D),
        primaryContainer: const Color(0xFF2B2A73),
        onPrimaryContainer: const Color(0xFFE4E6FF),
        secondary: const Color(0xFFB794F6),
        secondaryContainer: const Color(0xFF3B2470),
        onSecondaryContainer: const Color(0xFFEDE4FF),
        tertiary: const Color(0xFF38BDF8),
        surface: const Color(0xFF0C0D12),
        onSurface: const Color(0xFFECEDF3),
        onSurfaceVariant: const Color(0xFFA2A6B8),
        surfaceContainerLowest: const Color(0xFF08090C),
        surfaceContainerLow: const Color(0xFF15171E),
        surfaceContainer: const Color(0xFF1A1C25),
        surfaceContainerHigh: const Color(0xFF21242F),
        surfaceContainerHighest: const Color(0xFF292C39),
        outline: const Color(0xFF6E7285),
        outlineVariant: const Color(0xFF262935),
      );

  static ThemeData _build(ColorScheme scheme, AppPalette palette) {
    final TextTheme textTheme = _textTheme(scheme);
    final RoundedRectangleBorder buttonShape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(18),
    );

    return ThemeData(
      colorScheme: scheme,
      textTheme: textTheme,
      extensions: <ThemeExtension<dynamic>>[palette],
      scaffoldBackgroundColor: scheme.surface,
      splashFactory: InkSparkle.splashFactory,
      visualDensity: VisualDensity.adaptivePlatformDensity,

      appBarTheme: AppBarTheme(
        backgroundColor: scheme.surface,
        foregroundColor: scheme.onSurface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: textTheme.titleLarge,
      ),

      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size.fromHeight(56),
          textStyle: textTheme.labelLarge,
          shape: buttonShape,
        ),
      ),

      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size.fromHeight(56),
          textStyle: textTheme.labelLarge,
          side: BorderSide(color: scheme.outlineVariant),
          shape: buttonShape,
        ),
      ),

      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          textStyle: textTheme.labelLarge,
          foregroundColor: scheme.primary,
        ),
      ),

      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: scheme.primary,
        foregroundColor: scheme.onPrimary,
        elevation: 2,
        highlightElevation: 4,
        extendedTextStyle: textTheme.labelLarge,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      ),

      cardTheme: CardThemeData(
        elevation: 0,
        color: scheme.surfaceContainerLow,
        margin: EdgeInsets.zero,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppConstants.cardRadius),
          side: BorderSide(color: scheme.outlineVariant),
        ),
      ),

      listTileTheme: ListTileThemeData(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppConstants.cardRadius),
        ),
        contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
        titleTextStyle: textTheme.titleSmall,
        subtitleTextStyle: textTheme.bodySmall?.copyWith(
          color: scheme.onSurfaceVariant,
        ),
      ),

      navigationBarTheme: NavigationBarThemeData(
        height: 72,
        elevation: 0,
        backgroundColor: scheme.surfaceContainerLow,
        surfaceTintColor: Colors.transparent,
        indicatorColor: scheme.primaryContainer,
        indicatorShape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
        ),
        labelTextStyle: WidgetStateProperty.resolveWith<TextStyle?>(
          (Set<WidgetState> states) => textTheme.labelMedium?.copyWith(
            fontWeight: states.contains(WidgetState.selected)
                ? FontWeight.w700
                : FontWeight.w500,
            color: states.contains(WidgetState.selected)
                ? scheme.onSurface
                : scheme.onSurfaceVariant,
          ),
        ),
        iconTheme: WidgetStateProperty.resolveWith<IconThemeData?>(
          (Set<WidgetState> states) => IconThemeData(
            size: 24,
            color: states.contains(WidgetState.selected)
                ? scheme.onPrimaryContainer
                : scheme.onSurfaceVariant,
          ),
        ),
      ),

      searchBarTheme: SearchBarThemeData(
        elevation: const WidgetStatePropertyAll<double>(0),
        backgroundColor: WidgetStatePropertyAll<Color>(
          scheme.surfaceContainerLow,
        ),
        side: WidgetStatePropertyAll<BorderSide>(
          BorderSide(color: scheme.outlineVariant),
        ),
        shape: WidgetStatePropertyAll<OutlinedBorder>(
          RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        ),
        constraints: const BoxConstraints(minHeight: 54),
        padding: const WidgetStatePropertyAll<EdgeInsets>(
          EdgeInsets.symmetric(horizontal: 16),
        ),
        hintStyle: WidgetStatePropertyAll<TextStyle?>(
          textTheme.bodyLarge?.copyWith(color: scheme.onSurfaceVariant),
        ),
      ),

      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: scheme.surfaceContainerLow,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: scheme.outlineVariant),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: scheme.outlineVariant),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: scheme.primary, width: 1.6),
        ),
      ),

      segmentedButtonTheme: SegmentedButtonThemeData(
        style: SegmentedButton.styleFrom(
          selectedBackgroundColor: scheme.primaryContainer,
          selectedForegroundColor: scheme.onPrimaryContainer,
          side: BorderSide(color: scheme.outlineVariant),
          textStyle: textTheme.labelLarge,
        ),
      ),

      dialogTheme: DialogThemeData(
        backgroundColor: scheme.surfaceContainerLow,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
        titleTextStyle: textTheme.titleLarge,
      ),

      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: scheme.surfaceContainerLow,
        surfaceTintColor: Colors.transparent,
        showDragHandle: true,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
      ),

      popupMenuTheme: PopupMenuThemeData(
        color: scheme.surfaceContainerLow,
        surfaceTintColor: Colors.transparent,
        elevation: 6,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: scheme.outlineVariant),
        ),
      ),

      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: scheme.inverseSurface,
        contentTextStyle: textTheme.bodyMedium?.copyWith(
          color: scheme.onInverseSurface,
        ),
        insetPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),

      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: scheme.primary,
        linearTrackColor: scheme.surfaceContainerHighest,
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

  /// Plus Jakarta Sans: geometric and friendly at display sizes, still
  /// legible for long file names at body sizes.
  ///
  /// `google_fonts` fetches at first run and caches; if the request fails it
  /// falls back to the platform font rather than blocking the frame.
  static TextTheme _textTheme(ColorScheme scheme) {
    final TextTheme base = GoogleFonts.plusJakartaSansTextTheme(
      ThemeData(brightness: scheme.brightness).textTheme,
    );

    return base
        .copyWith(
          displaySmall: base.displaySmall?.copyWith(
            fontWeight: FontWeight.w800,
            letterSpacing: -1,
          ),
          headlineMedium: base.headlineMedium?.copyWith(
            fontWeight: FontWeight.w800,
            letterSpacing: -0.8,
          ),
          headlineSmall: base.headlineSmall?.copyWith(
            fontWeight: FontWeight.w700,
            letterSpacing: -0.4,
          ),
          titleLarge: base.titleLarge?.copyWith(
            fontWeight: FontWeight.w700,
            letterSpacing: -0.2,
          ),
          titleMedium: base.titleMedium?.copyWith(fontWeight: FontWeight.w700),
          titleSmall: base.titleSmall?.copyWith(fontWeight: FontWeight.w600),
          labelLarge: base.labelLarge?.copyWith(
            fontWeight: FontWeight.w700,
            letterSpacing: 0.1,
          ),
        )
        .apply(bodyColor: scheme.onSurface, displayColor: scheme.onSurface);
  }
}

/// Brand colours that Material's [ColorScheme] has no slot for.
///
/// Read with `AppPalette.of(context)`. Falls back to the light palette when
/// no extension is installed (widget tests pump a bare `MaterialApp`), so
/// widgets never need a null check.
@immutable
class AppPalette extends ThemeExtension<AppPalette> {
  const AppPalette({
    required this.brandGradient,
    required this.success,
    required this.successContainer,
    required this.onSuccessContainer,
    required this.pdf,
    required this.pdfContainer,
    required this.shadow,
  });

  static const AppPalette light = AppPalette(
    brandGradient: LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: <Color>[Color(0xFF4F46E5), Color(0xFF7C3AED), Color(0xFFA855F7)],
    ),
    success: Color(0xFF059669),
    successContainer: Color(0xFFD1FAE5),
    onSuccessContainer: Color(0xFF064E3B),
    pdf: Color(0xFFE11D48),
    pdfContainer: Color(0xFFFFE4E9),
    shadow: Color(0x144F46E5),
  );

  static const AppPalette dark = AppPalette(
    brandGradient: LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: <Color>[Color(0xFF4338CA), Color(0xFF6D28D9), Color(0xFF9333EA)],
    ),
    success: Color(0xFF34D399),
    successContainer: Color(0xFF0F3B2E),
    onSuccessContainer: Color(0xFFA7F3D0),
    pdf: Color(0xFFFB7185),
    pdfContainer: Color(0xFF3F1520),
    shadow: Color(0x66000000),
  );

  final LinearGradient brandGradient;
  final Color success;
  final Color successContainer;
  final Color onSuccessContainer;
  final Color pdf;
  final Color pdfContainer;

  /// Tint for soft card shadows.
  final Color shadow;

  static AppPalette of(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return theme.extension<AppPalette>() ??
        (theme.brightness == Brightness.dark ? dark : light);
  }

  @override
  AppPalette copyWith({
    LinearGradient? brandGradient,
    Color? success,
    Color? successContainer,
    Color? onSuccessContainer,
    Color? pdf,
    Color? pdfContainer,
    Color? shadow,
  }) => AppPalette(
    brandGradient: brandGradient ?? this.brandGradient,
    success: success ?? this.success,
    successContainer: successContainer ?? this.successContainer,
    onSuccessContainer: onSuccessContainer ?? this.onSuccessContainer,
    pdf: pdf ?? this.pdf,
    pdfContainer: pdfContainer ?? this.pdfContainer,
    shadow: shadow ?? this.shadow,
  );

  @override
  AppPalette lerp(AppPalette? other, double t) {
    if (other == null) {
      return this;
    }
    return AppPalette(
      brandGradient: LinearGradient.lerp(
        brandGradient,
        other.brandGradient,
        t,
      )!,
      success: Color.lerp(success, other.success, t)!,
      successContainer: Color.lerp(
        successContainer,
        other.successContainer,
        t,
      )!,
      onSuccessContainer: Color.lerp(
        onSuccessContainer,
        other.onSuccessContainer,
        t,
      )!,
      pdf: Color.lerp(pdf, other.pdf, t)!,
      pdfContainer: Color.lerp(pdfContainer, other.pdfContainer, t)!,
      shadow: Color.lerp(shadow, other.shadow, t)!,
    );
  }
}
