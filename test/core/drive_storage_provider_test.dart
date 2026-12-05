import 'dart:convert';
import 'dart:typed_data';

import 'package:drivescan/core/errors/failure.dart';
import 'package:drivescan/core/exceptions/app_exception.dart';
import 'package:drivescan/core/storage/drive_storage_provider.dart';
import 'package:drivescan/core/storage/storage_provider.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

class _FakeTokens implements DriveAccessTokenSource {
  bool granted = true;
  int issued = 0;
  final List<String> invalidated = <String>[];
  final List<bool> interactiveCalls = <bool>[];

  @override
  Future<String?> accessToken({required bool interactive}) async {
    interactiveCalls.add(interactive);
    if (!granted && !interactive) {
      return null;
    }
    granted = true;
    return 'token-${++issued}';
  }

  @override
  Future<void> invalidate(String token) async => invalidated.add(token);
}

/// A tiny in-memory Drive: enough of files.list/create/update to exercise
/// the provider's folder resolution, naming and error handling for real,
/// over HTTP, rather than mocking the googleapis client.
class _FakeDrive {
  final Map<String, Map<String, Object?>> files =
      <String, Map<String, Object?>>{};
  final List<http.Request> requests = <http.Request>[];
  int _nextId = 1;

  /// Responds 401 to the first N requests, as an expired token would.
  int rejectNextAuth = 0;

  /// Forces every request to fail with this status and reason.
  (int, String)? failWith;

  MockClient get client => MockClient(_handle);

  Future<http.Response> _handle(http.Request request) async {
    requests.add(request);
    if (rejectNextAuth > 0) {
      rejectNextAuth--;
      return _error(401, 'authError');
    }
    if (failWith case (final int status, final String reason)) {
      return _error(status, reason);
    }

    final String path = request.url.path;
    if (request.method == 'GET' && path == '/drive/v3/files') {
      return _json(<String, Object?>{
        'files': _query(request.url.queryParameters['q'] ?? ''),
      });
    }
    if (request.method == 'GET' && path.startsWith('/drive/v3/files/')) {
      final Map<String, Object?>? file = files[path.split('/').last];
      return file == null ? _error(404, 'notFound') : _json(file);
    }
    if (request.method == 'POST' &&
        (path == '/drive/v3/files' || path == '/upload/drive/v3/files')) {
      final Map<String, Object?> meta = _metadataOf(request);
      final String id = 'id${_nextId++}';
      files[id] = <String, Object?>{
        'id': id,
        'name': meta['name'],
        'mimeType': meta['mimeType'],
        'parents': meta['parents'] ?? <String>['root'],
        'appProperties': meta['appProperties'],
        'size': '${request.bodyBytes.length}',
        'trashed': false,
      };
      return _json(files[id]!);
    }
    if (request.method == 'PATCH') {
      final String id = path.split('/').last;
      final Map<String, Object?>? file = files[id];
      if (file == null) {
        return _error(404, 'notFound');
      }
      file.addAll(_metadataOf(request));
      file['updated'] = true;
      return _json(file);
    }
    return _error(400, 'unexpected ${request.method} $path');
  }

