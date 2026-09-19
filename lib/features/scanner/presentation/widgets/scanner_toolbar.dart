import 'package:flutter/material.dart';

/// The per-page action bar in the editor.
///
/// Actions are ordered by how often they are used, not by category: rotate is
/// first because a page arriving sideways is the single most common thing to
/// fix, and delete is last and visually separated so it is not adjacent to
/// anything harmless.
class ScannerToolbar extends StatelessWidget {
  const ScannerToolbar({
    required this.onRotateLeft,
    required this.onRotateRight,
    required this.onCrop,
    required this.onRetake,
    required this.onDuplicate,
    required this.onDelete,
    super.key,
    this.isEnabled = true,
  });

  final VoidCallback onRotateLeft;
  final VoidCallback onRotateRight;
  final VoidCallback onCrop;
  final VoidCallback onRetake;
  final VoidCallback onDuplicate;
  final VoidCallback onDelete;
  final bool isEnabled;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: Row(
        children: <Widget>[
          _ToolbarAction(
            icon: Icons.rotate_left_rounded,
            label: 'Rotate left',
            onPressed: isEnabled ? onRotateLeft : null,
          ),
          _ToolbarAction(
            icon: Icons.rotate_right_rounded,
            label: 'Rotate right',
            onPressed: isEnabled ? onRotateRight : null,
          ),
          _ToolbarAction(
            icon: Icons.crop_rounded,
            label: 'Crop',
            onPressed: isEnabled ? onCrop : null,
          ),
          _ToolbarAction(
            icon: Icons.replay_rounded,
            label: 'Retake',
            onPressed: isEnabled ? onRetake : null,
          ),
          _ToolbarAction(
            icon: Icons.copy_all_rounded,
            label: 'Duplicate',
            onPressed: isEnabled ? onDuplicate : null,
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: SizedBox(
              height: 32,
              child: VerticalDivider(color: scheme.outlineVariant, width: 1),
            ),
          ),
          _ToolbarAction(
            icon: Icons.delete_outline_rounded,
            label: 'Delete',
            isDestructive: true,
            onPressed: isEnabled ? onDelete : null,
          ),
        ],
      ),
    );
  }
}

class _ToolbarAction extends StatelessWidget {
  const _ToolbarAction({
    required this.icon,
    required this.label,
    required this.onPressed,
    this.isDestructive = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onPressed;
  final bool isDestructive;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final Color color = isDestructive ? scheme.error : scheme.onSurfaceVariant;

    return Semantics(
      button: true,
      enabled: onPressed != null,
      label: label,
      excludeSemantics: true,
      child: InkWell(
        onTap: onPressed,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          // 64×56 keeps the touch target above 48dp in both axes while the
          // label still fits beneath the icon.
          constraints: const BoxConstraints(minWidth: 64, minHeight: 56),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(
                icon,
                size: 22,
                color: onPressed == null
                    ? color.withValues(alpha: 0.38)
                    : color,
              ),
              const SizedBox(height: 4),
              Text(
                label,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: onPressed == null
                      ? color.withValues(alpha: 0.38)
                      : color,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
