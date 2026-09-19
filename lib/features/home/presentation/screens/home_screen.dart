import 'package:drivescan/app/constants.dart';
import 'package:drivescan/app/router.dart';
import 'package:drivescan/core/errors/failure.dart';
import 'package:drivescan/core/widgets/adaptive_page_body.dart';
import 'package:drivescan/core/widgets/user_avatar.dart';
import 'package:drivescan/features/auth/domain/entities/app_user.dart';
import 'package:drivescan/features/auth/presentation/providers/auth_providers.dart';
import 'package:drivescan/features/documents/presentation/providers/documents_providers.dart';
import 'package:drivescan/features/scanner/presentation/providers/scanner_providers.dart';
import 'package:drivescan/features/scanner/presentation/scanner_launcher.dart';
import 'package:drivescan/features/scanner/services/scanner_engine.dart';
import 'package:drivescan/shared/providers/theme_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// Start of the signed-in app: scan, the document library, and Drive.
class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Sign-out is the only auth action reachable from here. It rarely fails,
    // but when it does the user must hear about it — otherwise the menu just
    // closes and they are left wondering whether they are still signed in.
    // A SnackBar rather than an inline banner: this is a transient notice
    // about a menu action, not a blocker on the page's main task.
    ref.listen<AsyncValue<void>>(authControllerProvider, (
      AsyncValue<void>? _,
      AsyncValue<void> next,
    ) {
      if (next case AsyncError<void>(:final Object error)) {
        final String message = error is Failure && error.message.isNotEmpty
            ? error.message
            : "Couldn't sign out. Please try again.";
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(message)));
        ref.read(authControllerProvider.notifier).dismissError();
      }
    });

    final AppUser? user = ref.watch(currentUserProvider);

    // The router guarantees a session before this screen mounts. This guard
    // covers the single frame between sign-out and the redirect landing.
    if (user == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text(AppConstants.appName),
        actions: <Widget>[
          const _ThemeToggle(),
          const SizedBox(width: 4),
          _AccountMenu(user: user),
          const SizedBox(width: 8),
        ],
      ),
      body: AdaptivePageBody(
        maxWidth: 640,
        child: ListView(
          padding: const EdgeInsets.only(top: 8, bottom: 32),
          children: <Widget>[
            _ProfileCard(user: user),
            const SizedBox(height: 28),
            const _ScanCard(),
            const SizedBox(height: 28),
            Text('Library', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 12),
            Card(
              child: ListTile(
                leading: const _TileIcon(icon: Icons.folder_outlined),
                title: const Text('Documents'),
                subtitle: const Text('Open, search and share your saved PDFs'),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () => context.pushNamed(AppRoute.documents.name),
              ),
            ),
            const SizedBox(height: 8),
            const _DriveCard(),
          ],
        ),
      ),
    );
  }
}

/// The primary action. Deliberately the only filled, full-width control on the
/// screen — scanning is what the app is for, and everything else here is
/// secondary to it.
class _ScanCard extends ConsumerWidget {
  const _ScanCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ThemeData theme = Theme.of(context);
    final ScannerCapabilities? capabilities = ref.watch(
      scannerCapabilitiesProvider,
    );

