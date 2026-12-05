import 'dart:async';
import 'dart:collection';
import 'dart:io';
import 'dart:isolate';

import 'package:drivescan/core/exceptions/app_exception.dart';
import 'package:drivescan/features/scanner/domain/entities/scan_filter.dart';
import 'package:drivescan/features/scanner/domain/entities/scan_page.dart';
import 'package:drivescan/features/scanner/services/filter_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image/image.dart' as img;

/// Produces the bitmap the UI actually shows, and caches it on disk.
///
/// Three decisions worth stating, because they are what keep a fifty-page
/// session from running the device out of memory:
///
///  1. **Renders are derived, never authoritative.** The source file is never
///     modified. A render is a pure function of
///     [ScanPage.renderSignature] + size, so the filename encodes the inputs
///     and a stale entry is impossible — changing the filter changes the
///     signature and therefore the path.
///  2. **The cache is on disk, not in memory.** An in-memory `Map<String,
///     Uint8List>` is the obvious version of this and it is what makes long
///     sessions die: fifty preview bitmaps at 1400px is roughly 400 MB
///     decoded. On disk they are a few megabytes total and the OS pages them.
///  3. **Filters run against a downscaled copy.** Switching filters must feel
///     instant, and a filter pass is linear in pixel count. Rendering the
///     preview at 1400px rather than 4000px is a ~8× saving for a difference
///     nobody can see on a phone. Export re-runs the same filter at full
///     resolution in Phase 3, where a slower, better pass is the right call.
///
/// And two about *scheduling*, because every render decodes a full-resolution
/// source and a decoded 12 MP frame is ~48 MB:
///
///  * **At most [defaultMaxConcurrentRenders] isolates at once.** Opening the
///    editor on a twenty-page scan asks for twenty thumbnails, a preview and
///    six filter swatches in the same frame. Spawning an isolate for each put
///    over a gigabyte of decoded bitmaps in flight — the fastest way to get
///    the process killed on a 3 GB phone. Two keeps the CPU busy without
///    stacking memory.
///  * **Identical requests share one render.** The thumbnail strip and the
///    filter selector both show the current page at thumbnail size, and a
///    provider that is disposed and re-created mid-render asks again. Keyed
///    by output path, the second caller simply awaits the first.
class ImageRenderService {
  ImageRenderService({int maxConcurrentRenders = defaultMaxConcurrentRenders})
    : _pool = _RenderPool(maxConcurrentRenders);

  /// See the class comment: bounded by memory, not by core count.
  static const int defaultMaxConcurrentRenders = 2;

  /// Long edge of a thumbnail-strip image.
  static const int thumbnailSize = 260;

  /// Long edge of the full-screen preview. Comfortably above the pixel height
  /// of any current phone, so pinch-zoom has real detail to reveal.
  static const int previewSize = 1400;

  /// JPEG quality of on-screen renders. Export passes its own.
  static const int defaultJpegQuality = 88;

  final _RenderPool _pool;

  /// Renders in progress, keyed by target path.
  final Map<String, Future<File>> _inFlight = <String, Future<File>>{};

  /// Renders [page] at [maxDimension] and returns the cached file.
  ///
  /// Returns immediately when a matching render already exists, and joins an
  /// identical render already in progress rather than starting a second.
  Future<File> render({
    required ScanPage page,
    required String cacheDirectoryPath,
    int maxDimension = previewSize,
    int jpegQuality = defaultJpegQuality,
  }) async {
    final Directory cacheDirectory = Directory(cacheDirectoryPath);
    if (!cacheDirectory.existsSync()) {
      await cacheDirectory.create(recursive: true);
    }

    // jpegQuality belongs in the key as much as the size does: exporting the
    // same page at High and then Low differs only by quality, and omitting it
    // would serve the High render for the Low export.
    final File target = File(
      '$cacheDirectoryPath${Platform.pathSeparator}'
      '${page.renderSignature}_${maxDimension}q$jpegQuality.jpg',
    );

    if (target.existsSync() && await target.length() > 0) {
      return target;
    }

    final Future<File>? pending = _inFlight[target.path];
    if (pending != null) {
      return pending;
    }

    final Future<File> job = _renderQueued(
      page: page,
      target: target,
      cacheDirectoryPath: cacheDirectoryPath,
      maxDimension: maxDimension,
      jpegQuality: jpegQuality,
    );
    _inFlight[target.path] = job;
    try {
      return await job;
    } finally {
      // Only remove our own entry; a later request for the same path after a
      // failure must be free to try again rather than inherit the error.
      if (identical(_inFlight[target.path], job)) {
        // The removed future is `job`, already awaited above.
        _inFlight.remove(target.path)?.ignore();
      }
    }
  }

