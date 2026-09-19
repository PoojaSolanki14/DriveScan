import 'dart:io';
import 'dart:typed_data';

import 'package:drivescan/core/exceptions/app_exception.dart';
import 'package:drivescan/core/storage/storage_provider.dart';
import 'package:drivescan/core/utils/app_logger.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

/// Documents stored on the device, under `<app documents>/DriveScan/…`.
///
/// **On where this actually writes.** The spec asks for the user-visible
/// `Documents/DriveScan/2026/July/`. Since Android 10's scoped storage, an app
/// cannot freely write to shared Documents — it needs MediaStore or a SAF
/// directory the user picks, and on Android 11+ `MANAGE_EXTERNAL_STORAGE`
/// requires a Play Store policy exemption that a scanner app will not get.
///
/// So files go to the app's private documents directory, which needs no
/// permission and is backed up. The `DriveScan/YYYY/Month/` hierarchy inside
/// it is exactly as specified, and Share / Open-with / (Phase 4) Drive upload
/// are how a document leaves the app. A "Save to Downloads" action via
/// MediaStore would be a reasonable later addition; it is a different
/// capability, not a fix.
class LocalStorageProvider implements StorageProvider {
  LocalStorageProvider({this._overrideRoot});

  /// Injected by tests so they do not touch the real documents directory.
  final Directory? _overrideRoot;

  static const String providerIdentifier = 'local';
  static const String _rootFolderName = 'DriveScan';

  /// Suffix of the in-flight file an atomic [write] renames into place.
  /// [list] skips anything carrying it, so a write interrupted by a crash
  /// never surfaces as a phantom document.
  static const String _tempSuffix = '.drivescan-tmp';

  Directory? _cachedRoot;

  @override
  String get id => providerIdentifier;

  @override
  String get displayName => 'This device';

  @override
  Future<bool> isAvailable() async => true;

  @override
  Future<StoredFile> write({
    required String fileName,
    required Uint8List bytes,
    StorageFolder folder = StorageFolder.root,
    StorageWriteMode mode = StorageWriteMode.uniqueName,
  }) async {
    final Directory directory = await _directoryFor(folder);
    final String safeName = sanitiseFileName(fileName);

    final File target = mode == StorageWriteMode.overwrite
        ? File('${directory.path}${Platform.pathSeparator}$safeName')
        : File(_uniquePath(directory, safeName));

    // Atomic replace: write the bytes to a sibling temp file, flush, then
    // rename it over the target. Writing straight into the target truncates
    // it first, so a crash, a full disk or the OS killing the app mid-write
    // would leave the user's existing document half-written — and in
    // overwrite mode (re-saving after a page edit) that is the only copy.
    // A rename within one directory is atomic on every filesystem this app
    // runs on, so readers see either the old file or the new one, never a
    // torn mix. The temp file lives in the *same* directory because a rename
    // across filesystems is a copy, which would reintroduce the problem.
    final File temp = File(
      '${directory.path}${Platform.pathSeparator}'
      '.$safeName.${DateTime.now().microsecondsSinceEpoch}$_tempSuffix',
    );

    try {
      await temp.writeAsBytes(bytes, flush: true);
      await temp.rename(target.path);
    } on FileSystemException catch (error, stackTrace) {
      // Best effort: never leave a stray partial file behind. If the rename
      // failed, the original target is still intact.
      try {
        if (temp.existsSync()) {
          await temp.delete();
        }
      } on FileSystemException {
        // Nothing more to do; list() ignores temp files anyway.
      }
      throw _mapError(error, stackTrace, 'save the document');
    }

    // Size only: the path carries the document's title, and logs leave the
    // device in bug reports.
    AppLogger.i('Saved a document (${bytes.length} bytes)');
    return _toStoredFile(target, folder);
  }

  @override
  Future<Uint8List> read(StoredFile file) async {
    try {
      return await File(file.id).readAsBytes();
    } on FileSystemException catch (error, stackTrace) {
      throw _mapError(error, stackTrace, 'open the document');
    }
  }

  @override
  Future<List<StoredFile>> list({
    StorageFolder folder = StorageFolder.root,
  }) async {
    final Directory directory = await _directoryFor(folder, create: false);
    if (!directory.existsSync()) {
      return const <StoredFile>[];
    }

    final List<StoredFile> files = <StoredFile>[];
    await for (final FileSystemEntity entity in directory.list()) {
      if (entity is File && !entity.path.endsWith(_tempSuffix)) {
        files.add(_toStoredFile(entity, folder));
      }
    }

    files.sort(
      (StoredFile a, StoredFile b) => b.modifiedAt.compareTo(a.modifiedAt),
    );
    return files;
  }

