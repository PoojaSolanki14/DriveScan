import 'dart:async';
import 'dart:typed_data';

import 'package:drivescan/core/errors/failure.dart';
import 'package:drivescan/core/exceptions/app_exception.dart';
import 'package:drivescan/core/services/connectivity_service.dart';
import 'package:drivescan/core/storage/drive_storage_provider.dart';
import 'package:drivescan/core/storage/local_storage_provider.dart';
import 'package:drivescan/core/storage/storage_provider.dart';
import 'package:drivescan/core/utils/app_logger.dart';
import 'package:drivescan/features/auth/presentation/providers/auth_providers.dart';
import 'package:drivescan/features/pdf/domain/entities/pdf_document_model.dart';
import 'package:drivescan/features/pdf/services/local_file_resolver.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Every PDF saved on this device, newest first.
///
/// autoDispose so reopening the library always re-reads the disk: documents
/// are created from the scanner flow, which knows nothing about this list.
final FutureProvider<List<StoredFile>> documentsProvider =
    FutureProvider.autoDispose<List<StoredFile>>((Ref ref) async {
      await ref.watch(vaultMaintenanceProvider.future);
      final List<StoredFile> all = await ref
          .watch(localStorageProvider)
          .listAll();
      return all
          .where((StoredFile f) => f.mimeType == 'application/pdf')
          .toList(growable: false);
    });

/// A folder in the library and the documents directly inside it.
class DocumentFolder {
  const DocumentFolder({required this.folder, required this.files});

  final StorageFolder folder;

  /// Newest first, as [documentsProvider] orders them.
  final List<StoredFile> files;

  /// Folders from before user folders existed are year/month pairs; they
  /// read as "2026 / September".
  String get name => folder.segments.join(' / ');
}

/// The library split the way the Documents tab shows it — and the way Google
/// Drive shows it, since uploads keep each document's folder.
class DocumentLibrary {
  const DocumentLibrary({
    required this.all,
    required this.folders,
    required this.unfiled,
  });

  final List<StoredFile> all;

  /// Alphabetical, including folders that are still empty.
  final List<DocumentFolder> folders;

  /// Documents saved at the top level, outside any folder.
  final List<StoredFile> unfiled;
}

final FutureProvider<DocumentLibrary> documentLibraryProvider =
    FutureProvider.autoDispose<DocumentLibrary>((Ref ref) async {
      final List<StoredFile> all = await ref.watch(documentsProvider.future);
      final List<StorageFolder> empty = await ref
          .watch(localStorageProvider)
          .listEmptyFolders();

      final Map<String, DocumentFolder> byPath = <String, DocumentFolder>{};
      final List<StoredFile> unfiled = <StoredFile>[];
      for (final StoredFile file in all) {
        if (file.folder.isRoot) {
          unfiled.add(file);
          continue;
        }
        final String key = file.folder.segments.join('/');
        final DocumentFolder? existing = byPath[key];
        byPath[key] = DocumentFolder(
          folder: file.folder,
          files: <StoredFile>[...?existing?.files, file],
        );
      }
      for (final StorageFolder folder in empty) {
        byPath.putIfAbsent(
          folder.segments.join('/'),
          () => DocumentFolder(folder: folder, files: const <StoredFile>[]),
        );
      }

      final List<DocumentFolder> folders = byPath.values.toList()
        ..sort(
          (DocumentFolder a, DocumentFolder b) =>
              a.name.toLowerCase().compareTo(b.name.toLowerCase()),
        );
      return DocumentLibrary(all: all, folders: folders, unfiled: unfiled);
    });

/// One-time housekeeping for encryption at rest, run before the library is
/// first shown: removes decrypted copies left over from earlier shares, and
/// encrypts documents saved by versions that predate encryption.
///
/// Not autoDispose, so it runs once per process. Never throws — a failure
/// here must not hide the library.
final FutureProvider<void> vaultMaintenanceProvider = FutureProvider<void>((
  Ref ref,
) async {
  try {
    await ref.read(localFileResolverProvider).purgeSharedCopies();
    await ref.read(localStorageProvider).encryptLegacyFiles();
  } on Object catch (error, stackTrace) {
    AppLogger.w('Vault maintenance failed', error, stackTrace);
  }
});

