import 'dart:io';
import 'dart:typed_data';

import 'package:drivescan/core/exceptions/app_exception.dart';
import 'package:drivescan/core/storage/local_storage_provider.dart';
import 'package:drivescan/core/storage/storage_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

/// Turns a [StoredFile] into a path on this device, for APIs that need one.
///
/// Share sheets and "Open with…" hand the OS a *file*, but a [StoredFile]'s
/// id is only a path for the local provider — on Drive it is an opaque file
/// id, and passing it to `File(...)` would fail with "no longer on this
/// device" for a document that is perfectly fine. Routing through here keeps
/// that assumption in one place:
///
///  * local files resolve to their own path, with no copy — unless they are
///    encrypted at rest, in which case the receiving app needs a plain copy;
///  * anything else is read through its [StorageProvider] and written to the
///    temp directory under its display name, which is also what the receiving
///    app shows the user.
///
/// Temp copies cannot be deleted when the share sheet closes — the receiving
/// app may read the file long after — so [purgeSharedCopies] removes them on
/// the next launch instead. That bounds how long a decrypted copy of an
/// encrypted document lives outside the vault.
class LocalFileResolver {
  LocalFileResolver({
    required this._storage,
    this._local,
    Future<Directory> Function()? tempDirectory,
  }) : _tempDirectory = tempDirectory ?? getTemporaryDirectory;

  final StorageProvider _storage;
  final LocalStorageProvider? _local;
  final Future<Directory> Function() _tempDirectory;

  static const String _sharedFolder = 'shared';

  Future<String> pathFor(StoredFile file) async {
    if (file.providerId == LocalStorageProvider.providerIdentifier) {
      final LocalStorageProvider? local = _local;
      if (local == null || !local.encryptsAtRest) {
        return file.id;
      }
      return _writeTempCopy(file, await local.read(file));
    }

    if (file.providerId != _storage.id) {
      // Only one provider is active at a time today. When a chooser exists,
      // this should look the provider up by id instead of refusing.
      throw ImageProcessingException(
        'No storage provider available for ${file.providerId}',
        code: 'provider_unavailable',
      );
    }

    return _writeTempCopy(file, await _storage.read(file));
  }

  /// Deletes every copy made for sharing. Called once at startup.
  Future<void> purgeSharedCopies() async {
    try {
      final Directory dir = Directory(
        '${(await _tempDirectory()).path}${Platform.pathSeparator}$_sharedFolder',
      );
      if (dir.existsSync()) {
        await dir.delete(recursive: true);
      }
    } on FileSystemException {
      // A file still open by another app; the next launch will retry.
    }
  }

  Future<String> _writeTempCopy(StoredFile file, Uint8List bytes) async {
    final Directory base = await _tempDirectory();
    // A per-file subdirectory keeps the user-facing name intact while
    // avoiding collisions between two documents with the same name. The
    // directory is a hash of the id rather than the sanitised id itself: a
    // local id is a full path, and sanitising then truncating it to a legal
    // filename kept only the first 120 characters — two documents whose
    // paths differ only beyond that point mapped to the same directory and
    // overwrote each other's copy.
    final Directory dir = Directory(
      '${base.path}${Platform.pathSeparator}$_sharedFolder'
      '${Platform.pathSeparator}${_hashId(file.id)}',
    );
    await dir.create(recursive: true);

    final File local = File(
      '${dir.path}${Platform.pathSeparator}${sanitiseFileName(file.name)}',
    );
    await local.writeAsBytes(bytes, flush: true);
    return local.path;
  }

  /// 64-bit FNV-1a of [id], as 16 hex characters.
  ///
  /// Not cryptographic and does not need to be: it only has to be
  /// deterministic and short enough for a directory name, with collisions
  /// vanishingly unlikely across the handful of documents shared between two
  /// launches.
  static String _hashId(String id) {
    int hash = 0xcbf29ce484222325;
    for (final int unit in id.codeUnits) {
      hash ^= unit;
      hash *= 0x100000001b3;
    }
    return hash.toUnsigned(64).toRadixString(16).padLeft(16, '0');
  }
}

final Provider<LocalFileResolver> localFileResolverProvider =
    Provider<LocalFileResolver>(
      (Ref ref) => LocalFileResolver(
        storage: ref.watch(activeStorageProvider),
        local: ref.watch(localStorageProvider),
      ),
    );
