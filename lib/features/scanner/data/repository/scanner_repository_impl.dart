import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:drivescan/core/exceptions/app_exception.dart';
import 'package:drivescan/core/utils/app_logger.dart';
import 'package:drivescan/features/scanner/domain/entities/crop_points.dart';
import 'package:drivescan/features/scanner/domain/entities/scan_page.dart';
import 'package:drivescan/features/scanner/domain/entities/scanner_session.dart';
import 'package:drivescan/features/scanner/domain/repository/scanner_repository.dart';
import 'package:drivescan/features/scanner/services/crop_service.dart';
import 'package:drivescan/features/scanner/services/image_render_service.dart';
import 'package:drivescan/features/scanner/services/scanner_engine.dart';
import 'package:drivescan/features/scanner/services/scanner_session_service.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';
import 'package:uuid/uuid.dart';

/// Ties the engine, the session's file storage and the image pipeline
/// together. This is the only class that knows a [ScanPage] corresponds to
/// real files on disk.
class ScannerRepositoryImpl implements ScannerRepository {
  ScannerRepositoryImpl({
    required this._engine,
    required this._sessionService,
    required this._cropService,
    required this._renderService,
    ImagePicker? imagePicker,
    Uuid? uuid,
  }) : _imagePicker = imagePicker ?? ImagePicker(),
       _uuid = uuid ?? const Uuid();

  final ScannerEngine _engine;
  final ScannerSessionService _sessionService;
  final CropService _cropService;
  final ImageRenderService _renderService;
  final ImagePicker _imagePicker;
  final Uuid _uuid;

  @override
  Future<ScannerSession> startSession() async {
    final ScannerSession session = await _sessionService.createSession();
    // Deliberately not awaited: reclaiming space from abandoned sessions must
    // not delay the camera opening. purgeStaleSessions swallows its own
    // errors, so nothing can escape here.
    unawaited(_sessionService.purgeStaleSessions(exceptSessionId: session.id));
    return session;
  }

  @override
  Future<List<ScanPage>> captureWithNativeFlow({
    required ScannerSession session,
    required int pageLimit,
    required bool allowGalleryImport,
  }) async {
    if (_engine.flow != ScannerFlow.native) {
      throw const ScannerEngineException(
        'Active engine has no native flow',
        code: 'wrong_flow',
      );
    }

    final List<String> paths = await _engine.capture(
      pageLimit: pageLimit,
      allowGalleryImport: allowGalleryImport,
    );

    final List<ScanPage> pages = <ScanPage>[];
    try {
      for (final String path in paths) {
        final String id = _uuid.v4();
        final String adopted = await _sessionService.adoptFile(
          sessionDirectoryPath: session.directoryPath,
          sourcePath: path,
          pageId: id,
        );
        pages.add(
          ScanPage(
            id: id,
            sourcePath: adopted,
            capturedAt: DateTime.now(),
            source: PageSource.mlKit,
            // ML Kit already straightened the page, so there is nothing for
            // our warp to do. Leaving cropPoints null means the crop screen
            // opens with fresh handles if the user wants to adjust further.
          ),
        );
      }
    } on Object {
      // All or nothing: a half-adopted batch would hand the caller no pages
      // but leave the ones already copied orphaned in the session directory.
      for (final ScanPage page in pages) {
        await _sessionService.deleteFile(page.sourcePath);
      }
      rethrow;
    } finally {
      // ML Kit writes its results into our app cache and never cleans them
      // up; once copied (or once the copy has failed) they are dead weight —
      // a few megabytes per page, per scan, until the OS gets round to
      // clearing the cache.
      for (final String path in paths) {
        await _sessionService.deleteFile(path);
      }
    }
    return pages;
  }

  @override
  Future<ScanPage> addCapture({
    required ScannerSession session,
    required String temporaryImagePath,
  }) async {
    final String id = _uuid.v4();
    final String adopted;
    try {
      adopted = await _sessionService.adoptFile(
        sessionDirectoryPath: session.directoryPath,
        sourcePath: temporaryImagePath,
        pageId: id,
      );
    } finally {
      // The camera plugin's own temp file is ours to clean up — once copied,
      // and equally when the copy failed (disk full, session discarded
      // mid-capture): nothing else will ever reference it again.
      await _sessionService.deleteFile(temporaryImagePath);
    }

    return ScanPage(
      id: id,
      sourcePath: adopted,
      capturedAt: DateTime.now(),
    );
  }

  @override
  Future<List<ScanPage>> importFromGallery({
    required ScannerSession session,
  }) async {
    final List<XFile> picked;
    try {
      picked = await _imagePicker.pickMultiImage(requestFullMetadata: false);
    } on PlatformException catch (error, stackTrace) {
      throw ImportException(
        error.message ?? 'Photo picker failed',
        code: error.code,
        cause: error,
        stackTrace: stackTrace,
      );
    }

    final List<ScanPage> pages = <ScanPage>[];
    for (final XFile file in picked) {
      final String id = _uuid.v4();

      // HEIC is the default capture format on iPhones and increasingly on
      // Android. The `image` package cannot decode it, so anything it rejects
      // gets a second pass through the platform codec, which can.
      final String usablePath = await _ensureDecodablePath(
        session: session,
        pageId: id,
        sourcePath: file.path,
      );

      pages.add(
        ScanPage(
          id: id,
          sourcePath: usablePath,
          capturedAt: DateTime.now(),
          source: PageSource.gallery,
        ),
      );
    }
    return pages;
  }

