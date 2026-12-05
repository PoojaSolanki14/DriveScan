import 'package:drivescan/core/errors/failure.dart';
import 'package:drivescan/features/pdf/domain/entities/pdf_document_model.dart';
import 'package:drivescan/features/pdf/presentation/providers/pdf_providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Reorder, delete, duplicate and extract pages of an existing PDF.
///
/// The whole screen edits one list of *page numbers*. Reordering permutes it,
/// deleting removes an entry, duplicating repeats one, and extracting saves a
/// subset — so every operation is the same call to
/// `PdfRepository.reorderPages`, and nothing is written until the user commits.
/// The alternative, rewriting the file on every tap, would rebuild a 200-page
/// document each time somebody dragged a thumbnail.
class PdfPageEditorScreen extends ConsumerStatefulWidget {
  const PdfPageEditorScreen({required this.document, super.key});

  final PdfDocumentModel document;

  @override
  ConsumerState<PdfPageEditorScreen> createState() =>
      _PdfPageEditorScreenState();
}

class _PdfPageEditorScreenState extends ConsumerState<PdfPageEditorScreen> {
  /// Pages in their current order, each with a stable identity.
  ///
  /// A bare list of page numbers cannot key the rows: a duplicated page
  /// appears twice with the same number, and keying on number-plus-index —
  /// as this used to — changes every row's key after a move, so the reorder
  /// animation and each row's element state jumped to the wrong page.
  List<_PageEntry> _order = <_PageEntry>[];
  int _nextEntryId = 0;

  /// Page count read from the file itself when the screen opened.
  ///
  /// The dirty check compares against this rather than
  /// `document.metadata.pageCount`: a document opened from the library is
  /// built from a bare file listing and carries a page count of zero, which
  /// made every such document look edited the moment it opened — "Done" was
  /// enabled and the "tap Done to save" hint showed before any change.
  int _loadedCount = 0;
  bool _isLoading = true;
  bool _isSaving = false;
  Failure? _failure;

  _PageEntry _entry(int pageNumber) =>
      _PageEntry(id: _nextEntryId++, pageNumber: pageNumber);

  /// The page numbers to write, as a fresh list.
  ///
  /// Always a copy: the repository awaits file I/O before using it, and
  /// handing it the live list meant an edit made during that await changed
  /// what got written.
  List<int> get _pageNumbers =>
      List<int>.of(_order.map((_PageEntry e) => e.pageNumber));

