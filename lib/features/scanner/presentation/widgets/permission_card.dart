import 'package:drivescan/features/scanner/presentation/providers/camera_providers.dart';
import 'package:flutter/material.dart';

/// Explains why the camera is needed and offers the one action that will
/// actually work.
///
/// The distinction that matters is [CameraPermission.permanentlyDenied]: on
/// Android a second `request()` after a permanent denial returns immediately
/// with the same denial and shows no dialog. Offering "Allow" there is a
/// button that visibly does nothing, which reads as a broken app rather than a
/// settings problem — so that state gets "Open settings" instead.
class PermissionCard extends StatelessWidget {
  const PermissionCard({
    required this.permission,
    required this.onRequest,
    required this.onOpenSettings,
    super.key,
  });

  final CameraPermission permission;
  final VoidCallback onRequest;
  final VoidCallback onOpenSettings;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;

    final bool permanent = permission == CameraPermission.permanentlyDenied;

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Container(
                width: 88,
                height: 88,
                decoration: BoxDecoration(
                  color: scheme.primaryContainer,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  permanent
                      ? Icons.no_photography_outlined
                      : Icons.photo_camera_outlined,
                  size: 40,
                  color: scheme.onPrimaryContainer,
                ),
              ),
              const SizedBox(height: 24),
              Text(
                permanent ? 'Camera access is off' : 'Allow camera access',
                style: theme.textTheme.headlineSmall,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 12),
              Text(
                permanent
                    ? 'Drive Scan needs the camera to scan documents. Turn it '
                          'on in Settings, then come back.'
                    : 'Drive Scan uses the camera only to scan the documents '
                          'you choose. Nothing is captured until you tap the '
                          'shutter.',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 28),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: permanent ? onOpenSettings : onRequest,
                  child: Text(permanent ? 'Open settings' : 'Allow camera'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
