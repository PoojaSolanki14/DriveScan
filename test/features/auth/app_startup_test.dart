import 'dart:async';

import 'package:drivescan/app/router.dart';
import 'package:drivescan/features/auth/domain/entities/app_user.dart';
import 'package:drivescan/features/auth/domain/repository/auth_repository.dart';
import 'package:drivescan/features/auth/presentation/providers/auth_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeAuthRepository implements AuthRepository {
  // Closed by the test's tearDown.
  // ignore: close_sinks
  final StreamController<AppUser?> auth = StreamController<AppUser?>();
  int restoreCalls = 0;

  @override
  Stream<AppUser?> authStateChanges() => auth.stream;

  @override
  AppUser? get currentUser => null;

  @override
  Future<AppUser?> restoreSession() async {
    restoreCalls++;
    return null;
  }

  @override
  Future<AppUser> signInWithGoogle() => throw UnimplementedError();

  @override
  Future<void> signOut() async {}

  @override
  Future<void> revokeAccess() async {}
}

void main() {
  late _FakeAuthRepository repository;
  late ProviderContainer container;

  setUp(() {
    repository = _FakeAuthRepository();
    container = ProviderContainer(
      overrides: [authRepositoryProvider.overrideWithValue(repository)],
    );
    addTearDown(container.dispose);
    addTearDown(repository.auth.close);
  });

  // Regression: startup `read`s the auth stream. With nothing else listening
  // during the splash, Riverpod paused the stream provider and the startup
  // future never completed — the app sat on the splash forever.
  test('startup completes when only the router is listening', () async {
    final List<AppFlowState> flow = <AppFlowState>[];
    container.listen<AppFlowState>(
      appFlowStateProvider,
      (AppFlowState? _, AppFlowState next) => flow.add(next),
      fireImmediately: true,
    );

    repository.auth.add(null);
    await container
        .read(appStartupProvider.future)
        .timeout(const Duration(seconds: 3));

    expect(repository.restoreCalls, 1);
    expect(container.read(appFlowStateProvider), AppFlowState.signedOut);
  });

  test('a later sign-out does not re-run startup or silent restore', () async {
    container.listen<AppFlowState>(
      appFlowStateProvider,
      (AppFlowState? _, AppFlowState _) {},
      fireImmediately: true,
    );
    repository.auth.add(const AppUser(id: 'u1', email: 'a@b.c'));
    await container
        .read(appStartupProvider.future)
        .timeout(const Duration(seconds: 3));
    expect(container.read(appFlowStateProvider), AppFlowState.signedIn);

    repository.auth.add(null);
    await Future<void>.delayed(Duration.zero);

    expect(container.read(appFlowStateProvider), AppFlowState.signedOut);
    expect(repository.restoreCalls, 0);
  });
}
