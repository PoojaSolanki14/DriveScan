import 'dart:async';
import 'dart:typed_data';

import 'package:drivescan/core/exceptions/app_exception.dart';
import 'package:drivescan/core/storage/storage_provider.dart';
import 'package:drivescan/core/utils/app_logger.dart';
import 'package:googleapis/drive/v3.dart' as drive;
import 'package:http/http.dart' as http;

/// Supplies OAuth access tokens for the Drive scope.
///
/// Lives in core, implemented by the auth feature, so storage never imports
/// `google_sign_in` and tests can hand in a fake without a platform channel.
abstract interface class DriveAccessTokenSource {
  /// Returns a token for [DriveStorageProvider.scopes], or `null` when the
  /// user has not granted it and [interactive] is false.
  ///
  /// With [interactive] true this may show Google's consent sheet, so it must
  /// only be reached from a user gesture.
  Future<String?> accessToken({required bool interactive});

  /// Drops a token the API rejected, so the next [accessToken] fetches a
  /// fresh one instead of replaying the dead one from the platform cache.
  Future<void> invalidate(String token);
}

/// Stores documents in the user's Google Drive, under a `DriveScan` folder.
///
/// Uses the `drive.file` scope only: the app can see and change the files it
/// created and nothing else in the user's Drive. That is the difference
/// between a non-sensitive scope and a restricted one that needs a paid
/// security assessment — and it is simply the right amount of access for a
/// scanner.
class DriveStorageProvider implements StorageProvider {
  DriveStorageProvider({required this._tokens, http.Client? httpClient})
    : _inner = httpClient ?? http.Client();

  static const String providerId = 'google_drive';
  static const List<String> scopes = <String>[
    'https://www.googleapis.com/auth/drive.file',
  ];

  static const String _folderMime = 'application/vnd.google-apps.folder';
  static const String _rootFolderName = 'DriveScan';

  /// Marks folders this app created, so a user's own folder that happens to
  /// be called "DriveScan" is never written into. `drive.file` would hide it
  /// anyway; the property makes the intent explicit and survives renames.
  static const String _appPropertyKey = 'drivescan';

  static const String _fileFields =
      'id,name,size,modifiedTime,mimeType,parents';

  final DriveAccessTokenSource _tokens;
  final http.Client _inner;

  /// Folder path → Drive id. Folders are looked up far more often than they
  /// change, and every lookup is a network round trip.
  final Map<String, String> _folderIds = <String, String>{};

  /// Set by [connect]. Every other call is non-interactive: a background
  /// refresh must never pop a consent sheet.
  bool _interactive = false;

  @override
  String get id => providerId;

  @override
  String get displayName => 'Google Drive';

  /// Asks for the Drive scope, showing Google's consent sheet if needed.
  ///
  /// Call from a button handler. Returns whether access was granted.
  Future<bool> connect() async {
    _interactive = true;
    try {
      return await _tokens.accessToken(interactive: true) != null;
    } finally {
      _interactive = false;
    }
  }

  @override
  Future<bool> isAvailable() async {
    try {
      return await _tokens.accessToken(interactive: false) != null;
    } on Object catch (error, stackTrace) {
      AppLogger.w('Drive availability check failed', error, stackTrace);
      return false;
    }
  }

  @override
  Future<StoredFile> write({
    required String fileName,
    required Uint8List bytes,
    StorageFolder folder = StorageFolder.root,
    StorageWriteMode mode = StorageWriteMode.uniqueName,
  }) {
    return _guard('upload', () async {
      final drive.DriveApi api = _api();
      final String parentId = await _ensureFolder(api, folder);
      final drive.Media media = drive.Media(
        Stream<List<int>>.value(bytes),
        bytes.length,
        contentType: _mimeFor(fileName),
      );

      final drive.File? existing = await _findChild(api, parentId, fileName);
      drive.File result;
      if (existing != null && mode == StorageWriteMode.overwrite) {
        // Updating in place keeps the file id, so links and Drive's own
        // version history survive a re-save.
        result = await api.files.update(
          drive.File(),
          existing.id!,
          uploadMedia: media,
          $fields: _fileFields,
        );
      } else {
        final String name = existing == null
            ? fileName
            : await _uniqueName(api, parentId, fileName);
        result = await api.files.create(
          drive.File(
            name: name,
            parents: <String>[parentId],
            mimeType: _mimeFor(name),
          ),
          uploadMedia: media,
          $fields: _fileFields,
        );
      }
      return _toStoredFile(result, folder);
    });
  }

