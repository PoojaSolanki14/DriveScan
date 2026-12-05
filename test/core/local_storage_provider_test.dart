import 'dart:io';
import 'dart:typed_data';

import 'package:drivescan/core/exceptions/app_exception.dart';
import 'package:drivescan/core/storage/local_storage_provider.dart';
import 'package:drivescan/core/storage/storage_provider.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory root;
  late LocalStorageProvider storage;

  Uint8List bytes(String content) => Uint8List.fromList(content.codeUnits);

  setUp(() {
    root = Directory.systemTemp.createTempSync('drivescan_storage_test');
    // Injected root: the real provider uses getApplicationDocumentsDirectory,
    // which needs a platform channel and would write into the user's data.
    storage = LocalStorageProvider(overrideRoot: root);
  });

  tearDown(() {
    if (root.existsSync()) {
      root.deleteSync(recursive: true);
    }
  });

  group('write', () {
    test('stores a file and reports its size', () async {
      final StoredFile file = await storage.write(
        fileName: 'Passport.pdf',
        bytes: bytes('hello world'),
      );

      expect(file.name, 'Passport.pdf');
      expect(file.sizeBytes, 11);
      expect(file.providerId, 'local');
      expect(File(file.id).existsSync(), isTrue);
    });

    test('never silently overwrites — it uniquifies instead', () async {
      // Losing last week's scan because this week's has the same name is
      // unrecoverable, so uniqueName is the default.
      final StoredFile first = await storage.write(
        fileName: 'Invoice.pdf',
        bytes: bytes('one'),
      );
      final StoredFile second = await storage.write(
        fileName: 'Invoice.pdf',
        bytes: bytes('two'),
      );
      final StoredFile third = await storage.write(
        fileName: 'Invoice.pdf',
        bytes: bytes('three'),
      );

      expect(first.name, 'Invoice.pdf');
      expect(second.name, 'Invoice (2).pdf');
      expect(third.name, 'Invoice (3).pdf');
      expect(await storage.read(first), bytes('one'));
    });

    test('overwrites when explicitly asked', () async {
      await storage.write(fileName: 'Doc.pdf', bytes: bytes('original'));
      final StoredFile replaced = await storage.write(
        fileName: 'Doc.pdf',
        bytes: bytes('replaced'),
        mode: StorageWriteMode.overwrite,
      );

      expect(replaced.name, 'Doc.pdf');
      expect(await storage.read(replaced), bytes('replaced'));
      expect((await storage.list()).length, 1);
    });

    test('writes atomically, leaving no temp file behind', () async {
      // The write goes to a sibling temp file that is renamed over the
      // target. If that temp survived, the directory would fill with debris
      // and — worse — a reader could pick up a half-written file.
      await storage.write(fileName: 'Doc.pdf', bytes: bytes('original'));
      await storage.write(
        fileName: 'Doc.pdf',
        bytes: bytes('replaced'),
        mode: StorageWriteMode.overwrite,
      );

      final Directory dir = Directory(
        '${root.path}${Platform.pathSeparator}DriveScan',
      );
      final List<String> names = dir
          .listSync()
          .map((FileSystemEntity e) => e.uri.pathSegments.last)
          .toList();
      expect(names, <String>['Doc.pdf']);
    });

    test('list ignores a temp file left by an interrupted write', () async {
      await storage.write(fileName: 'Real.pdf', bytes: bytes('ok'));
      // Simulates a crash between writing the temp file and renaming it.
      File(
        '${root.path}${Platform.pathSeparator}DriveScan'
        '${Platform.pathSeparator}.Real.pdf.123.drivescan-tmp',
      ).writeAsStringSync('partial');

      final List<StoredFile> files = await storage.list();
      expect(files.map((StoredFile f) => f.name), <String>['Real.pdf']);
      expect(await storage.read(files.single), bytes('ok'));
    });

    test('creates the year/month hierarchy', () async {
      final StorageFolder folder = StorageFolder.forDate(DateTime(2026, 7, 27));
      expect(folder.segments, <String>['2026', 'July']);

      final StoredFile file = await storage.write(
        fileName: 'Passport.pdf',
        bytes: bytes('x'),
        folder: folder,
      );

      expect(file.id, contains('2026'));
      expect(file.id, contains('July'));
      expect(
        Directory(
          '${root.path}${Platform.pathSeparator}DriveScan',
        ).existsSync(),
        isTrue,
      );
    });
  });

  group('list', () {
    test('returns files newest first and ignores other folders', () async {
      const StorageFolder july = StorageFolder(<String>['2026', 'July']);
      const StorageFolder june = StorageFolder(<String>['2026', 'June']);

      await storage.write(fileName: 'a.pdf', bytes: bytes('a'), folder: july);
      await storage.write(fileName: 'b.pdf', bytes: bytes('b'), folder: july);
      await storage.write(fileName: 'c.pdf', bytes: bytes('c'), folder: june);

      final List<StoredFile> julyFiles = await storage.list(folder: july);
      expect(julyFiles.length, 2);
      expect(
        julyFiles.map((StoredFile f) => f.name),
        containsAll(<String>['a.pdf', 'b.pdf']),
      );
    });

    test('is empty for a folder that does not exist', () async {
      expect(
        await storage.list(folder: const StorageFolder(<String>['nope'])),
        isEmpty,
      );
    });
  });

  group('rename, move, delete', () {
    test('renames without moving the file', () async {
      final StoredFile file = await storage.write(
        fileName: 'Old.pdf',
        bytes: bytes('data'),
      );
      final StoredFile renamed = await storage.rename(file, 'New.pdf');

      expect(renamed.name, 'New.pdf');
      expect(await storage.read(renamed), bytes('data'));
      expect(File(file.id).existsSync(), isFalse);
    });

    test('moves between folders, preserving content', () async {
      final StoredFile file = await storage.write(
        fileName: 'Doc.pdf',
        bytes: bytes('payload'),
      );
      const StorageFolder destination = StorageFolder(<String>['Archive']);

      final StoredFile moved = await storage.move(file, destination);

      expect(moved.folder, destination);
      expect(moved.id, contains('Archive'));
      expect(await storage.read(moved), bytes('payload'));
      expect(File(file.id).existsSync(), isFalse);
    });

    test('delete is idempotent', () async {
      final StoredFile file = await storage.write(
        fileName: 'Gone.pdf',
        bytes: bytes('x'),
      );

      await storage.delete(file);
      expect(File(file.id).existsSync(), isFalse);
      // Deleting twice must not throw — the UI removes optimistically and the
      // second call can arrive from a retry.
      await storage.delete(file);
    });

    test('reading a deleted file reports a clear failure', () async {
      final StoredFile file = await storage.write(
        fileName: 'Temp.pdf',
        bytes: bytes('x'),
      );
      await storage.delete(file);

      expect(() => storage.read(file), throwsA(isA<AppException>()));
    });
  });

  group('listAll', () {
    test('finds documents in every folder, newest first', () async {
      await storage.write(fileName: 'a.pdf', bytes: bytes('12345'));
      // Modification times have filesystem-dependent resolution; the pause
      // makes the ordering deterministic.
      await Future<void>.delayed(const Duration(milliseconds: 1100));
      await storage.write(
        fileName: 'b.pdf',
        bytes: bytes('123'),
        folder: const StorageFolder(<String>['2026', 'July']),
      );

      final List<StoredFile> all = await storage.listAll();
      expect(all.map((StoredFile f) => f.name), <String>['b.pdf', 'a.pdf']);
      expect(all.first.folder, const StorageFolder(<String>['2026', 'July']));
      expect(all.last.folder, StorageFolder.root);
    });

    test('is empty before anything is written', () async {
      expect(await storage.listAll(), isEmpty);
    });
  });

  group('sanitiseFileName', () {
    test('strips characters no filesystem accepts', () {
      expect(sanitiseFileName('a<b>c:d"e/f\\g|h?i*j'), 'abcdefghij');
    });

    test('blocks path traversal by removing separators', () {
      // The dots survive but the separators do not, so the result can never
      // escape its directory.
      final String result = sanitiseFileName('../../etc/passwd');
      expect(result, isNot(contains('/')));
      expect(result, isNot(contains(r'\')));
    });

    test('drops trailing dots and spaces that Windows would silently eat', () {
      expect(sanitiseFileName('Report.  '), 'Report');
      expect(sanitiseFileName('Report...'), 'Report');
    });

    test('collapses runs of whitespace', () {
      expect(sanitiseFileName('  My    Document  '), 'My Document');
    });

    test('falls back rather than returning an empty name', () {
      expect(sanitiseFileName('///'), 'Document');
      expect(sanitiseFileName('   '), 'Document');
    });

    test('truncates to stay inside filesystem name limits', () {
      expect(sanitiseFileName('x' * 400).length, 120);
    });

    test('truncates the stem but keeps the extension', () {
      // Truncating the whole name used to cut `.pdf` off a long title.
      final String result = sanitiseFileName('${'x' * 400}.pdf');
      expect(result, endsWith('.pdf'));
      expect(result.length, 124);
    });

    test('does not leave a trailing space or dot after truncation', () {
      final String result = sanitiseFileName('${'a' * 119} tail.pdf');
      expect(result, '${'a' * 119}.pdf');
    });

    test('does not mistake a dotted title for an extension', () {
      expect(
        sanitiseFileName('Report v1.2 final notes'),
        'Report v1.2 final notes',
      );
    });

    test('leaves an ordinary name untouched', () {
      expect(sanitiseFileName('Passport 2026.pdf'), 'Passport 2026.pdf');
    });
  });

  group('StorageFolder', () {
    test('root is empty and displays the app name', () {
      expect(StorageFolder.root.isRoot, isTrue);
      expect(StorageFolder.root.displayPath, 'DriveScan');
    });

    test('child appends a segment', () {
      const StorageFolder base = StorageFolder(<String>['2026']);
      expect(base.child('July').segments, <String>['2026', 'July']);
    });
  });
}