  @override
  Future<ScanPage> applyCrop({
    required ScanPage page,
    required CropPoints points,
  }) async {
    final CropPoints normalized = points.normalized();

    // A full-frame quad means "no crop". Writing an identity warp would burn
    // seconds and lose a resample generation for no visible change.
    if (normalized.isFullFrame || !normalized.isValid) {
      await _sessionService.deleteFile(page.croppedPath);
      return page.copyWith(croppedPath: null, cropPoints: null);
    }

    // Always warp from the untouched source, never from a previous crop —
    // re-cropping a crop compounds resampling artefacts and makes the corners
    // meaningless, since they were picked against the original.
    final Uint8List bytes = await File(page.sourcePath).readAsBytes();
    final Uint8List warped = await _cropService.warpToRectangle(
      imageBytes: bytes,
      points: normalized,
    );

    final String sessionDirectory = File(page.sourcePath).parent.path;
    final String outputPath = await _sessionService.writeDerivedFile(
      sessionDirectoryPath: sessionDirectory,
      pageId: page.id,
      bytes: warped,
    );

    await _sessionService.deleteFile(page.croppedPath);

    return page.copyWith(croppedPath: outputPath, cropPoints: normalized);
  }

  @override
  Future<ScanPage> duplicatePage({
    required ScannerSession session,
    required ScanPage page,
  }) async {
    final String id = _uuid.v4();

    final String source = await _sessionService.adoptFile(
      sessionDirectoryPath: session.directoryPath,
      sourcePath: page.sourcePath,
      pageId: id,
    );

    String? cropped;
    if (page.croppedPath != null) {
      cropped = await _sessionService.adoptFile(
        sessionDirectoryPath: session.directoryPath,
        sourcePath: page.croppedPath!,
        pageId: id,
        suffix: 'crop',
      );
    }

    return page.copyWith(
      id: id,
      sourcePath: source,
      croppedPath: cropped,
      capturedAt: DateTime.now(),
    );
  }

  @override
  Future<void> deletePage(ScanPage page) async {
    await _sessionService.deleteFile(page.sourcePath);
    await _sessionService.deleteFile(page.croppedPath);
    await _renderService.evictPage(
      pageId: page.id,
      cacheDirectoryPath: _sessionService.renderCachePathFor(
        File(page.sourcePath).parent.path,
      ),
    );
  }

  @override
  Future<void> discardSession(ScannerSession session) =>
      _sessionService.deleteSession(session);

  /// Returns a path the `image` package can definitely decode.
  ///
  /// Tries the file as-is first — the common case, costing one header read.
  /// Only if that fails does it go through `dart:ui`, which delegates to the
  /// platform codec and therefore understands HEIC on Android 10+ and iOS.
  /// The result is re-encoded as JPEG so the rest of the pipeline, which runs
  /// on isolates without engine access, can work with it.
  Future<String> _ensureDecodablePath({
    required ScannerSession session,
    required String pageId,
    required String sourcePath,
  }) async {
    final String adopted = await _sessionService.adoptFile(
      sessionDirectoryPath: session.directoryPath,
      sourcePath: sourcePath,
      pageId: pageId,
    );

    final Uint8List bytes = await File(adopted).readAsBytes();
    if (img.findFormatForData(bytes) != img.ImageFormat.invalid) {
      return adopted;
    }

    AppLogger.d('Transcoding unsupported image format for import');

    try {
      final ui.Codec codec = await ui.instantiateImageCodec(bytes);
      final ui.FrameInfo frame = await codec.getNextFrame();
      final ByteData? rgba = await frame.image.toByteData();
      final int width = frame.image.width;
      final int height = frame.image.height;
      frame.image.dispose();
      codec.dispose();

      if (rgba == null) {
        throw const ImportException(
          'Platform decoder returned no pixels',
          code: 'transcode_failed',
        );
      }

      // The JPEG encode runs on an isolate. On the UI thread it was a
      // multi-second freeze per 12 MP HEIC, multiplied by however many photos
      // the user picked. The decode above has to stay here — dart:ui codecs
      // need the engine — but it runs on the engine's own threads anyway.
      // The pixels cross as TransferableTypedData, which moves the ~48 MB
      // buffer rather than copying it; the result comes back via
      // Isolate.exit, likewise without a copy.
      final TransferableTypedData pixels = TransferableTypedData.fromList(
        <TypedData>[rgba],
      );
      final Uint8List jpeg = await Isolate.run(
        () => _encodeRgbaAsJpeg(
          pixels: pixels,
          width: width,
          height: height,
        ),
      );

      final String transcoded = await _sessionService.writeDerivedFile(
        sessionDirectoryPath: session.directoryPath,
        pageId: pageId,
        bytes: jpeg,
        suffix: 'import',
      );

      await _sessionService.deleteFile(adopted);
      return transcoded;
    } on ImportException {
      rethrow;
    } on Object catch (error, stackTrace) {
      throw ImportException(
        'Unsupported image format',
        cause: error,
        stackTrace: stackTrace,
      );
    }
  }
}

/// Isolate body for the HEIC transcode: wraps raw RGBA as an image and
/// encodes it as a high-quality JPEG.
Uint8List _encodeRgbaAsJpeg({
  required TransferableTypedData pixels,
  required int width,
  required int height,
}) {
  final img.Image decoded = img.Image.fromBytes(
    width: width,
    height: height,
    bytes: pixels.materialize(),
    numChannels: 4,
  );
  return img.encodeJpg(decoded, quality: 95);
}
