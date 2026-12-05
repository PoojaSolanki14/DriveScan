import 'package:drivescan/core/widgets/action_sheet.dart';
import 'package:flutter/material.dart';

/// The per-page action bar in the editor.
///
/// Four controls are visible: rotate both ways, crop, and "More". The three
/// that live under More — retake, duplicate, delete — are used far less
/// often, and a bar of seven small icons is exactly the kind of thing that
/// makes an app feel like it needs a manual. Delete in particular is better
/// one tap further away, behind a row that says what it will do.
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

  Future<void> _showMore(BuildContext context) => showActionSheet(
    context,
    title: 'This page',
    actions: <SheetAction>[
      SheetAction(
        icon: Icons.replay_rounded,
        label: 'Retake',
        description: 'Take the photo again. The page keeps its place.',
        onTap: onRetake,
      ),
      SheetAction(
        icon: Icons.copy_all_rounded,
        label: 'Duplicate',
        description: 'Add a copy of this page right after it.',
        onTap: onDuplicate,
      ),
      SheetAction(
        icon: Icons.delete_outline_rounded,
        label: 'Delete',
        description: 'Remove this page from the scan.',
        isDestructive: true,
        onTap: onDelete,
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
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
            icon: Icons.more_horiz_rounded,
            label: 'More',
            onPressed: isEnabled ? () => _showMore(context) : null,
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
  });

  final IconData icon;
  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final Color color = onPressed == null
        ? scheme.onSurfaceVariant.withValues(alpha: 0.38)
        : scheme.onSurface;

    return Semantics(
      button: true,
      enabled: onPressed != null,
      label: label,
      excludeSemantics: true,
      child: InkWell(
        onTap: onPressed,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          // 72×60 keeps the touch target above 48dp in both axes while the
          // label still fits beneath the icon.
          constraints: const BoxConstraints(minWidth: 72, minHeight: 60),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerHighest.withValues(
                    alpha: onPressed == null ? 0.4 : 1,
                  ),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, size: 22, color: color),
              ),
              const SizedBox(height: 4),
              Text(
                label,
                style: theme.textTheme.labelSmall?.copyWith(color: color),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
