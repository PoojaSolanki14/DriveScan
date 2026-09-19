import 'package:drivescan/app/constants.dart';
import 'package:drivescan/app/router.dart';
import 'package:drivescan/app/theme.dart';
import 'package:drivescan/shared/providers/theme_provider.dart';
import 'package:dynamic_color/dynamic_color.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// Root widget.
class DriveScanApp extends ConsumerWidget {
  const DriveScanApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final GoRouter router = ref.watch(routerProvider);
    final ThemeMode themeMode = ref.watch(themeModeProvider);

    // Android 12+ exposes a palette derived from the user's wallpaper. Where
    // it exists we use it; everywhere else `AppTheme` seeds its own. The
    // harmonise step pulls Material's fixed semantic colours (error, etc.)
    // toward the dynamic palette so they do not clash with it.
    return DynamicColorBuilder(
      builder: (ColorScheme? lightDynamic, ColorScheme? darkDynamic) {
        return MaterialApp.router(
          title: AppConstants.appName,
          debugShowCheckedModeBanner: false,
          routerConfig: router,
          theme: AppTheme.light(lightDynamic?.harmonized()),
          darkTheme: AppTheme.dark(darkDynamic?.harmonized()),
          themeMode: themeMode,
          builder: (BuildContext context, Widget? child) {
            // Clamp accessibility text scaling. Users who set 200% deserve
            // larger text, but past ~1.4 the login button's label wraps out of
            // its own bounds, and a broken sign-in helps nobody.
            final MediaQueryData media = MediaQuery.of(context);
            return MediaQuery(
              data: media.copyWith(
                textScaler: media.textScaler.clamp(
                  minScaleFactor: 0.85,
                  maxScaleFactor: 1.4,
                ),
              ),
              child: child ?? const SizedBox.shrink(),
            );
          },
        );
      },
    );
  }
}
