import 'package:drivescan/app/constants.dart';
import 'package:drivescan/app/theme.dart';
import 'package:drivescan/core/errors/failure.dart';
import 'package:drivescan/core/utils/app_logger.dart';
import 'package:drivescan/core/widgets/motion.dart';
import 'package:drivescan/core/widgets/section_header.dart';
import 'package:drivescan/core/widgets/user_avatar.dart';
import 'package:drivescan/features/auth/domain/entities/app_user.dart';
import 'package:drivescan/features/auth/presentation/providers/auth_providers.dart';
import 'package:drivescan/features/documents/presentation/providers/documents_providers.dart';
import 'package:drivescan/shared/providers/app_info_provider.dart';
import 'package:drivescan/shared/providers/theme_provider.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

/// Account, appearance, Drive, privacy and app information.
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Sign-out rarely fails, but when it does the user must hear about it —
    // otherwise the button just stops spinning and they are left wondering
    // whether they are still signed in.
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
    if (user == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    final List<Widget> sections = <Widget>[
      _ProfileCard(user: user),
      const _AppearanceSection(),
      const _DriveSection(),
      const _SecuritySection(),
      const _AboutSection(),
      const _SignOutButton(),
    ];

    return Scaffold(
      body: CustomScrollView(
        physics: const BouncingScrollPhysics(),
        slivers: <Widget>[
          SliverAppBar.large(
            title: const Text('Settings'),
            backgroundColor: Theme.of(context).colorScheme.surface,
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(
              AppConstants.screenPadding - 4,
              0,
              AppConstants.screenPadding - 4,
              32,
            ),
            sliver: SliverList.separated(
              itemCount: sections.length,
              separatorBuilder: (_, _) => const SizedBox(height: 24),
              itemBuilder: (_, int index) =>
                  FadeSlideIn.staggered(index: index, child: sections[index]),
            ),
          ),
        ],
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
        padding: const EdgeInsets.all(18),
        child: Row(
          children: <Widget>[
            UserAvatar(
              initials: user.initials,
              photoUrl: user.photoUrl,
              radius: 30,
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    user.displayName ?? user.greetingName,
                    style: theme.textTheme.titleMedium,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 2),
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

class _AppearanceSection extends ConsumerWidget {
  const _AppearanceSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ThemeMode mode = ref.watch(themeModeProvider);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        const SectionHeader(title: 'Appearance'),
        SegmentedButton<ThemeMode>(
          showSelectedIcon: false,
          segments: const <ButtonSegment<ThemeMode>>[
            ButtonSegment<ThemeMode>(
              value: ThemeMode.system,
              icon: Icon(Icons.brightness_auto_rounded),
              label: Text('System'),
            ),
            ButtonSegment<ThemeMode>(
              value: ThemeMode.light,
              icon: Icon(Icons.light_mode_rounded),
              label: Text('Light'),
            ),
            ButtonSegment<ThemeMode>(
              value: ThemeMode.dark,
              icon: Icon(Icons.dark_mode_rounded),
              label: Text('Dark'),
            ),
          ],
          selected: <ThemeMode>{mode},
          onSelectionChanged: (Set<ThemeMode> selection) {
            HapticFeedback.selectionClick();
            ref.read(themeProvider.notifier).setThemeMode(selection.first);
          },
        ),
      ],
    );
  }
}

class _DriveSection extends ConsumerWidget {
  const _DriveSection();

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
    final AppPalette palette = AppPalette.of(context);
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final AsyncValue<bool> connection = ref.watch(driveConnectionProvider);
    final bool connected = connection.value ?? false;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        const SectionHeader(title: 'Google Drive'),
        _SettingsGroup(
          children: <Widget>[
            _SettingsTile(
              icon: connected
                  ? Icons.cloud_done_rounded
                  : Icons.add_to_drive_rounded,
              iconColor: connected ? palette.success : scheme.primary,
              title: connected ? 'Connected' : 'Not connected',
              subtitle: connected
                  ? 'Your PDFs can be kept safe in a DriveScan folder in your Drive.'
                  : 'Connect to keep copies of your PDFs online.',
              trailing: connection.isLoading
                  ? const SizedBox.square(
                      dimension: 22,
                      child: CircularProgressIndicator(strokeWidth: 2.4),
                    )
                  : connected
                  ? null
                  : TextButton(
                      onPressed: () => _connect(context, ref),
                      child: const Text('Connect'),
                    ),
            ),
          ],
        ),
      ],
    );
  }
}

