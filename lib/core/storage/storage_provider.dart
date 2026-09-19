import 'dart:typed_data';

import 'package:freezed_annotation/freezed_annotation.dart';

part 'storage_provider.freezed.dart';
part 'storage_provider.g.dart';

/// A destination that documents can be written to and read back from.
///
/// This exists so that Phase 4 adds Google Drive by writing one new class
/// rather than editing every screen that saves a file. The alternative —
/// scattering `File(...)` and `path_provider` calls through the PDF feature —
/// is the thing that makes cloud sync a rewrite instead of an addition.
///
/// Two constraints shape the interface:
///
///  * **Identity is a [StoredFile], not a path.** A Drive object has an id and
///    no filesystem path; a local file has a path and no id. Callers hold the
///    opaque handle and never construct one themselves.
///  * **Folders are logical.** [StorageFolder] is a list of path segments, not
///    a native directory. Locally that becomes nested directories; on Drive it
///    becomes a folder-id chain. Neither leaks upward.
abstract interface class StorageProvider {
  /// Stable identifier, e.g. `local` or `google_drive`. Persisted alongside a
  /// document so it can be reopened from the right place.
  String get id;

  /// Shown in the UI when the user picks a destination.
  String get displayName;

  /// Whether this provider can be used right now.
  ///
  /// Always true for local storage; for Drive it means "signed in with the
  /// right scopes granted".
  Future<bool> isAvailable();

  /// Writes [bytes] and returns a handle to the stored result.
  ///
  /// Implementations must not overwrite silently — see
  /// [StorageWriteMode].
  Future<StoredFile> write({
    required String fileName,
    required Uint8List bytes,
    StorageFolder folder = StorageFolder.root,
    StorageWriteMode mode = StorageWriteMode.uniqueName,
  });

  Future<Uint8List> read(StoredFile file);

  /// Lists files directly inside [folder], newest first.
  Future<List<StoredFile>> list({StorageFolder folder = StorageFolder.root});

  Future<StoredFile> rename(StoredFile file, String newName);

  Future<StoredFile> move(StoredFile file, StorageFolder destination);

  Future<void> delete(StoredFile file);

  /// Free and total bytes, when the provider can report them.
  ///
  /// Nullable because not every backend exposes a quota.
  Future<StorageQuota?> quota();
}

/// What to do when the target name already exists.
enum StorageWriteMode {
  /// Append ` (2)`, ` (3)`… — the default, because a scan silently replacing
  /// last week's scan of the same name is unrecoverable.
  uniqueName,

  /// Replace deliberately, e.g. re-saving after editing a document.
  overwrite,
}

/// A logical folder, as path segments.
///
/// `StorageFolder(['2026', 'July'])` is `2026/July` locally and a two-level
/// folder chain on Drive.
@freezed
abstract class StorageFolder with _$StorageFolder {
  /// The conventional destination for a scan made on [date].
  ///
  /// Year/month rather than a flat list because a scanner accumulates
  /// hundreds of files and a single directory becomes unusable — and because
  /// "when did I scan it" is how people actually remember documents.
  factory StorageFolder.forDate(DateTime date) => StorageFolder(<String>[
    date.year.toString(),
    _monthNames[date.month - 1],
  ]);
  const factory StorageFolder(List<String> segments) = _StorageFolder;

  const StorageFolder._();

  factory StorageFolder.fromJson(Map<String, dynamic> json) =>
      _$StorageFolderFromJson(json);

  static const StorageFolder root = StorageFolder(<String>[]);

  static const List<String> _monthNames = <String>[
    'January',
    'February',
    'March',
    'April',
    'May',
    'June',
    'July',
    'August',
    'September',
    'October',
    'November',
    'December',
  ];

  bool get isRoot => segments.isEmpty;

  String get displayPath =>
      segments.isEmpty ? 'DriveScan' : segments.join(' / ');

  StorageFolder child(String segment) =>
      StorageFolder(<String>[...segments, segment]);
}

/// A handle to something already stored.
@freezed
abstract class StoredFile with _$StoredFile {
  const factory StoredFile({
    /// Provider-scoped identifier. A filesystem path locally, a file id on
    /// Drive. Opaque to callers.
    required String id,

    required String name,
    required int sizeBytes,
    required DateTime modifiedAt,

    /// Which [StorageProvider.id] this belongs to.
    required String providerId,

    @Default(StorageFolder.root) StorageFolder folder,

    /// MIME type, when known.
    String? mimeType,
  }) = _StoredFile;

  const StoredFile._();

  factory StoredFile.fromJson(Map<String, dynamic> json) =>
      _$StoredFileFromJson(json);

  /// Name without its extension, for pre-filling a rename field.
  String get baseName {
    final int dot = name.lastIndexOf('.');
    return dot <= 0 ? name : name.substring(0, dot);
  }

  String get extension {
    final int dot = name.lastIndexOf('.');
    return dot <= 0 ? '' : name.substring(dot);
  }
}

@freezed
abstract class StorageQuota with _$StorageQuota {
  const factory StorageQuota({
    required int usedBytes,
    required int totalBytes,
  }) = _StorageQuota;

  const StorageQuota._();

  factory StorageQuota.fromJson(Map<String, dynamic> json) =>
      _$StorageQuotaFromJson(json);

  int get freeBytes => (totalBytes - usedBytes).clamp(0, totalBytes);

  double get usedFraction => totalBytes == 0 ? 0 : usedBytes / totalBytes;
}
