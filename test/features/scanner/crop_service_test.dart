import 'dart:math' as math;
import 'dart:typed_data';

import 'package:drivescan/core/exceptions/app_exception.dart';
import 'package:drivescan/features/scanner/domain/entities/crop_points.dart';
import 'package:drivescan/features/scanner/services/crop_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

/// A test image whose colour encodes position: red rises with x, green with y.
/// Any geometric error then shows up as a wrong colour at a known coordinate,
/// which is far easier to diagnose than "the output looks off".
Uint8List _positionEncodedImage({int size = 200}) {
  final img.Image image = img.Image(width: size, height: size);
  for (int y = 0; y < size; y++) {
    for (int x = 0; x < size; x++) {
      image.setPixelRgb(
        x,
        y,
        (x * 255 / (size - 1)).round(),
        (y * 255 / (size - 1)).round(),
        0,
      );
    }
  }
  return Uint8List.fromList(img.encodeJpg(image));
}

img.Image _decode(Uint8List bytes) => img.decodeImage(bytes)!;

void main() {
  const CropService service = CropService();

  group('warpToRectangle geometry', () {
    test('a full-frame quad reproduces the source', () async {
      final Uint8List source = _positionEncodedImage();

      final Uint8List result = await service.warpToRectangle(
        imageBytes: source,
        points: CropPoints.full,
      );
      final img.Image output = _decode(result);

      expect(output.width, closeTo(200, 2));
      expect(output.height, closeTo(200, 2));

      // Corners keep their encoded position. JPEG is lossy, so the tolerance
      // is generous; a transform error would be off by tens, not ones.
      expect(output.getPixel(2, 2).r, closeTo(0, 12));
      expect(output.getPixel(output.width - 3, 2).r, closeTo(255, 12));
      expect(output.getPixel(2, output.height - 3).g, closeTo(255, 12));
    });

    test('an inset quad crops to the requested region', () async {
      final Uint8List source = _positionEncodedImage();

      // Take the middle half of the image.
      const CropPoints quad = CropPoints(
        topLeft: NormalizedPoint(x: 0.25, y: 0.25),
        topRight: NormalizedPoint(x: 0.75, y: 0.25),
        bottomRight: NormalizedPoint(x: 0.75, y: 0.75),
        bottomLeft: NormalizedPoint(x: 0.25, y: 0.75),
      );

      final img.Image output = _decode(
        await service.warpToRectangle(imageBytes: source, points: quad),
      );

      // Half of a 200px image.
      expect(output.width, closeTo(100, 3));
      expect(output.height, closeTo(100, 3));

      // Top-left of the output should be source (0.25, 0.25) → ~64 in both.
      expect(output.getPixel(2, 2).r, closeTo(64, 15));
      expect(output.getPixel(2, 2).g, closeTo(64, 15));

      // Bottom-right should be source (0.75, 0.75) → ~191.
      final img.Pixel bottomRight = output.getPixel(
        output.width - 3,
        output.height - 3,
      );
      expect(bottomRight.r, closeTo(191, 15));
      expect(bottomRight.g, closeTo(191, 15));
    });

    test('a trapezoid is straightened, not merely cropped', () async {
      final Uint8List source = _positionEncodedImage();

      // Narrow at the top, wide at the bottom — a page photographed from low
      // down. Under a corner-lerp this comes out with a curved gradient; under
      // a true homography the midpoint lands where the maths says it should.
      const CropPoints trapezoid = CropPoints(
        topLeft: NormalizedPoint(x: 0.3, y: 0.1),
        topRight: NormalizedPoint(x: 0.7, y: 0.1),
        bottomRight: NormalizedPoint(x: 0.9, y: 0.9),
        bottomLeft: NormalizedPoint(x: 0.1, y: 0.9),
      );

      final img.Image output = _decode(
        await service.warpToRectangle(imageBytes: source, points: trapezoid),
      );

      // Each output corner must carry the colour of the source corner it came
      // from. This is the check that fails under an affine approximation.
      expect(output.getPixel(2, 2).r, closeTo(0.3 * 255, 20));
      expect(output.getPixel(output.width - 3, 2).r, closeTo(0.7 * 255, 20));
      expect(output.getPixel(2, output.height - 3).r, closeTo(0.1 * 255, 20));
      expect(
        output.getPixel(output.width - 3, output.height - 3).r,
        closeTo(0.9 * 255, 20),
      );
    });

    test('output is capped at maxOutputDimension', () async {
      final Uint8List large = _positionEncodedImage(size: 3000);

      final img.Image output = _decode(
        await service.warpToRectangle(
          imageBytes: large,
          points: CropPoints.full,
        ),
      );

      expect(output.width, lessThanOrEqualTo(CropService.maxOutputDimension));
      expect(output.height, lessThanOrEqualTo(CropService.maxOutputDimension));
    });

    test(
      'rejects a self-intersecting quad rather than emitting a bow-tie',
      () async {
        // topRight and topLeft swapped: the classic result of dragging one
        // handle past another.
        const CropPoints crossed = CropPoints(
          topLeft: NormalizedPoint(x: 0.9, y: 0.1),
          topRight: NormalizedPoint(x: 0.1, y: 0.1),
          bottomRight: NormalizedPoint(x: 0.9, y: 0.9),
          bottomLeft: NormalizedPoint(x: 0.1, y: 0.9),
        );

        expect(
          () => service.warpToRectangle(
            imageBytes: _positionEncodedImage(),
            points: crossed,
          ),
          throwsA(isA<ImageProcessingException>()),
        );
      },
    );

    test('rejects undecodable bytes', () async {
      expect(
        () => service.warpToRectangle(
          imageBytes: Uint8List.fromList(<int>[1, 2, 3, 4]),
          points: CropPoints.full,
        ),
        throwsA(isA<ImageProcessingException>()),
      );
    });
  });

  group('CropPoints', () {
    test('full frame is recognised so the warp can be skipped', () {
      expect(CropPoints.full.isFullFrame, isTrue);
      expect(CropPoints.inset().isFullFrame, isFalse);
    });

    test('normalize reorders corners dragged out of sequence', () {
      const CropPoints crossed = CropPoints(
        topLeft: NormalizedPoint(x: 0.9, y: 0.1),
        topRight: NormalizedPoint(x: 0.1, y: 0.1),
        bottomRight: NormalizedPoint(x: 0.9, y: 0.9),
        bottomLeft: NormalizedPoint(x: 0.1, y: 0.9),
      );

      final CropPoints fixed = crossed.normalized();

      expect(fixed.isValid, isTrue);
      expect(fixed.topLeft.x, lessThan(fixed.topRight.x));
      expect(fixed.topLeft.y, lessThan(fixed.bottomLeft.y));
    });

    group('near 45°', () {
      // A square of half-diagonal 0.4 about the image centre, rotated so its
      // first corner sits at [degrees] measured clockwise from due-left.
      // At exactly 0 the first corner is due-left of the centroid: the point
      // where atan2 wraps from -π to +π and the old sort flipped the output.
      CropPoints rotatedSquare(double degrees) {
        NormalizedPoint corner(double offsetDegrees) {
          final double radians =
              (180 + degrees + offsetDegrees) * math.pi / 180;
          return NormalizedPoint(
            x: 0.5 + 0.4 * math.cos(radians),
            y: 0.5 + 0.4 * math.sin(radians),
          );
        }

        // Ascending angle with +y down is clockwise on screen.
        return CropPoints(
          topLeft: corner(0),
          topRight: corner(90),
          bottomRight: corner(180),
          bottomLeft: corner(270),
        );
      }

      void expectSameLabels(CropPoints actual, CropPoints expected) {
        for (int i = 0; i < 4; i++) {
          expect(actual.corners[i].x, closeTo(expected.corners[i].x, 1e-12));
          expect(actual.corners[i].y, closeTo(expected.corners[i].y, 1e-12));
        }
      }

      test('a correctly labelled quad keeps its labels either side of 45°', () {
        for (final double jitter in <double>[-1, -0.001, 0, 0.001, 1]) {
          final CropPoints quad = rotatedSquare(jitter);
          final CropPoints result = quad.normalized();

          expect(result.isValid, isTrue, reason: 'jitter $jitter');
          expectSameLabels(result, quad);
        }
      });

      test('a scrambled diamond resolves to one deterministic labelling', () {
        final CropPoints square = rotatedSquare(0);
        // Same four points, labelled as a bow-tie so the input labelling is
        // unusable and the geometric rule has to decide.
        final CropPoints scrambled = CropPoints(
          topLeft: square.topLeft,
          topRight: square.bottomRight,
          bottomRight: square.topRight,
          bottomLeft: square.bottomLeft,
        );

        final CropPoints result = scrambled.normalized();

        expect(result.isValid, isTrue);
        // Exact tie between "left corner is top-left" and "top corner is
        // top-left": resolved to the leftmost.
        expect(result.topLeft.x, closeTo(0.1, 1e-9));
        expect(result.topLeft.y, closeTo(0.5, 1e-9));
        expect(result.topRight.y, closeTo(0.1, 1e-9));
      });

      test('output is always a clockwise permutation of the input', () {
        for (final double degrees in <double>[
          -3,
          -0.5,
          -1e-7,
          0,
          1e-7,
          0.5,
          3,
        ]) {
          final CropPoints square = rotatedSquare(degrees);
          final CropPoints scrambled = CropPoints(
            topLeft: square.bottomRight,
            topRight: square.topLeft,
            bottomRight: square.bottomLeft,
            bottomLeft: square.topRight,
          );

          final CropPoints result = scrambled.normalized();

          expect(result.isValid, isTrue, reason: '$degrees°');
          expect(
            result.corners.toSet(),
            square.corners.toSet(),
            reason: 'no corner may be dropped or duplicated',
          );
        }
      });
    });

    test('rejects a collapsed quad', () {
      const CropPoints collapsed = CropPoints(
        topLeft: NormalizedPoint(x: 0.5, y: 0.5),
        topRight: NormalizedPoint(x: 0.51, y: 0.5),
        bottomRight: NormalizedPoint(x: 0.51, y: 0.51),
        bottomLeft: NormalizedPoint(x: 0.5, y: 0.51),
      );

      expect(collapsed.isValid, isFalse);
    });

    test('clamps corners dragged outside the image', () {
      const NormalizedPoint outside = NormalizedPoint(x: 1.4, y: -0.3);
      final NormalizedPoint clamped = outside.clamped();

      expect(clamped.x, 1.0);
      expect(clamped.y, 0.0);
    });
  });
}