  @override
  Future<Uint8List> read(StoredFile file) {
    return _guard('download', () async {
      final Object response = await _api().files.get(
        file.id,
        downloadOptions: drive.DownloadOptions.fullMedia,
      );
      final drive.Media media = response as drive.Media;
      final BytesBuilder builder = BytesBuilder(copy: false);
      await media.stream.forEach(builder.add);
      return builder.takeBytes();
    });
  }

  @override
  Future<List<StoredFile>> list({StorageFolder folder = StorageFolder.root}) {
    return _guard('list', () async {
      final drive.DriveApi api = _api();
      final String parentId = await _ensureFolder(api, folder);
      final List<StoredFile> files = <StoredFile>[];
      String? pageToken;
      do {
        final drive.FileList page = await api.files.list(
          q:
              "'${_escape(parentId)}' in parents and trashed = false "
              "and mimeType != '$_folderMime'",
          orderBy: 'modifiedTime desc',
          pageSize: 100,
          pageToken: pageToken,
          spaces: 'drive',
          $fields: 'nextPageToken,files($_fileFields)',
        );
        files.addAll(
          (page.files ?? const <drive.File>[]).map(
            (drive.File f) => _toStoredFile(f, folder),
          ),
        );
        pageToken = page.nextPageToken;
      } while (pageToken != null);
      return files;
    });
  }

  @override
  Future<StoredFile> rename(StoredFile file, String newName) {
    return _guard('rename', () async {
      final drive.File result = await _api().files.update(
        drive.File(name: newName),
        file.id,
        $fields: _fileFields,
      );
      return _toStoredFile(result, file.folder);
    });
  }

  @override
  Future<StoredFile> move(StoredFile file, StorageFolder destination) {
    return _guard('move', () async {
      final drive.DriveApi api = _api();
      final String from = await _ensureFolder(api, file.folder);
      final String to = await _ensureFolder(api, destination);
      final drive.File result = await api.files.update(
        drive.File(),
        file.id,
        addParents: to,
        removeParents: from,
        $fields: _fileFields,
      );
      return _toStoredFile(result, destination);
    });
  }

  /// Mirrors a local folder move for a document that was uploaded earlier.
  ///
  /// The app only knows a local file's path, not its Drive id, so the copy is
  /// found by name in the folder it was uploaded to. Best effort by design:
  /// never prompts, never creates the source folder, and returns false when
  /// Drive is not connected or the document was never uploaded. [newName]
  /// covers the local move having appended " (2)" to avoid a collision.
  Future<bool> moveByName({
    required String name,
    required StorageFolder from,
    required StorageFolder to,
    String? newName,
  }) async {
    if (!await isAvailable()) {
      return false;
    }
    return _guard('move', () async {
      final drive.DriveApi api = _api();
      final String? fromId = await _findFolder(api, from);
      if (fromId == null) {
        return false;
      }
      final drive.File? file = await _findChild(api, fromId, name);
      if (file == null) {
        return false;
      }
      final String toId = await _ensureFolder(api, to);
      await api.files.update(
        drive.File(name: newName != null && newName != name ? newName : null),
        file.id!,
        addParents: toId,
        removeParents: fromId,
        $fields: 'id',
      );
      return true;
    });
  }

  @override
  Future<void> delete(StoredFile file) {
    // Trash rather than hard-delete: Drive keeps it for 30 days, which is the
    // undo a destructive button on a phone ought to have.
    return _guard('delete', () async {
      await _api().files.update(drive.File(trashed: true), file.id);
    });
  }

  @override
  Future<StorageQuota?> quota() {
    return _guard('quota', () async {
      final drive.About about = await _api().about.get($fields: 'storageQuota');
      final drive.AboutStorageQuota? q = about.storageQuota;
      final int? limit = int.tryParse(q?.limit ?? '');
      final int? used = int.tryParse(q?.usage ?? '');
      // No limit means an unlimited (e.g. Workspace pooled) account; there is
      // no honest fraction to show.
      if (limit == null || used == null) {
        return null;
      }
      return StorageQuota(usedBytes: used, totalBytes: limit);
    });
  }

  // ---------------------------------------------------------------------------
  // Internals
  // ---------------------------------------------------------------------------

  drive.DriveApi _api() => drive.DriveApi(
    _AuthenticatedClient(_inner, _tokens, interactive: () => _interactive),
  );

