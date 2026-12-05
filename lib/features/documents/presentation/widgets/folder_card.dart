import 'package:drivescan/app/theme.dart';
import 'package:drivescan/core/widgets/motion.dart';
import 'package:drivescan/features/documents/presentation/providers/documents_providers.dart';
import 'package:flutter/material.dart';

/// A folder tile for the Documents grid.
class FolderCard extends StatelessWidget {
  const FolderCard({required this.folder, required this.onTap, super.key});

  final DocumentFolder folder;
  final VoidCallback onTap;

  /// Each folder keeps the same colour between launches (derived from its
  /// name), which makes a grid of them far quicker to scan by eye.
  static Color _accent(BuildContext context, String name) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final AppPalette palette = AppPalette.of(context);
    final List<Color> accents = <Color>[
      scheme.primary,
      scheme.secondary,
      scheme.tertiary,
      palette.success,
      palette.pdf,
      const Color(0xFFF59E0B),
    ];
    final int hash = name.toLowerCase().codeUnits.fold(
      0,
      (int h, int c) => (h * 31 + c) & 0x7fffffff,
    );
    return accents[hash % accents.length];
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final Color accent = _accent(context, folder.name);
    final int count = folder.files.length;

    return PressScale(
      child: Card(
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Icon(Icons.folder_rounded, color: accent, size: 26),
                ),
                const Spacer(),
                Text(
                  folder.name,
                  style: theme.textTheme.titleSmall,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 2),
                Text(
                  switch (count) {
                    0 => 'Empty',
                    1 => '1 document',
                    _ => '$count documents',
                  },
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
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

/// The dashed "New folder" tile that ends the grid.
class NewFolderCard extends StatelessWidget {
  const NewFolderCard({required this.onTap, super.key});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final BorderRadius radius = BorderRadius.circular(20);

    return PressScale(
      child: Material(
        color: theme.colorScheme.primaryContainer.withValues(alpha: 0.4),
        shape: RoundedRectangleBorder(
          borderRadius: radius,
          side: BorderSide(
            color: theme.colorScheme.primary.withValues(alpha: 0.3),
          ),
        ),
        child: InkWell(
          borderRadius: radius,
          onTap: onTap,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              Icon(
                Icons.create_new_folder_rounded,
                color: theme.colorScheme.primary,
                size: 30,
              ),
              const SizedBox(height: 8),
              Text(
                'New folder',
                style: theme.textTheme.labelLarge?.copyWith(
                  color: theme.colorScheme.primary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