    return Card(
      color: theme.colorScheme.primaryContainer,
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Icon(
                  Icons.document_scanner_outlined,
                  color: theme.colorScheme.onPrimaryContainer,
                ),
                const SizedBox(width: 12),
                Text(
                  'Scan a document',
                  style: theme.textTheme.titleMedium?.copyWith(
                    color: theme.colorScheme.onPrimaryContainer,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              capabilities?.autoCapture ?? false
                  ? 'Automatic edge detection and capture. Multiple pages in '
                        'one go.'
                  : 'Capture a page, then straighten it with the corner '
                        'handles.',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onPrimaryContainer.withValues(
                  alpha: 0.8,
                ),
              ),
            ),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: () => startScan(context, ref),
                icon: const Icon(Icons.add_a_photo_outlined, size: 20),
                label: const Text('Start scanning'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ProfileCard extends StatelessWidget {
  const _ProfileCard({required this.user});

  final AppUser user;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Row(
          children: <Widget>[
            UserAvatar(
              initials: user.initials,
              photoUrl: user.photoUrl,
              radius: 28,
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    'Hello ${user.greetingName} 👋',
                    style: theme.textTheme.titleLarge,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    user.email,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TileIcon extends StatelessWidget {
  const _TileIcon({required this.icon});

  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return CircleAvatar(
      backgroundColor: scheme.secondaryContainer,
      child: Icon(icon, color: scheme.onSecondaryContainer),
    );
  }
}

/// Google Drive status, with the one-tap grant.
///
/// Connecting here is optional — the first "Save to Google Drive" asks too —
/// but it lets a user who knows they want Drive get the consent out of the
/// way before they are in the middle of saving something.
class _DriveCard extends ConsumerWidget {
  const _DriveCard();

  Future<void> _connect(BuildContext context, WidgetRef ref) async {
    final Failure? failure = await ref
        .read(driveConnectionProvider.notifier)
        .connect();
    if (failure != null && context.mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(failure.message)));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AsyncValue<bool> connection = ref.watch(driveConnectionProvider);
    final bool connected = connection.value ?? false;

    return Card(
      child: ListTile(
        leading: _TileIcon(
          icon: connected
              ? Icons.cloud_done_outlined
              : Icons.add_to_drive_outlined,
        ),
        title: const Text('Google Drive'),
        subtitle: Text(
          connected
              ? 'Connected. Saved PDFs go to the DriveScan folder.'
              : 'Save PDFs to a DriveScan folder in your Drive',
        ),
        trailing: connection.isLoading
            ? const SizedBox.square(
                dimension: 24,
                child: CircularProgressIndicator(strokeWidth: 2.5),
              )
            : connected
            ? null
            : TextButton(
                onPressed: () => _connect(context, ref),
                child: const Text('Connect'),
              ),
      ),
    );
  }
}

class _ThemeToggle extends ConsumerWidget {
  const _ThemeToggle();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ThemeMode mode = ref.watch(themeModeProvider);

    // Cycles system → light → dark. A three-state cycle keeps "follow the
    // system" reachable, which a plain on/off switch throws away permanently
    // the first time it is tapped.
    final (IconData icon, String tooltip, ThemeMode next) = switch (mode) {
      ThemeMode.system => (
        Icons.brightness_auto_outlined,
        'Theme: system',
        ThemeMode.light,
      ),
      ThemeMode.light => (
        Icons.light_mode_outlined,
        'Theme: light',
        ThemeMode.dark,
      ),
      ThemeMode.dark => (
        Icons.dark_mode_outlined,
        'Theme: dark',
        ThemeMode.system,
      ),
    };

    return IconButton(
      icon: Icon(icon),
      tooltip: tooltip,
      onPressed: () => ref.read(themeProvider.notifier).setThemeMode(next),
    );
  }
}

class _AccountMenu extends ConsumerWidget {
  const _AccountMenu({required this.user});

  final AppUser user;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bool isBusy = ref.watch(authControllerProvider).isLoading;

    return PopupMenuButton<_AccountAction>(
      tooltip: 'Account',
      position: PopupMenuPosition.under,
      enabled: !isBusy,
      icon: UserAvatar(
        initials: user.initials,
        photoUrl: user.photoUrl,
        radius: 16,
      ),
      onSelected: (_AccountAction action) async {
        switch (action) {
          case _AccountAction.signOut:
            await ref.read(authControllerProvider.notifier).signOut();
        }
      },
      itemBuilder: (_) => <PopupMenuEntry<_AccountAction>>[
        PopupMenuItem<_AccountAction>(
          enabled: false,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                user.displayName ?? user.greetingName,
                style: Theme.of(context).textTheme.titleSmall,
              ),
              Text(user.email, style: Theme.of(context).textTheme.bodySmall),
            ],
          ),
        ),
        const PopupMenuDivider(),
        const PopupMenuItem<_AccountAction>(
          value: _AccountAction.signOut,
          child: ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.logout_rounded),
            title: Text('Log out'),
          ),
        ),
      ],
    );
  }
}

enum _AccountAction { signOut }
