import 'dart:io';

import 'package:drivescan/features/scanner/domain/entities/scan_page.dart';
import 'package:drivescan/features/scanner/presentation/providers/scanner_providers.dart';
import 'package:drivescan/features/scanner/services/image_render_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// A page rendered at a given size, with its filter and rotation applied.
///
/// Every place a page is shown goes through this widget so the disk-backed
/// render cache is the only path to pixels. Rendering `Image.file(sourcePath)`
/// directly anywhere would show the *unfiltered* original and silently
/// disagree with the rest of the UI.
class PageImage extends ConsumerStatefulWidget {
  const PageImage({
    required this.page,
    super.key,
    this.maxDimension = ImageRenderService.thumbnailSize,
    this.fit = BoxFit.cover,
  });

  final ScanPage page;
  final int maxDimension;
  final BoxFit fit;

  @override
  ConsumerState<PageImage> createState() => _PageImageState();
}

class _PageImageState extends ConsumerState<PageImage> {
  /// The last render shown for this page, kept so an edit re-renders *under*
  /// the old image instead of replacing it with a spinner.
  ///
  /// The provider alone cannot do this: an edit changes the page, which is
  /// part of the family key, so the new render is a brand-new provider with
  /// no previous value to fall back on — `AsyncValue.value` is null during
  /// its first load. Rotating a page used to blank it for the length of a
  /// render every time.
  File? _lastRender;

  @override
  void didUpdateWidget(PageImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    // A different page (the editor switching selection) must not show the
    // previous page's pixels while its own load.
    if (oldWidget.page.id != widget.page.id ||
        oldWidget.maxDimension != widget.maxDimension) {
      _lastRender = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final AsyncValue<File> render = ref.watch(
      pageRenderProvider((
        page: widget.page,
        maxDimension: widget.maxDimension,
      )),
    );

    // hasValue rather than matching AsyncData: a provider refreshing with a
    // previous value is AsyncLoading *with* a value, and should keep showing
    // it.
    if (render.hasValue) {
      _lastRender = render.requireValue;
    }
    final File? shown = render.hasValue ? render.requireValue : _lastRender;

    if (shown != null && !(render.hasError && !render.isLoading)) {
      return Image.file(
        shown,
        fit: widget.fit,
        // The path already encodes crop, filter and rotation, so a changed
        // render is a different file and Flutter's image cache cannot serve a
        // stale one. gaplessPlayback keeps the previous frame while the new
        // file decodes instead of flashing empty.
        gaplessPlayback: true,
        errorBuilder: (_, _, _) => const _RenderPlaceholder(isError: true),
      );
    }
    if (render.hasError) {
      return const _RenderPlaceholder(isError: true);
    }
    return const _RenderPlaceholder(isError: false);
  }
}

class _RenderPlaceholder extends StatelessWidget {
  const _RenderPlaceholder({required this.isError});

  final bool isError;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;

    return ColoredBox(
      color: scheme.surfaceContainerHighest,
      child: Center(
        child: isError
            ? Icon(
                Icons.broken_image_outlined,
                color: scheme.onSurfaceVariant,
                size: 20,
              )
            : SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: scheme.onSurfaceVariant,
                ),
              ),
      ),
    );
  }
}
