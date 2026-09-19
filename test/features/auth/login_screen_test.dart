import 'dart:async';

import 'package:drivescan/core/exceptions/app_exception.dart';
import 'package:drivescan/core/services/connectivity_service.dart';
import 'package:drivescan/core/widgets/inline_error_banner.dart';
import 'package:drivescan/features/auth/domain/entities/app_user.dart';
import 'package:drivescan/features/auth/domain/repository/auth_repository.dart';
import 'package:drivescan/features/auth/presentation/providers/auth_providers.dart';
import 'package:drivescan/features/auth/presentation/screens/login_screen.dart';
import 'package:drivescan/shared/providers/app_info_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

/// An [AuthRepository] whose sign-in result the test controls.
class _FakeAuthRepository implements AuthRepository {
  _FakeAuthRepository({this.signInError});

  /// Thrown from [signInWithGoogle] when set.
  final AppException? signInError;

  /// Completed by the test to release a pending sign-in.
  final Completer<void> gate = Completer<void>();

  bool useGate = false;

  @override
  Stream<AppUser?> authStateChanges() => const Stream<AppUser?>.empty();

  @override
  AppUser? get currentUser => null;

  @override
  Future<AppUser> signInWithGoogle() async {
    if (useGate) {
      await gate.future;
    }
    if (signInError != null) {
      throw signInError!;
    }
    return const AppUser(id: 'u1', email: 'pooja@example.com');
  }

  @override
  Future<AppUser?> restoreSession() async => null;

  @override
  Future<void> signOut() async {}

  @override
  Future<void> revokeAccess() async {}
}

Widget _wrap({
  required _FakeAuthRepository repository,
  bool isOnline = true,
}) {
  return ProviderScope(
    // `Override` is not exported from flutter_riverpod 3.x, so the list type
    // is left to inference rather than annotated.
    overrides: [
      authRepositoryProvider.overrideWithValue(repository),
      connectivityProvider.overrideWith(
        (Ref ref) => Stream<bool>.value(isOnline),
      ),
      appVersionProvider.overrideWithValue('1.0.0 (1)'),
    ],
    child: const MaterialApp(home: LoginScreen()),
  );
}

void main() {
  setUpAll(() {
    // Keep the test hermetic: without this, google_fonts attempts an HTTP
    // fetch and logs failures on every pump.
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  testWidgets('shows the brand, tagline and a single sign-in action', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(_wrap(repository: _FakeAuthRepository()));
    await tester.pump();

    expect(find.text('DriveScan'), findsOneWidget);
    expect(find.text('Scan PDFs & Save to Google Drive'), findsOneWidget);
    expect(find.text('Continue with Google'), findsOneWidget);
    expect(find.text('Version 1.0.0 (1)'), findsOneWidget);

    // The value of this screen is that it offers exactly one path.
    expect(find.byType(TextField), findsNothing);
  });

  testWidgets('shows a busy state while sign-in is in flight', (
    WidgetTester tester,
  ) async {
    final _FakeAuthRepository repository = _FakeAuthRepository()
      ..useGate = true;

    await tester.pumpWidget(_wrap(repository: repository));
    await tester.pump();

    await tester.tap(find.text('Continue with Google'));
    await tester.pump();

    expect(find.text('Signing in…'), findsOneWidget);
    expect(find.text('Continue with Google'), findsNothing);

    repository.gate.complete();
    await tester.pumpAndSettle();
  });

  testWidgets('surfaces a failure inline rather than in a dialog', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      _wrap(
        repository: _FakeAuthRepository(
          signInError: const NetworkException('no route to host'),
        ),
      ),
    );
    await tester.pump();

    await tester.tap(find.text('Continue with Google'));
    await tester.pumpAndSettle();

    expect(find.byType(InlineErrorBanner), findsOneWidget);
    expect(find.textContaining("You're offline"), findsOneWidget);
    expect(find.byType(AlertDialog), findsNothing);
    // The retry affordance must remain reachable.
    expect(find.text('Try again'), findsOneWidget);
  });

  testWidgets('stays silent when the user cancels the account picker', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      _wrap(
        repository: _FakeAuthRepository(
          signInError: const SignInCancelledException(),
        ),
      ),
    );
    await tester.pump();

    await tester.tap(find.text('Continue with Google'));
    await tester.pumpAndSettle();

    expect(find.byType(InlineErrorBanner), findsNothing);
    expect(find.text('Continue with Google'), findsOneWidget);
  });

  testWidgets('disables sign-in and explains why when offline', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      _wrap(repository: _FakeAuthRepository(), isOnline: false),
    );
    await tester.pump();

    expect(find.textContaining('Connect to the internet'), findsOneWidget);

    final FilledButton button = tester.widget<FilledButton>(
      find.byType(FilledButton),
    );
    expect(button.onPressed, isNull);
  });
}
