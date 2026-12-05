import 'package:drivescan/core/widgets/motion.dart';
import 'package:drivescan/features/pdf/domain/entities/pdf_document_model.dart';
import 'package:drivescan/features/pdf/domain/entities/pdf_quality.dart';
import 'package:drivescan/features/pdf/presentation/providers/pdf_providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Three big choices — Best, Balanced, Smallest — each showing what the file
/// will weigh.
///
/// The size is measured, not guessed — it renders a couple of real pages at
/// the target settings. That is slower than a formula but it is the only
/// version a user can trust, and "Best / 18 MB" is a meaningless label if the
/// file turns out to be 40.
class QualitySelector extends ConsumerWidget {
  const QualitySelector({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final PdfExportSettings settings = ref.watch(pdfExportProvider);
    final SavePreset? selected = SavePreset.matching(
      settings.quality,
      settings.compression,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        for (final SavePreset preset in SavePreset.values)
          _PresetTile(
            preset: preset,
            isSelected: selected == preset,
            onTap: () {
              HapticFeedback.selectionClick();
              ref.read(pdfExportProvider.notifier).setPreset(preset);
            },
          ),
      ],
    );
  }
}

class _PresetTile extends ConsumerWidget {
  const _PresetTile({
    required this.preset,
    required this.isSelected,
    required this.onTap,
  });

  final SavePreset preset;
  final bool isSelected;
  final VoidCallback onTap;

  IconData get _icon => switch (preset) {
    SavePreset.best => Icons.workspace_premium_rounded,
    SavePreset.balanced => Icons.balance_rounded,
    SavePreset.smallest => Icons.send_rounded,
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final bool recommended = preset == SavePreset.recommended;

    final AsyncValue<int> estimate = ref.watch(
      estimatedSizeProvider((
        quality: preset.quality,
        compression: preset.compression,
      )),
    );

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Semantics(
        button: true,
        selected: isSelected,
        label:
            '${preset.label}${recommended ? ', recommended' : ''}. '
            '${preset.description}',
        excludeSemantics: true,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(18),
          child: AnimatedContainer(
            duration: Motion.short,
            curve: Motion.emphasized,
            padding: const EdgeInsets.fromLTRB(14, 14, 16, 14),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              color: isSelected
                  ? scheme.primaryContainer.withValues(alpha: 0.55)
                  : scheme.surfaceContainerLow,
              border: Border.all(
                color: isSelected ? scheme.primary : scheme.outlineVariant,
                width: isSelected ? 2 : 1,
              ),
            ),
            child: Row(
              children: <Widget>[
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: isSelected
                        ? scheme.primary
                        : scheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Icon(
                    _icon,
                    size: 22,
                    color: isSelected
                        ? scheme.onPrimary
                        : scheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          Text(preset.label, style: theme.textTheme.titleSmall),
                          if (recommended) ...<Widget>[
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: scheme.primary,
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                'Recommended',
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: scheme.onPrimary,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        preset.description,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                AnimatedSwitcher(
                  duration: Motion.short,
                  child: switch (estimate) {
                    AsyncData<int>(:final int value) => Text(
                      value == 0 ? '—' : formatBytes(value),
                      key: ValueKey<int>(value),
                      style: theme.textTheme.labelLarge?.copyWith(
                        color: isSelected
                            ? scheme.onPrimaryContainer
                            : scheme.onSurfaceVariant,
                      ),
                    ),
                    AsyncError<int>() => Icon(
                      Icons.help_outline_rounded,
                      key: const ValueKey<String>('error'),
                      size: 18,
                      color: scheme.onSurfaceVariant,
                    ),
                    _ => SizedBox(
                      key: const ValueKey<String>('loading'),
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
