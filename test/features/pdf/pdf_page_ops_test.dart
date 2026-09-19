import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:drivescan/core/exceptions/app_exception.dart';
import 'package:drivescan/features/pdf/services/pdf_page_ops_service.dart';
import 'package:drivescan/features/pdf/services/pdf_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

late Directory _tempDir;

String _writePage(String name) {
  final File file = File('${_tempDir.path}${Platform.pathSeparator}$name');
  if (file.existsSync()) {
    return file.path;
  }

  const int width = 300;
  const int height = 400;
  final img.Image image = img.Image(width: width, height: height);
  for (int y = 0; y < height; y++) {
    for (int x = 0; x < width; x++) {
      final int v = (128 + 90 * math.sin(x / 11.3) * math.cos(y / 9.7))
          .clamp(0, 255)
          .round();
      image.setPixelRgb(x, y, v, v, v);
    }
  }
  file.writeAsBytesSync(img.encodeJpg(image));
  return file.path;
}

/// Builds a real PDF with [pageCount] pages, for the operations to act on.
Future<Uint8List> buildPdf(int pageCount, {String title = 'Doc'}) {
  return const PdfService().build(
    PdfBuildRequest(
      pages: <PdfPageInput>[
        for (int i = 0; i < pageCount; i++)
          PdfPageInput(sourcePath: _writePage('p$i.jpg')),
      ],
      title: title,
      longestEdge: 600,
      jpegQuality: 75,
    ),
  );
}

void main() {
  const PdfPageOpsService ops = PdfPageOpsService();

  setUpAll(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    // Deliberately NOT calling pdfrxFlutterInitialize(): it resolves a cache
    // directory through path_provider, whose plugin does not exist in a unit
    // test, and it swallows the resulting MissingPluginException into an
    // unawaited future that later fails the whole suite.
    //
    // None of the document APIs used here need it — pdfrx reaches PDFium
    // directly over FFI, and the native library is present on a desktop host.
    // So merge and split are exercised against real PDFium rather than a mock.
    _tempDir = Directory.systemTemp.createTempSync('drivescan_ops_test');
  });

  tearDownAll(() {
    if (_tempDir.existsSync()) {
      _tempDir.deleteSync(recursive: true);
    }
  });

  group('pageCount', () {
    test('reads the page count of a generated document', () async {
      expect(await ops.pageCount(await buildPdf(3)), 3);
      expect(await ops.pageCount(await buildPdf(1)), 1);
    });

    test('rejects bytes that are not a PDF', () async {
      expect(
        () => ops.pageCount(Uint8List.fromList(<int>[1, 2, 3, 4, 5])),
        throwsA(isA<ImageProcessingException>()),
      );
    });
  });

  group('merge', () {
    test('concatenates page counts', () async {
      final Uint8List a = await buildPdf(2, title: 'A');
      final Uint8List b = await buildPdf(3, title: 'B');

      final Uint8List merged = await ops.merge(<Uint8List>[a, b]);

      expect(await ops.pageCount(merged), 5);
    });

    test('returns the single input unchanged', () async {
      final Uint8List only = await buildPdf(2);
      expect(await ops.merge(<Uint8List>[only]), same(only));
    });

    test('rejects an empty list', () {
      expect(
        () => ops.merge(<Uint8List>[]),
        throwsA(isA<ImageProcessingException>()),
      );
    });
  });

  group('extractPages', () {
    test('keeps only the requested pages, in order', () async {
      final Uint8List source = await buildPdf(5);

      final Uint8List extracted = await ops.extractPages(
        document: source,
        pageNumbers: <int>[4, 2],
      );

      expect(await ops.pageCount(extracted), 2);
    });

    test('a repeated page number duplicates that page', () async {
      final Uint8List source = await buildPdf(2);

      final Uint8List result = await ops.extractPages(
        document: source,
        pageNumbers: <int>[1, 1, 2],
      );

      expect(await ops.pageCount(result), 3);
    });

    test('omitting a page number deletes that page', () async {
      final Uint8List source = await buildPdf(4);

      final Uint8List result = await ops.extractPages(
        document: source,
        pageNumbers: <int>[1, 3, 4],
      );

      expect(await ops.pageCount(result), 3);
    });

    test('rejects a page number outside the document', () async {
      final Uint8List source = await buildPdf(2);

      expect(
        () => ops.extractPages(document: source, pageNumbers: <int>[5]),
        throwsA(isA<ImageProcessingException>()),
      );
      expect(
        () => ops.extractPages(document: source, pageNumbers: <int>[0]),
        throwsA(isA<ImageProcessingException>()),
      );
    });

    test('rejects an empty selection', () async {
      final Uint8List source = await buildPdf(2);
      expect(
        () => ops.extractPages(document: source, pageNumbers: <int>[]),
        throwsA(isA<ImageProcessingException>()),
      );
    });
  });

  group('splitIntoPages', () {
    test('produces one single-page document per page', () async {
      final List<Uint8List> parts = await ops.splitIntoPages(
        await buildPdf(3),
      );

      expect(parts.length, 3);
      for (final Uint8List part in parts) {
        expect(await ops.pageCount(part), 1);
      }
    });
  });

  group('canOpen', () {
    test('accepts a real PDF and rejects rubbish', () async {
      expect(await ops.canOpen(await buildPdf(1)), isTrue);
      expect(
        await ops.canOpen(Uint8List.fromList(<int>[0, 1, 2, 3])),
        isFalse,
      );
    });
  });
}
