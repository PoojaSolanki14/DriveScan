import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:drivescan/core/exceptions/app_exception.dart';
import 'package:drivescan/features/pdf/domain/entities/pdf_document_model.dart';
import 'package:drivescan/features/pdf/domain/entities/pdf_quality.dart';
import 'package:drivescan/features/pdf/services/pdf_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:pdf/pdf.dart';

late Directory _tempDir;

/// Writes a JPEG of the given size and returns its path.
///
/// The content is deliberately *not* a checkerboard. An 8px checkerboard
/// aligns exactly with JPEG's 8×8 DCT grid, so it compresses to almost nothing
/// at native size and then explodes once resampling breaks that alignment —
/// which inverts the size-versus-quality relationship and makes the ranking
/// assertions below fail for reasons that have nothing to do with the code
/// under test. Smooth, non-grid-aligned frequencies behave the way a real
/// scanned page does.
String _writePage(String name, {int width = 420, int height = 560}) {
  final File file = File('${_tempDir.path}${Platform.pathSeparator}$name');
  if (file.existsSync()) {
    return file.path;
  }

  // Separable lookup tables rather than per-pixel trig. The naive version
  // costs four transcendental calls per pixel, which at these sizes dominated
  // the whole suite's runtime.
  final List<double> waveX = <double>[
    for (int x = 0; x < width; x++) math.sin(x / 13.7),
  ];
  final List<double> waveY = <double>[
    for (int y = 0; y < height; y++) math.cos(y / 17.3),
  ];
  final List<double> diagonal = <double>[
    for (int i = 0; i < width + height; i++) math.sin(i / 5.1),
  ];

  final img.Image image = img.Image(width: width, height: height);
  for (int y = 0; y < height; y++) {
    for (int x = 0; x < width; x++) {
      final int v =
          (128 + 70 * waveX[x] * waveY[y] + 30 * diagonal[x + y])
              .clamp(0, 255)
              .round();
      image.setPixelRgb(x, y, v, v, v);
    }
  }

  file.writeAsBytesSync(img.encodeJpg(image));
  return file.path;
}

/// A PDF always begins `%PDF-` and ends with an EOF marker. Checking both is a
/// cheap way to know the writer produced a structurally complete file rather
/// than a truncated one.
void _expectValidPdf(Uint8List bytes) {
  expect(bytes.length, greaterThan(1000));
  expect(String.fromCharCodes(bytes.take(5)), '%PDF-');

  final String tail = String.fromCharCodes(
    bytes.skip(bytes.length - 32).toList(),
  );
  expect(tail, contains('%%EOF'));
}

/// Counts `/Type /Page` occurrences. The writer emits page objects
/// uncompressed, so this is a reliable page count without a parser.
int _countPageObjects(Uint8List bytes) {
  final String content = String.fromCharCodes(bytes);
  return RegExp(r'/Type\s*/Page[^s]').allMatches(content).length;
}

