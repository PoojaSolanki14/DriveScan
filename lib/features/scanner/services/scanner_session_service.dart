import 'dart:io';

import 'package:drivescan/core/exceptions/app_exception.dart';
import 'package:drivescan/core/utils/app_logger.dart';
import 'package:drivescan/features/scanner/domain/entities/scanner_session.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

/// Owns the on-disk lifetime of a scan session.
///
/// Every file a session touches lives under one directory that is deleted as a
/// unit. That matters because the three sources of pages all write somewhere
/// we do not control — the camera plugin writes to its own cache, ML Kit
/// returns content URIs backed by Play services, and the photo picker hands
/// back a copy in the OS temp area. Any of those can be reclaimed by the
/// system while the user is still editing. Copying in on arrival is what stops
/// page 3 of a long scan turning into a grey box.
class ScannerSessionService {
  ScannerSessionService({Uuid? uuid}) : _uuid = uuid ?? const Uuid();

  final Uuid _uuid;

  static const String _rootFolderName = 'scan_sessions';
  static const String _cacheFolderName = 'renders';

  /// Creates a session directory and returns the empty session.
  Future<ScannerSession> createSession() async {
    final Directory root = await _sessionsRoot();
    final String id = _uuid.v4();
    final Directory directory = Directory(
      '${root.path}${Platform.pathSeparator}$id',
    );

    try {
      await directory.create(recursive: true);
      await Directory(renderCachePathFor(directory.path)).create();
    } on FileSystemException catch (error, stackTrace) {
      throw _mapFileSystemError(error, stackTrace, 'create session directory');
    }

    AppLogger.d('Scan session $id created at ${directory.path}');

    return ScannerSession(
      id: id,
      createdAt: DateTime.now(),
      directoryPath: directory.path,
    );
  }

  /// Where renders for a session are cached.
  String renderCachePathFor(String sessionDirectoryPath) =>
      '$sessionDirectoryPath${Platform.pathSeparator}$_cacheFolderName';

  /// Copies [sourcePath] into the session and returns the new path.
  ///
  /// Copy rather than move: ML Kit and the photo picker may hand back a file
  /// they still own, and moving it out from under them has produced
  /// permission errors on some OEM Android builds.
  Future<String> adoptFile({
    required String sessionDirectoryPath,
    required String sourcePath,
    required String pageId,
    String suffix = 'src',
  }) async {
    final File source = File(sourcePath);
    if (!source.existsSync()) {
      throw ImportException(
        'Source file no longer exists: $sourcePath',
        code: 'missing_source',
      );
    }

    final String extension = _extensionOf(sourcePath);
    final String target =
        '$sessionDirectoryPath${Platform.pathSeparator}'
        '${pageId}_$suffix$extension';

    try {
      await source.copy(target);
      return target;
    } on FileSystemException catch (error, stackTrace) {
      throw _mapFileSystemError(error, stackTrace, 'copy capture into session');
    }
  }

  /// Writes derived bytes (a warp result) into the session.
  Future<String> writeDerivedFile({
    required String sessionDirectoryPath,
    required String pageId,
    required List<int> bytes,
    String suffix = 'crop',
  }) async {
    // A monotonic suffix keeps successive crops of the same page from
    // colliding. The caller deletes the file it replaces — re-cropping is
    // always done from the untouched source, so an old derived file has no
    // remaining value and fifty pages re-cropped twice would otherwise be a
    // few hundred megabytes of dead weight.
    final String stamp = DateTime.now().microsecondsSinceEpoch.toRadixString(
      36,
    );
    final String target =
        '$sessionDirectoryPath${Platform.pathSeparator}'
        '${pageId}_${suffix}_$stamp.jpg';

    try {
      await File(target).writeAsBytes(bytes, flush: true);
      return target;
    } on FileSystemException catch (error, stackTrace) {
      throw _mapFileSystemError(error, stackTrace, 'write processed image');
    }
  }

  /// Deletes one file, ignoring a file that has already gone.
  Future<void> deleteFile(String? path) async {
    if (path == null) {
      return;
    }
    try {
      final File file = File(path);
      if (file.existsSync()) {
        await file.delete();
      }
    } on FileSystemException catch (error, stackTrace) {
      AppLogger.w('Could not delete $path', error, stackTrace);
    }
  }

  /// Deletes an entire session directory.
  Future<void> deleteSession(ScannerSession session) async {
    try {
      final Directory directory = Directory(session.directoryPath);
      if (directory.existsSync()) {
        await directory.delete(recursive: true);
        AppLogger.d('Scan session ${session.id} deleted');
      }
    } on FileSystemException catch (error, stackTrace) {
      AppLogger.w('Could not delete session directory', error, stackTrace);
    }
  }

  /// Removes session directories left behind by a crash or a force-quit.
  ///
  /// The temp directory is not guaranteed to be cleared by the OS on any
  /// particular schedule, and a few abandoned scans of a dozen 4 MB pages each
  /// is real storage the user never agreed to give up. Called at scanner
  /// start-up, where the cost is hidden behind the camera warming up.
  Future<void> purgeStaleSessions({
    Duration olderThan = const Duration(hours: 12),
    String? exceptSessionId,
  }) async {
    try {
      final Directory root = await _sessionsRoot();
      if (!root.existsSync()) {
        return;
      }

      final DateTime cutoff = DateTime.now().subtract(olderThan);

      await for (final FileSystemEntity entity in root.list()) {
        if (entity is! Directory) {
          continue;
        }
        final String name = entity.uri.pathSegments
            .where((String s) => s.isNotEmpty)
            .last;
        if (name == exceptSessionId) {
          continue;
        }
        if (entity.statSync().modified.isBefore(cutoff)) {
          await entity.delete(recursive: true);
          AppLogger.d('Purged stale scan session $name');
        }
      }
    } on Object catch (error, stackTrace) {
      // Housekeeping must never break the scanner.
      AppLogger.w('Stale session purge failed', error, stackTrace);
    }
  }

  Future<Directory> _sessionsRoot() async {
    final Directory temp = await getTemporaryDirectory();
    return Directory('${temp.path}${Platform.pathSeparator}$_rootFolderName');
  }

  String _extensionOf(String path) {
    final int dot = path.lastIndexOf('.');
    if (dot == -1 || dot < path.length - 6) {
      return '.jpg';
    }
    return path.substring(dot).toLowerCase();
  }

  AppException _mapFileSystemError(
    FileSystemException error,
    StackTrace stackTrace,
    String action,
  ) {
    // 28 is ENOSPC on both Android and iOS.
    if (error.osError?.errorCode == 28) {
      return const StorageFullException();
    }
    return ImageProcessingException(
      'Could not $action',
      code: error.osError?.errorCode.toString(),
      cause: error,
      stackTrace: stackTrace,
    );
  }
}

final Provider<ScannerSessionService> scannerSessionServiceProvider =
    Provider<ScannerSessionService>((Ref ref) => ScannerSessionService());
