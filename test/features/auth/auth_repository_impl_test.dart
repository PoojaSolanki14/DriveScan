import 'package:drivescan/core/services/connectivity_service.dart';
import 'package:drivescan/core/storage/secure_storage_service.dart';
import 'package:drivescan/features/auth/data/datasource/firebase_auth_datasource.dart';
import 'package:drivescan/features/auth/data/datasource/google_auth_datasource.dart';
import 'package:drivescan/features/auth/data/repository/auth_repository_impl.dart';
import 'package:drivescan/features/auth/domain/entities/app_user.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeGoogle implements GoogleAuthDataSource {
  bool failSignOut = false;
  int silentAttempts = 0;

  @override
  Future<String> authenticate() async => 'id-token';

  @override
  Future<String?> attemptSilentAuthentication() async {
    silentAttempts++;
    return 'id-token';
  }

  @override
  Future<void> signOut() async {
    if (failSignOut) {
      throw StateError('google exploded');
    }
  }

  @override
  Future<void> disconnect() async => throw StateError('google exploded');

  @override
  Future<String?> accessToken({required bool interactive}) async => null;

  @override
  Future<void> invalidate(String token) async {}
}

class _FakeFirebase implements FirebaseAuthDataSource {
  int signOutCalls = 0;

  @override
  AppUser? get currentUser => null;

  @override
  Stream<AppUser?> userChanges() => const Stream<AppUser?>.empty();

  @override
  Future<AppUser> signInWithGoogleIdToken(String idToken) async =>
      const AppUser(id: 'u1', email: 'someone@example.com');

  @override
  Future<void> signOut() async => signOutCalls++;
}

class _OnlineConnectivity implements ConnectivityService {
  @override
  Future<bool> hasConnection() async => true;

  @override
  Stream<bool> onConnectivityChanged() => const Stream<bool>.empty();
}

class _RecordingStorage implements SecureStorageService {
  final List<String> deleted = <String>[];
  bool cleared = false;

  @override
  Future<void> clear() async => cleared = true;

  @override
  Future<void> delete(String key) async => deleted.add(key);

  @override
  Future<String?> read(String key) async => null;

  @override
  Future<void> write(String key, String value) async {}
}

void main() {
  late _FakeGoogle google;
  late _FakeFirebase firebase;
  late _RecordingStorage storage;
  late AuthRepositoryImpl repository;

  setUp(() {
    google = _FakeGoogle();
    firebase = _FakeFirebase();
    storage = _RecordingStorage();
    repository = AuthRepositoryImpl(
      firebaseAuth: firebase,
      googleAuth: google,
      connectivity: _OnlineConnectivity(),
      secureStorage: storage,
      userScopedStorageKeys: const <String>['user.drive_folder'],
    );
  });

  test('signs out of Firebase even when the Google step throws', () async {
    google.failSignOut = true;

    await repository.signOut();

    expect(firebase.signOutCalls, 1);
  });

  test('revokeAccess still ends the Firebase session', () async {
    await repository.revokeAccess();

    expect(firebase.signOutCalls, 1);
  });

  test('clears only user-scoped keys, keeping device preferences', () async {
    await repository.signOut();

    expect(storage.deleted, <String>['user.drive_folder']);
    expect(storage.cleared, isFalse);
  });

  test(
    'never silently restores a session after an explicit sign-out',
    () async {
      await repository.signOut();

      expect(await repository.restoreSession(), isNull);
      expect(google.silentAttempts, 0);
    },
  );

  test('silently restores when there was no explicit sign-out', () async {
    expect(await repository.restoreSession(), isNotNull);
    expect(google.silentAttempts, 1);
  });
}
