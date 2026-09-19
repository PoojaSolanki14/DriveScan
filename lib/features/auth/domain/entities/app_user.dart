import 'package:freezed_annotation/freezed_annotation.dart';

part 'app_user.freezed.dart';
part 'app_user.g.dart';

/// The signed-in user, as the rest of the app understands them.
///
/// Deliberately decoupled from `firebase_auth.User`: nothing above the data
/// layer should import a Firebase type, so swapping or adding an auth provider
/// later stays a data-layer change.
@freezed
abstract class AppUser with _$AppUser {
  const factory AppUser({
    /// Firebase UID. Stable for the lifetime of the account and safe to use as
    /// a Firestore document id in later phases.
    required String id,
    required String email,
    String? displayName,
    String? photoUrl,
    @Default(false) bool isEmailVerified,
    DateTime? createdAt,
    DateTime? lastSignInAt,
  }) = _AppUser;

  const AppUser._();

  factory AppUser.fromJson(Map<String, dynamic> json) =>
      _$AppUserFromJson(json);

  /// Best available name for greeting the user.
  ///
  /// Falls back to the local part of the email, since a Google account can
  /// legitimately have no display name.
  String get greetingName {
    final String? name = displayName?.trim();
    if (name != null && name.isNotEmpty) {
      return name.split(' ').first;
    }
    final int at = email.indexOf('@');
    return at > 0 ? email.substring(0, at) : email;
  }

  /// One- or two-letter monogram for the avatar placeholder when the user has
  /// no photo, or while it is still loading.
  String get initials {
    final String? name = displayName?.trim();
    if (name == null || name.isEmpty) {
      return email.isNotEmpty ? email[0].toUpperCase() : '?';
    }
    final List<String> parts = name
        .split(RegExp(r'\s+'))
        .where((String p) => p.isNotEmpty)
        .toList();
    if (parts.length == 1) {
      return parts.first[0].toUpperCase();
    }
    return (parts.first[0] + parts.last[0]).toUpperCase();
  }
}
