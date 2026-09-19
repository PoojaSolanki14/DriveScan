import 'dart:io';
import 'dart:typed_data';

import 'package:drivescan/core/storage/storage_provider.dart';
import 'package:drivescan/features/pdf/services/local_file_resolver.dart';
import 'package:flutter_test/flutter_test.dart';

/// A non-local provider: ids are opaque, bytes come from memory.
class _FakeRemoteStorage implements StorageProvider {
  _FakeRemoteStorage(this.bytes);

  final Uint8List bytes;

  @override
  String get id => 'remote';

  @override
  String get displayName => 'Remote';

  @override
  Future<Uint8List> read(StoredFile file) async => bytes;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late Directory temp;

  setUp(() => temp = Directory.systemTemp.createTempSync('resolver_test'));
  tearDown(() => temp.deleteSync(recursive: true));

  StoredFile fileOf(String providerId, String id) => StoredFile(
    id: id,
    name: 'Invoice.pdf',
    sizeBytes: 3,
    modifiedAt: DateTime(2026),
    providerId: providerId,
  );

  test('a local file resolves to its own path, without copying', () async {
    final LocalFileResolver resolver = LocalFileResolver(
      storage: _FakeRemoteStorage(Uint8List(0)),
      tempDirectory: () async => temp,
    );
    expect(
      await resolver.pathFor(fileOf('local', '/docs/Invoice.pdf')),
      '/docs/Invoice.pdf',
    );
    expect(temp.listSync(), isEmpty);
  });

  test('a remote file is copied to a temp path with its name', () async {
    final Uint8List bytes = Uint8List.fromList(<int>[1, 2, 3]);
    final LocalFileResolver resolver = LocalFileResolver(
      storage: _FakeRemoteStorage(bytes),
      tempDirectory: () async => temp,
    );

    final String path = await resolver.pathFor(fileOf('remote', 'abc123'));

    expect(path, startsWith(temp.path));
    expect(path, endsWith('Invoice.pdf'));
    expect(File(path).readAsBytesSync(), bytes);
  });

  test('refuses a file from a provider that is not active', () {
    final LocalFileResolver resolver = LocalFileResolver(
      storage: _FakeRemoteStorage(Uint8List(0)),
      tempDirectory: () async => temp,
    );
    expect(
      () => resolver.pathFor(fileOf('google_drive', 'x')),
      throwsA(isA<Exception>()),
    );
  });
}
