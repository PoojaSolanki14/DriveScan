import 'dart:io';
import 'dart:typed_data';

import 'package:drivescan/core/exceptions/app_exception.dart';
import 'package:drivescan/core/security/document_cipher.dart';
import 'package:drivescan/core/storage/local_storage_provider.dart';
import 'package:drivescan/core/storage/storage_provider.dart';
import 'package:drivescan/features/pdf/services/local_file_resolver.dart';
import 'package:flutter_test/flutter_test.dart';

/// A key store that never touches the platform Keystore.
class _MemoryKeyStore implements DocumentKeyStore {
  _MemoryKeyStore([int seed = 7]) : _key = List<int>.filled(32, seed);

  final List<int> _key;

  @override
  Future<List<int>> readOrCreate() async => _key;
}

void main() {
  final Uint8List pdf = Uint8List.fromList(
    '%PDF-1.7 a small but real-looking document'.codeUnits,
  );

  group('DocumentCipher', () {
    test('round-trips and never stores plaintext', () async {
      final DocumentCipher cipher = DocumentCipher(keyStore: _MemoryKeyStore());

      final Uint8List sealed = await cipher.encrypt(pdf);

      expect(DocumentCipher.isEncrypted(sealed), isTrue);
      expect(sealed.length, pdf.length + DocumentCipher.overhead);
      expect(String.fromCharCodes(sealed).contains('%PDF'), isFalse);
      expect(await cipher.decrypt(sealed), pdf);
    });

    test('uses a fresh nonce every time', () async {
      final DocumentCipher cipher = DocumentCipher(keyStore: _MemoryKeyStore());
      expect(await cipher.encrypt(pdf), isNot(await cipher.encrypt(pdf)));
    });

    test('passes through documents saved before encryption', () async {
      final DocumentCipher cipher = DocumentCipher(keyStore: _MemoryKeyStore());
      expect(await cipher.decrypt(pdf), pdf);
    });

    test('rejects a tampered file instead of returning garbage', () async {
      final DocumentCipher cipher = DocumentCipher(keyStore: _MemoryKeyStore());
      final Uint8List sealed = await cipher.encrypt(pdf);
      sealed[sealed.length - 20] ^= 0xFF;

      expect(
        () => cipher.decrypt(sealed),
        throwsA(
          isA<StorageException>().having(
            (StorageException e) => e.code,
            'code',
            'decrypt_failed',
          ),
        ),
      );
    });

    test('rejects a file sealed with a different key', () async {
      final Uint8List sealed = await DocumentCipher(
        keyStore: _MemoryKeyStore(1),
      ).encrypt(pdf);
      expect(
        () => DocumentCipher(keyStore: _MemoryKeyStore(2)).decrypt(sealed),
        throwsA(isA<StorageException>()),
      );
    });
  });

  group('LocalStorageProvider with encryption', () {
    late Directory temp;
    late LocalStorageProvider storage;

    setUp(() {
      temp = Directory.systemTemp.createTempSync('vault_test');
      storage = LocalStorageProvider(
        overrideRoot: temp,
        cipher: DocumentCipher(keyStore: _MemoryKeyStore()),
      );
    });
    tearDown(() => temp.deleteSync(recursive: true));

    test('writes ciphertext to disk and reads plaintext back', () async {
      final StoredFile file = await storage.write(
        fileName: 'Invoice.pdf',
        bytes: pdf,
      );

      expect(
        DocumentCipher.isEncrypted(File(file.id).readAsBytesSync()),
        isTrue,
      );
      expect(await storage.read(file), pdf);
    });

    test('encrypts legacy files in place, keeping their date', () async {
      final Directory root = Directory('${temp.path}/DriveScan')
        ..createSync(recursive: true);
      final File legacy = File('${root.path}/Old.pdf')..writeAsBytesSync(pdf);
      final DateTime modified = DateTime(2025, 3, 4, 5, 6);
      legacy.setLastModifiedSync(modified);

      await storage.encryptLegacyFiles();

      expect(DocumentCipher.isEncrypted(legacy.readAsBytesSync()), isTrue);
      expect(legacy.lastModifiedSync(), modified);
      final StoredFile listed = (await storage.listAll()).single;
      expect(await storage.read(listed), pdf);
    });

    test('shares a decrypted temporary copy, never the vault file', () async {
      final Directory shareDir = Directory('${temp.path}/cache')..createSync();
      final StoredFile file = await storage.write(
        fileName: 'Invoice.pdf',
        bytes: pdf,
      );
      final LocalFileResolver resolver = LocalFileResolver(
        storage: storage,
        local: storage,
        tempDirectory: () async => shareDir,
      );

      final String path = await resolver.pathFor(file);

      expect(path, isNot(file.id));
      expect(path, endsWith('Invoice.pdf'));
      expect(File(path).readAsBytesSync(), pdf);

      await resolver.purgeSharedCopies();
      expect(File(path).existsSync(), isFalse);
    });
  });
}