  Future<String> _ensureFolder(drive.DriveApi api, StorageFolder folder) async {
    final List<String> path = <String>[_rootFolderName, ...folder.segments];
    String? parentId;
    await _dropCacheIfTrashed(api, path);

    for (int depth = 1; depth <= path.length; depth++) {
      final String key = path.take(depth).join('/');
      final String? cached = _folderIds[key];
      if (cached != null) {
        parentId = cached;
        continue;
      }
      final String name = path[depth - 1];
      final String parentClause = parentId == null
          ? "'root' in parents"
          : "'${_escape(parentId)}' in parents";
      final drive.FileList found = await api.files.list(
        q:
            "$parentClause and name = '${_escape(name)}' "
            "and mimeType = '$_folderMime' and trashed = false "
            "and appProperties has { key='$_appPropertyKey' and value='1' }",
        spaces: 'drive',
        pageSize: 1,
        $fields: 'files(id)',
      );
      final String? existingId = found.files?.firstOrNull?.id;
      final String id =
          existingId ??
          (await api.files.create(
            drive.File(
              name: name,
              mimeType: _folderMime,
              parents: <String>[?parentId],
              appProperties: <String, String>{_appPropertyKey: '1'},
            ),
            $fields: 'id',
          )).id!;
      _folderIds[key] = id;
      parentId = id;
    }
    return parentId!;
  }

  /// Confirms the deepest cached folder on [path] still exists and is not in
  /// the trash; if it is gone, forgets every cached id.
  ///
  /// The cache has no other invalidation, and Drive happily accepts a new
  /// file whose parent is trashed — the upload "succeeds" and the user never
  /// sees it. One `files.get` per operation is the price of noticing that
  /// the user tidied up their Drive. A folder inside a trashed folder reports
  /// `trashed: true` itself, so checking the deepest cached ancestor covers
  /// the whole chain.
  Future<void> _dropCacheIfTrashed(
    drive.DriveApi api,
    List<String> path,
  ) async {
    String? deepest;
    for (int depth = path.length; depth >= 1; depth--) {
      deepest = _folderIds[path.take(depth).join('/')];
      if (deepest != null) {
        break;
      }
    }
    if (deepest == null) {
      return;
    }
    bool live;
    try {
      final drive.File file =
          await api.files.get(deepest, $fields: 'id,trashed') as drive.File;
      live = file.trashed != true;
    } on drive.DetailedApiRequestError catch (error) {
      if (error.status != 404) {
        rethrow;
      }
      live = false;
    }
    if (!live) {
      AppLogger.i('Drive folder was removed by the user; re-creating it');
      _folderIds.clear();
    }
  }

  /// Like [_ensureFolder], but never creates anything: null when any folder
  /// on the path does not exist.
  Future<String?> _findFolder(drive.DriveApi api, StorageFolder folder) async {
    final List<String> path = <String>[_rootFolderName, ...folder.segments];
    String? parentId;
    for (int depth = 1; depth <= path.length; depth++) {
      final String key = path.take(depth).join('/');
      final String? cached = _folderIds[key];
      if (cached != null) {
        parentId = cached;
        continue;
      }
      final String parentClause = parentId == null
          ? "'root' in parents"
          : "'${_escape(parentId)}' in parents";
      final drive.FileList found = await api.files.list(
        q:
            "$parentClause and name = '${_escape(path[depth - 1])}' "
            "and mimeType = '$_folderMime' and trashed = false "
            "and appProperties has { key='$_appPropertyKey' and value='1' }",
        spaces: 'drive',
        pageSize: 1,
        $fields: 'files(id)',
      );
      final String? id = found.files?.firstOrNull?.id;
      if (id == null) {
        return null;
      }
      _folderIds[key] = id;
      parentId = id;
    }
    return parentId;
  }

  Future<drive.File?> _findChild(
    drive.DriveApi api,
    String parentId,
    String name,
  ) async {
    final drive.FileList found = await api.files.list(
      q:
          "'${_escape(parentId)}' in parents and name = '${_escape(name)}' "
          'and trashed = false',
      spaces: 'drive',
      pageSize: 1,
      $fields: 'files($_fileFields)',
    );
    return found.files?.firstOrNull;
  }

