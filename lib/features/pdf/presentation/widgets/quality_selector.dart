import 'package:drivescan/features/pdf/domain/entities/pdf_document_model.dart';
import 'package:drivescan/features/pdf/domain/entities/pdf_quality.dart';
import 'package:drivescan/features/pdf/presentation/providers/pdf_providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Quality and compression pickers, each showing what it costs in bytes.
///
/// The size is measured, not guessed — it renders a couple of real pages at
/// the target settings. That is slower than a formula but it is the only
/// version a user can trust, and "High / 18 MB" is a meaningless label if the
/// file turns out to be 40.
class QualitySelector extends ConsumerWidget {
  const QualitySelector({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final PdfExportSettings settings = ref.watch(pdfExportProvider);
    final ThemeData theme = Theme.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text('Quality', style: theme.textTheme.titleSmall),
        const SizedBox(height: 8),
        ...ScanQuality.values.map(
          (ScanQuality quality) => _QualityTile(
            quality: quality,
            compression: settings.compression,
            isSelected: settings.quality == quality,
            onTap: () =>
                ref.read(pdfExportProvider.notifier).setQuality(quality),
          ),
        ),

        const SizedBox(height: 20),
        Text('Compression', style: theme.textTheme.titleSmall),
        const SizedBox(height: 8),
        SegmentedButton<CompressionLevel>(
          segments: CompressionLevel.values
              .map(
                (CompressionLevel level) =>
                    ButtonSegment<CompressionLevel>(
                      value: level,
                      label: Text(level.label),
                    ),
              )
              .toList(),
          selected: <CompressionLevel>{settings.compression},
          showSelectedIcon: false,
          onSelectionChanged: (Set<CompressionLevel> selection) => ref
              .read(pdfExportProvider.notifier)
              .setCompression(selection.first),
        ),
        const SizedBox(height: 6),
        Text(
          settings.compression.description,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}

class _QualityTile extends ConsumerWidget {
  const _QualityTile({
    required this.quality,
    required this.compression,
    required this.isSelected,
    required this.onTap,
  });

  final ScanQuality quality;
  final CompressionLevel compression;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;

    final AsyncValue<int> estimate = ref.watch(
      estimatedSizeProvider((quality: quality, compression: compression)),
    );

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Semantics(
        button: true,
        selected: isSelected,
        label: '${quality.label} quality, ${quality.description}',
        excludeSemantics: true,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(14),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              color: isSelected ? scheme.primaryContainer : null,
              border: Border.all(
                color: isSelected ? scheme.primary : scheme.outlineVariant,
                width: isSelected ? 2 : 1,
              ),
            ),
            child: Row(
              children: <Widget>[
                Icon(
                  isSelected
                      ? Icons.radio_button_checked_rounded
                      : Icons.radio_button_unchecked_rounded,
                  color: isSelected ? scheme.primary : scheme.outline,
                  size: 20,
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        '${quality.label}  ·  ~${quality.approximateDpi} DPI',
                        style: theme.textTheme.titleSmall,
                      ),
                      Text(
                        quality.description,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                switch (estimate) {
                  AsyncData<int>(:final int value) => Text(
                    value == 0 ? '—' : formatBytes(value),
                    style: theme.textTheme.labelLarge?.copyWith(
                      color: isSelected
                          ? scheme.onPrimaryContainer
                          : scheme.onSurfaceVariant,
                    ),
                  ),
                  AsyncError<int>() => Icon(
                    Icons.help_outline_rounded,
                    size: 18,
                    color: scheme.onSurfaceVariant,
                  ),
                  _ => SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                },
              ],
            ),
          ),
        ),
      ),
    );
  }
}
