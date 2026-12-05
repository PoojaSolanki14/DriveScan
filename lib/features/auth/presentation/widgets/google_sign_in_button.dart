import 'package:drivescan/core/widgets/google_logo.dart';
import 'package:flutter/material.dart';

/// "Continue with Google", following Google's button guidelines.
///
/// While [isLoading] the button stays mounted and keeps its size — it swaps
/// the mark for a spinner rather than being replaced by one. Removing the
/// button would shift the layout and lose the tap target, and a full-screen
/// blocking dialog would hide the account picker that is about to appear.
class GoogleSignInButton extends StatelessWidget {
  const GoogleSignInButton({
    required this.onPressed,
    super.key,
    this.isLoading = false,
    this.isEnabled = true,
  });

  final VoidCallback onPressed;
  final bool isLoading;
  final bool isEnabled;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final bool interactive = isEnabled && !isLoading;

    return Semantics(
      button: true,
      enabled: interactive,
      label: 'Continue with Google',
      // The spinner is announced separately; without this the label would be
      // read twice on some screen readers.
      excludeSemantics: true,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(18),
          boxShadow: interactive
              ? <BoxShadow>[
                  BoxShadow(
                    color: scheme.shadow.withValues(alpha: 0.08),
                    blurRadius: 16,
                    offset: const Offset(0, 6),
                  ),
                ]
              : null,
        ),
        child: SizedBox(
          height: 58,
          child: FilledButton.tonal(
            onPressed: interactive ? onPressed : null,
            style: FilledButton.styleFrom(
              backgroundColor: scheme.surfaceContainerLowest,
              foregroundColor: scheme.onSurface,
              disabledBackgroundColor: scheme.surfaceContainerHighest
                  .withValues(alpha: 0.6),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(18),
                side: BorderSide(color: scheme.outlineVariant),
              ),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                SizedBox(
                  width: 20,
                  height: 20,
                  child: isLoading
                      ? CircularProgressIndicator(
                          strokeWidth: 2,
                          color: scheme.onSurfaceVariant,
                        )
                      : const GoogleLogo(),
                ),
                const SizedBox(width: 12),
                Text(
                  isLoading ? 'Signing in…' : 'Continue with Google',
                  style: theme.textTheme.labelLarge,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
