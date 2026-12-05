import 'package:drivescan/app/constants.dart';
import 'package:drivescan/app/theme.dart';
import 'package:drivescan/core/widgets/app_mark.dart';
import 'package:drivescan/core/widgets/motion.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Shown while the app determines whether a session exists.
///
/// Uses the same gradient as the login hero so the hand-off between the two
/// reads as the content arriving rather than a screen change.
class SplashScreen extends StatelessWidget {
  const SplashScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final bool reduced = Motion.reduced(context);

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        body: DecoratedBox(
          decoration: BoxDecoration(
            gradient: AppPalette.of(context).brandGradient,
          ),
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                // A small overshoot on the mark: the one playful moment,
                // over in under a second.
                TweenAnimationBuilder<double>(
                  tween: Tween<double>(begin: reduced ? 1 : 0.6, end: 1),
                  duration: const Duration(milliseconds: 700),
                  curve: Curves.easeOutBack,
                  builder: (_, double scale, Widget? child) =>
                      Transform.scale(scale: scale, child: child),
                  child: const AppMark(size: 96, onBrand: true),
                ),
                const SizedBox(height: 24),
                FadeSlideIn(
                  delay: const Duration(milliseconds: 150),
                  child: Text(
                    AppConstants.appName,
                    style: theme.textTheme.headlineMedium?.copyWith(
                      color: Colors.white,
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                FadeSlideIn(
                  delay: const Duration(milliseconds: 250),
                  child: Text(
                    AppConstants.appTagline,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: Colors.white.withValues(alpha: 0.8),
                    ),
                  ),
                ),
                const SizedBox(height: 40),
                SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.4,
                    color: Colors.white.withValues(alpha: 0.9),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
