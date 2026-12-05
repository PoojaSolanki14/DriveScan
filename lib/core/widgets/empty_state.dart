import 'package:drivescan/app/theme.dart';
import 'package:drivescan/core/widgets/motion.dart';
import 'package:flutter/material.dart';

/// One step in a [HowItWorks] list.
typedef HowItWorksStep = ({IconData icon, String title, String detail});

/// The three things a person does with this app, as a numbered list.
///
/// Shown wherever there is nothing else to show yet. An empty screen that
/// only says "No documents" leaves a first-time user guessing; one that says
/// what to do next does not.
class HowItWorks extends StatelessWidget {
  const HowItWorks({super.key, this.steps = defaultSteps});

  final List<HowItWorksStep> steps;

  static const List<HowItWorksStep> defaultSteps = <HowItWorksStep>[
    (
      icon: Icons.document_scanner_rounded,
      title: 'Tap Scan',
      detail: 'Point your camera at any paper. The edges are found for you.',
    ),
    (
      icon: Icons.auto_fix_high_rounded,
      title: 'Check the pages',
      detail:
          'Rotate, crop or make the text clearer. Add more pages if you like.',
    ),
    (
      icon: Icons.picture_as_pdf_rounded,
      title: 'Save as PDF',
      detail: 'Give it a name. Then share it or keep a copy in Google Drive.',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        for (int i = 0; i < steps.length; i++)
          FadeSlideIn.staggered(
            index: i,
            base: const Duration(milliseconds: 200),
            child: Padding(
              padding: EdgeInsets.only(bottom: i == steps.length - 1 ? 0 : 14),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: scheme.primaryContainer,
                      borderRadius: BorderRadius.circular(13),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      '${i + 1}',
                      style: theme.textTheme.titleMedium?.copyWith(
                        color: scheme.onPrimaryContainer,
                      ),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(steps[i].title, style: theme.textTheme.titleSmall),
                        const SizedBox(height: 2),
                        Text(
                          steps[i].detail,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

/// A friendly "nothing here yet" with the one or two things to do about it.
class EmptyState extends StatelessWidget {
  const EmptyState({
    required this.icon,
    required this.title,
    required this.message,
    super.key,
    this.primaryLabel,
    this.onPrimary,
    this.primaryIcon,
    this.secondaryLabel,
    this.onSecondary,
    this.secondaryIcon,
    this.showHowItWorks = false,
  });

  final IconData icon;
  final String title;
  final String message;
  final String? primaryLabel;
  final VoidCallback? onPrimary;
  final IconData? primaryIcon;
  final String? secondaryLabel;
  final VoidCallback? onSecondary;
  final IconData? secondaryIcon;

  /// Appends the [HowItWorks] steps under the message.
  final bool showHowItWorks;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final AppPalette palette = AppPalette.of(context);
    final String? primaryLabel = this.primaryLabel;
    final String? secondaryLabel = this.secondaryLabel;

    return FadeSlideIn(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Center(
            child: Container(
              width: 112,
              height: 112,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: theme.colorScheme.primaryContainer,
              ),
              alignment: Alignment.center,
              child: ShaderMask(
                shaderCallback: palette.brandGradient.createShader,
                child: Icon(icon, size: 52, color: Colors.white),
              ),
            ),
          ),
          const SizedBox(height: 22),
          Text(
            title,
            textAlign: TextAlign.center,
            style: theme.textTheme.titleLarge,
          ),
          const SizedBox(height: 8),
          Text(
            message,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          if (showHowItWorks) ...<Widget>[
            const SizedBox(height: 28),
            const HowItWorks(),
          ],
          if (primaryLabel != null) ...<Widget>[
            const SizedBox(height: 28),
            FilledButton.icon(
              onPressed: onPrimary,
              icon: Icon(primaryIcon ?? Icons.document_scanner_rounded),
              label: Text(primaryLabel),
            ),
          ],
          if (secondaryLabel != null) ...<Widget>[
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: onSecondary,
              icon: Icon(secondaryIcon ?? Icons.add_rounded),
              label: Text(secondaryLabel),
            ),
          ],
        ],
      ),
    );
  }
}