  @override
  Future<StoredFile> rename(StoredFile file, String newName) async {
    final File source = File(file.id);
    final String safeName = sanitiseFileName(newName);
    final Directory parent = source.parent;
    final String target = _uniquePath(parent, safeName);

    try {
      final File renamed = await source.rename(target);
      return _toStoredFile(renamed, file.folder);
    } on FileSystemException catch (error, stackTrace) {
      throw _mapError(error, stackTrace, 'rename the document');
    }
  }

  @override
  Future<StoredFile> move(StoredFile file, StorageFolder destination) async {
    final Directory directory = await _directoryFor(destination);
    final String target = _uniquePath(directory, file.name);

    try {
      final File moved = await File(file.id).rename(target);
      return _toStoredFile(moved, destination);
    } on FileSystemException catch (error, stackTrace) {
      // rename() fails across filesystems; copy-then-delete always works.
      try {
        final File copied = await File(file.id).copy(target);
        await File(file.id).delete();
        return _toStoredFile(copied, destination);
      } on FileSystemException {
        throw _mapError(error, stackTrace, 'move the document');
      }
    }
  }

  @override
  Future<void> delete(StoredFile file) async {
    try {
      final File target = File(file.id);
      if (target.existsSync()) {
        await target.delete();
      }
    } on FileSystemException catch (error, stackTrace) {
      throw _mapError(error, stackTrace, 'delete the document');
    }
  }

  @override
  Future<StorageQuota?> quota() async {
    // Dart has no cross-platform free-space call, and the value that matters
    // to a user is device-wide free space rather than anything this provider
    // owns. Reporting the app's own footprint would be misleading, so this
    // returns null until a platform channel exists to answer it properly.
    return null;
  }

  /// Every document under the DriveScan root, across all year/month
  /// folders, newest first.
  ///
  /// [list] answers "what is in this folder"; the document library needs
  /// "what have I scanned", which is this.
  Future<List<StoredFile>> listAll() async {
    final Directory root = await _root();
    if (!root.existsSync()) {
      return const <StoredFile>[];
    }
    final List<StoredFile> files = <StoredFile>[];
    await for (final FileSystemEntity entity in root.list(recursive: true)) {
      if (entity is! File || entity.path.endsWith(_tempSuffix)) {
        continue;
      }
      final List<String> relative = entity.parent.path
          .substring(root.path.length)
          .split(Platform.pathSeparator)
          .where((String s) => s.isNotEmpty)
          .toList();
      try {
        files.add(_toStoredFile(entity, StorageFolder(relative)));
      } on FileSystemException {
        // Deleted mid-walk; it simply is not listed.
      }
    }
    files.sort(
      (StoredFile a, StoredFile b) => b.modifiedAt.compareTo(a.modifiedAt),
    );
    return files;
  }

  Future<Directory> _root() async {
    final Directory? override = _overrideRoot;
    if (override != null) {
      return _cachedRoot ??= Directory(
        '${override.path}${Platform.pathSeparator}$_rootFolderName',
      );
    }
    final Directory documents = await getApplicationDocumentsDirectory();
    return _cachedRoot ??= Directory(
      '${documents.path}${Platform.pathSeparator}$_rootFolderName',
    );
  }

  Future<Directory> _directoryFor(
    StorageFolder folder, {
    bool create = true,
  }) async {
    final Directory root = await _root();
    final Directory directory = folder.isRoot
        ? root
        : Directory(
            <String>[
              root.path,
              ...folder.segments.map(sanitiseFileName),
            ].join(Platform.pathSeparator),
          );

    if (create && !directory.existsSync()) {
      try {
        await directory.create(recursive: true);
      } on FileSystemException catch (error, stackTrace) {
        throw _mapError(error, stackTrace, 'create the destination folder');
      }
    }
    return directory;
  }

  StoredFile _toStoredFile(File file, StorageFolder folder) {
    final FileStat stat = file.statSync();
    return StoredFile(
      id: file.path,
      name: file.uri.pathSegments.last,
      sizeBytes: stat.size,
      modifiedAt: stat.modified,
      providerId: providerIdentifier,
      folder: folder,
      mimeType: file.path.toLowerCase().endsWith('.pdf')
          ? 'application/pdf'
          : null,
    );
  }

