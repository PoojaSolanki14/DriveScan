import 'package:drivescan/app/app_shell.dart';
import 'package:drivescan/app/constants.dart';
import 'package:drivescan/core/errors/failure.dart';
import 'package:drivescan/core/storage/storage_provider.dart';
import 'package:drivescan/core/widgets/empty_state.dart';
import 'package:drivescan/core/widgets/inline_error_banner.dart';
import 'package:drivescan/core/widgets/motion.dart';
import 'package:drivescan/core/widgets/section_header.dart';
import 'package:drivescan/features/documents/presentation/document_actions.dart';
import 'package:drivescan/features/documents/presentation/providers/documents_providers.dart';
import 'package:drivescan/features/documents/presentation/screens/folder_screen.dart';
import 'package:drivescan/features/documents/presentation/widgets/document_card.dart';
import 'package:drivescan/features/documents/presentation/widgets/folder_card.dart';
import 'package:drivescan/features/documents/presentation/widgets/folder_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Everything saved on this phone: folders first, then the documents that
/// are not in one.
///
/// There is no "Scan" button here any more — the bar underneath has it, and a
/// second one competing for the same tap only made people wonder whether the
/// two did different things.
class DocumentsScreen extends ConsumerStatefulWidget {
  const DocumentsScreen({super.key});

  @override
  ConsumerState<DocumentsScreen> createState() => _DocumentsScreenState();
}

class _DocumentsScreenState extends ConsumerState<DocumentsScreen> {
  String _query = '';

  static const EdgeInsets _padding = EdgeInsets.symmetric(
    horizontal: AppConstants.screenPadding - 4,
  );

  Future<void> _scan() => scanInto(context, ref, StorageFolder.root);

  Future<void> _newFolder() => showCreateFolderDialog(context, ref);

