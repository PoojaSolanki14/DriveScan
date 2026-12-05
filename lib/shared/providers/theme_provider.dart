import 'dart:async';

import 'package:drivescan/app/constants.dart';
import 'package:drivescan/core/exceptions/app_exception.dart';
import 'package:drivescan/core/storage/secure_storage_service.dart';
import 'package:drivescan/core/utils/app_logger.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The user's light/dark preference, persisted across launches.
///
/// Defaults to [ThemeMode.system] so the app matches the OS until the user
/// says otherwise.
class ThemeController extends AsyncNotifier<ThemeMode> {
  @override
  FutureOr<ThemeMode> build() async {
    final SecureStorageService storage = ref.watch(
      secureStorageServiceProvider,
    );
    final String? stored = await storage.read(AppConstants.kThemeModeKey);
    return _decode(stored);
  }

  /// Never throws: callers are fire-and-forget button handlers, where a
  /// rethrown error would only surface as an uncaught zone error.
  Future<void> setThemeMode(ThemeMode mode) async {
    // Update optimistically: theme switching should feel instantaneous, and a
    // failed write only means the choice does not survive a restart — not
    // worth interrupting the user over, so it is logged and kept in memory.
    state = AsyncValue<ThemeMode>.data(mode);
    try {
      await ref
          .read(secureStorageServiceProvider)
          .write(AppConstants.kThemeModeKey, mode.name);
    } on StorageException catch (error, stackTrace) {
      AppLogger.w('Theme preference not persisted', error, stackTrace);
    }
  }

  static ThemeMode _decode(String? raw) => switch (raw) {
    'light' => ThemeMode.light,
    'dark' => ThemeMode.dark,
    _ => ThemeMode.system,
  };
}

final AsyncNotifierProvider<ThemeController, ThemeMode> themeProvider =
    AsyncNotifierProvider<ThemeController, ThemeMode>(ThemeController.new);

/// The resolved mode for `MaterialApp.themeMode`.
///
/// Collapses the async load into a usable value so the first frame renders in
/// the system theme rather than waiting on disk.
final Provider<ThemeMode> themeModeProvider = Provider<ThemeMode>(
  (Ref ref) => ref.watch(themeProvider).value ?? ThemeMode.system,
);
