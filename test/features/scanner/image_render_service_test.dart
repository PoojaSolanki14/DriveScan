import 'dart:io';

import 'package:drivescan/features/scanner/domain/entities/scan_page.dart';
import 'package:drivescan/features/scanner/services/image_render_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

void main() {
  late Directory root;
  late String cachePath;

  setUp(() {
    root = Directory.systemTemp.createTempSync('render_test');
    cachePath = '${root.path}${Platform.pathSeparator}renders';
  });

  tearDown(() => root.deleteSync(recursive: true));

  String writeJpeg(String name, {int width = 60, int height = 40}) {
    final String path = '${root.path}${Platform.pathSeparator}$name';
    File(path).writeAsBytesSync(
      img.encodeJpg(img.Image(width: width, height: height)),
    );
    return path;
  }

  List<String> cacheEntries() => Directory(cachePath)
      .listSync()
      .map((FileSystemEntity e) => e.uri.pathSegments.last)
      .toList();

  test('identical concurrent requests share one render', () async {
    final ImageRenderService service = ImageRenderService();
    final ScanPage page = ScanPage(
      id: 'a',
      sourcePath: writeJpeg('a_src.jpg'),
      capturedAt: DateTime(2026),
    );

    final List<File> results = await Future.wait(<Future<File>>[
      for (int i = 0; i < 4; i++)
        service.render(page: page, cacheDirectoryPath: cachePath),
    ]);

    expect(results.map((File f) => f.path).toSet(), hasLength(1));
    expect(results.first.lengthSync(), greaterThan(0));
    // Exactly the one render — and no temp file left behind by the
    // write-then-rename.
    expect(cacheEntries(), hasLength(1));
    expect(cacheEntries().single, isNot(endsWith('.tmp')));
  });

  test('re-cropping renders to a new path', () async {
    final ImageRenderService service = ImageRenderService();
    final ScanPage first = ScanPage(
      id: 'a',
      sourcePath: writeJpeg('a_src.jpg'),
      capturedAt: DateTime(2026),
      croppedPath: writeJpeg('a_crop_1.jpg'),
    );
    final ScanPage second = first.copyWith(
      croppedPath: writeJpeg('a_crop_2.jpg', width: 30, height: 50),
    );

    final File a = await service.render(
      page: first,
      cacheDirectoryPath: cachePath,
    );
    final File b = await service.render(
      page: second,
      cacheDirectoryPath: cachePath,
    );

    expect(b.path, isNot(a.path));
    final img.Image decoded = img.decodeJpg(b.readAsBytesSync())!;
    expect(decoded.width, 30);
    expect(decoded.height, 50);
  });

  test('many pages render correctly through the bounded pool', () async {
    final ImageRenderService service = ImageRenderService();
    final List<ScanPage> pages = <ScanPage>[
      for (int i = 0; i < 6; i++)
        ScanPage(
          id: 'p$i',
          sourcePath: writeJpeg('p${i}_src.jpg'),
          capturedAt: DateTime(2026),
        ),
    ];

    final List<File> results = await Future.wait(<Future<File>>[
      for (final ScanPage page in pages)
        service.render(
          page: page,
          cacheDirectoryPath: cachePath,
          maxDimension: ImageRenderService.thumbnailSize,
        ),
    ]);

    expect(results.every((File f) => f.lengthSync() > 0), isTrue);
    expect(cacheEntries(), hasLength(6));
  });
}
