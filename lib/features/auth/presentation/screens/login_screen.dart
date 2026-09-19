import 'package:drivescan/app/constants.dart';
import 'package:drivescan/core/errors/failure.dart';
import 'package:drivescan/core/services/connectivity_service.dart';
import 'package:drivescan/core/utils/app_logger.dart';
import 'package:drivescan/core/widgets/adaptive_page_body.dart';
import 'package:drivescan/core/widgets/app_mark.dart';
import 'package:drivescan/core/widgets/inline_error_banner.dart';
import 'package:drivescan/features/auth/presentation/providers/auth_providers.dart';
import 'package:drivescan/features/auth/presentation/widgets/google_sign_in_button.dart';
import 'package:drivescan/shared/providers/app_info_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

/// One decision, one button.
///
/// No email/password field, no sign-up flow, no "or continue with" divider —
/// every one of those would be a second path to maintain for an app whose
/// entire purpose is writing to the user's Google Drive.
class LoginScreen extends ConsumerWidget {
  const LoginScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ThemeData theme = Theme.of(context);
    final AsyncValue<void> authState = ref.watch(authControllerProvider);
    final bool isOnline = ref.watch(connectivityProvider).value ?? true;

    final Failure? failure = switch (authState) {
      AsyncError<void>(:final Object error) when error is Failure => error,
      _ => null,
    };

    return Scaffold(
      body: AdaptivePageBody(
        child: Column(
          children: <Widget>[
            const Spacer(flex: 3),

            const AppMark(size: 96),
            const SizedBox(height: 28),

            Text(
              AppConstants.appName,
              style: theme.textTheme.displaySmall,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 10),
            Text(
              AppConstants.appTagline,
              style: theme.textTheme.bodyLarge?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
              textAlign: TextAlign.center,
            ),

            const Spacer(flex: 4),

            if (!isOnline) ...<Widget>[
              const _OfflineNotice(),
              const SizedBox(height: 12),
            ],

            if (failure != null) ...<Widget>[
              InlineErrorBanner(
                failure: failure,
                onRetry: () => ref
                    .read(authControllerProvider.notifier)
                    .signInWithGoogle(),
                onDismiss: () =>
                    ref.read(authControllerProvider.notifier).dismissError(),
              ),
              const SizedBox(height: 16),
            ],

            GoogleSignInButton(
              isLoading: authState.isLoading,
              isEnabled: isOnline,
              onPressed: () =>
                  ref.read(authControllerProvider.notifier).signInWithGoogle(),
            ),

            const SizedBox(height: 20),
            const _LegalFooter(),
            const SizedBox(height: 12),
          ],
        ),
      ),
    );
  }
}

class _OfflineNotice extends StatelessWidget {
  const _OfflineNotice();

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: <Widget>[
          Icon(
            Icons.cloud_off_rounded,
            size: 20,
            color: theme.colorScheme.onSurfaceVariant,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              "You're offline. Connect to the internet to sign in.",
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _LegalFooter extends ConsumerWidget {
  const _LegalFooter();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ThemeData theme = Theme.of(context);
    final String version = ref.watch(appVersionProvider);

    final TextStyle? linkStyle = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
      decoration: TextDecoration.underline,
      decorationColor: theme.colorScheme.outline,
    );

    return Column(
      children: <Widget>[
        Text(
          'By continuing you agree to our',
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 2),
        Wrap(
          alignment: WrapAlignment.center,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: <Widget>[
            _LegalLink(
              label: 'Terms',
              url: AppConstants.termsUrl,
              style: linkStyle,
            ),
            Text('  ·  ', style: theme.textTheme.bodySmall),
            _LegalLink(
              label: 'Privacy Policy',
              url: AppConstants.privacyUrl,
              style: linkStyle,
            ),
          ],
        ),
        if (version.isNotEmpty) ...<Widget>[
          const SizedBox(height: 8),
          Text(
            'Version $version',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.outline,
            ),
          ),
        ],
      ],
    );
  }
}

class _LegalLink extends StatelessWidget {
  const _LegalLink({required this.label, required this.url, this.style});

  final String label;
  final String url;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: () async {
        final Uri uri = Uri.parse(url);
        try {
          await launchUrl(uri, mode: LaunchMode.externalApplication);
        } on Object catch (error, stackTrace) {
          // A device with no browser is rare but real (kiosk builds). Failing
          // silently is correct here — this is a footnote, not a task.
          AppLogger.w('Could not open $url', error, stackTrace);
        }
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Text(label, style: style),
      ),
    );
  }
}
