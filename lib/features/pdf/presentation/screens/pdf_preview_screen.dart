import 'dart:async';
import 'dart:typed_data';

import 'package:drivescan/core/errors/failure.dart';
import 'package:drivescan/core/widgets/action_sheet.dart';
import 'package:drivescan/features/documents/presentation/providers/documents_providers.dart';
import 'package:drivescan/features/pdf/domain/entities/pdf_document_model.dart';
import 'package:drivescan/features/pdf/presentation/providers/pdf_providers.dart';
import 'package:drivescan/features/pdf/presentation/screens/pdf_page_editor_screen.dart';
import 'package:drivescan/features/pdf/services/local_file_resolver.dart';
import 'package:drivescan/features/pdf/services/share_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pdfrx/pdfrx.dart';

/// Reads a finished PDF, with the ways of getting it out of the app along
/// the bottom.
///
/// Rendering is pdfrx (PDFium), which brings pinch and double-tap zoom, text
/// selection and search for free. The alternative viewers were
/// `flutter_pdfview` — Android/iOS only, view-only — and Syncfusion, which is
/// not free for commercial use past $1M revenue or five developers.
///
/// Share, Google Drive and Print are always visible as labelled buttons;
/// a popup menu hid them behind three dots that most people never tapped.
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
          .shareFile(filePath: path, subject: _document.name, origin: origin);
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
      showToast(context, 'Saved to Google Drive');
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
      showToast(context, 'Pages updated');
    }
  }

  Future<void> _more() => showActionSheet(
    context,
    title: _document.name,
    actions: <SheetAction>[
      SheetAction(
        icon: Icons.auto_awesome_motion_outlined,
        label: 'Edit pages',
        description: 'Reorder, remove or copy pages of this PDF.',
        onTap: _editPages,
      ),
      SheetAction(
        icon: Icons.open_in_new_rounded,
        label: 'Open in another app',
        description: 'Use a different PDF reader on this phone.',
        onTap: _openWith,
      ),
    ],
  );

  void _reportFailure(Failure failure) {
    if (!mounted || failure.message.isEmpty) {
      return;
    }
    showToast(context, failure.message);
  }

  @override
  Widget build(BuildContext context) {
    final AsyncValue<Uint8List> bytes = ref.watch(
      documentBytesProvider(_document),
    );
    final DriveUploadStatus? drive = ref.watch(
      driveUploadProvider.select(
        (Map<String, DriveUploadStatus> s) => s[_document.file.id],
      ),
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
            tooltip: _showThumbnails ? 'Hide page list' : 'Show page list',
            onPressed: () => setState(() => _showThumbnails = !_showThumbnails),
          ),
          const SizedBox(width: 4),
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
      bottomNavigationBar: _ActionBar(
        driveStatus: drive,
        onShare: _share,
        onDrive: _saveToDrive,
        onPrint: _print,
        onMore: _more,
      ),
    );
  }
}

/// Four big, labelled buttons along the bottom.
class _ActionBar extends StatelessWidget {
  const _ActionBar({
    required this.driveStatus,
    required this.onShare,
    required this.onDrive,
    required this.onPrint,
    required this.onMore,
  });

  final DriveUploadStatus? driveStatus;
  final VoidCallback onShare;
  final VoidCallback onDrive;
  final VoidCallback onPrint;
  final VoidCallback onMore;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;

    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        border: Border(top: BorderSide(color: scheme.outlineVariant)),
      ),
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          child: Row(
            children: <Widget>[
              Expanded(
                child: _ActionButton(
                  icon: Icons.ios_share_rounded,
                  label: 'Share',
                  emphasised: true,
                  onTap: onShare,
                ),
              ),
              Expanded(
                child: switch (driveStatus) {
                  DriveUploadStatus.uploading => const _ActionButton(
                    icon: Icons.cloud_upload_outlined,
                    label: 'Saving…',
                    busy: true,
                    onTap: null,
                  ),
                  DriveUploadStatus.done => const _ActionButton(
                    icon: Icons.cloud_done_rounded,
                    label: 'In Drive',
                    onTap: null,
                  ),
                  null => _ActionButton(
                    icon: Icons.add_to_drive_rounded,
                    label: 'Drive',
                    onTap: onDrive,
                  ),
                },
              ),
              Expanded(
                child: _ActionButton(
                  icon: Icons.print_outlined,
                  label: 'Print',
                  onTap: onPrint,
                ),
              ),
              Expanded(
                child: _ActionButton(
                  icon: Icons.more_horiz_rounded,
                  label: 'More',
                  onTap: onMore,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ActionButton extends StatelessWidget {
  const _ActionButton({
    required this.icon,
    required this.label,
    required this.onTap,
    this.emphasised = false,
    this.busy = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final bool emphasised;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final Color color = onTap == null && !busy
        ? scheme.onSurfaceVariant
        : emphasised
        ? scheme.primary
        : scheme.onSurface;

    return Semantics(
      button: true,
      enabled: onTap != null,
      label: label,
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: emphasised
                      ? scheme.primaryContainer
                      : scheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(13),
                ),
                alignment: Alignment.center,
                child: busy
                    ? SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: color,
                        ),
                      )
                    : Icon(icon, size: 22, color: color),
              ),
              const SizedBox(height: 4),
              Text(
                label,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: color,
                  fontWeight: emphasised ? FontWeight.w700 : FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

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
                onTap: () =>
                    unawaited(controller.goToPage(pageNumber: pageNumber)),
                child: AspectRatio(
                  aspectRatio: 1 / 1.414,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: scheme.surface,
                      border: Border.all(
                        color: isCurrent
                            ? scheme.primary
                            : scheme.outlineVariant,
                        width: isCurrent ? 2.5 : 1,
                      ),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Center(
                      child: Text(
                        '$pageNumber',
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(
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
