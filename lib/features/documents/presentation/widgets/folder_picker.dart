import 'dart:async';

import 'package:drivescan/core/exceptions/app_exception.dart';
import 'package:drivescan/core/storage/local_storage_provider.dart';
import 'package:drivescan/core/storage/storage_provider.dart';
import 'package:drivescan/features/documents/presentation/providers/documents_providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Lets the user pick a folder — or make a new one — from a bottom sheet.
///
/// Returns the chosen folder, [StorageFolder.root] for "No folder", or null
/// when dismissed. [current] is ticked so the sheet doubles as "where is this
/// now".
Future<StorageFolder?> showFolderPicker(
  BuildContext context, {
  required String title,
  StorageFolder? current,
}) {
  return showModalBottomSheet<StorageFolder>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    builder: (_) => _FolderPickerSheet(title: title, current: current),
  );
}

/// Asks for a name and creates the folder. Returns it, or null if cancelled.
///
/// Validation happens in the dialog, so a duplicate name is explained in
/// place instead of closing the dialog and losing what was typed.
Future<StorageFolder?> showCreateFolderDialog(
  BuildContext context,
  WidgetRef ref,
) async {
  final StorageFolder? created = await showDialog<StorageFolder>(
    context: context,
    builder: (_) => const _CreateFolderDialog(),
  );
  if (created != null) {
    unawaited(HapticFeedback.lightImpact());
    ref.invalidate(documentsProvider);
    ref.invalidate(documentLibraryProvider);
  }
  return created;
}

class _FolderPickerSheet extends ConsumerWidget {
  const _FolderPickerSheet({required this.title, this.current});

  final String title;
  final StorageFolder? current;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ThemeData theme = Theme.of(context);
    final AsyncValue<DocumentLibrary> library = ref.watch(
      documentLibraryProvider,
    );
    final List<DocumentFolder> folders =
        library.value?.folders ?? const <DocumentFolder>[];

    Widget option({
      required IconData icon,
      required String label,
      required StorageFolder folder,
      String? subtitle,
    }) {
      final bool selected = current == folder;
      return ListTile(
        leading: Icon(
          icon,
          color: selected
              ? theme.colorScheme.primary
              : theme.colorScheme.onSurfaceVariant,
        ),
        title: Text(label),
        subtitle: subtitle == null ? null : Text(subtitle),
        trailing: selected
            ? Icon(Icons.check_rounded, color: theme.colorScheme.primary)
            : null,
        selected: selected,
        onTap: () => Navigator.of(context).pop(folder),
      );
    }

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.7,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
              child: Text(title, style: theme.textTheme.titleLarge),
            ),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: <Widget>[
                  option(
                    icon: Icons.inbox_rounded,
                    label: 'No folder',
                    subtitle: 'Kept with your other documents',
                    folder: StorageFolder.root,
                  ),
                  for (final DocumentFolder folder in folders)
                    option(
                      icon: Icons.folder_rounded,
                      label: folder.name,
                      folder: folder.folder,
                    ),
                ],
              ),
            ),
            const Divider(),
            ListTile(
              leading: Icon(
                Icons.create_new_folder_rounded,
                color: theme.colorScheme.primary,
              ),
              title: Text(
                'New folder',
                style: TextStyle(color: theme.colorScheme.primary),
              ),
              onTap: () async {
                final StorageFolder? created = await showCreateFolderDialog(
                  context,
                  ref,
                );
                if (created != null && context.mounted) {
                  Navigator.of(context).pop(created);
                }
              },
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }
}

class _CreateFolderDialog extends ConsumerStatefulWidget {
  const _CreateFolderDialog();

  @override
  ConsumerState<_CreateFolderDialog> createState() =>
      _CreateFolderDialogState();
}

class _CreateFolderDialogState extends ConsumerState<_CreateFolderDialog> {
  final TextEditingController _controller = TextEditingController();
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    final String name = _controller.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'Enter a name');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final StorageFolder folder = await ref
          .read(localStorageProvider)
          .createFolder(name);
      if (mounted) {
        Navigator.of(context).pop(folder);
      }
    } on StorageException catch (error) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = error.code == LocalStorageProvider.folderExistsCode
              ? 'A folder with this name already exists'
              : "Couldn't create the folder";
        });
      }
    } on AppException {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = "Couldn't create the folder";
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      icon: const Icon(Icons.create_new_folder_rounded),
      title: const Text('New folder'),
      content: TextField(
        controller: _controller,
        autofocus: true,
        enabled: !_busy,
        textCapitalization: TextCapitalization.words,
        decoration: InputDecoration(
          hintText: 'e.g. Bills, Aadhaar, College',
          errorText: _error,
        ),
        // Characters no filesystem (or Drive name) should carry.
        inputFormatters: <TextInputFormatter>[
          FilteringTextInputFormatter.deny(RegExp(r'[<>:"/\\|?*]')),
          LengthLimitingTextInputFormatter(40),
        ],
        onChanged: (_) {
          if (_error != null) {
            setState(() => _error = null);
          }
        },
        onSubmitted: (_) => _create(),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        TextButton(
          onPressed: _busy ? null : _create,
          child: const Text('Create'),
        ),
      ],
    );
  }
}