  Future<File> _renderQueued({
    required ScanPage page,
    required File target,
    required String cacheDirectoryPath,
    required int maxDimension,
    required int jpegQuality,
  }) async {
    await _pool.acquire();
    try {
      // Re-checked after queueing: a render for this exact path may have
      // finished while we waited.
      if (target.existsSync() && await target.length() > 0) {
        return target;
      }
      await _renderToTarget(
        page: page,
        target: target,
        cacheDirectoryPath: cacheDirectoryPath,
        maxDimension: maxDimension,
        jpegQuality: jpegQuality,
      );
      return target;
    } finally {
      _pool.release();
    }
  }

  Future<void> _renderToTarget({
    required ScanPage page,
    required File target,
    required String cacheDirectoryPath,
    required int maxDimension,
    required int jpegQuality,
  }) async {
    // A smaller render can start from the preview-size render of the same
    // signature when one is already on disk: it is already cropped, rotated
    // and filtered, and decoding 1400px instead of 4000px is roughly an 8×
    // saving on the step that dominates thumbnail cost. One extra JPEG
    // generation is invisible at 260px.
    final File preview = File(
      '$cacheDirectoryPath${Platform.pathSeparator}'
      '${page.renderSignature}_${previewSize}q$defaultJpegQuality.jpg',
    );
    final bool fromPreview =
        maxDimension < previewSize &&
        preview.path != target.path &&
        preview.existsSync() &&
        await preview.length() > 0;

    final String sourcePath = fromPreview
        ? preview.path
        : page.renderSourcePath;
    if (!File(sourcePath).existsSync()) {
      throw ImageProcessingException(
        'Source image is missing: $sourcePath',
        code: 'source_missing',
      );
    }

    // A preview render already has the page's filter and rotation baked in;
    // applying them again would double-rotate and double-filter.
    final int filterIndex = fromPreview
        ? ScanFilter.original.index
        : page.filter.index;
    final int rotation = fromPreview ? 0 : page.rotationQuarterTurns;
    final String targetPath = target.path;

    try {
      await Isolate.run(
        () => _renderInIsolate(
          sourcePath: sourcePath,
          targetPath: targetPath,
          filterIndex: filterIndex,
          rotationQuarterTurns: rotation,
          maxDimension: maxDimension,
          jpegQuality: jpegQuality,
        ),
      );
    } on ImageProcessingException {
      rethrow;
    } on FileSystemException catch (error, stackTrace) {
      // ENOSPC surfaces here rather than as a distinct exception type.
      if (error.osError?.errorCode == 28) {
        throw const StorageFullException();
      }
      throw ImageProcessingException(
        'Could not write render',
        cause: error,
        stackTrace: stackTrace,
      );
    } on Object catch (error, stackTrace) {
      throw ImageProcessingException(
        'Rendering failed',
        cause: error,
        stackTrace: stackTrace,
      );
    }
  }

  /// Removes every cached render belonging to [pageId].
  ///
  /// Called when a page is deleted. Renders for *other* signatures of the same
  /// page (an earlier filter choice) are deliberately left alone during
  /// editing — they make undo instant and are reclaimed with the session.
  Future<void> evictPage({
    required String pageId,
    required String cacheDirectoryPath,
  }) async {
    final Directory directory = Directory(cacheDirectoryPath);
    if (!directory.existsSync()) {
      return;
    }
    await for (final FileSystemEntity entity in directory.list()) {
      if (entity is File &&
          entity.uri.pathSegments.last.startsWith('$pageId-')) {
        try {
          await entity.delete();
        } on FileSystemException {
          // A render we cannot delete is harmless; the session teardown will
          // take the whole directory.
        }
      }
    }
  }
}

// -----------------------------------------------------------------------------
// Isolate body
// -----------------------------------------------------------------------------