  /// Returns a path that does not collide, appending ` (2)`, ` (3)`, …
  String _uniquePath(Directory directory, String fileName) {
    String candidate = '${directory.path}${Platform.pathSeparator}$fileName';
    if (!File(candidate).existsSync()) {
      return candidate;
    }

    final int dot = fileName.lastIndexOf('.');
    final String stem = dot <= 0 ? fileName : fileName.substring(0, dot);
    final String extension = dot <= 0 ? '' : fileName.substring(dot);

    // Bounded so a pathological directory cannot spin here forever.
    for (int suffix = 2; suffix < 1000; suffix++) {
      candidate =
          '${directory.path}${Platform.pathSeparator}$stem ($suffix)$extension';
      if (!File(candidate).existsSync()) {
        return candidate;
      }
    }

    // Astronomically unlikely; a timestamp is still better than throwing.
    return '${directory.path}${Platform.pathSeparator}$stem '
        '(${DateTime.now().millisecondsSinceEpoch})$extension';
  }

  AppException _mapError(
    FileSystemException error,
    StackTrace stackTrace,
    String action,
  ) {
    final int? code = error.osError?.errorCode;
    // 28 is ENOSPC on Android and iOS; 112 is ERROR_DISK_FULL on Windows.
    if (code == 28 || code == 112) {
      return const StorageFullException();
    }
    // 13 EACCES / 1 EPERM.
    if (code == 13 || code == 1) {
      return PermissionDeniedException(
        'Could not $action: permission denied',
        cause: error,
        stackTrace: stackTrace,
      );
    }
    return ImageProcessingException(
      'Could not $action',
      code: code?.toString(),
      cause: error,
      stackTrace: stackTrace,
    );
  }
}

/// Strips characters that are illegal in a filename on any supported platform.
///
/// Applied at the storage boundary rather than in the rename dialog, because
/// names also arrive from auto-suggestion and from merge/split, and a single
/// chokepoint is the only way to be sure none of them can emit `../`.
String sanitiseFileName(String input) {
  final String collapsed = input
      // Windows-reserved plus path separators. `..` is handled by removing the
      // separators, which is what makes traversal impossible.
      .replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1F]'), '')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  // Trailing dots and spaces are silently dropped by Windows, which turns
  // "Report." into "Report" and breaks any stored reference to it.
  final String trimmed = collapsed.replaceAll(RegExp(r'[. ]+$'), '');

  if (trimmed.isEmpty) {
    return 'Document';
  }

  // The stem and the extension are limited separately. Truncating the whole
  // name to 120 characters, as this used to, cut a long title's `.pdf` off —
  // the file then had no extension, was not recognised as a PDF by the
  // listing's MIME check, and opened as "unknown file" in other apps.
  //
  // Only a short alphanumeric tail counts as an extension, so a name like
  // "Report v1.2 final notes" is not split at "v1".
  final int dot = trimmed.lastIndexOf('.');
  if (dot > 0) {
    final String extension = trimmed.substring(dot);
    final String stem = trimmed
        .substring(0, dot)
        .replaceAll(RegExp(r'[. ]+$'), '');
    if (stem.isNotEmpty && _extensionPattern.hasMatch(extension)) {
      return '${_truncateStem(stem)}$extension';
    }
  }
  return _truncateStem(trimmed);
}

final RegExp _extensionPattern = RegExp(r'^\.[A-Za-z0-9]{1,10}$');

/// 120 leaves room for a " (12)" suffix and the extension inside the 255-byte
/// limit that every common filesystem shares.
const int _maxStemLength = 120;

String _truncateStem(String stem) {
  if (stem.length <= _maxStemLength) {
    return stem;
  }
  int end = _maxStemLength;
  // Never split a surrogate pair: half an emoji is an invalid filename on
  // some filesystems and an unreadable one on the rest.
  final int last = stem.codeUnitAt(end - 1);
  if (last >= 0xD800 && last <= 0xDBFF) {
    end -= 1;
  }
  // Truncation can expose a trailing space or dot, which Windows would drop.
  return stem.substring(0, end).replaceAll(RegExp(r'[. ]+$'), '');
}

final Provider<LocalStorageProvider> localStorageProvider =
    Provider<LocalStorageProvider>((Ref ref) => LocalStorageProvider());

/// The destination documents are written to.
///
/// Phase 4 overrides this (or introduces a chooser) to return a Drive-backed
/// provider; nothing that depends on it needs to change.
final Provider<StorageProvider> activeStorageProvider =
    Provider<StorageProvider>((Ref ref) => ref.watch(localStorageProvider));
