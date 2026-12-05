import 'dart:async';

import 'package:drivescan/core/errors/failure.dart';
import 'package:drivescan/core/storage/drive_storage_provider.dart';
import 'package:drivescan/core/storage/local_storage_provider.dart';
import 'package:drivescan/core/storage/storage_provider.dart';
import 'package:drivescan/core/utils/app_logger.dart';
import 'package:drivescan/core/widgets/action_sheet.dart';
import 'package:drivescan/features/documents/presentation/providers/documents_providers.dart';
import 'package:drivescan/features/documents/presentation/widgets/document_card.dart';
import 'package:drivescan/features/documents/presentation/widgets/folder_picker.dart';
import 'package:drivescan/features/pdf/presentation/providers/pdf_providers.dart';
import 'package:drivescan/features/pdf/presentation/screens/pdf_preview_screen.dart';
import 'package:drivescan/features/pdf/services/local_file_resolver.dart';
import 'package:drivescan/features/pdf/services/share_service.dart';
import 'package:drivescan/features/scanner/presentation/scanner_launcher.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

// What a user can do to a saved document, from any screen that lists one.
//
// Home's "Recent" list, the Documents tab and the folder screen all offer
// the same actions through [showDocumentActions]; keeping them here means
// they behave identically, including their wording and error handling.

/// The menu for one document: a bottom sheet with every action explained.
Future<void> showDocumentActions(
  BuildContext context,
  WidgetRef ref,
  StoredFile file,
) {
  final bool uploading =
      ref.read(driveUploadProvider)[file.id] == DriveUploadStatus.uploading;

  return showActionSheet(
    context,
    title: file.baseName,
    subtitle: file.folder.isRoot
        ? 'Saved on this phone'
        : 'In ${file.folder.segments.join(' / ')}',
    leading: const PdfBadge(size: 36),
    actions: <SheetAction>[
      SheetAction(
        icon: Icons.open_in_full_rounded,
        label: 'Open',
        description: 'Read the PDF page by page.',
        onTap: () => openDocument(context, ref, file),
      ),
      SheetAction(
        icon: Icons.ios_share_rounded,
        label: 'Share',
        description: 'Send it on WhatsApp, email, or any other app.',
        onTap: () => shareDocument(context, ref, file),
      ),
      SheetAction(
        icon: Icons.add_to_drive_rounded,
        label: 'Save to Google Drive',
        description: uploading
            ? 'Saving now…'
            : 'Keep a copy online so you never lose it.',
        enabled: !uploading,
        onTap: () => uploadDocument(context, ref, file),
      ),
      SheetAction(
        icon: Icons.drive_file_move_rounded,
        label: 'Move to folder',
        description: 'Keep related documents together.',
        onTap: () => moveDocument(context, ref, file),
      ),
      SheetAction(
        icon: Icons.drive_file_rename_outline_rounded,
        label: 'Rename',
        description: 'Give it a name you will recognise later.',
        onTap: () => renameDocument(context, ref, file),
      ),
      SheetAction(
        icon: Icons.delete_outline_rounded,
        label: 'Delete',
        description: 'Remove it from this phone. You will be asked first.',
        isDestructive: true,
        onTap: () => deleteDocument(context, ref, file),
      ),
    ],
  );
}

/// Starts a scan whose PDF defaults to [folder] on the save screen.
///
/// The target is reset afterwards so a later scan from Home does not
/// silently inherit a folder chosen here.
Future<void> scanInto(
  BuildContext context,
  WidgetRef ref,
  StorageFolder folder,
) async {
  unawaited(HapticFeedback.lightImpact());
  ref.read(scanTargetFolderProvider.notifier).set(folder);
  try {
    await startScan(context, ref);
  } finally {
    if (context.mounted) {
      ref.read(scanTargetFolderProvider.notifier).set(StorageFolder.root);
      _refreshLibrary(ref);
    }
  }
}

/// Opens the viewer full-screen, over the tab bar.
Future<void> openDocument(
  BuildContext context,
  WidgetRef ref,
  StoredFile file,
) async {
  await Navigator.of(context, rootNavigator: true).push<void>(
    MaterialPageRoute<void>(
      builder: (_) => PdfPreviewScreen(document: documentFromStoredFile(file)),
    ),
  );
  // Edits in the viewer (reorder, delete pages) rewrite the file.
  if (context.mounted) {
    _refreshLibrary(ref);
  }
}

Future<void> uploadDocument(
  BuildContext context,
  WidgetRef ref,
  StoredFile file,
) async {
  final Failure? failure = await ref
      .read(driveUploadProvider.notifier)
      .upload(file);
  if (!context.mounted) {
    return;
  }
  final bool done =
      ref.read(driveUploadProvider)[file.id] == DriveUploadStatus.done;
  if (done) {
    unawaited(HapticFeedback.lightImpact());
  }
  final String? message =
      failure?.message ?? (done ? 'Saved to Google Drive' : null);
  if (message != null) {
    showToast(context, message);
  }
}

Future<void> shareDocument(
  BuildContext context,
  WidgetRef ref,
  StoredFile file,
) async {
  try {
    // Documents are encrypted at rest; the resolver hands back a decrypted
    // temporary copy that the receiving app can read.
    final String path = await ref.read(localFileResolverProvider).pathFor(file);
    await ref
        .read(shareServiceProvider)
        .shareFile(filePath: path, subject: file.baseName);
  } on Object catch (error) {
    if (context.mounted) {
      showToast(context, mapExceptionToFailure(error).message);
    }
  }
}

