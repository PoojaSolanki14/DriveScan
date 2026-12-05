import 'dart:math' as math;

import 'package:drivescan/app/constants.dart';
import 'package:drivescan/app/theme.dart';
import 'package:drivescan/core/errors/failure.dart';
import 'package:drivescan/core/services/connectivity_service.dart';
import 'package:drivescan/core/utils/app_logger.dart';
import 'package:drivescan/core/widgets/app_mark.dart';
import 'package:drivescan/core/widgets/inline_error_banner.dart';
import 'package:drivescan/core/widgets/motion.dart';
import 'package:drivescan/features/auth/presentation/providers/auth_providers.dart';
import 'package:drivescan/features/auth/presentation/widgets/google_sign_in_button.dart';
import 'package:drivescan/shared/providers/app_info_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        // Scrollable so small phones and large text never overflow, while
        // the min-height + spaceBetween pair still pins the sign-in button
        // to the bottom on tall screens. (A Spacer inside a scroll view
        // would need intrinsic sizing; this does not.)
        body: LayoutBuilder(
          builder: (BuildContext context, BoxConstraints viewport) {
            // On short screens the feature list gives way, so the sign-in
            // button stays above the fold instead of needing a scroll.
            final bool compact = viewport.maxHeight < 720;
            return SingleChildScrollView(
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: viewport.maxHeight),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        const _Hero(),
                        _Content(
                          padding: const EdgeInsets.fromLTRB(
                            AppConstants.screenPadding,
                            28,
                            AppConstants.screenPadding,
                            20,
                          ),
                          children: <Widget>[
                            FadeSlideIn(
                              delay: const Duration(milliseconds: 120),
                              child: Text(
                                AppConstants.appName,
                                style: theme.textTheme.displaySmall,
                              ),
                            ),
                            const SizedBox(height: 6),
                            FadeSlideIn(
                              delay: const Duration(milliseconds: 180),
                              child: Text(
                                AppConstants.appTagline,
                                style: theme.textTheme.bodyLarge?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ),
                            if (!compact) const SizedBox(height: 24),
                            if (!compact)
                              for (final (int i, _Feature feature)
                                  in _features.indexed)
                                FadeSlideIn.staggered(
                                  base: const Duration(milliseconds: 240),
                                  index: i,
                                  child: _FeatureRow(feature: feature),
                                ),
                          ],
                        ),
                      ],
                    ),
                    _Content(
                      padding: const EdgeInsets.fromLTRB(
                        AppConstants.screenPadding,
                        0,
                        AppConstants.screenPadding,
                        12,
                      ),
                      children: <Widget>[
                        AnimatedSize(
                          duration: Motion.medium,
                          curve: Motion.emphasized,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: <Widget>[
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
                                  onDismiss: () => ref
                                      .read(authControllerProvider.notifier)
                                      .dismissError(),
                                ),
                                const SizedBox(height: 16),
                              ],
                            ],
                          ),
                        ),
                        FadeSlideIn(
                          delay: const Duration(milliseconds: 420),
                          child: PressScale(
                            child: GoogleSignInButton(
                              isLoading: authState.isLoading,
                              isEnabled: isOnline,
                              onPressed: () {
                                HapticFeedback.lightImpact();
                                ref
                                    .read(authControllerProvider.notifier)
                                    .signInWithGoogle();
                              },
                            ),
                          ),
                        ),
                        const SizedBox(height: 20),
                        const _LegalFooter(),
                      ],
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

/// Centres a column of content and caps its width on tablets.
class _Content extends StatelessWidget {
  const _Content({required this.padding, required this.children});

  final EdgeInsets padding;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(
          maxWidth: AppConstants.maxContentWidth,
        ),
        child: Padding(
          padding: padding,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: children,
          ),
        ),
      ),
    );
  }
}

typedef _Feature = ({IconData icon, String title, String subtitle});

const List<_Feature> _features = <_Feature>[
  (
    icon: Icons.auto_awesome_rounded,
    title: 'Smart scanning',
    subtitle: 'Edges detected and pages straightened automatically',
  ),
  (
    icon: Icons.lock_rounded,
    title: 'Private by design',
    subtitle: 'Encrypted on your phone, screenshots blocked',
  ),
  (
    icon: Icons.add_to_drive_rounded,
    title: 'Straight to Drive',
    subtitle: 'One tap saves the PDF to your Google Drive',
  ),
];

class _FeatureRow extends StatelessWidget {
  const _FeatureRow({required this.feature});

