import 'dart:async';

import 'package:drivescan/core/errors/failure.dart';
import 'package:drivescan/core/widgets/action_sheet.dart';
import 'package:drivescan/core/widgets/inline_error_banner.dart';
import 'package:drivescan/features/pdf/presentation/providers/pdf_providers.dart';
import 'package:drivescan/features/pdf/presentation/screens/export_screen.dart';
import 'package:drivescan/features/scanner/domain/entities/scan_filter.dart';
import 'package:drivescan/features/scanner/domain/entities/scan_page.dart';
import 'package:drivescan/features/scanner/presentation/providers/scanner_providers.dart';
import 'package:drivescan/features/scanner/presentation/screens/camera_screen.dart';
import 'package:drivescan/features/scanner/presentation/screens/crop_screen.dart';
import 'package:drivescan/features/scanner/presentation/screens/page_preview_screen.dart';
import 'package:drivescan/features/scanner/presentation/widgets/filter_selector.dart';
import 'package:drivescan/features/scanner/presentation/widgets/page_thumbnail.dart';
import 'package:drivescan/features/scanner/presentation/widgets/scanner_toolbar.dart';
import 'package:drivescan/features/scanner/presentation/widgets/thumbnail_strip.dart';
import 'package:drivescan/features/scanner/services/image_render_service.dart';
import 'package:drivescan/features/scanner/services/scanner_engine.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Check the pages, fix any that need it, then save.
///
/// This is the screen both engines converge on. Whether the pages arrived from
/// Google's activity or our own camera, everything from here down is identical
/// — which is the practical payoff of the [ScannerEngine] abstraction.
///
/// The one thing to do here is the big button at the bottom. Everything else
/// on the screen is optional and says so by being smaller.
class MultiPageScreen extends ConsumerWidget {
  const MultiPageScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final List<ScanPage> pages = ref.watch(scanPagesProvider);
    final int selectedIndex = ref
        .watch(selectedPageIndexProvider)
        .clamp(0, pages.isEmpty ? 0 : pages.length - 1);
    final Failure? failure = ref.watch(scannerFailureProvider);

    if (pages.isEmpty) {
      return _EmptyEditor(failure: failure);
    }

