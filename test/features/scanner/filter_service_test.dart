import 'package:drivescan/features/scanner/domain/entities/scan_filter.dart';
import 'package:drivescan/features/scanner/services/filter_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

/// A washed-out page: mid-grey "paper" with slightly darker "ink", the way a
/// document photographed in poor light actually arrives. Nothing near black or
/// white, so any filter that fails to stretch the range shows up immediately.
img.Image _lowContrastDocument({int size = 64}) {
  final img.Image image = img.Image(width: size, height: size);
  for (int y = 0; y < size; y++) {
    for (int x = 0; x < size; x++) {
      final bool isInk = (y ~/ 6).isEven && x > size * 0.2 && x < size * 0.8;
      final int value = isInk ? 96 : 150;
      image.setPixelRgb(x, y, value, value, value);
    }
  }
  return image;
}

/// Luminance range actually present in the image.
(int, int) _range(img.Image image) {
  int min = 255;
  int max = 0;
  for (final img.Pixel pixel in image) {
    final int luminance = pixel.luminance.round();
    if (luminance < min) {
      min = luminance;
    }
    if (luminance > max) {
      max = luminance;
    }
  }
  return (min, max);
}

void main() {
  group('applyScanFilter', () {
    test('original is a pass-through', () {
      final img.Image source = _lowContrastDocument();
      final img.Image result = applyScanFilter(source, ScanFilter.original);

      expect(result.width, source.width);
      expect(_range(result), _range(source));
    });

    test('every filter returns an image of unchanged dimensions', () {
      final img.Image source = _lowContrastDocument();

      for (final ScanFilter filter in ScanFilter.values) {
        final img.Image result = applyScanFilter(source, filter);
        expect(result.width, source.width, reason: filter.name);
        expect(result.height, source.height, reason: filter.name);
      }
    });

    test('magic color widens a washed-out range toward full scale', () {
      final img.Image source = _lowContrastDocument();
      final (int sourceMin, int sourceMax) = _range(source);

      final img.Image result = applyScanFilter(source, ScanFilter.magicColor);
      final (int resultMin, int resultMax) = _range(result);

      expect(
        resultMax - resultMin,
        greaterThan(sourceMax - sourceMin),
        reason: 'the whole point of the filter is contrast recovery',
      );
      // Paper should end up genuinely light, not merely lighter.
      expect(resultMax, greaterThan(220));
    });

    test('black & white produces only two values', () {
      final img.Image result = applyScanFilter(
        _lowContrastDocument(),
        ScanFilter.blackWhite,
      );

      final Set<int> values = <int>{
        for (final img.Pixel pixel in result) pixel.r.round(),
      };

      expect(values, <int>{0, 255});
    });

    test('black & white keeps the ink, rather than flattening to one tone', () {
      // Otsu on a two-population image must find the split between them. A
      // result that is entirely black or entirely white means the threshold
      // landed outside the data.
      final img.Image result = applyScanFilter(
        _lowContrastDocument(),
        ScanFilter.blackWhite,
      );

      int dark = 0;
      int light = 0;
      for (final img.Pixel pixel in result) {
        if (pixel.r < 128) {
          dark++;
        } else {
          light++;
        }
      }

      expect(dark, greaterThan(0));
      expect(light, greaterThan(0));
    });

    test('grayscale and receipt are monochrome', () {
      for (final ScanFilter filter in <ScanFilter>[
        ScanFilter.grayscale,
        ScanFilter.receipt,
        ScanFilter.blackWhite,
      ]) {
        final img.Image result = applyScanFilter(
          _lowContrastDocument(),
          filter,
        );
        for (final img.Pixel pixel in result) {
          expect(pixel.r, pixel.g, reason: filter.name);
          expect(pixel.g, pixel.b, reason: filter.name);
        }
        expect(filter.isMonochrome, isTrue, reason: filter.name);
      }
    });

    test('a flat image survives instead of turning to noise', () {
      // A blank page or a lens-cap shot has zero range. The percentile stretch
      // would divide by zero without its guard.
      final img.Image flat = img.Image(width: 16, height: 16);
      for (final img.Pixel pixel in flat) {
        pixel.setRgb(128, 128, 128);
      }

      for (final ScanFilter filter in ScanFilter.values) {
        final img.Image result = applyScanFilter(flat, filter);
        expect(result.width, 16, reason: filter.name);
        for (final img.Pixel pixel in result) {
          expect(pixel.r.isFinite, isTrue, reason: filter.name);
        }
      }
    });
  });
}