  /// Understands just the clauses the provider emits.
  List<Map<String, Object?>> _query(String q) {
    final String? parent = RegExp(
      r"'((?:[^'\\]|\\.)*)' in parents",
    ).firstMatch(q)?.group(1);
    final String? name = RegExp(
      r"name = '((?:[^'\\]|\\.)*)'",
    ).firstMatch(q)?.group(1)?.replaceAll(r"\'", "'").replaceAll(r'\\', r'\');
    final bool foldersOnly = q.contains(
      "mimeType = 'application/vnd.google-apps.folder'",
    );
    return files.values.where((Map<String, Object?> f) {
      return f['trashed'] != true &&
          (parent == null ||
              (f['parents']! as List<Object?>).contains(parent)) &&
          (name == null || f['name'] == name) &&
          (!foldersOnly ||
              f['mimeType'] == 'application/vnd.google-apps.folder');
    }).toList();
  }

  Map<String, Object?> _metadataOf(http.Request request) {
    final String contentType = request.headers['content-type'] ?? '';
    if (contentType.startsWith('application/json')) {
      return jsonDecode(request.body) as Map<String, Object?>;
    }
    // Multipart upload: the first part is the JSON metadata.
    final String body = latin1.decode(request.bodyBytes);
    final int start = body.indexOf('{');
    final int end = body.indexOf('}\r\n');
    if (start < 0 || end < 0) {
      return <String, Object?>{};
    }
    return jsonDecode(body.substring(start, end + 1)) as Map<String, Object?>;
  }

  http.Response _json(Object body) => http.Response(
    jsonEncode(body),
    200,
    headers: <String, String>{'content-type': 'application/json'},
  );

  http.Response _error(int status, String reason) => http.Response(
    jsonEncode(<String, Object?>{
      'error': <String, Object?>{
        'code': status,
        'message': reason,
        'errors': <Object?>[
          <String, Object?>{'reason': reason, 'message': reason},
        ],
      },
    }),
    status,
    headers: <String, String>{'content-type': 'application/json'},
  );
}

void main() {
  late _FakeDrive server;
  late _FakeTokens tokens;
  late DriveStorageProvider drive;

  final Uint8List pdf = Uint8List.fromList(utf8.encode('%PDF-1.7 test'));
  const StorageFolder july = StorageFolder(<String>['2026', 'July']);

  setUp(() {
    server = _FakeDrive();
    tokens = _FakeTokens();
    drive = DriveStorageProvider(tokens: tokens, httpClient: server.client);
  });

  Iterable<Map<String, Object?>> foldersNamed(String name) =>
      server.files.values.where(
        (Map<String, Object?> f) =>
            f['name'] == name &&
            f['mimeType'] == 'application/vnd.google-apps.folder',
      );

  test(
    'creates the DriveScan/year/month chain once and uploads into it',
    () async {
      final StoredFile first = await drive.write(
        fileName: 'Receipt.pdf',
        bytes: pdf,
        folder: july,
      );
      await drive.write(fileName: 'Other.pdf', bytes: pdf, folder: july);

      expect(foldersNamed('DriveScan'), hasLength(1));
      expect(foldersNamed('2026'), hasLength(1));
      expect(foldersNamed('July'), hasLength(1));

      final String julyId = foldersNamed('July').single['id']! as String;
      expect(server.files[first.id]!['parents'], <String>[julyId]);
      expect(first.providerId, DriveStorageProvider.providerId);
      expect(first.name, 'Receipt.pdf');
      // Folders are tagged so a user's own "DriveScan" folder is never used.
      expect(
        foldersNamed('DriveScan').single['appProperties'],
        <String, Object?>{'drivescan': '1'},
      );
    },
  );

  test('uniqueName mode never replaces an existing upload', () async {
    await drive.write(fileName: 'Scan.pdf', bytes: pdf, folder: july);
    final StoredFile second = await drive.write(
      fileName: 'Scan.pdf',
      bytes: pdf,
      folder: july,
    );
    expect(second.name, 'Scan (2).pdf');
  });

  test('overwrite mode updates the same Drive file in place', () async {
    final StoredFile first = await drive.write(
      fileName: 'Scan.pdf',
      bytes: pdf,
      folder: july,
    );
    final StoredFile again = await drive.write(
      fileName: 'Scan.pdf',
      bytes: pdf,
      folder: july,
      mode: StorageWriteMode.overwrite,
    );
    expect(again.id, first.id);
    expect(server.files[first.id]!['updated'], isTrue);
  });

  test('escapes quotes so a title cannot alter the Drive query', () async {
    await drive.write(fileName: "Bob's receipt.pdf", bytes: pdf);
    await drive.write(fileName: "Bob's receipt.pdf", bytes: pdf);

    final Iterable<String> queries = server.requests
        .map((http.Request r) => r.url.queryParameters['q'])
        .whereType<String>();
    expect(queries, anyElement(contains(r"name = 'Bob\'s receipt.pdf'")));
    // The escaped query matched, so the second write was de-duplicated.
    expect(
      server.files.values.map((Map<String, Object?> f) => f['name']),
      contains("Bob's receipt (2).pdf"),
    );
  });

  test('retries once with a fresh token after a 401', () async {
    server.rejectNextAuth = 1;
    await drive.write(fileName: 'a.pdf', bytes: pdf);

    expect(tokens.invalidated, <String>['token-1']);
    expect(server.requests[1].headers['Authorization'], 'Bearer token-2');
  });

  test('never prompts for consent outside connect()', () async {
    await drive.write(fileName: 'a.pdf', bytes: pdf);
    expect(tokens.interactiveCalls, everyElement(isFalse));

    await drive.connect();
    expect(tokens.interactiveCalls.last, isTrue);
  });

  test('reports "not connected" when the scope was never granted', () async {
    tokens.granted = false;
    expect(await drive.isAvailable(), isFalse);
    await expectLater(
      drive.write(fileName: 'a.pdf', bytes: pdf),
      throwsA(
        isA<CloudStorageException>().having(
          (CloudStorageException e) => e.code,
          'code',
          'drive_not_connected',
        ),
      ),
    );
  });

  test('maps a full Drive to a quota failure with its own copy', () async {
    server.failWith = (403, 'storageQuotaExceeded');
    Object? error;
    try {
      await drive.write(fileName: 'a.pdf', bytes: pdf);
    } on Object catch (e) {
      error = e;
    }
    expect(
      error,
      isA<CloudStorageException>().having(
        (CloudStorageException e) => e.code,
        'code',
        'drive_quota',
      ),
    );
    final Failure failure = mapExceptionToFailure(error!);
    expect(failure, isA<StorageFailure>());
    expect(failure.message, contains('Drive is full'));
  });

  test('marks server errors as retryable', () async {
    server.failWith = (503, 'backendError');
    Object? error;
    try {
      await drive.write(fileName: 'a.pdf', bytes: pdf);
    } on Object catch (e) {
      error = e;
    }
    expect(mapExceptionToFailure(error!).isRetryable, isTrue);
  });

  test('delete moves the file to trash instead of destroying it', () async {
    final StoredFile file = await drive.write(fileName: 'a.pdf', bytes: pdf);
    await drive.delete(file);
    expect(server.files[file.id]!['trashed'], isTrue);
  });

  test('re-creates the folder chain after the user trashes it', () async {
    await drive.write(fileName: 'a.pdf', bytes: pdf, folder: july);
    final String oldJuly = foldersNamed('July').single['id']! as String;

    // The user tidies up in the Drive app: the whole DriveScan tree goes to
    // the trash. Drive marks every descendant trashed as well.
    for (final Map<String, Object?> f in server.files.values) {
      f['trashed'] = true;
    }

    final StoredFile second = await drive.write(
      fileName: 'b.pdf',
      bytes: pdf,
      folder: july,
    );

    final Iterable<Map<String, Object?>> liveJuly = foldersNamed(
      'July',
    ).where((Map<String, Object?> f) => f['trashed'] != true);
    expect(liveJuly, hasLength(1));
    final String newJuly = liveJuly.single['id']! as String;
    expect(newJuly, isNot(oldJuly));
    // The new upload landed in the live folder, not the trashed one.
    expect(server.files[second.id]!['parents'], <String>[newJuly]);
  });

  test('a deleted cached folder is also re-created', () async {
    await drive.write(fileName: 'a.pdf', bytes: pdf, folder: july);
    server.files.clear();

    await drive.write(fileName: 'b.pdf', bytes: pdf, folder: july);

    expect(foldersNamed('DriveScan'), hasLength(1));
    expect(foldersNamed('July'), hasLength(1));
  });
}