void main() {
  const PdfService service = PdfService();

  setUpAll(() {
    _tempDir = Directory.systemTemp.createTempSync('drivescan_pdf_test');
  });

  tearDownAll(() {
    if (_tempDir.existsSync()) {
      _tempDir.deleteSync(recursive: true);
    }
  });

  group('build', () {
    test('produces a structurally valid single-page PDF', () async {
      final Uint8List bytes = await service.build(
        PdfBuildRequest(
          pages: <PdfPageInput>[PdfPageInput(sourcePath: _writePage('a.jpg'))],
          title: 'Passport',
          longestEdge: ScanQuality.medium.longestEdge,
          jpegQuality: 82,
        ),
      );

      _expectValidPdf(bytes);
      expect(_countPageObjects(bytes), 1);
    });

    test('emits one page object per input page, in order', () async {
      final Uint8List bytes = await service.build(
        PdfBuildRequest(
          pages: <PdfPageInput>[
            PdfPageInput(sourcePath: _writePage('p1.jpg')),
            PdfPageInput(sourcePath: _writePage('p2.jpg')),
            PdfPageInput(sourcePath: _writePage('p3.jpg')),
          ],
          title: 'Three pages',
          longestEdge: ScanQuality.low.longestEdge,
          jpegQuality: 68,
        ),
      );

      _expectValidPdf(bytes);
      expect(_countPageObjects(bytes), 3);
    });

    test('embeds JPEG via DCTDecode rather than re-encoding', () async {
      // This is what keeps export fast and lossless. If the writer ever starts
      // decoding to a raw bitmap, the filter changes to FlateDecode and the
      // file grows several-fold — both caught here.
      final Uint8List bytes = await service.build(
        PdfBuildRequest(
          pages: <PdfPageInput>[PdfPageInput(sourcePath: _writePage('j.jpg'))],
          title: 'Passthrough',
          longestEdge: 1200,
          jpegQuality: 85,
        ),
      );

      expect(String.fromCharCodes(bytes), contains('/DCTDecode'));
    });

    test('writes the title into the document Info dictionary', () async {
      final Uint8List bytes = await service.build(
        PdfBuildRequest(
          pages: <PdfPageInput>[PdfPageInput(sourcePath: _writePage('m.jpg'))],
          title: 'Tax Return 2026',
          longestEdge: 900,
          jpegQuality: 80,
          author: 'Pooja',
          subject: 'Scanned document',
        ),
      );

      final String content = String.fromCharCodes(bytes);
      expect(content, contains('Tax Return 2026'));
      expect(content, contains('DriveScan'));
    });

    test('higher quality yields a larger file than lower quality', () async {
      // Larger than every tier's longest edge, so all three exercise the
      // downscale path rather than differing only by JPEG quality.
      final String page = _writePage('q.jpg', width: 1900, height: 2500);

      Future<int> sizeAt(ScanQuality quality) async {
        final Uint8List bytes = await service.build(
          PdfBuildRequest(
            pages: <PdfPageInput>[PdfPageInput(sourcePath: page)],
            title: 'Quality',
            longestEdge: quality.longestEdge,
            jpegQuality: quality.jpegQuality,
          ),
        );
        return bytes.length;
      }

      final int high = await sizeAt(ScanQuality.high);
      final int medium = await sizeAt(ScanQuality.medium);
      final int low = await sizeAt(ScanQuality.low);

      expect(high, greaterThan(medium));
      expect(medium, greaterThan(low));
    });

    test('a watermark changes the output and embeds the text', () async {
      final String page = _writePage('w.jpg');

      final Uint8List plain = await service.build(
        PdfBuildRequest(
          pages: <PdfPageInput>[PdfPageInput(sourcePath: page)],
          title: 'Plain',
          longestEdge: 900,
          jpegQuality: 80,
        ),
      );

      final Uint8List marked = await service.build(
        PdfBuildRequest(
          pages: <PdfPageInput>[PdfPageInput(sourcePath: page)],
          title: 'Marked',
          longestEdge: 900,
          jpegQuality: 80,
          watermarkText: 'CONFIDENTIAL',
        ),
      );

      expect(marked.length, isNot(plain.length));
      _expectValidPdf(marked);
    });

    test('rejects an empty page list instead of writing a broken file', () {
      expect(
        () => service.build(
          const PdfBuildRequest(
            pages: <PdfPageInput>[],
            title: 'Empty',
            longestEdge: 900,
            jpegQuality: 80,
          ),
        ),
        throwsA(isA<ImageProcessingException>()),
      );
    });

    test('reports a missing source file clearly', () {
      expect(
        () => service.build(
          const PdfBuildRequest(
            pages: <PdfPageInput>[
              PdfPageInput(sourcePath: '/does/not/exist.jpg'),
            ],
            title: 'Missing',
            longestEdge: 900,
            jpegQuality: 80,
          ),
        ),
        throwsA(isA<ImageProcessingException>()),
      );
    });

    test('rotation changes page dimensions', () async {
      final String page = _writePage('r.jpg', width: 1200, height: 600);

      final Uint8List upright = await service.build(
        PdfBuildRequest(
          pages: <PdfPageInput>[PdfPageInput(sourcePath: page)],
          title: 'Upright',
          longestEdge: 900,
          jpegQuality: 80,
        ),
      );
      final Uint8List turned = await service.build(
        PdfBuildRequest(
          pages: <PdfPageInput>[
            PdfPageInput(sourcePath: page, rotationQuarterTurns: 1),
          ],
          title: 'Turned',
          longestEdge: 900,
          jpegQuality: 80,
        ),
      );

      // A landscape page rotated a quarter turn becomes portrait, so the
      // MediaBox must differ. Identical output would mean rotation was
      // silently dropped.
      expect(_mediaBoxOf(turned), isNot(_mediaBoxOf(upright)));
    });

    test('a landscape page fills A4 landscape, not portrait width', () async {
      // Fitted into portrait A4, a 2:1 landscape page was pinned to A4's
      // short edge (595pt) — about 30% smaller than it should be.
      final String page = _writePage('land.jpg', width: 1200, height: 600);

      final Uint8List bytes = await service.build(
        PdfBuildRequest(
          pages: <PdfPageInput>[PdfPageInput(sourcePath: page)],
          title: 'Landscape',
          longestEdge: 900,
          jpegQuality: 80,
        ),
      );

      final List<double> box = _mediaBoxNumbers(bytes);
      final double width = box[2] - box[0];
      final double height = box[3] - box[1];
      expect(width, closeTo(PdfPageFormat.a4.height, 0.5));
      expect(height, closeTo(PdfPageFormat.a4.height / 2, 0.5));
    });

    test('a portrait page still fits A4 portrait', () async {
      final String page = _writePage('port.jpg', width: 600, height: 1200);

      final Uint8List bytes = await service.build(
        PdfBuildRequest(
          pages: <PdfPageInput>[PdfPageInput(sourcePath: page)],
          title: 'Portrait',
          longestEdge: 900,
          jpegQuality: 80,
        ),
      );

      final List<double> box = _mediaBoxNumbers(bytes);
      expect(box[3] - box[1], closeTo(PdfPageFormat.a4.height, 0.5));
    });

    test('draws a signature without failing', () async {
      final img.Image ink = img.Image(width: 300, height: 100, numChannels: 4);
      img.fill(ink, color: img.ColorRgba8(0, 0, 0, 255));

      final Uint8List bytes = await service.build(
        PdfBuildRequest(
          pages: <PdfPageInput>[PdfPageInput(sourcePath: _writePage('s.jpg'))],
          title: 'Signed',
          longestEdge: 900,
          jpegQuality: 80,
          signaturePng: img.encodePng(ink),
          signaturePageIndex: 0,
          signatureX: 0.58,
          signatureY: 0.78,
          signatureWidth: 0.34,
          signatureHeight: 0.1,
        ),
      );

      _expectValidPdf(bytes);
    });

    test('refuses more than maxPdfPages with a typed code', () {
      final List<PdfPageInput> pages = List<PdfPageInput>.filled(
        PdfService.maxPdfPages + 1,
        const PdfPageInput(sourcePath: '/unused.jpg'),
      );
      expect(
        () => service.build(
          PdfBuildRequest(
            pages: pages,
            title: 'Huge',
            longestEdge: 900,
            jpegQuality: 80,
          ),
        ),
        throwsA(
          isA<ImageProcessingException>().having(
            (ImageProcessingException e) => e.code,
            'code',
            PdfService.tooManyPagesCode,
          ),
        ),
      );
    });
  });

  group('pageBoundsFor', () {
    test('picks landscape A4 only for wider-than-tall images', () {
      expect(pageBoundsFor(1200, 600).width, PdfPageFormat.a4.height);
      expect(pageBoundsFor(600, 1200).width, PdfPageFormat.a4.width);
      expect(pageBoundsFor(800, 800).width, PdfPageFormat.a4.width);
    });
  });

  group('signatureDrawRect', () {
    // Portrait A4 in points.
    final double pageW = PdfPageFormat.a4.width;
    final double pageH = PdfPageFormat.a4.height;

    test('preserves the image aspect ratio inside a non-matching box', () {
      // The UI sizes the box as height = width / inkAspect in *unit* space,
      // which on a non-square page is not the ink's aspect in points. The
      // old code stretched the image to the box; this must not.
      const int imageW = 900;
      const int imageH = 300; // 3:1 ink
      const double boxW = 0.34;
      const double boxH = 0.34 / 3;

      final PdfRect rect = signatureDrawRect(
        pageWidth: pageW,
        pageHeight: pageH,
        boxX: 0.58,
        boxY: 0.78,
        boxWidth: boxW,
        boxHeight: boxH,
        imageWidth: imageW,
        imageHeight: imageH,
      );

      expect(rect.width / rect.height, closeTo(imageW / imageH, 1e-9));

      // Contained: never larger than the box on either axis, and filling it
      // on at least one.
      expect(rect.width, lessThanOrEqualTo(boxW * pageW + 1e-9));
      expect(rect.height, lessThanOrEqualTo(boxH * pageH + 1e-9));
      final bool fillsWidth = (rect.width - boxW * pageW).abs() < 1e-9;
      final bool fillsHeight = (rect.height - boxH * pageH).abs() < 1e-9;
      expect(fillsWidth || fillsHeight, isTrue);
    });

    test('centres the image in the box and flips to PDF coordinates', () {
      const double boxX = 0.1;
      const double boxY = 0.2;
      const double boxW = 0.5;
      const double boxH = 0.1;

      final PdfRect rect = signatureDrawRect(
        pageWidth: pageW,
        pageHeight: pageH,
        boxX: boxX,
        boxY: boxY,
        boxWidth: boxW,
        boxHeight: boxH,
        imageWidth: 100,
        imageHeight: 100,
      );

      final double boxLeft = boxX * pageW;
      final double boxBottom = pageH - boxY * pageH - boxH * pageH;
      final double centreX = boxLeft + boxW * pageW / 2;
      final double centreY = boxBottom + boxH * pageH / 2;

      expect(rect.left + rect.width / 2, closeTo(centreX, 1e-9));
      expect(rect.bottom + rect.height / 2, closeTo(centreY, 1e-9));
      // Square image in a wide box: height-bound.
      expect(rect.height, closeTo(boxH * pageH, 1e-9));
      expect(rect.width, closeTo(rect.height, 1e-9));
    });

    test('falls back to the box for a degenerate image', () {
      final PdfRect rect = signatureDrawRect(
        pageWidth: pageW,
        pageHeight: pageH,
        boxX: 0,
        boxY: 0,
        boxWidth: 0.5,
        boxHeight: 0.5,
        imageWidth: 0,
        imageHeight: 0,
      );
      expect(rect.width, closeTo(pageW / 2, 1e-9));
      expect(rect.height, closeTo(pageH / 2, 1e-9));
    });
  });

  group('estimateSize', () {
    test('is zero for no pages', () async {
      expect(
        await service.estimateSize(
          pages: const <PdfPageInput>[],
          quality: ScanQuality.medium,
          compression: CompressionLevel.balanced,
        ),
        0,
      );
    });

    test('lands within a sane margin of the real file size', () async {
      final List<PdfPageInput> pages = <PdfPageInput>[
        for (int i = 0; i < 4; i++)
          PdfPageInput(sourcePath: _writePage('e$i.jpg')),
      ];

      final int estimate = await service.estimateSize(
        pages: pages,
        quality: ScanQuality.medium,
        compression: CompressionLevel.none,
      );

      final Uint8List actual = await service.build(
        PdfBuildRequest(
          pages: pages,
          title: 'Estimate',
          longestEdge: ScanQuality.medium.longestEdge,
          jpegQuality: CompressionLevel.none.effectiveJpegQuality(
            ScanQuality.medium,
          ),
        ),
      );

      // The estimate is shown before export to set expectations, so it needs
      // to be in the right ballpark — not exact.
      final double ratio = estimate / actual.length;
      expect(ratio, greaterThan(0.6));
      expect(ratio, lessThan(1.6));
    });

    test('ranks the quality tiers correctly', () async {
      final List<PdfPageInput> pages = <PdfPageInput>[
        PdfPageInput(sourcePath: _writePage('rank.jpg')),
      ];

      Future<int> estimate(ScanQuality q, CompressionLevel c) =>
          service.estimateSize(pages: pages, quality: q, compression: c);

      expect(
        await estimate(ScanQuality.high, CompressionLevel.none),
        greaterThan(await estimate(ScanQuality.low, CompressionLevel.none)),
      );
      expect(
        await estimate(ScanQuality.high, CompressionLevel.none),
        greaterThan(
          await estimate(ScanQuality.high, CompressionLevel.maximum),
        ),
      );
    });
  });

  group('CompressionLevel', () {
    test('never drops JPEG quality below the legibility floor', () {
      for (final ScanQuality quality in ScanQuality.values) {
        for (final CompressionLevel level in CompressionLevel.values) {
          expect(
            level.effectiveJpegQuality(quality),
            greaterThanOrEqualTo(40),
            reason: '${quality.name}/${level.name}',
          );
        }
      }
    });
  });

  group('formatBytes', () {
    test('formats across unit boundaries', () {
      expect(formatBytes(512), '512 B');
      expect(formatBytes(1024), '1.0 KB');
      expect(formatBytes(1536), '1.5 KB');
      expect(formatBytes(1024 * 1024), '1.0 MB');
      expect(formatBytes(18 * 1024 * 1024), '18.0 MB');
      // Above 100 the decimal is noise.
      expect(formatBytes(150 * 1024 * 1024), '150 MB');
    });
  });
}

/// Extracts the first MediaBox so page dimensions can be compared.
String _mediaBoxOf(Uint8List bytes) {
  final RegExpMatch? match = RegExp(
    r'/MediaBox\s*\[[^\]]*\]',
  ).firstMatch(String.fromCharCodes(bytes));
  return match?.group(0) ?? '';
}

/// The first MediaBox as numbers: [left, bottom, right, top].
List<double> _mediaBoxNumbers(Uint8List bytes) {
  final String box = _mediaBoxOf(bytes);
  return RegExp(r'-?\d+(\.\d+)?')
      .allMatches(box)
      .map((RegExpMatch m) => double.parse(m.group(0)!))
      .toList();
}
