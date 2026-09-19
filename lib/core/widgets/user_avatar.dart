import 'package:flutter/material.dart';

/// Circular profile picture with an initials fallback.
///
/// The fallback is not just for users without a photo: Google's avatar CDN can
/// be slow or blocked, and a bare grey circle reads as broken. Initials render
/// immediately from data we already have.
///
/// Takes primitives rather than the auth feature's user entity so that core
/// does not depend on a feature.
class UserAvatar extends StatelessWidget {
  const UserAvatar({
    required this.initials,
    super.key,
    this.photoUrl,
    this.radius = 24,
  });

  /// One or two letters shown when there is no photo, or it fails to load.
  final String initials;
  final String? photoUrl;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final String? photoUrl = this.photoUrl;

    return CircleAvatar(
      radius: radius,
      backgroundColor: scheme.primaryContainer,
      foregroundImage: photoUrl == null || photoUrl.isEmpty
          ? null
          : NetworkImage(photoUrl),
      // Shown while the network image loads and if it fails outright.
      onForegroundImageError: photoUrl == null || photoUrl.isEmpty
          ? null
          : (_, _) {},
      child: Text(
        initials,
        style: TextStyle(
          fontSize: radius * 0.7,
          fontWeight: FontWeight.w600,
          color: scheme.onPrimaryContainer,
        ),
      ),
    );
  }
}
