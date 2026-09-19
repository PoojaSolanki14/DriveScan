import 'dart:async';
import 'dart:typed_data';

import 'package:drivescan/core/errors/failure.dart';
import 'package:drivescan/features/documents/presentation/providers/documents_providers.dart';
import 'package:drivescan/features/pdf/domain/entities/pdf_document_model.dart';
import 'package:drivescan/features/pdf/presentation/providers/pdf_providers.dart';
import 'package:drivescan/features/pdf/presentation/screens/pdf_page_editor_screen.dart';
import 'package:drivescan/features/pdf/services/local_file_resolver.dart';
import 'package:drivescan/features/pdf/services/share_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pdfrx/pdfrx.dart';

/// Views a finished PDF, with the actions that get it out of the app.
///
/// Rendering is pdfrx (PDFium), which brings pinch and double-tap zoom, text
/// selection and search for free. The alternative viewers were
/// `flutter_pdfview` — Android/iOS only, view-only — and Syncfusion, which is
/// not free for commercial use past $1M revenue or five developers.
class PdfPreviewScreen extends ConsumerStatefulWidget {
  const PdfPreviewScreen({required this.document, super.key});

  final PdfDocumentModel document;

  @override
  ConsumerState<PdfPreviewScreen> createState() => _PdfPreviewScreenState();
}

class _PdfPreviewScreenState extends ConsumerState<PdfPreviewScreen> {
  final PdfViewerController _viewer = PdfViewerController();
  late PdfDocumentModel _document = widget.document;
  bool _showThumbnails = false;
  int _currentPage = 1;
  int _pageCount = 0;

  Future<void> _share() async {
    try {
      // iPad anchors the share popover to a rect; without one UIKit throws.
      final RenderBox? box = context.findRenderObject() as RenderBox?;
      // Captured before the await: the context may not be usable after it.
      final Rect? origin = box == null
          ? null
          : box.localToGlobal(Offset.zero) & box.size;
      // file.id is only a path for local storage; the resolver makes a local
      // copy for any other provider.
      final String path = await ref
          .read(localFileResolverProvider)
          .pathFor(_document.file);
      await ref
          .read(shareServiceProvider)
          .shareFile(
            filePath: path,
            subject: _document.name,
            origin: origin,
          );
    } on Object catch (error) {
      _reportFailure(mapExceptionToFailure(error));
    }
  }

