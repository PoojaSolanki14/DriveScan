import 'package:drivescan/core/exceptions/app_exception.dart';
import 'package:drivescan/core/utils/app_logger.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Key/value storage backed by the Android Keystore and the iOS Keychain.
///
/// What this is **not** used for: session tokens. Firebase Auth persists its
/// own refresh token in platform-secure storage and exposes the session via
/// `authStateChanges()`, so duplicating it here would add a second copy of a
/// credential without adding any security. This holds small user preferences
/// that we would rather not leave in plain `SharedPreferences`.
class SecureStorageService {
  SecureStorageService({FlutterSecureStorage? storage})
    : _storage =
          storage ??
          const FlutterSecureStorage(
            // `first_unlock` rather than the stricter `first_unlock_this_device`
            // so preferences survive a device-to-device transfer, and rather
            // than `unlocked` so a background task can still read them.
            iOptions: IOSOptions(
              accessibility: KeychainAccessibility.first_unlock,
            ),
          );

  final FlutterSecureStorage _storage;

  Future<String?> read(String key) async {
    try {
      return await _storage.read(key: key);
    } on Object catch (error, stackTrace) {
      // A corrupt keystore entry (common after a restore-from-backup on
      // Android) must not be fatal — degrade to "no value stored".
      AppLogger.w('Secure read failed for "$key"', error, stackTrace);
      return null;
    }
  }

  Future<void> write(String key, String value) async {
    try {
      await _storage.write(key: key, value: value);
    } on Object catch (error, stackTrace) {
      AppLogger.e('Secure write failed for "$key"', error, stackTrace);
      throw StorageException(
        'Could not persist "$key"',
        cause: error,
        stackTrace: stackTrace,
      );
    }
  }

  Future<void> delete(String key) async {
    try {
      await _storage.delete(key: key);
    } on Object catch (error, stackTrace) {
      AppLogger.w('Secure delete failed for "$key"', error, stackTrace);
    }
  }

  /// Wipes everything this app owns. Called on sign-out so a second user on a
  /// shared device does not inherit the first user's preferences.
  Future<void> clear() async {
    try {
      await _storage.deleteAll();
    } on Object catch (error, stackTrace) {
      AppLogger.w('Secure clear failed', error, stackTrace);
    }
  }
}

final Provider<SecureStorageService> secureStorageServiceProvider =
    Provider<SecureStorageService>((Ref ref) => SecureStorageService());
