import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// One row in an [showActionSheet] sheet.
class SheetAction {
  const SheetAction({
    required this.icon,
    required this.label,
    required this.onTap,
    this.description,
    this.isDestructive = false,
    this.enabled = true,
  });

  final IconData icon;

  /// Short verb phrase: "Share", "Move to folder".
  final String label;

  /// One plain sentence saying what will happen. This is what makes the sheet
  /// usable by someone who has never seen the app: the icon and label alone
  /// assume vocabulary they may not have.
  final String? description;

  final bool isDestructive;
  final bool enabled;

  /// Runs *after* the sheet has closed, so it may push routes or show dialogs
  /// with the caller's own context.
  final VoidCallback onTap;
}

/// The app's one menu style: a bottom sheet of large, labelled rows.
///
/// Replaces every popup menu. Popup menus are small, appear wherever the
/// finger happened to be, and offer no room to explain an action. A sheet
/// comes up from the same place every time, can be dismissed by swiping, and
/// every row has space for a sentence.
Future<void> showActionSheet(
  BuildContext context, {
  required String title,
  required List<SheetAction> actions,
  String? subtitle,
  Widget? leading,
}) {
  return showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    builder: (BuildContext sheetContext) => _ActionSheet(
      title: title,
      subtitle: subtitle,
      leading: leading,
      actions: actions,
    ),
  );
}

class _ActionSheet extends StatelessWidget {
  const _ActionSheet({
    required this.title,
    required this.actions,
    this.subtitle,
    this.leading,
  });

  final String title;
  final String? subtitle;
  final Widget? leading;
  final List<SheetAction> actions;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final String? subtitle = this.subtitle;

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.8,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 4, 24, 12),
              child: Row(
                children: <Widget>[
                  if (leading != null) ...<Widget>[
                    leading!,
                    const SizedBox(width: 14),
                  ],
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          title,
                          style: theme.textTheme.titleMedium,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        if (subtitle != null) ...<Widget>[
                          const SizedBox(height: 2),
                          Text(
                            subtitle,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                children: <Widget>[
                  for (int i = 0; i < actions.length; i++) ...<Widget>[
                    // A hairline before the first destructive row keeps
                    // "Delete" from sitting flush against "Share".
                    if (actions[i].isDestructive &&
                        (i == 0 || !actions[i - 1].isDestructive))
                      const Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 6,
                        ),
                        child: Divider(),
                      ),
                    _ActionRow(action: actions[i]),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ActionRow extends StatelessWidget {
  const _ActionRow({required this.action});

  final SheetAction action;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final Color tint = action.isDestructive ? scheme.error : scheme.primary;
    final Color foreground = action.isDestructive
        ? scheme.error
        : scheme.onSurface;
    final double alpha = action.enabled ? 1 : 0.38;
    final String? description = action.description;

    return ListTile(
      enabled: action.enabled,
      minVerticalPadding: 12,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      leading: Container(
        width: 44,
        height: 44,
        decoration: BoxDecoration(
          color: tint.withValues(alpha: 0.12 * alpha),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Icon(
          action.icon,
          color: tint.withValues(alpha: alpha),
          size: 22,
        ),
      ),
      title: Text(
        action.label,
        style: theme.textTheme.titleSmall?.copyWith(
          color: foreground.withValues(alpha: alpha),
        ),
      ),
      subtitle: description == null
          ? null
          : Text(
              description,
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant.withValues(alpha: alpha),
              ),
            ),
      onTap: () {
        HapticFeedback.selectionClick();
        Navigator.of(context).pop();
        action.onTap();
      },
    );
  }
}

/// A yes/no question in plain words.
///
/// Returns true when the user confirms. The confirm button is the only
/// coloured one, and for destructive actions it is red, so the choice reads
/// correctly even to someone who skips the message.
Future<bool> confirmAction(
  BuildContext context, {
  required String title,
  required String message,
  required String confirmLabel,
  String cancelLabel = 'Cancel',
  IconData? icon,
  bool isDestructive = false,
}) async {
  final bool? result = await showDialog<bool>(
    context: context,
    builder: (BuildContext context) {
      final ColorScheme scheme = Theme.of(context).colorScheme;
      return AlertDialog(
        icon: icon == null
            ? null
            : Icon(icon, color: isDestructive ? scheme.error : scheme.primary),
        title: Text(title),
        content: Text(message),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(cancelLabel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            style: isDestructive
                ? FilledButton.styleFrom(
                    backgroundColor: scheme.error,
                    foregroundColor: scheme.onError,
                  )
                : null,
            child: Text(confirmLabel),
          ),
        ],
      );
    },
  );
  return result ?? false;
}

/// Shows a short confirmation message at the bottom of the screen.
void showToast(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}
