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
///  * local files resolve to their own path, with no copy;
///  * anything else is read through its [StorageProvider] and written to the
///    temp directory under its display name, which is also what the receiving
///    app shows the user.
///
/// Temp copies are left for the OS to reclaim: the receiving app may read the
/// file long after the share sheet closes, so deleting it eagerly would break
/// the share.
class LocalFileResolver {
  LocalFileResolver({
    required this._storage,
    Future<Directory> Function()? tempDirectory,
  }) : _tempDirectory = tempDirectory ?? getTemporaryDirectory;

  final StorageProvider _storage;
  final Future<Directory> Function() _tempDirectory;

  Future<String> pathFor(StoredFile file) async {
    if (file.providerId == LocalStorageProvider.providerIdentifier) {
      return file.id;
    }

    if (file.providerId != _storage.id) {
      // Only one provider is active at a time today. When a chooser exists,
      // this should look the provider up by id instead of refusing.
      throw ImageProcessingException(
        'No storage provider available for ${file.providerId}',
        code: 'provider_unavailable',
      );
    }

    final Uint8List bytes = await _storage.read(file);
    final Directory base = await _tempDirectory();
    // A per-file subdirectory keeps the user-facing name intact while
    // avoiding collisions between two documents with the same name.
    final Directory dir = Directory(
      '${base.path}${Platform.pathSeparator}shared'
      '${Platform.pathSeparator}${sanitiseFileName(file.id)}',
    );
    await dir.create(recursive: true);

    final File local = File(
      '${dir.path}${Platform.pathSeparator}${sanitiseFileName(file.name)}',
    );
    await local.writeAsBytes(bytes, flush: true);
    return local.path;
  }
}

final Provider<LocalFileResolver> localFileResolverProvider =
    Provider<LocalFileResolver>(
      (Ref ref) => LocalFileResolver(storage: ref.watch(activeStorageProvider)),
    );