/// Reads, transforms and writes entirely inside the isolate.
///
/// Paths cross the boundary rather than bytes — sending a decoded 12MP bitmap
/// back to the main isolate would copy ~50 MB and defeat the point.
void _renderInIsolate({
  required String sourcePath,
  required String targetPath,
  required int filterIndex,
  required int rotationQuarterTurns,
  required int maxDimension,
  required int jpegQuality,
}) {
  final img.Image? decoded = img.decodeImage(
    File(sourcePath).readAsBytesSync(),
  );
  if (decoded == null) {
    throw const ImageProcessingException(
      'Could not decode image',
      code: 'decode_failed',
    );
  }

  // Downscale first — before orientation, rotation and filter. Every one of
  // those is linear in pixel count, and `bakeOrientation` clones the whole
  // image even when there is nothing to rotate, so running it on the decoded
  // 12 MP frame cost one or two extra full-resolution copies (~50–100 MB of
  // transient allocation) for pixels about to be thrown away. The EXIF
  // orientation is lifted off before resizing — `copyResize` would otherwise
  // bake it at full resolution itself — and put back on the small image.
  //
  // A quarter-turn does not change the longest edge, so sizing against the
  // raw (un-oriented) dimensions yields the same final size.
  //
  // The `image` package has no scaled JPEG decode, so the decode itself is
  // still full resolution; this is as early as the downscale can go here.
  final img.IfdDirectory ifd = decoded.exif.imageIfd;
  final int? orientation = ifd.hasOrientation ? ifd.orientation : null;
  ifd.orientation = null;

  img.Image working = decoded;
  final int longestEdge = working.width > working.height
      ? working.width
      : working.height;
  if (longestEdge > maxDimension) {
    final bool landscape = working.width >= working.height;
    working = img.copyResize(
      working,
      width: landscape ? maxDimension : null,
      height: landscape ? null : maxDimension,
      interpolation: img.Interpolation.average,
    );
  }

  if (orientation != null && orientation != 1) {
    working.exif.imageIfd.orientation = orientation;
    working = img.bakeOrientation(working);
  }

  if (rotationQuarterTurns % 4 != 0) {
    working = img.copyRotate(working, angle: (rotationQuarterTurns % 4) * 90);
  }

  working = applyScanFilter(working, ScanFilter.values[filterIndex]);

  // Written to a sibling temp file and renamed into place. The cache treats
  // "exists and is non-empty" as "done", so writing the target directly
  // meant a render killed mid-write (app backgrounded, isolate torn down,
  // disk full) left a truncated JPEG that every later request accepted as a
  // cache hit and showed as a half-grey page for the rest of the session. A
  // rename within one directory is atomic on Android and iOS: readers see
  // either no file or the whole file.
  final File temp = File(
    '$targetPath.${DateTime.now().microsecondsSinceEpoch}.tmp',
  );
  try {
    temp.writeAsBytesSync(
      img.encodeJpg(working, quality: jpegQuality),
      flush: true,
    );
    temp.renameSync(targetPath);
  } on Object {
    try {
      if (temp.existsSync()) {
        temp.deleteSync();
      }
    } on FileSystemException {
      // Best effort; the session teardown removes the directory anyway.
    }
    rethrow;
  }
}

/// A counting semaphore: at most `permits` holders at once, the rest queued
/// in arrival order.
class _RenderPool {
  _RenderPool(this._available) : assert(_available > 0, 'need one permit');

  int _available;
  final Queue<Completer<void>> _waiters = Queue<Completer<void>>();

  Future<void> acquire() {
    if (_available > 0) {
      _available--;
      return Future<void>.value();
    }
    final Completer<void> waiter = Completer<void>();
    _waiters.add(waiter);
    return waiter.future;
  }

  void release() {
    if (_waiters.isNotEmpty) {
      // Hand the permit straight to the next waiter rather than returning it
      // to the pool, so a newcomer cannot jump the queue.
      _waiters.removeFirst().complete();
    } else {
      _available++;
    }
  }
}

/// One shared instance: the concurrency limit and the in-flight map only work
/// if every caller goes through the same service.
final Provider<ImageRenderService> imageRenderServiceProvider =
    Provider<ImageRenderService>((Ref ref) => ImageRenderService());
