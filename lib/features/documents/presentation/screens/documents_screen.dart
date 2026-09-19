import 'package:drivescan/core/errors/failure.dart';
import 'package:drivescan/core/storage/local_storage_provider.dart';
import 'package:drivescan/core/storage/storage_provider.dart';
import 'package:drivescan/core/widgets/adaptive_page_body.dart';
import 'package:drivescan/core/widgets/inline_error_banner.dart';
import 'package:drivescan/features/documents/presentation/providers/documents_providers.dart';
import 'package:drivescan/features/pdf/domain/entities/pdf_document_model.dart';
import 'package:drivescan/features/pdf/presentation/screens/pdf_preview_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

/// Everything the user has saved on this device, with a way to reopen it,
/// send it to Drive, or delete it.
///
/// Without this a document was reachable only from the preview that followed
/// the export; once that screen closed, the file existed but the user could
/// never find it again.
class DocumentsScreen extends ConsumerStatefulWidget {
  const DocumentsScreen({super.key});

  @override
  ConsumerState<DocumentsScreen> createState() => _DocumentsScreenState();
}

class _DocumentsScreenState extends ConsumerState<DocumentsScreen> {
  String _query = '';

  Future<void> _open(StoredFile file) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) =>
            PdfPreviewScreen(document: documentFromStoredFile(file)),
      ),
    );
    // Edits in the preview (reorder, delete pages) rewrite the file.
    ref.invalidate(documentsProvider);
  }

  Future<void> _upload(StoredFile file) async {
    final Failure? failure = await ref
        .read(driveUploadProvider.notifier)
        .upload(file);
    if (!mounted) {
      return;
    }
    final bool done =
        ref.read(driveUploadProvider)[file.id] == DriveUploadStatus.done;
    final String? message =
        failure?.message ?? (done ? 'Saved to Google Drive' : null);
    if (message != null) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(message)));
    }
  }

  Future<void> _delete(StoredFile file) async {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: const Text('Delete document?'),
        content: Text(
          '"${file.baseName}" will be removed from this device. Copies '
          'already in Google Drive are not affected.',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true) {
      return;
    }
    try {
      await ref.read(localStorageProvider).delete(file);
    } on Object catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(mapExceptionToFailure(error).message)),
        );
      }
    }
    ref.invalidate(documentsProvider);
  }

  @override
  Widget build(BuildContext context) {
    final AsyncValue<List<StoredFile>> documents = ref.watch(documentsProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Documents')),
      body: AdaptivePageBody(
        maxWidth: 720,
        child: switch (documents) {
          AsyncValue<List<StoredFile>>(:final List<StoredFile> value?) =>
            _buildList(value),
          AsyncError<List<StoredFile>>(:final Object error) => Center(
            child: InlineErrorBanner(
              failure: mapExceptionToFailure(error),
              onRetry: () => ref.invalidate(documentsProvider),
            ),
          ),
          _ => const Center(child: CircularProgressIndicator()),
        },
      ),
    );
  }

  Widget _buildList(List<StoredFile> all) {
    final String query = _query.trim().toLowerCase();
    final List<StoredFile> visible = query.isEmpty
        ? all
        : all
              .where((StoredFile f) => f.name.toLowerCase().contains(query))
              .toList();

    return RefreshIndicator(
      onRefresh: () => ref.refresh(documentsProvider.future),
      child: ListView(
        padding: const EdgeInsets.only(top: 8, bottom: 32),
        children: <Widget>[
          if (all.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: SearchBar(
                hintText: 'Search documents',
                leading: const Icon(Icons.search_rounded),
                elevation: const WidgetStatePropertyAll<double>(0),
                onChanged: (String value) => setState(() => _query = value),
              ),
            ),
          if (all.isEmpty)
            const _EmptyState()
          else if (visible.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 48),
              child: Center(child: Text('No documents match "$_query"')),
            )
          else
            for (final StoredFile file in visible)
              _DocumentTile(
                key: ValueKey<String>(file.id),
                file: file,
                onOpen: () => _open(file),
                onUpload: () => _upload(file),
                onDelete: () => _delete(file),
              ),
        ],
      ),
    );
  }
}

class _DocumentTile extends ConsumerWidget {
  const _DocumentTile({
    required this.file,
    required this.onOpen,
    required this.onUpload,
    required this.onDelete,
    super.key,
  });

  final StoredFile file;
  final VoidCallback onOpen;
  final VoidCallback onUpload;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ThemeData theme = Theme.of(context);
    final DriveUploadStatus? status = ref.watch(
      driveUploadProvider.select(
        (Map<String, DriveUploadStatus> s) => s[file.id],
      ),
    );

    return Card(
      child: ListTile(
        onTap: onOpen,
        leading: CircleAvatar(
          backgroundColor: theme.colorScheme.secondaryContainer,
          child: Icon(
            Icons.picture_as_pdf_outlined,
            color: theme.colorScheme.onSecondaryContainer,
          ),
        ),
        title: Text(
          file.baseName,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        subtitle: Text(
          '${DateFormat.yMMMd().add_jm().format(file.modifiedAt)}  ·  '
          '${formatBytes(file.sizeBytes)}',
        ),
        trailing: switch (status) {
          DriveUploadStatus.uploading => const SizedBox.square(
            dimension: 24,
            child: CircularProgressIndicator(strokeWidth: 2.5),
          ),
          _ => PopupMenuButton<_DocumentAction>(
            tooltip: 'Document actions',
            icon: status == DriveUploadStatus.done
                ? Icon(
                    Icons.cloud_done_outlined,
                    color: theme.colorScheme.primary,
                  )
                : null,
            onSelected: (_DocumentAction action) => switch (action) {
              _DocumentAction.upload => onUpload(),
              _DocumentAction.delete => onDelete(),
            },
            itemBuilder: (_) => const <PopupMenuEntry<_DocumentAction>>[
              PopupMenuItem<_DocumentAction>(
                value: _DocumentAction.upload,
                child: ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.add_to_drive_outlined),
                  title: Text('Save to Google Drive'),
                ),
              ),
              PopupMenuItem<_DocumentAction>(
                value: _DocumentAction.delete,
                child: ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.delete_outline_rounded),
                  title: Text('Delete'),
                ),
              ),
            ],
          ),
        },
      ),
    );
  }
}

enum _DocumentAction { upload, delete }

class _EmptyState extends StatelessWidget {
  const _EmptyState();

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 96),
      child: Column(
        children: <Widget>[
          Icon(
            Icons.folder_open_outlined,
            size: 56,
            color: theme.colorScheme.onSurfaceVariant,
          ),
          const SizedBox(height: 16),
          Text('No documents yet', style: theme.textTheme.titleMedium),
          const SizedBox(height: 4),
          Text(
            'PDFs you save from a scan appear here.',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}
