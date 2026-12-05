import 'dart:io';
import 'dart:typed_data';

import 'package:drivescan/core/exceptions/app_exception.dart';
import 'package:drivescan/core/storage/local_storage_provider.dart';
import 'package:drivescan/core/storage/storage_provider.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory temp;
  late LocalStorageProvider storage;
  final Uint8List bytes = Uint8List.fromList(<int>[1, 2, 3]);

  setUp(() {
    temp = Directory.systemTemp.createTempSync('folders_test');
    storage = LocalStorageProvider(overrideRoot: temp);
  });
  tearDown(() => temp.deleteSync(recursive: true));

  test('a new folder is listed while it is still empty', () async {
    final StorageFolder bills = await storage.createFolder('Bills');

    expect(bills, const StorageFolder(<String>['Bills']));
    expect(await storage.listEmptyFolders(), <StorageFolder>[bills]);
  });

  test('refuses a duplicate name, ignoring case', () async {
    await storage.createFolder('Bills');
    expect(
      () => storage.createFolder('bills'),
      throwsA(
        isA<StorageException>().having(
          (StorageException e) => e.code,
          'code',
          LocalStorageProvider.folderExistsCode,
        ),
      ),
    );
  });

  test('a folder with documents is not listed as empty', () async {
    final StorageFolder bills = await storage.createFolder('Bills');
    await storage.write(fileName: 'Wifi.pdf', bytes: bytes, folder: bills);

    expect(await storage.listEmptyFolders(), isEmpty);
    expect((await storage.listAll()).single.folder, bills);
  });

  test('deleting a folder that holds documents is refused', () async {
    final StorageFolder bills = await storage.createFolder('Bills');
    await storage.write(fileName: 'Wifi.pdf', bytes: bytes, folder: bills);

    expect(
      () => storage.deleteFolder(bills),
      throwsA(
        isA<StorageException>().having(
          (StorageException e) => e.code,
          'code',
          LocalStorageProvider.folderNotEmptyCode,
        ),
      ),
    );
    expect(await storage.listAll(), hasLength(1));
  });

  test('an empty folder can be deleted', () async {
    final StorageFolder bills = await storage.createFolder('Bills');
    await storage.deleteFolder(bills);
    expect(await storage.listEmptyFolders(), isEmpty);
  });

  test('moving out of an old year/month folder removes the empty shell, '
      'but moving out of a user folder keeps it', () async {
    final StoredFile dated = await storage.write(
      fileName: 'Old.pdf',
      bytes: bytes,
      folder: const StorageFolder(<String>['2026', 'July']),
    );
    final StorageFolder bills = await storage.createFolder('Bills');

    final StoredFile moved = await storage.move(dated, bills);
    expect(moved.folder, bills);
    expect(Directory('${temp.path}/DriveScan/2026').existsSync(), isFalse);

    await storage.move(moved, StorageFolder.root);
    expect(await storage.listEmptyFolders(), <StorageFolder>[bills]);
  });
}