/// Wraps a file from the library in the model the PDF screens expect.
///
/// Page count and timestamps come from the file itself; the viewer reads the
/// real page count when it opens, so 0 here only means "not yet known".
PdfDocumentModel documentFromStoredFile(StoredFile file) => PdfDocumentModel(
  id: file.id,
  file: file,
  metadata: PdfMetadata(
    title: file.baseName,
    createdAt: file.modifiedAt,
    modifiedAt: file.modifiedAt,
    pageCount: 0,
    fileSizeBytes: file.sizeBytes,
  ),
);

final Provider<DriveStorageProvider> driveStorageProvider =
    Provider<DriveStorageProvider>(
      (Ref ref) =>
          DriveStorageProvider(tokens: ref.watch(googleAuthDataSourceProvider)),
    );

/// Whether the user has granted Drive access to this app.
///
/// Rebuilt on sign-in/sign-out, since the grant belongs to the account.
class DriveConnectionController extends AsyncNotifier<bool> {
  @override
  Future<bool> build() {
    ref.watch(currentUserProvider);
    return ref.read(driveStorageProvider).isAvailable();
  }

  /// Shows Google's consent sheet. Call only from a button handler.
  ///
  /// Returns the failure to show, or `null` on success or cancellation.
  Future<Failure?> connect() async {
    state = const AsyncLoading<bool>();
    try {
      final bool granted = await ref.read(driveStorageProvider).connect();
      state = AsyncData<bool>(granted);
      return null;
    } on Object catch (error, stackTrace) {
      state = const AsyncData<bool>(false);
      final Failure failure = mapExceptionToFailure(error);
      if (failure is! CancelledFailure) {
        AppLogger.w('Drive connect failed', error, stackTrace);
        return failure;
      }
      return null;
    }
  }
}

final AsyncNotifierProvider<DriveConnectionController, bool>
driveConnectionProvider =
    AsyncNotifierProvider<DriveConnectionController, bool>(
      DriveConnectionController.new,
    );

/// Per-document upload progress, keyed by the local [StoredFile.id].
enum DriveUploadStatus { uploading, done }

/// Copies local documents to Google Drive.
///
/// The device stays the primary copy: scanning works offline, and Drive is
/// where a finished document goes, not somewhere the app depends on to open
/// it. Uploads overwrite by name within the same year/month folder, so
/// saving the same document twice updates it (keeping Drive's version
/// history) rather than piling up " (2)" copies.
class DriveUploadController extends Notifier<Map<String, DriveUploadStatus>> {
  @override
  Map<String, DriveUploadStatus> build() => const <String, DriveUploadStatus>{};

  /// Returns the failure to show, or `null` on success or cancellation.
  Future<Failure?> upload(StoredFile file) async {
    if (state[file.id] == DriveUploadStatus.uploading) {
      return null;
    }
    _set(file.id, DriveUploadStatus.uploading);
    try {
      if (!await ref.read(connectivityServiceProvider).hasConnection()) {
        throw const NetworkException('No connection for Drive upload');
      }

      final DriveStorageProvider drive = ref.read(driveStorageProvider);
      // Asking here, at the moment of the first upload, is what makes the
      // consent sheet make sense to the user.
      if (!await drive.isAvailable()) {
        final Failure? failure = await ref
            .read(driveConnectionProvider.notifier)
            .connect();
        if (failure != null) {
          _clear(file.id);
          return failure;
        }
        if (ref.read(driveConnectionProvider).value != true) {
          _clear(file.id);
          return null;
        }
      }

      final Uint8List bytes = await ref.read(localStorageProvider).read(file);
      await drive.write(
        fileName: file.name,
        bytes: bytes,
        folder: file.folder,
        mode: StorageWriteMode.overwrite,
      );
      _set(file.id, DriveUploadStatus.done);
      return null;
    } on Object catch (error, stackTrace) {
      _clear(file.id);
      final Failure failure = mapExceptionToFailure(error);
      if (failure is CancelledFailure) {
        return null;
      }
      AppLogger.e('Drive upload failed', error, stackTrace);
      return failure;
    }
  }

  void _set(String id, DriveUploadStatus status) {
    state = <String, DriveUploadStatus>{...state, id: status};
  }

  void _clear(String id) {
    state = <String, DriveUploadStatus>{...state}..remove(id);
  }
}

final NotifierProvider<DriveUploadController, Map<String, DriveUploadStatus>>
driveUploadProvider =
    NotifierProvider<DriveUploadController, Map<String, DriveUploadStatus>>(
      DriveUploadController.new,
    );