class _SecuritySection extends StatelessWidget {
  const _SecuritySection();

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = AppPalette.of(context);
    final bool isAndroid =
        !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
    final Widget enabled = Icon(
      Icons.check_circle_rounded,
      color: palette.success,
      size: 22,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        const SectionHeader(title: 'Privacy & security'),
        _SettingsGroup(
          children: <Widget>[
            _SettingsTile(
              icon: Icons.lock_rounded,
              iconColor: palette.success,
              title: 'Encrypted storage',
              subtitle:
                  'Your PDFs are scrambled on this phone so only this app can read them. '
                  'Nobody can open them by plugging the phone into a computer.',
              trailing: enabled,
            ),
            _SettingsTile(
              icon: isAndroid
                  ? Icons.screenshot_monitor_rounded
                  : Icons.visibility_off_rounded,
              iconColor: palette.success,
              title: isAndroid
                  ? 'Screenshot protection'
                  : 'App switcher privacy',
              subtitle: isAndroid
                  ? 'Screenshots, screen recording and the recent-apps '
                        'preview are blocked.'
                  : 'Your documents are hidden in the app switcher.',
              trailing: enabled,
            ),
            _SettingsTile(
              icon: Icons.cloud_off_rounded,
              iconColor: palette.success,
              title: 'Offline first',
              subtitle:
                  'Scans are processed on your phone. Nothing is uploaded '
                  'unless you choose Save to Google Drive.',
              trailing: enabled,
            ),
          ],
        ),
      ],
    );
  }
}

class _AboutSection extends ConsumerWidget {
  const _AboutSection();

  Future<void> _open(String url) async {
    try {
      await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    } on Object catch (error, stackTrace) {
      AppLogger.w('Could not open $url', error, stackTrace);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final String version = ref.watch(appVersionProvider);
    final Widget chevron = Icon(
      Icons.chevron_right_rounded,
      color: scheme.onSurfaceVariant,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        const SectionHeader(title: 'About'),
        _SettingsGroup(
          children: <Widget>[
            _SettingsTile(
              icon: Icons.description_rounded,
              iconColor: scheme.primary,
              title: 'Terms of service',
              trailing: chevron,
              onTap: () => _open(AppConstants.termsUrl),
            ),
            _SettingsTile(
              icon: Icons.privacy_tip_rounded,
              iconColor: scheme.primary,
              title: 'Privacy policy',
              trailing: chevron,
              onTap: () => _open(AppConstants.privacyUrl),
            ),
            _SettingsTile(
              icon: Icons.info_rounded,
              iconColor: scheme.primary,
              title: AppConstants.appName,
              subtitle: version.isEmpty ? null : 'Version $version',
            ),
          ],
        ),
      ],
    );
  }
}

class _SignOutButton extends ConsumerWidget {
  const _SignOutButton();

  Future<void> _confirm(BuildContext context, WidgetRef ref) async {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        icon: const Icon(Icons.logout_rounded),
        title: const Text('Log out?'),
        content: const Text(
          'Your documents stay on this device and in Google Drive. You can '
          'sign in again at any time.',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            style: TextButton.styleFrom(foregroundColor: scheme.error),
            child: const Text('Log out'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await ref.read(authControllerProvider.notifier).signOut();
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final bool busy = ref.watch(authControllerProvider).isLoading;

    return OutlinedButton.icon(
      onPressed: busy ? null : () => _confirm(context, ref),
      style: OutlinedButton.styleFrom(
        foregroundColor: scheme.error,
        side: BorderSide(color: scheme.error.withValues(alpha: 0.4)),
      ),
      icon: busy
          ? SizedBox.square(
              dimension: 18,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: scheme.error,
              ),
            )
          : const Icon(Icons.logout_rounded),
      label: const Text('Log out'),
    );
  }
}

/// A card holding related rows, separated by hairlines.
class _SettingsGroup extends StatelessWidget {
  const _SettingsGroup({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Column(
        children: <Widget>[
          for (int i = 0; i < children.length; i++) ...<Widget>[
            if (i > 0) const Divider(indent: 68),
            children[i],
          ],
        ],
      ),
    );
  }
}

class _SettingsTile extends StatelessWidget {
  const _SettingsTile({
    required this.icon,
    required this.iconColor,
    required this.title,
    this.subtitle,
    this.trailing,
    this.onTap,
  });

  final IconData icon;
  final Color iconColor;
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final String? subtitle = this.subtitle;

    return ListTile(
      onTap: onTap,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      shape: const RoundedRectangleBorder(),
      leading: Container(
        width: 38,
        height: 38,
        decoration: BoxDecoration(
          color: iconColor.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Icon(icon, color: iconColor, size: 20),
      ),
      title: Text(title),
      subtitle: subtitle == null ? null : Text(subtitle),
      trailing: trailing,
    );
  }
}