  // Pushed on the tab's own navigator, so the bottom bar stays visible and
  // Back returns here.
  Future<void> _openFolder(DocumentFolder folder) =>
      Navigator.of(context).push<void>(
        MaterialPageRoute<void>(
          builder: (_) => FolderScreen(folder: folder.folder),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final AsyncValue<DocumentLibrary> library = ref.watch(
      documentLibraryProvider,
    );
    final DocumentLibrary? value = library.value;
    final bool isEmpty =
        value != null && value.all.isEmpty && value.folders.isEmpty;

    return Scaffold(
      body: RefreshIndicator(
        onRefresh: () => ref.refresh(documentLibraryProvider.future),
        edgeOffset: 120,
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(
            parent: BouncingScrollPhysics(),
          ),
          slivers: <Widget>[
            SliverAppBar.large(
              title: const Text('Documents'),
              backgroundColor: Theme.of(context).colorScheme.surface,
              actions: <Widget>[
                IconButton(
                  tooltip: 'New folder',
                  onPressed: _newFolder,
                  icon: const Icon(Icons.create_new_folder_outlined),
                ),
                const SizedBox(width: 8),
              ],
            ),
            ...switch (library) {
              AsyncValue<DocumentLibrary>(:final DocumentLibrary value?) =>
                isEmpty ? _empty() : _content(value),
              AsyncError<DocumentLibrary>(:final Object error) => <Widget>[
                SliverPadding(
                  padding: _padding,
                  sliver: SliverToBoxAdapter(
                    child: InlineErrorBanner(
                      failure: mapExceptionToFailure(error),
                      onRetry: () => ref.invalidate(documentLibraryProvider),
                    ),
                  ),
                ),
              ],
              _ => <Widget>[
                SliverPadding(
                  padding: _padding,
                  sliver: SliverList.separated(
                    itemCount: 5,
                    separatorBuilder: (_, _) => const SizedBox(height: 10),
                    itemBuilder: (_, _) => const DocumentCardSkeleton(),
                  ),
                ),
              ],
            },
            // Room for the bottom bar and the Scan button's overhang.
            const SliverToBoxAdapter(
              child: SizedBox(height: AppShell.barHeight + 36),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _empty() => <Widget>[
    SliverFillRemaining(
      hasScrollBody: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(32, 0, 32, 24),
        child: EmptyState(
          icon: Icons.folder_copy_rounded,
          title: 'Nothing saved yet',
          message:
              'Every PDF you make will be listed here. You can also make '
              'folders — Bills, ID cards, School — to keep them tidy.',
          showHowItWorks: true,
          primaryLabel: 'Scan your first document',
          onPrimary: _scan,
          secondaryLabel: 'Make a folder',
          secondaryIcon: Icons.create_new_folder_rounded,
          onSecondary: _newFolder,
        ),
      ),
    ),
  ];

  List<Widget> _content(DocumentLibrary library) {
    final String query = _query.trim().toLowerCase();

    return <Widget>[
      SliverPadding(
        padding: _padding.copyWith(bottom: 20),
        sliver: SliverToBoxAdapter(
          child: SearchBar(
            hintText: 'Search by name',
            leading: const Icon(Icons.search_rounded),
            trailing: <Widget>[
              if (_query.isNotEmpty)
                IconButton(
                  tooltip: 'Clear search',
                  icon: const Icon(Icons.close_rounded),
                  onPressed: () => setState(() => _query = ''),
                ),
            ],
            onChanged: (String value) => setState(() => _query = value),
          ),
        ),
      ),
      if (query.isNotEmpty)
        ..._searchResults(library, query)
      else ...<Widget>[..._folders(library), ..._unfiled(library)],
    ];
  }

  List<Widget> _folders(DocumentLibrary library) {
    if (library.folders.isEmpty) {
      return const <Widget>[];
    }
    return <Widget>[
      SliverPadding(
        padding: _padding,
        sliver: SliverToBoxAdapter(
          child: SectionHeader(
            title: 'Folders',
            actionLabel: 'New folder',
            onAction: _newFolder,
          ),
        ),
      ),
      SliverPadding(
        padding: _padding.copyWith(bottom: 24),
        sliver: SliverGrid.builder(
          gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
            maxCrossAxisExtent: 220,
            mainAxisExtent: 132,
            mainAxisSpacing: 12,
            crossAxisSpacing: 12,
          ),
          itemCount: library.folders.length,
          itemBuilder: (BuildContext context, int index) {
            final DocumentFolder folder = library.folders[index];
            return FadeSlideIn.staggered(
              key: ValueKey<String>(folder.name),
              index: index,
              child: FolderCard(
                folder: folder,
                onTap: () => _openFolder(folder),
              ),
            );
          },
        ),
      ),
    ];
  }

  List<Widget> _unfiled(DocumentLibrary library) {
    if (library.unfiled.isEmpty) {
      if (library.folders.isEmpty) {
        return const <Widget>[];
      }
      // Everything is filed away. Say so, rather than ending the page on
      // the folder grid as if something failed to load.
      return <Widget>[
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(32, 16, 32, 0),
            child: Text(
              'All your documents are in folders. Tap one to open it.',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ),
      ];
    }
    return <Widget>[
      SliverPadding(
        padding: _padding,
        sliver: SliverToBoxAdapter(
          child: SectionHeader(
            title: library.folders.isEmpty
                ? 'All documents'
                : 'Other documents',
          ),
        ),
      ),
      SliverPadding(
        padding: _padding,
        sliver: SliverList.separated(
          itemCount: library.unfiled.length,
          separatorBuilder: (_, _) => const SizedBox(height: 10),
          itemBuilder: (_, int index) {
            final StoredFile file = library.unfiled[index];
            return FadeSlideIn.staggered(
              key: ValueKey<String>(file.id),
              index: index,
              child: DocumentCard(file: file),
            );
          },
        ),
      ),
    ];
  }

  List<Widget> _searchResults(DocumentLibrary library, String query) {
    final ThemeData theme = Theme.of(context);
    final List<StoredFile> results = library.all
        .where(
          (StoredFile f) =>
              f.name.toLowerCase().contains(query) ||
              f.folder.segments.any(
                (String s) => s.toLowerCase().contains(query),
              ),
        )
        .toList();

    if (results.isEmpty) {
      return <Widget>[
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(32, 48, 32, 0),
            child: Column(
              children: <Widget>[
                Icon(
                  Icons.search_off_rounded,
                  size: 40,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                const SizedBox(height: 12),
                Text(
                  'Nothing called "$_query"',
                  style: theme.textTheme.bodyLarge,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 4),
                Text(
                  'Try a shorter word, or check the spelling.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ),
      ];
    }

    return <Widget>[
      SliverPadding(
        padding: _padding,
        sliver: SliverToBoxAdapter(
          child: SectionHeader(
            title:
                '${results.length} '
                '${results.length == 1 ? 'document' : 'documents'} found',
          ),
        ),
      ),
      SliverPadding(
        padding: _padding,
        sliver: SliverList.separated(
          itemCount: results.length,
          separatorBuilder: (_, _) => const SizedBox(height: 10),
          itemBuilder: (_, int index) => DocumentCard(
            key: ValueKey<String>(results[index].id),
            file: results[index],
            showFolder: true,
          ),
        ),
      ),
    ];
  }
}