  bool get _isDirty {
    if (_order.length != _loadedCount) {
      return true;
    }
    for (int i = 0; i < _order.length; i++) {
      if (_order[i].pageNumber != i + 1) {
        return true;
      }
    }
    return false;
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final int count = await ref
          .read(pdfRepositoryProvider)
          .pageCountOf(widget.document);
      if (mounted) {
        setState(() {
          _loadedCount = count;
          _order = List<_PageEntry>.generate(count, (int i) => _entry(i + 1));
          _isLoading = false;
        });
      }
    } on Object catch (error) {
      if (mounted) {
        setState(() {
          _failure = mapExceptionToFailure(error);
          _isLoading = false;
        });
      }
    }
  }

  Future<void> _save() async {
    if (_order.isEmpty) {
      return;
    }
    setState(() => _isSaving = true);

    try {
      final PdfDocumentModel updated = await ref
          .read(pdfRepositoryProvider)
          .reorderPages(document: widget.document, pageNumbers: _pageNumbers);
      if (mounted) {
        Navigator.of(context).pop(updated);
      }
    } on Object catch (error) {
      if (mounted) {
        setState(() {
          _failure = mapExceptionToFailure(error);
          _isSaving = false;
        });
      }
    }
  }

  Future<void> _extractSelection(int index) async {
    if (_isSaving) {
      return;
    }
    // Read before the await: the row at [index] may be a different page by
    // the time the write finishes.
    final int pageNumber = _order[index].pageNumber;
    final String title = '${widget.document.name} - page $pageNumber';
    setState(() => _isSaving = true);

    try {
      await ref
          .read(pdfRepositoryProvider)
          .extractPages(
            document: widget.document,
            pageNumbers: <int>[pageNumber],
            title: title,
          );
      if (mounted) {
        setState(() => _isSaving = false);
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Saved "$title"')));
      }
    } on Object catch (error) {
      if (mounted) {
        setState(() {
          _failure = mapExceptionToFailure(error);
          _isSaving = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Edit pages'),
        actions: <Widget>[
          TextButton(
            onPressed: _isDirty && !_isSaving && _order.isNotEmpty
                ? _save
                : null,
            child: Text(_isSaving ? 'Saving…' : 'Done'),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: <Widget>[
                if (_failure != null)
                  MaterialBanner(
                    content: Text(_failure!.message),
                    actions: <Widget>[
                      TextButton(
                        onPressed: () => setState(() => _failure = null),
                        child: const Text('Dismiss'),
                      ),
                    ],
                  ),
                Expanded(
                  child: ReorderableListView.builder(
                    padding: const EdgeInsets.all(12),
                    itemCount: _order.length,
                    // The row handles are disabled while saving, but the
                    // platform's default drag handles (desktop) are not, so
                    // a drop during a save is ignored here as well.
                    onReorderItem: (int oldIndex, int newIndex) {
                      if (_isSaving) {
                        return;
                      }
                      setState(() {
                        final _PageEntry page = _order.removeAt(oldIndex);
                        _order.insert(newIndex.clamp(0, _order.length), page);
                      });
                    },
                    itemBuilder: (BuildContext context, int index) {
                      final _PageEntry entry = _order[index];
                      return _PageRow(
                        key: ValueKey<int>(entry.id),
                        index: index,
                        originalPageNumber: entry.pageNumber,
                        canDelete: _order.length > 1,
                        // Row actions are disabled while a write is in
                        // flight: the write uses a snapshot, and edits made
                        // during it would silently not be saved.
                        enabled: !_isSaving,
                        onDelete: () => setState(() => _order.removeAt(index)),
                        onDuplicate: () => setState(
                          () => _order.insert(
                            index + 1,
                            _entry(entry.pageNumber),
                          ),
                        ),
                        onExtract: () => _extractSelection(index),
                      );
                    },
                  ),
                ),
                if (_isDirty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                    child: Text(
                      '${_order.length} page${_order.length == 1 ? '' : 's'} '
                      'after changes — tap Done to save',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
              ],
            ),
    );
  }
}

class _PageRow extends StatelessWidget {
  const _PageRow({
    required this.index,
    required this.originalPageNumber,
    required this.canDelete,
    required this.enabled,
    required this.onDelete,
    required this.onDuplicate,
    required this.onExtract,
    super.key,
  });

  final int index;
  final int originalPageNumber;
  final bool canDelete;
  final bool enabled;
  final VoidCallback onDelete;
  final VoidCallback onDuplicate;
  final VoidCallback onExtract;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);

    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        leading: CircleAvatar(
          backgroundColor: theme.colorScheme.secondaryContainer,
          child: Text(
            '${index + 1}',
            style: TextStyle(color: theme.colorScheme.onSecondaryContainer),
          ),
        ),
        title: Text('Page ${index + 1}'),
        subtitle: originalPageNumber == index + 1
            ? null
            // Showing the origin makes a reordered document legible: without
            // it, "page 3" after two moves is impossible to trace back.
            : Text('Originally page $originalPageNumber'),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            IconButton(
              icon: const Icon(Icons.copy_all_rounded),
              tooltip: 'Duplicate',
              onPressed: enabled ? onDuplicate : null,
            ),
            IconButton(
              icon: const Icon(Icons.file_upload_outlined),
              tooltip: 'Save as separate PDF',
              onPressed: enabled ? onExtract : null,
            ),
            IconButton(
              icon: const Icon(Icons.delete_outline_rounded),
              tooltip: 'Remove',
              color: theme.colorScheme.error,
              onPressed: enabled && canDelete ? onDelete : null,
            ),
            ReorderableDragStartListener(
              index: index,
              enabled: enabled,
              child: const Padding(
                padding: EdgeInsets.symmetric(horizontal: 4),
                child: Icon(Icons.drag_handle_rounded),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// One row in the editor: a source page number plus an identity that
/// survives moves and distinguishes duplicates of the same page.
class _PageEntry {
  const _PageEntry({required this.id, required this.pageNumber});

  final int id;
  final int pageNumber;
}