    final ScanPage page = pages[selectedIndex];
    final ThemeData theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.close_rounded),
          tooltip: 'Discard scan',
          onPressed: () => _confirmDiscard(context, ref),
        ),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            const Text('Check your pages'),
            Text(
              'Page ${selectedIndex + 1} of ${pages.length}',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
      body: Column(
        children: <Widget>[
          if (failure != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: InlineErrorBanner(
                failure: failure,
                onDismiss: () =>
                    ref.read(scannerFailureProvider.notifier).clear(),
              ),
            ),

          Expanded(
            child: Semantics(
              button: true,
              label: 'Page ${selectedIndex + 1}. Tap to zoom in.',
              excludeSemantics: true,
              child: GestureDetector(
                onTap: () => Navigator.of(context).push<void>(
                  MaterialPageRoute<void>(
                    builder: (_) =>
                        PagePreviewScreen(initialIndex: selectedIndex),
                  ),
                ),
                child: Hero(
                  tag: page.id,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                    child: Center(
                      child: Material(
                        elevation: 2,
                        borderRadius: BorderRadius.circular(10),
                        clipBehavior: Clip.antiAlias,
                        child: PageImage(
                          page: page,
                          maxDimension: ImageRenderService.previewSize,
                          fit: BoxFit.contain,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),

          ScannerToolbar(
            onRotateLeft: () => ref
                .read(scannerSessionProvider.notifier)
                .rotatePage(page.id, quarterTurns: -1),
            onRotateRight: () =>
                ref.read(scannerSessionProvider.notifier).rotatePage(page.id),
            onCrop: () => Navigator.of(context).push<void>(
              MaterialPageRoute<void>(
                builder: (_) => CropScreen(pageId: page.id),
              ),
            ),
            onRetake: () => _retake(context, ref, page.id),
            onDuplicate: () => ref
                .read(scannerSessionProvider.notifier)
                .duplicatePage(page.id),
            onDelete: () => _confirmDelete(context, ref, page, pages.length),
          ),

          const Divider(height: 1),

          FilterSelector(
            page: page,
            onFilterSelected: (ScanFilter filter) => ref
                .read(scannerSessionProvider.notifier)
                .setFilter(page.id, filter),
            onApplyToAll: pages.length > 1
                ? () => ref
                      .read(scannerSessionProvider.notifier)
                      .setFilterForAllPages(page.filter)
                : null,
          ),

          ThumbnailStrip(
            pages: pages,
            selectedIndex: selectedIndex,
            onSelected: (int index) =>
                ref.read(selectedPageIndexProvider.notifier).select(index),
            onReorder: (int oldIndex, int newIndex) {
              ref
                  .read(scannerSessionProvider.notifier)
                  .reorderPage(oldIndex, newIndex);
              // Follow the page the user just moved rather than leaving the
              // selection on whatever slid into its old slot.
              ref.read(selectedPageIndexProvider.notifier).select(newIndex);
            },
            onAddPage: () => _addPage(context, ref),
          ),
        ],
      ),
      bottomNavigationBar: _SaveBar(
        pageCount: pages.length,
        onSave: () => _openExport(context, ref),
      ),
    );
  }

  Future<void> _addPage(BuildContext context, WidgetRef ref) async {
    final ScannerEngine? engine = ref.read(scannerEngineProvider).value;
    if (engine == null) {
      return;
    }

    if (engine.flow == ScannerFlow.native) {
      final int added = await ref
          .read(scannerSessionProvider.notifier)
          .captureWithNativeFlow();
      // ML Kit turned out not to run here; the engine has switched to the
      // in-app camera, so fall through to it instead of leaving the user at
      // an error banner with an "add page" button that will fail again.
      if (added > 0 || !ref.read(mlKitUnavailableProvider)) {
        return;
      }
      ref.read(scannerFailureProvider.notifier).clear();
    }

    if (!context.mounted) {
      return;
    }
    await Navigator.of(
      context,
    ).push<bool>(MaterialPageRoute<bool>(builder: (_) => const CameraScreen()));
  }

  Future<void> _retake(
    BuildContext context,
    WidgetRef ref,
    String pageId,
  ) async {
    final ScannerEngine? engine = ref.read(scannerEngineProvider).value;

    // ML Kit cannot be told "replace this one page" — its flow always returns
    // a fresh batch. So retake uses the in-app camera on both engines, which
    // is also the only way to keep the page's position in the document.
    if (engine == null || !context.mounted) {
      return;
    }

    await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => CameraScreen(replacePageId: pageId),
      ),
    );
  }

  Future<void> _confirmDelete(
    BuildContext context,
    WidgetRef ref,
    ScanPage page,
    int totalPages,
  ) async {
    // Deleting the last page empties the whole scan, which is worth a
    // confirmation; deleting one of many is cheap to redo and is not.
    if (totalPages > 1) {
      // Stay where the user was: the page that slides into the deleted slot,
      // or the new last page when the last one went. Jumping back to page 1
      // after deleting page 14 of 20 loses the user's place in the review.
      final int index = ref
          .read(scanPagesProvider)
          .indexWhere((ScanPage p) => p.id == page.id);
      final Future<void> deletion = ref
          .read(scannerSessionProvider.notifier)
          .deletePage(page.id);
      // The list update is synchronous inside deletePage, so the clamp in
      // select() already sees the shorter list; no need to wait for the files.
      if (index != -1) {
        ref.read(selectedPageIndexProvider.notifier).select(index);
      }
      if (context.mounted) {
        showToast(context, 'Page removed');
      }
      await deletion;
      return;
    }

    final bool confirmed = await confirmAction(
      context,
      icon: Icons.delete_outline_rounded,
      title: 'Delete the only page?',
      message: 'This ends the scan. You can start a new one any time.',
      confirmLabel: 'Delete',
      isDestructive: true,
    );
    if (!confirmed || !context.mounted) {
      return;
    }
    await ref.read(scannerSessionProvider.notifier).discard();
    if (context.mounted) {
      Navigator.of(context).pop();
    }
  }

  Future<void> _confirmDiscard(BuildContext context, WidgetRef ref) async {
    final int count = ref.read(scanPagesProvider).length;
    final bool confirmed = await confirmAction(
      context,
      icon: Icons.delete_sweep_rounded,
      title: 'Throw away this scan?',
      message:
          'The $count ${count == 1 ? 'page' : 'pages'} you captured will be '
          'deleted. Nothing has been saved yet.',
      confirmLabel: 'Throw away',
      cancelLabel: 'Keep editing',
      isDestructive: true,
    );
    if (!confirmed || !context.mounted) {
      return;
    }
    await ref.read(scannerSessionProvider.notifier).discard();
    if (context.mounted) {
      Navigator.of(context).pop();
    }
  }

  /// Opens the save screen with fresh settings.
  ///
  /// Resetting first means the suggested filename carries the current
  /// timestamp, and that a watermark added to a previous document does not
  /// silently reappear on this one.
  Future<void> _openExport(BuildContext context, WidgetRef ref) async {
    ref.read(pdfExportProvider.notifier).reset();
    ref.read(pdfExportRunnerProvider.notifier).reset();

    await Navigator.of(
      context,
    ).push<void>(MaterialPageRoute<void>(builder: (_) => const ExportScreen()));
  }
}

class _SaveBar extends StatelessWidget {
  const _SaveBar({required this.pageCount, required this.onSave});

  final int pageCount;
  final VoidCallback onSave;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;

    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.surface,
        border: Border(top: BorderSide(color: scheme.outlineVariant)),
      ),
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 12),
          child: FilledButton.icon(
            onPressed: onSave,
            icon: const Icon(Icons.picture_as_pdf_rounded),
            label: Text(
              'Save as PDF  ·  $pageCount ${pageCount == 1 ? 'page' : 'pages'}',
            ),
          ),
        ),
      ),
    );
  }
}

class _EmptyEditor extends StatelessWidget {
  const _EmptyEditor({required this.failure});

  final Failure? failure;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              if (failure != null) ...<Widget>[
                InlineErrorBanner(failure: failure!),
                const SizedBox(height: 24),
              ],
              Icon(
                Icons.document_scanner_outlined,
                size: 48,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
              const SizedBox(height: 16),
              Text(
                'No pages yet',
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
