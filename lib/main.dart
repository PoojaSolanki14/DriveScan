import 'dart:async';
import 'dart:ui' show PlatformDispatcher;

import 'package:drivescan/app/app.dart';
import 'package:drivescan/app/constants.dart';
import 'package:drivescan/app/theme.dart';
import 'package:drivescan/core/utils/app_logger.dart';
import 'package:drivescan/firebase_options.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

Future<void> main() async {
  // runZonedGuarded wraps everything so that errors thrown outside a Flutter
  // callback — a stray async gap, a platform-channel completion — are logged
  // rather than vanishing. Phase 9 points these handlers at Crashlytics.
  await runZonedGuarded<Future<void>>(
    () async {
      WidgetsFlutterBinding.ensureInitialized();

      FlutterError.onError = (FlutterErrorDetails details) {
        FlutterError.presentError(details);
        AppLogger.e(
          'Flutter framework error',
          details.exception,
          details.stack,
        );
      };

      PlatformDispatcher.instance.onError = (Object error, StackTrace stack) {
        AppLogger.e('Uncaught platform error', error, stack);
        return true;
      };

      await SystemChrome.setPreferredOrientations(<DeviceOrientation>[
        DeviceOrientation.portraitUp,
        DeviceOrientation.portraitDown,
      ]);

      // Edge-to-edge is mandatory on Android 15+; setting it explicitly keeps
      // earlier versions rendering the same way.
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);

      try {
        await Firebase.initializeApp(
          options: DefaultFirebaseOptions.currentPlatform,
        );
      } on Object catch (error, stackTrace) {
        // Without this the zone handler logs the error and the user is left
        // on the native launch screen forever. Nothing in the app works
        // without Firebase Auth, so a plain explanation is the best we can do.
        AppLogger.e('Firebase initialization failed', error, stackTrace);
        runApp(const _StartupFailureApp());
        return;
      }
      AppLogger.i('Firebase initialized');

      runApp(const ProviderScope(child: DriveScanApp()));
    },
    (Object error, StackTrace stack) {
      AppLogger.e('Uncaught zone error', error, stack);
    },
  );
}

/// Shown only when the app cannot start at all.
///
/// Deliberately depends on nothing but Flutter itself — no providers, no
/// theme extensions, no fonts package — since any of those may be what broke.
class _StartupFailureApp extends StatelessWidget {
  const _StartupFailureApp();

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: AppConstants.appName,
      debugShowCheckedModeBanner: false,
      theme: ThemeData(colorSchemeSeed: AppTheme.seedColor),
      darkTheme: ThemeData(
        colorSchemeSeed: AppTheme.seedColor,
        brightness: Brightness.dark,
      ),
      home: Builder(
        builder: (BuildContext context) {
          final ThemeData theme = Theme.of(context);
          return Scaffold(
            body: SafeArea(
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Icon(
                        Icons.error_outline_rounded,
                        size: 48,
                        color: theme.colorScheme.error,
                      ),
                      const SizedBox(height: 16),
                      Text(
                        "${AppConstants.appName} couldn't start",
                        style: theme.textTheme.titleLarge,
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Close the app and open it again. If this keeps '
                        'happening, update the app from the store.',
                        style: theme.textTheme.bodyMedium,
                        textAlign: TextAlign.center,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
