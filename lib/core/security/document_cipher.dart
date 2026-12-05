import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:drivescan/core/exceptions/app_exception.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Encrypts documents at rest with AES-256-GCM.
///
/// On-disk layout: `DSX1` magic, 12-byte nonce, ciphertext, 16-byte GCM tag.
/// The magic is what lets [decrypt] tell an encrypted file from a document
/// saved before encryption existed, so upgrading never strands old scans.
///
/// The key is generated on first use and held in the Android Keystore / iOS
/// Keychain — never on disk next to the files. GCM authenticates as well as
/// encrypts, so a tampered or truncated file fails loudly instead of opening
/// as garbage.
class DocumentCipher {
  DocumentCipher({DocumentKeyStore? keyStore})
    : _keyStore = keyStore ?? DocumentKeyStore();

  final DocumentKeyStore _keyStore;
  final AesGcm _algorithm = AesGcm.with256bits();

  static const List<int> _magic = <int>[0x44, 0x53, 0x58, 0x31]; // "DSX1"
  static const int _nonceLength = 12;
  static const int _macLength = 16;

  /// Bytes an encrypted file carries beyond its plaintext.
  static const int overhead = 4 + _nonceLength + _macLength;

  Future<SecretKey>? _key;

  Future<SecretKey> _secretKey() => _key ??= _loadKey();

  Future<SecretKey> _loadKey() async {
    try {
      return SecretKey(await _keyStore.readOrCreate());
    } on Object {
      // Do not cache a failure — the Keystore can be briefly unavailable
      // right after boot, and the next attempt should retry.
      _key = null;
      rethrow;
    }
  }

  static bool isEncrypted(List<int> bytes) {
    if (bytes.length < overhead) {
      return false;
    }
    for (int i = 0; i < _magic.length; i++) {
      if (bytes[i] != _magic[i]) {
        return false;
      }
    }
    return true;
  }

  Future<Uint8List> encrypt(Uint8List plaintext) async {
    final SecretBox box = await _algorithm.encrypt(
      plaintext,
      secretKey: await _secretKey(),
    );
    final BytesBuilder out = BytesBuilder(copy: false)
      ..add(_magic)
      ..add(box.concatenation());
    return out.takeBytes();
  }

  /// Returns [bytes] unchanged when they are not in the encrypted format, so
  /// documents written by earlier versions still open.
  Future<Uint8List> decrypt(Uint8List bytes) async {
    if (!isEncrypted(bytes)) {
      return bytes;
    }
    try {
      final SecretBox box = SecretBox.fromConcatenation(
        Uint8List.sublistView(bytes, _magic.length),
        nonceLength: _nonceLength,
        macLength: _macLength,
      );
      final List<int> clear = await _algorithm.decrypt(
        box,
        secretKey: await _secretKey(),
      );
      return clear is Uint8List ? clear : Uint8List.fromList(clear);
    } on SecretBoxAuthenticationError catch (error, stackTrace) {
      // Wrong key (app data was reset but files survived) or a damaged file.
      throw StorageException(
        'Document could not be decrypted',
        code: 'decrypt_failed',
        cause: error,
        stackTrace: stackTrace,
      );
    }
  }
}

/// Holds the document key in its own secure-storage namespace.
///
/// Separate from [SecureStorageService] on purpose: that store can be wiped
/// wholesale, and losing this key makes every saved document unreadable.
/// `resetOnError: false` for the same reason — the plugin's default answer
/// to a Keystore hiccup is to erase everything, which here means data loss.
class DocumentKeyStore {
  DocumentKeyStore({FlutterSecureStorage? storage})
    : _storage =
          storage ??
          const FlutterSecureStorage(
            aOptions: AndroidOptions(
              storageNamespace: 'drivescan_vault',
              resetOnError: false,
            ),
            // `this_device`: the files are excluded from backup, so a key
            // that migrated to a new phone would have nothing to decrypt.
            iOptions: IOSOptions(
              accountName: 'drivescan_vault',
              accessibility: KeychainAccessibility.first_unlock_this_device,
            ),
          );

  final FlutterSecureStorage _storage;

  static const String _keyName = 'documents.aes256';

  Future<List<int>> readOrCreate() async {
    final String? stored;
    try {
      stored = await _storage.read(key: _keyName);
    } on Object catch (error, stackTrace) {
      // Never fall through to generating a new key here: that would silently
      // orphan every existing document. Surface it instead.
      throw StorageException(
        'Document key unavailable',
        code: 'key_unavailable',
        cause: error,
        stackTrace: stackTrace,
      );
    }
    if (stored != null) {
      return base64Decode(stored);
    }

    final Random random = Random.secure();
    final List<int> key = List<int>.generate(32, (_) => random.nextInt(256));
    try {
      await _storage.write(key: _keyName, value: base64Encode(key));
    } on Object catch (error, stackTrace) {
      throw StorageException(
        'Document key could not be saved',
        code: 'key_unavailable',
        cause: error,
        stackTrace: stackTrace,
      );
    }
    return key;
  }
}

final Provider<DocumentCipher> documentCipherProvider =
    Provider<DocumentCipher>((Ref ref) => DocumentCipher());