  /// Mirrors the local provider's " (2)", " (3)" naming, so a document keeps
  /// the same name wherever it is saved.
  Future<String> _uniqueName(
    drive.DriveApi api,
    String parentId,
    String fileName,
  ) async {
    final int dot = fileName.lastIndexOf('.');
    final String stem = dot <= 0 ? fileName : fileName.substring(0, dot);
    final String ext = dot <= 0 ? '' : fileName.substring(dot);
    for (int n = 2; n < 1000; n++) {
      final String candidate = '$stem ($n)$ext';
      if (await _findChild(api, parentId, candidate) == null) {
        return candidate;
      }
    }
    // Pathological; a timestamp is still unique and still readable.
    return '$stem ${DateTime.now().millisecondsSinceEpoch}$ext';
  }

  StoredFile _toStoredFile(drive.File f, StorageFolder folder) => StoredFile(
    id: f.id!,
    name: f.name ?? 'Untitled',
    sizeBytes: int.tryParse(f.size ?? '') ?? 0,
    modifiedAt: f.modifiedTime?.toLocal() ?? DateTime.now(),
    providerId: providerId,
    folder: folder,
    mimeType: f.mimeType,
  );

  /// Drive's query language quotes with `'` and escapes with `\`. Anything a
  /// user typed goes through here, so a title like `Bob's receipt` cannot
  /// break out of the string literal and change the query.
  static String _escape(String value) =>
      value.replaceAll(r'\', r'\\').replaceAll("'", r"\'");

  static String _mimeFor(String name) => name.toLowerCase().endsWith('.pdf')
      ? 'application/pdf'
      : 'application/octet-stream';

  /// Converts transport and API failures into the app's exception types, so
  /// the UI maps them to copy like every other failure.
  Future<T> _guard<T>(String operation, Future<T> Function() body) async {
    try {
      return await body();
    } on AppException {
      rethrow;
    } on drive.DetailedApiRequestError catch (error, stackTrace) {
      final int? status = error.status;
      throw CloudStorageException(
        'Drive $operation failed ($status): ${error.message}',
        code: switch (status) {
          401 || 403 when _isQuota(error) => 'drive_quota',
          401 || 403 => 'drive_unauthorized',
          404 => 'drive_not_found',
          429 || 500 || 502 || 503 || 504 => 'drive_unavailable',
          _ => 'drive_error',
        },
        cause: error,
        stackTrace: stackTrace,
      );
    } on http.ClientException catch (error, stackTrace) {
      throw NetworkException(
        'Drive $operation failed: network',
        cause: error,
        stackTrace: stackTrace,
      );
    } on TimeoutException catch (error, stackTrace) {
      throw NetworkException(
        'Drive $operation timed out',
        cause: error,
        stackTrace: stackTrace,
      );
    }
  }

  static bool _isQuota(drive.DetailedApiRequestError error) => error.errors.any(
    // Element type comes from _discoveryapis_commons, which googleapis
    // does not re-export; inference names it for us.
    (e) => e.reason == 'storageQuotaExceeded' || e.reason == 'quotaExceeded',
  );
}

/// Adds a bearer token to every request, and retries once with a fresh token
/// when Drive answers 401 — tokens are cached by the platform and can expire
/// between the cache check and the request.
class _AuthenticatedClient extends http.BaseClient {
  _AuthenticatedClient(this._inner, this._tokens, {required this.interactive});

  final http.Client _inner;
  final DriveAccessTokenSource _tokens;
  final bool Function() interactive;

  static const Duration _timeout = Duration(minutes: 2);

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final String token = await _token();
    // Buffer the body so the request can be replayed after a 401. Uploads are
    // single PDFs held in memory already, so this costs no extra peak.
    final Uint8List body = await request.finalize().toBytes();

    final http.StreamedResponse first = await _send(request, body, token);
    if (first.statusCode != 401) {
      return first;
    }
    await first.stream.drain<void>();
    await _tokens.invalidate(token);
    return _send(request, body, await _token());
  }

  Future<String> _token() async {
    final String? token = await _tokens.accessToken(interactive: interactive());
    if (token == null) {
      throw const CloudStorageException(
        'Google Drive access has not been granted',
        code: 'drive_not_connected',
      );
    }
    return token;
  }

  Future<http.StreamedResponse> _send(
    http.BaseRequest original,
    Uint8List body,
    String token,
  ) {
    final http.Request copy = http.Request(original.method, original.url)
      ..headers.addAll(original.headers)
      ..headers['Authorization'] = 'Bearer $token'
      ..followRedirects = original.followRedirects
      ..maxRedirects = original.maxRedirects
      ..bodyBytes = body;
    return _inner.send(copy).timeout(_timeout);
  }
}
