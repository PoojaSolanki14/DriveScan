import 'package:drivescan/core/errors/failure.dart';
import 'package:drivescan/core/exceptions/app_exception.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('mapExceptionToFailure', () {
    test('maps a user cancellation to a silent, non-retryable failure', () {
      // The UI checks for this type to stay quiet. If this regresses, users
      // get an error banner for backing out of the account picker.
      final Failure failure = mapExceptionToFailure(
        const SignInCancelledException(),
      );

      expect(failure, isA<CancelledFailure>());
      expect(failure.message, isEmpty);
      expect(failure.isRetryable, isFalse);
    });

    test('maps a network exception to NetworkFailure', () {
      final Failure failure = mapExceptionToFailure(
        const NetworkException('socket closed'),
      );

      expect(failure, isA<NetworkFailure>());
      expect(failure.isRetryable, isTrue);
      expect(failure.debugDetail, 'socket closed');
    });

    test('routes a provider configuration error to PlayServicesFailure', () {
      final Failure failure = mapExceptionToFailure(
        const GoogleSignInFailedException(
          'sdk unavailable',
          code: 'providerConfigurationError',
        ),
      );

      expect(failure, isA<PlayServicesFailure>());
      expect(failure.message, contains('Google Play services'));
    });

    test('gives client configuration errors actionable copy', () {
      // Reinstalling the same build cannot fix a console/build mismatch, so
      // the copy must not suggest it.
      for (final String code in <String>[
        'clientConfigurationError',
        'missing_server_client_id',
        'missing_id_token',
      ]) {
        final Failure failure = mapExceptionToFailure(
          GoogleSignInFailedException('bad config', code: code),
        );

        expect(failure, isA<AuthFailure>(), reason: code);
        expect(failure.message, contains("isn't set up correctly"));
        expect(failure.message, isNot(contains('reinstall')));
      }
    });

    test('no longer treats retired 6.x codes as Play services failures', () {
      for (final String code in <String>[
        'SIGN_IN_REQUIRED',
        'API_NOT_CONNECTED',
      ]) {
        final Failure failure = mapExceptionToFailure(
          GoogleSignInFailedException('legacy', code: code),
        );

        expect(failure, isA<AuthFailure>(), reason: code);
      }
    });

    test('maps a generic Google failure to AuthFailure', () {
      final Failure failure = mapExceptionToFailure(
        const GoogleSignInFailedException('boom', code: 'unknownError'),
      );

      expect(failure, isA<AuthFailure>());
      expect(failure.message, isNotEmpty);
    });

    test('gives expired Firebase sessions their own copy', () {
      final Failure failure = mapExceptionToFailure(
        const AuthException('token expired', code: 'user-token-expired'),
      );

      expect(failure, isA<AuthFailure>());
      expect(failure.message, contains('session expired'));
    });

    test('never leaks raw SDK text into user-facing copy', () {
      const String sdkNoise = 'PlatformException(sign_in_failed, 10:, null)';
      final Failure failure = mapExceptionToFailure(
        const AuthException(sdkNoise, code: 'internal-error'),
      );

      expect(failure.message, isNot(contains('PlatformException')));
      expect(failure.debugDetail, contains(sdkNoise));
    });

    test('falls back to UnexpectedFailure for an unknown error', () {
      final Failure failure = mapExceptionToFailure(StateError('nope'));

      expect(failure, isA<UnexpectedFailure>());
      expect(failure.message, isNotEmpty);
    });

    test('gives each document filesystem failure its own copy', () {
      // A failed save used to surface as "That image couldn't be processed",
      // which sent users back to the scanner for a storage problem.
      const Map<String, String> expected = <String, String>{
        'save_failed': 'saved',
        'open_failed': 'opened',
        'rename_failed': 'renamed',
        'move_failed': 'moved',
        'delete_failed': 'deleted',
        'folder_create_failed': 'folder',
        'folder_delete_failed': 'folder',
      };
      for (final MapEntry<String, String> entry in expected.entries) {
        final Failure failure = mapExceptionToFailure(
          StorageException('Could not do it', code: entry.key),
        );
        expect(failure.message, contains(entry.value), reason: entry.key);
        expect(failure.message, isNot(contains('image')), reason: entry.key);
        expect(failure.message, isNot(contains('settings')), reason: entry.key);
      }
    });
  });
}
