import 'package:drivescan/app/constants.dart';
import 'package:drivescan/core/errors/failure.dart';
import 'package:drivescan/core/storage/storage_provider.dart';
import 'package:drivescan/core/widgets/action_sheet.dart';
import 'package:drivescan/core/widgets/empty_state.dart';
import 'package:drivescan/core/widgets/inline_error_banner.dart';
import 'package:drivescan/core/widgets/motion.dart';
import 'package:drivescan/features/documents/presentation/document_actions.dart';
import 'package:drivescan/features/documents/presentation/providers/documents_providers.dart';
import 'package:drivescan/features/documents/presentation/widgets/document_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The documents inside one folder. Scanning from here saves into it, so
/// "Bills → Scan here" puts the new bill in Bills, on the phone and in Drive.
class FolderScreen extends ConsumerWidget {
  const FolderScreen({required this.folder, super.key});

  final StorageFolder folder;

  Future<void> _showFolderActions(
    BuildContext context,
    WidgetRef ref,
    DocumentFolder current,
  ) {
    final bool empty = current.files.isEmpty;
    return showActionSheet(
      context,
      title: current.name,
      subtitle: empty
          ? 'Empty folder'
          : '${current.files.length} '
                '${current.files.length == 1 ? 'document' : 'documents'}',
      leading: Icon(
        Icons.folder_rounded,
        color: Theme.of(context).colorScheme.primary,
        size: 32,
      ),
      actions: <SheetAction>[
        SheetAction(
          icon: Icons.document_scanner_rounded,
          label: 'Scan into this folder',
          description: 'New PDFs land here automatically.',
          onTap: () => scanInto(context, ref, folder),
        ),
        SheetAction(
          icon: Icons.folder_delete_rounded,
          label: 'Delete folder',
          description: empty
              ? 'The folder is empty, so nothing else is removed.'
              : 'Move or delete its documents first.',
          isDestructive: true,
          enabled: empty,
          onTap: () async {
            if (await deleteFolder(context, ref, current) && context.mounted) {
              Navigator.of(context).pop();
            }
          },
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ThemeData theme = Theme.of(context);
    final AsyncValue<DocumentLibrary> library = ref.watch(
      documentLibraryProvider,
    );
    final DocumentFolder? current = library.value?.folders
        .where((DocumentFolder f) => f.folder == folder)
        .firstOrNull;
    final String name = folder.segments.join(' / ');
    final List<StoredFile> files = current?.files ?? const <StoredFile>[];

    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'folder-scan',
        onPressed: () => scanInto(context, ref, folder),
        icon: const Icon(Icons.document_scanner_rounded),
        label: const Text('Scan here'),
      ),
      body: RefreshIndicator(
        onRefresh: () => ref.refresh(documentLibraryProvider.future),
        edgeOffset: 120,
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(
            parent: BouncingScrollPhysics(),
          ),
          slivers: <Widget>[
            SliverAppBar.large(
              title: Text(name),
              backgroundColor: theme.colorScheme.surface,
              actions: <Widget>[
                if (current != null)
                  IconButton(
                    tooltip: 'Folder options',
                    icon: const Icon(Icons.more_horiz_rounded),
                    onPressed: () => _showFolderActions(context, ref, current),
                  ),
                const SizedBox(width: 8),
              ],
            ),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppConstants.screenPadding,
                  0,
                  AppConstants.screenPadding,
                  12,
                ),
                child: Row(
                  children: <Widget>[
                    Icon(
                      Icons.add_to_drive_rounded,
                      size: 16,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        'Documents saved to Google Drive from here go into a '
                        '"$name" folder there too.',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            ...switch (library) {
              AsyncError<DocumentLibrary>(:final Object error) => <Widget>[
                SliverPadding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  sliver: SliverToBoxAdapter(
                    child: InlineErrorBanner(
                      failure: mapExceptionToFailure(error),
                      onRetry: () => ref.invalidate(documentLibraryProvider),
                    ),
                  ),
                ),
              ],
              AsyncData<DocumentLibrary>() when files.isEmpty => <Widget>[
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(32, 0, 32, 96),
                    child: EmptyState(
                      icon: Icons.folder_open_rounded,
                      title: 'This folder is empty',
                      message:
                          'Tap "Scan here" to put a new document in it, or '
                          'use "Move to folder" on any document you already '
                          'have.',
                    ),
                  ),
                ),
              ],
              AsyncData<DocumentLibrary>() => <Widget>[
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 104),
                  sliver: SliverList.separated(
                    itemCount: files.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 10),
                    itemBuilder: (_, int index) => FadeSlideIn.staggered(
                      key: ValueKey<String>(files[index].id),
                      index: index,
                      child: DocumentCard(file: files[index]),
                    ),
                  ),
                ),
              ],
              _ => <Widget>[
                SliverPadding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  sliver: SliverList.separated(
                    itemCount: 3,
                    separatorBuilder: (_, _) => const SizedBox(height: 10),
                    itemBuilder: (_, _) => const DocumentCardSkeleton(),
                  ),
                ),
              ],
            },
          ],
        ),
      ),
    );
  }
}