  Future<void> _saveToDrive() async {
    final Failure? failure = await ref
        .read(driveUploadProvider.notifier)
        .upload(_document.file);
    if (!mounted) {
      return;
    }
    if (failure != null) {
      _reportFailure(failure);
    } else if (ref.read(driveUploadProvider)[_document.file.id] ==
        DriveUploadStatus.done) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Saved to Google Drive')));
    }
  }

  Future<void> _print() async {
    try {
      final Uint8List bytes = await ref
          .read(pdfRepositoryProvider)
          .bytesOf(_document);
      await ref
          .read(shareServiceProvider)
          .printDocument(bytes: bytes, documentName: _document.name);
    } on Object catch (error) {
      _reportFailure(mapExceptionToFailure(error));
    }
  }

  Future<void> _openWith() async {
    try {
      final String path = await ref
          .read(localFileResolverProvider)
          .pathFor(_document.file);
      await ref.read(shareServiceProvider).openWith(path);
    } on Object catch (error) {
      _reportFailure(mapExceptionToFailure(error));
    }
  }

  Future<void> _editPages() async {
    final PdfDocumentModel? updated = await Navigator.of(context)
        .push<PdfDocumentModel>(
          MaterialPageRoute<PdfDocumentModel>(
            builder: (_) => PdfPageEditorScreen(document: _document),
          ),
        );

    if (updated != null && mounted) {
      setState(() => _document = updated);
      // The file changed underneath the viewer; without an explicit reload it
      // keeps showing the pages it already rasterised.
      ref.invalidate(documentBytesProvider(updated));
    }
  }

  void _reportFailure(Failure failure) {
    if (!mounted || failure.message.isEmpty) {
      return;
    }
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(failure.message)));
  }

  @override
  Widget build(BuildContext context) {
    final AsyncValue<Uint8List> bytes = ref.watch(
      documentBytesProvider(_document),
    );

    return Scaffold(
      appBar: AppBar(
        title: Text(_document.name, overflow: TextOverflow.ellipsis),
        actions: <Widget>[
          IconButton(
            icon: Icon(
              _showThumbnails
                  ? Icons.grid_view_rounded
                  : Icons.grid_view_outlined,
            ),
            tooltip: 'Page thumbnails',
            onPressed: () =>
                setState(() => _showThumbnails = !_showThumbnails),
          ),
          PopupMenuButton<_PreviewAction>(
            tooltip: 'More actions',
            onSelected: (_PreviewAction action) async {
              switch (action) {
                case _PreviewAction.saveToDrive:
                  await _saveToDrive();
                case _PreviewAction.share:
                  await _share();
                case _PreviewAction.print:
                  await _print();
                case _PreviewAction.openWith:
                  await _openWith();
                case _PreviewAction.editPages:
                  await _editPages();
              }
            },
            itemBuilder: (_) => const <PopupMenuEntry<_PreviewAction>>[
              PopupMenuItem<_PreviewAction>(
                value: _PreviewAction.saveToDrive,
                child: ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.add_to_drive_outlined),
                  title: Text('Save to Google Drive'),
                ),
              ),
              PopupMenuItem<_PreviewAction>(
                value: _PreviewAction.share,
                child: ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.share_outlined),
                  title: Text('Share'),
                ),
              ),
              PopupMenuItem<_PreviewAction>(
                value: _PreviewAction.print,
                child: ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.print_outlined),
                  title: Text('Print'),
                ),
              ),
              PopupMenuItem<_PreviewAction>(
                value: _PreviewAction.openWith,
                child: ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.open_in_new_rounded),
                  title: Text('Open with…'),
                ),
              ),
              PopupMenuDivider(),
              PopupMenuItem<_PreviewAction>(
                value: _PreviewAction.editPages,
                child: ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.auto_awesome_motion_outlined),
                  title: Text('Edit pages'),
                ),
              ),
            ],
          ),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(28),
          child: Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              _pageCount == 0
                  ? _document.displaySize
                  : 'Page $_currentPage of $_pageCount  ·  '
                        '${_document.displaySize}',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        ),
      ),
      body: switch (bytes) {
        AsyncData<Uint8List>(:final Uint8List value) => Row(
          children: <Widget>[
            if (_showThumbnails)
              SizedBox(
                width: 96,
                child: _ThumbnailSidebar(
                  controller: _viewer,
                  pageCount: _pageCount,
                  currentPage: _currentPage,
                ),
              ),
            Expanded(
              child: PdfViewer.data(
                value,
                sourceName: _document.file.name,
                controller: _viewer,
                params: PdfViewerParams(
                  // maxScale moved onto the size delegate in pdfrx 2.x. 8×
                  // is enough to read small print on a scanned form without
                  // letting the page dissolve into JPEG blocks.
                  sizeDelegateProvider:
                      const PdfViewerSizeDelegateProviderLegacy(maxScale: 8),
                  onViewerReady: (PdfDocument document, _) {
                    if (mounted) {
                      setState(() => _pageCount = document.pages.length);
                    }
                  },
                  onPageChanged: (int? pageNumber) {
                    if (pageNumber != null && mounted) {
                      setState(() => _currentPage = pageNumber);
                    }
                  },
                ),
              ),
            ),
          ],
        ),
        AsyncError<Uint8List>(:final Object error) => _PreviewError(
          failure: mapExceptionToFailure(error),
          onRetry: () => ref.invalidate(documentBytesProvider(_document)),
        ),
        _ => const Center(child: CircularProgressIndicator()),
      },
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _share,
        icon: const Icon(Icons.share_outlined),
        label: const Text('Share'),
      ),
    );
  }
}

enum _PreviewAction { saveToDrive, share, print, openWith, editPages }

class _ThumbnailSidebar extends StatelessWidget {
  const _ThumbnailSidebar({
    required this.controller,
    required this.pageCount,
    required this.currentPage,
  });

  final PdfViewerController controller;
  final int pageCount;
  final int currentPage;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;

    return ColoredBox(
      color: scheme.surfaceContainer,
      child: ListView.builder(
        padding: const EdgeInsets.symmetric(vertical: 8),
        itemCount: pageCount,
        itemBuilder: (BuildContext context, int index) {
          final int pageNumber = index + 1;
          final bool isCurrent = pageNumber == currentPage;

          return Padding(
            padding: const EdgeInsets.fromLTRB(8, 4, 8, 4),
            child: Semantics(
              button: true,
              selected: isCurrent,
              label: 'Go to page $pageNumber',
              excludeSemantics: true,
              child: InkWell(
                onTap: () => unawaited(controller.goToPage(
                  pageNumber: pageNumber,
                )),
                child: AspectRatio(
                  aspectRatio: 1 / 1.414,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: scheme.surface,
                      border: Border.all(
                        color: isCurrent ? scheme.primary : scheme.outlineVariant,
                        width: isCurrent ? 2.5 : 1,
                      ),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Center(
                      child: Text(
                        '$pageNumber',
                        style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          color: isCurrent
                              ? scheme.primary
                              : scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _PreviewError extends StatelessWidget {
  const _PreviewError({required this.failure, required this.onRetry});

  final Failure failure;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(
              Icons.picture_as_pdf_outlined,
              size: 44,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
            const SizedBox(height: 16),
            Text(
              failure.message,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            const SizedBox(height: 20),
            if (failure.isRetryable)
              FilledButton.tonal(
                onPressed: onRetry,
                child: const Text('Try again'),
              ),
          ],
        ),
      ),
    );
  }
}
