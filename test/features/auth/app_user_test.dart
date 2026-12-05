import 'package:drivescan/features/auth/domain/entities/app_user.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('AppUser.greetingName', () {
    test('uses the first word of the display name', () {
      const AppUser user = AppUser(
        id: 'u1',
        email: 'pooja@example.com',
        displayName: 'Pooja Sharma',
      );

      expect(user.greetingName, 'Pooja');
    });

    test(
      'falls back to the email local part when there is no display name',
      () {
        const AppUser user = AppUser(id: 'u1', email: 'pooja@example.com');

        expect(user.greetingName, 'pooja');
      },
    );

    test('falls back when the display name is blank', () {
      // Google returns an empty string rather than null for some accounts.
      const AppUser user = AppUser(
        id: 'u1',
        email: 'pooja@example.com',
        displayName: '   ',
      );

      expect(user.greetingName, 'pooja');
    });
  });

  group('AppUser.initials', () {
    test('takes first and last initials of a multi-word name', () {
      const AppUser user = AppUser(
        id: 'u1',
        email: 'p@example.com',
        displayName: 'Pooja Rani Sharma',
      );

      expect(user.initials, 'PS');
    });

    test('takes a single initial for a one-word name', () {
      const AppUser user = AppUser(
        id: 'u1',
        email: 'p@example.com',
        displayName: 'Pooja',
      );

      expect(user.initials, 'P');
    });

    test('collapses irregular whitespace between names', () {
      const AppUser user = AppUser(
        id: 'u1',
        email: 'p@example.com',
        displayName: 'Pooja   Sharma',
      );

      expect(user.initials, 'PS');
    });

    test('falls back to the email initial with no display name', () {
      const AppUser user = AppUser(id: 'u1', email: 'pooja@example.com');

      expect(user.initials, 'P');
    });

    test('does not throw when both name and email are empty', () {
      const AppUser user = AppUser(id: 'u1', email: '');

      expect(user.initials, '?');
    });
  });

  group('serialisation', () {
    test('round-trips through JSON', () {
      final AppUser user = AppUser(
        id: 'u1',
        email: 'pooja@example.com',
        displayName: 'Pooja Sharma',
        photoUrl: 'https://example.com/p.jpg',
        isEmailVerified: true,
        createdAt: DateTime.utc(2026, 7, 27),
      );

      expect(AppUser.fromJson(user.toJson()), user);
    });
  });
}