/// Asks for a new name and applies it.
Future<void> renameDocument(
  BuildContext context,
  WidgetRef ref,
  StoredFile file,
) async {
  final String? name = await showDialog<String>(
    context: context,
    builder: (_) => _RenameDialog(initialName: file.baseName),
  );
  if (name == null || name == file.baseName || !context.mounted) {
    return;
  }
  try {
    await ref.read(localStorageProvider).rename(file, '$name${file.extension}');
    unawaited(HapticFeedback.lightImpact());
  } on Object catch (error) {
    if (context.mounted) {
      showToast(context, mapExceptionToFailure(error).message);
    }
    return;
  }
  if (context.mounted) {
    _refreshLibrary(ref);
    showToast(context, 'Renamed to "$name"');
  }
}

/// Asks first — deleting is the one action here that cannot be undone.
Future<void> deleteDocument(
  BuildContext context,
  WidgetRef ref,
  StoredFile file,
) async {
  final bool confirmed = await confirmAction(
    context,
    icon: Icons.delete_outline_rounded,
    title: 'Delete this document?',
    message:
        '"${file.baseName}" will be removed from this phone. A copy you '
        'already saved to Google Drive stays there.',
    confirmLabel: 'Delete',
    isDestructive: true,
  );
  if (!confirmed || !context.mounted) {
    return;
  }
  try {
    await ref.read(localStorageProvider).delete(file);
    unawaited(HapticFeedback.mediumImpact());
  } on Object catch (error) {
    if (context.mounted) {
      showToast(context, mapExceptionToFailure(error).message);
    }
  }
  if (context.mounted) {
    _refreshLibrary(ref);
    showToast(context, 'Deleted "${file.baseName}"');
  }
}

/// Moves a document to another folder, on the device and — if it was already
/// saved there — in Google Drive, so both stay organised the same way.
Future<void> moveDocument(
  BuildContext context,
  WidgetRef ref,
  StoredFile file,
) async {
  final StorageFolder? destination = await showFolderPicker(
    context,
    title: 'Move to folder',
    current: file.folder,
  );
  if (destination == null || destination == file.folder || !context.mounted) {
    return;
  }

  final StoredFile moved;
  try {
    moved = await ref.read(localStorageProvider).move(file, destination);
  } on Object catch (error) {
    if (context.mounted) {
      showToast(context, mapExceptionToFailure(error).message);
    }
    return;
  }

  unawaited(HapticFeedback.lightImpact());
  if (!context.mounted) {
    return;
  }
  _refreshLibrary(ref);
  showToast(
    context,
    destination.isRoot
        ? 'Moved out of the folder'
        : 'Moved to ${destination.segments.join(' / ')}',
  );

  // In the background: the local move is what the user asked for and it is
  // done. The Drive copy follows when Drive is connected and reachable.
  final DriveStorageProvider drive = ref.read(driveStorageProvider);
  unawaited(
    drive
        .moveByName(
          name: file.name,
          from: file.folder,
          to: destination,
          newName: moved.name,
        )
        .then<void>(
          (bool movedOnDrive) {
            if (movedOnDrive) {
              AppLogger.i('Moved the Drive copy to match');
            }
          },
          onError: (Object error, StackTrace stackTrace) =>
              AppLogger.w('Drive copy was not moved', error, stackTrace),
        ),
  );
}

/// Deletes an empty folder after confirming. Folders with documents must be
/// emptied first — the storage layer refuses, and so does this.
Future<bool> deleteFolder(
  BuildContext context,
  WidgetRef ref,
  DocumentFolder folder,
) async {
  if (folder.files.isNotEmpty) {
    showToast(context, 'Move or delete the documents in this folder first.');
    return false;
  }
  final bool confirmed = await confirmAction(
    context,
    icon: Icons.folder_delete_rounded,
    title: 'Delete "${folder.name}"?',
    message:
        'The folder is empty, so nothing else is removed. A folder with the '
        'same name in Google Drive stays there.',
    confirmLabel: 'Delete',
    isDestructive: true,
  );
  if (!confirmed || !context.mounted) {
    return false;
  }
  try {
    await ref.read(localStorageProvider).deleteFolder(folder.folder);
  } on Object catch (error) {
    if (context.mounted) {
      showToast(context, mapExceptionToFailure(error).message);
    }
    return false;
  }
  if (context.mounted) {
    _refreshLibrary(ref);
  }
  return true;
}

void _refreshLibrary(WidgetRef ref) {
  ref
    ..invalidate(documentsProvider)
    ..invalidate(documentLibraryProvider);
}

class _RenameDialog extends StatefulWidget {
  const _RenameDialog({required this.initialName});

  final String initialName;

  @override
  State<_RenameDialog> createState() => _RenameDialogState();
}

class _RenameDialogState extends State<_RenameDialog> {
  late final TextEditingController _controller =
      TextEditingController(text: widget.initialName)
        ..selection = TextSelection(
          baseOffset: 0,
          extentOffset: widget.initialName.length,
        );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final String name = _controller.text.trim();
    if (name.isEmpty) {
      return;
    }
    Navigator.of(context).pop(name);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      icon: const Icon(Icons.drive_file_rename_outline_rounded),
      title: const Text('Rename document'),
      content: TextField(
        controller: _controller,
        autofocus: true,
        textCapitalization: TextCapitalization.sentences,
        decoration: const InputDecoration(
          labelText: 'Name',
          suffixText: '.pdf',
        ),
        inputFormatters: <TextInputFormatter>[
          FilteringTextInputFormatter.deny(RegExp(r'[<>:"/\\|?*]')),
          LengthLimitingTextInputFormatter(120),
        ],
        onSubmitted: (_) => _submit(),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(onPressed: _submit, child: const Text('Rename')),
      ],
    );
  }
}