  final _Feature feature;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);

    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Row(
        children: <Widget>[
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: theme.colorScheme.primaryContainer,
              borderRadius: BorderRadius.circular(13),
            ),
            child: Icon(
              feature.icon,
              size: 21,
              color: theme.colorScheme.onPrimaryContainer,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(feature.title, style: theme.textTheme.titleSmall),
                const SizedBox(height: 1),
                Text(
                  feature.subtitle,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The gradient header with an animated stack of pages being scanned.
class _Hero extends StatelessWidget {
  const _Hero();

  @override
  Widget build(BuildContext context) {
    final double height = (MediaQuery.sizeOf(context).height * 0.4).clamp(
      220,
      360,
    );

    return Container(
      height: height,
      decoration: BoxDecoration(
        gradient: AppPalette.of(context).brandGradient,
        borderRadius: const BorderRadius.vertical(bottom: Radius.circular(36)),
      ),
      child: SafeArea(
        bottom: false,
        child: Stack(
          children: <Widget>[
            const Positioned(
              top: 12,
              left: AppConstants.screenPadding,
              child: AppMark(size: 44, onBrand: true),
            ),
            Positioned.fill(
              top: 40,
              child: Center(
                child: SizedBox(
                  height: height * 0.62,
                  child: const AspectRatio(
                    aspectRatio: 0.78,
                    child: _ScanIllustration(),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Three pages fan out, a scan line sweeps the front one, and a check pops
/// in. Plays once — the screen then sits still.
class _ScanIllustration extends StatefulWidget {
  const _ScanIllustration();

  @override
  State<_ScanIllustration> createState() => _ScanIllustrationState();
}

class _ScanIllustrationState extends State<_ScanIllustration>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1800),
  );

  late final Animation<double> _fan = CurvedAnimation(
    parent: _controller,
    curve: const Interval(0, 0.35, curve: Curves.easeOutBack),
  );
  late final Animation<double> _scan = CurvedAnimation(
    parent: _controller,
    curve: const Interval(0.3, 0.8, curve: Curves.easeInOut),
  );
  late final Animation<double> _check = CurvedAnimation(
    parent: _controller,
    curve: const Interval(0.78, 1, curve: Curves.elasticOut),
  );

  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) {
      return;
    }
    _started = true;
    if (Motion.reduced(context)) {
      _controller.value = 1;
    } else {
      _controller.forward();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (BuildContext context, _) {
        final double fan = _fan.value;
        final double scanT = _scan.value;
        // Visible only while sweeping.
        final double scanOpacity = scanT <= 0 || scanT >= 1
            ? 0
            : math.sin(scanT * math.pi);

        return LayoutBuilder(
          builder: (BuildContext context, BoxConstraints box) {
            return Stack(
              clipBehavior: Clip.none,
              children: <Widget>[
                _Page(angle: -0.14 * fan, dx: -box.maxWidth * 0.2 * fan),
                _Page(angle: 0.14 * fan, dx: box.maxWidth * 0.2 * fan),
                _Page(
                  angle: 0,
                  dx: 0,
                  front: true,
                  overlay: Positioned(
                    left: 0,
                    right: 0,
                    top: box.maxHeight * scanT - 1.5,
                    child: Opacity(
                      opacity: scanOpacity,
                      child: Container(
                        height: 3,
                        decoration: BoxDecoration(
                          color: const Color(0xFF22D3EE),
                          boxShadow: <BoxShadow>[
                            BoxShadow(
                              color: const Color(
                                0xFF22D3EE,
                              ).withValues(alpha: 0.7),
                              blurRadius: 14,
                              spreadRadius: 2,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                Positioned(
                  right: -12,
                  bottom: -12,
                  child: Transform.scale(
                    scale: _check.value,
                    child: Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: const Color(0xFF10B981),
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.white, width: 3),
                      ),
                      child: const Icon(
                        Icons.check_rounded,
                        color: Colors.white,
                        size: 24,
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }
}

class _Page extends StatelessWidget {
  const _Page({
    required this.angle,
    required this.dx,
    this.front = false,
    this.overlay,
  });

  final double angle;
  final double dx;
  final bool front;
  final Widget? overlay;

  @override
  Widget build(BuildContext context) {
    final Widget? overlay = this.overlay;
    final Color line = const Color(0xFF4F46E5).withValues(alpha: 0.14);

    return Positioned.fill(
      child: Transform.translate(
        offset: Offset(dx, 0),
        child: Transform.rotate(
          angle: angle,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: front ? 1 : 0.7),
              borderRadius: BorderRadius.circular(14),
              boxShadow: <BoxShadow>[
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.18),
                  blurRadius: 20,
                  offset: const Offset(0, 10),
                ),
              ],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: Stack(
                children: <Widget>[
                  Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        FractionallySizedBox(
                          widthFactor: 0.55,
                          child: _Line(color: line, height: 9),
                        ),
                        const SizedBox(height: 12),
                        for (final double w in <double>[1, 0.9, 1, 0.75])
                          Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: FractionallySizedBox(
                              widthFactor: w,
                              child: _Line(color: line, height: 6),
                            ),
                          ),
                        const Spacer(),
                        FractionallySizedBox(
                          widthFactor: 0.4,
                          child: _Line(color: line, height: 6),
                        ),
                      ],
                    ),
                  ),
                  ?overlay,
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Line extends StatelessWidget {
  const _Line({required this.color, required this.height});

  final Color color;
  final double height;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: height,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(height),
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
