import 'dart:io';

import 'package:drivescan/features/scanner/domain/entities/scan_page.dart';
import 'package:drivescan/features/scanner/presentation/providers/scanner_providers.dart';
import 'package:drivescan/features/scanner/services/image_render_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:photo_view/photo_view.dart';
import 'package:photo_view/photo_view_gallery.dart';

/// Full-screen zoomable view of the captured pages.
///
/// Reached by tapping the page in the editor. Swiping moves between pages so
/// checking a long scan does not mean returning to the editor between each
/// one.
class PagePreviewScreen extends ConsumerStatefulWidget {
  const PagePreviewScreen({required this.initialIndex, super.key});

  final int initialIndex;

  @override
  ConsumerState<PagePreviewScreen> createState() => _PagePreviewScreenState();
}

class _PagePreviewScreenState extends ConsumerState<PagePreviewScreen> {
  late final PageController _controller = PageController(
    initialPage: widget.initialIndex,
  );
  late int _index = widget.initialIndex;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final List<ScanPage> pages = ref.watch(scanPagesProvider);

    if (pages.isEmpty) {
      return const Scaffold(backgroundColor: Colors.black);
    }

    final int safeIndex = _index.clamp(0, pages.length - 1);

    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text('Page ${safeIndex + 1} of ${pages.length}'),
      ),
      body: PhotoViewGallery.builder(
        pageController: _controller,
        itemCount: pages.length,
        onPageChanged: (int index) => setState(() => _index = index),
        backgroundDecoration: const BoxDecoration(color: Colors.black),
        builder: (BuildContext context, int index) {
          return PhotoViewGalleryPageOptions.customChild(
            // Keyed by render signature so a filter or rotation change while
            // this screen is open rebuilds the right page rather than reusing
            // a stale zoom state.
            child: _ZoomablePage(page: pages[index]),
            minScale: PhotoViewComputedScale.contained,
            maxScale: PhotoViewComputedScale.covered * 4,
            heroAttributes: PhotoViewHeroAttributes(tag: pages[index].id),
          );
        },
      ),
    );
  }
}

class _ZoomablePage extends ConsumerWidget {
  const _ZoomablePage({required this.page});

  final ScanPage page;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // The preview render, not the thumbnail: this is the one place where the
    // user can zoom in, so there must be real detail behind the gesture.
    final AsyncValue<File> render = ref.watch(
      pageRenderProvider((
        page: page,
        maxDimension: ImageRenderService.previewSize,
      )),
    );

    // hasValue rather than AsyncData, so a reload keeps the current image up
    // instead of dropping to a spinner.
    return switch (render) {
      AsyncValue<File>(hasValue: true, :final File value) => Image.file(
        value,
        fit: BoxFit.contain,
        gaplessPlayback: true,
      ),
      AsyncError<File>() => const Center(
        child: Icon(Icons.broken_image_outlined, color: Colors.white54),
      ),
      _ => const Center(
        child: CircularProgressIndicator(color: Colors.white),
      ),
    };
  }
}
