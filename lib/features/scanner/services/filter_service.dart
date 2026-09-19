import 'dart:math' as math;

import 'package:drivescan/features/scanner/domain/entities/scan_filter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image/image.dart' as img;

/// Document enhancement filters.
///
/// The functions here are top-level and operate in place on a decoded
/// [img.Image] so the render pipeline can chain rotate → filter → resize
/// inside a single isolate hop, rather than shipping a multi-megabyte bitmap
/// back and forth between each step.
///
/// Everything is written against a histogram of the actual image rather than
/// fixed constants. A hard-coded contrast curve looks right on the one photo
/// it was tuned against and wrong on a dim receipt; deriving black and white
/// points per image is what makes "Magic Color" hold up across a real range of
/// lighting.
class FilterService {
  const FilterService();

  /// Applies [filter] to [source], returning a new image.
  img.Image apply(img.Image source, ScanFilter filter) =>
      applyScanFilter(source, filter);
}

/// Top-level so it is callable from inside an isolate body.
img.Image applyScanFilter(img.Image source, ScanFilter filter) {
  return switch (filter) {
    ScanFilter.original => source,
    ScanFilter.magicColor => _magicColor(source),
    ScanFilter.blackWhite => _blackWhite(source),
    ScanFilter.grayscale => _grayscale(source),
    ScanFilter.photo => _photo(source),
    ScanFilter.receipt => _receipt(source),
    ScanFilter.highContrast => _highContrast(source),
  };
}

// -----------------------------------------------------------------------------
// Filters
// -----------------------------------------------------------------------------

/// The document default: paper goes white, ink stays dark, colour survives.
///
/// Per-channel auto-levelling doubles as a white balance — it independently
/// stretches R, G and B to full range, which removes the warm cast of indoor
/// light and the grey cast of shadow without a dedicated white-balance pass.
img.Image _magicColor(img.Image source) {
  final img.Image out = _autoLevelPerChannel(source, lowPercent: 0.5);
  return _adjust(out, contrast: 1.15, saturation: 1.05, gamma: 0.95);
}

/// Wrapper around [img.adjustColor] that avoids two of its sharp edges.
///
/// First, `adjustColor` mutates the image it is handed and returns that same
/// instance. Passing a caller's image straight in silently corrupts it, which
/// matters here because the filter carousel renders several filters from one
/// decode.
///
/// Second, it applies contrast *before* gamma within a single pass, with no
/// clamp between. Contrast is `0.5 * (1 - c) + v * c`, so with `c > 1` a black
/// pixel goes negative — and the gamma step is `pow(v, gamma)`, which returns
/// NaN for a negative base and a fractional exponent. That NaN survives the
/// final clamp and lands as pure white, turning an entire image to a white
/// rectangle. Splitting the two into separate calls clamps to `0..1` in
/// between, because each call clamps on the way out.
img.Image _adjust(
  img.Image source, {
  num? contrast,
  num? saturation,
  num? gamma,
}) {
  img.Image out = source.clone();
  if (contrast != null || saturation != null) {
    out = img.adjustColor(out, contrast: contrast, saturation: saturation);
  }
  if (gamma != null) {
    out = img.adjustColor(out, gamma: gamma);
  }
  return out;
}

/// Two-tone via Otsu's method.
///
/// Otsu picks the threshold that best separates the image's own two luminance
/// populations, so it adapts to a grey photocopy and a bright white page
/// alike. A fixed threshold blows out one and fills in the other.
img.Image _blackWhite(img.Image source) {
  // _autoLevelLuminance already returns a fresh image, so grayscale's
  // in-place mutation lands on that copy rather than the caller's.
  final img.Image gray = img.grayscale(_autoLevelLuminance(source));
  final int threshold = _otsuThreshold(gray);

  for (final img.Pixel pixel in gray) {
    final int value = pixel.r <= threshold ? 0 : 255;
    pixel.setRgb(value, value, value);
  }
  return gray;
}

img.Image _grayscale(img.Image source) =>
    img.grayscale(_autoLevelLuminance(source));

/// Gentle correction for pages that are mostly photographic.
img.Image _photo(img.Image source) =>
    _adjust(source, contrast: 1.08, saturation: 1.12, gamma: 0.98);

/// Thermal receipts are low-contrast, often yellowed, and the paper is rarely
/// white. Aggressive levelling plus a gamma lift pushes the background to
/// white without eating the faint print.
img.Image _receipt(img.Image source) {
  // grayscale mutates in place, so it gets a copy rather than the caller's.
  final img.Image gray = img.grayscale(source.clone());
  final img.Image levelled = _autoLevelLuminance(
    gray,
    lowPercent: 5.0,
    highPercent: 90.0,
  );
  return _adjust(levelled, contrast: 1.5, gamma: 0.85);
}

/// For faded originals and pencil.
img.Image _highContrast(img.Image source) {
  final img.Image levelled = _autoLevelPerChannel(
    source,
    lowPercent: 2.0,
    highPercent: 98.0,
  );
  return _adjust(levelled, contrast: 1.6, saturation: 1.1);
}

// -----------------------------------------------------------------------------
// Histogram helpers
// -----------------------------------------------------------------------------

/// Stretches each channel independently between its own percentile bounds.
///
/// Percentiles rather than absolute min/max: a single blown highlight or one
/// dark speck of dust would otherwise anchor the range and leave the stretch
/// doing nothing.
img.Image _autoLevelPerChannel(
  img.Image source, {
  double lowPercent = 1.0,
  double highPercent = 99.0,
}) {
  final List<List<int>> histograms = <List<int>>[
    List<int>.filled(256, 0),
    List<int>.filled(256, 0),
    List<int>.filled(256, 0),
  ];

  for (final img.Pixel pixel in source) {
    histograms[0][pixel.r.toInt().clamp(0, 255)]++;
    histograms[1][pixel.g.toInt().clamp(0, 255)]++;
    histograms[2][pixel.b.toInt().clamp(0, 255)]++;
  }

  final int total = source.width * source.height;
  final List<Uint8Lut> luts = <Uint8Lut>[
    _buildStretchLut(histograms[0], total, lowPercent, highPercent),
    _buildStretchLut(histograms[1], total, lowPercent, highPercent),
    _buildStretchLut(histograms[2], total, lowPercent, highPercent),
  ];

  final img.Image out = source.clone();
  for (final img.Pixel pixel in out) {
    pixel.setRgb(
      luts[0][pixel.r.toInt().clamp(0, 255)],
      luts[1][pixel.g.toInt().clamp(0, 255)],
      luts[2][pixel.b.toInt().clamp(0, 255)],
    );
  }
  return out;
}

/// Stretches all channels by one luminance-derived curve, preserving hue.
img.Image _autoLevelLuminance(
  img.Image source, {
  double lowPercent = 1.0,
  double highPercent = 99.0,
}) {
  final List<int> histogram = List<int>.filled(256, 0);
  for (final img.Pixel pixel in source) {
    histogram[pixel.luminance.toInt().clamp(0, 255)]++;
  }

  final Uint8Lut lut = _buildStretchLut(
    histogram,
    source.width * source.height,
    lowPercent,
    highPercent,
  );

  final img.Image out = source.clone();
  for (final img.Pixel pixel in out) {
    pixel.setRgb(
      lut[pixel.r.toInt().clamp(0, 255)],
      lut[pixel.g.toInt().clamp(0, 255)],
      lut[pixel.b.toInt().clamp(0, 255)],
    );
  }
  return out;
}

typedef Uint8Lut = List<int>;

/// Builds a 256-entry lookup table mapping the percentile window onto 0..255.
///
/// A LUT rather than per-pixel arithmetic: the mapping is evaluated 256 times
/// instead of several million, which is most of why these filters stay
/// interactive on a low-end device.
Uint8Lut _buildStretchLut(
  List<int> histogram,
  int totalPixels,
  double lowPercent,
  double highPercent,
) {
  final int lowTarget = (totalPixels * lowPercent / 100).round();
  final int highTarget = (totalPixels * highPercent / 100).round();

  int low = 0;
  int high = 255;
  int running = 0;

  for (int i = 0; i < 256; i++) {
    running += histogram[i];
    if (running >= lowTarget) {
      low = i;
      break;
    }
  }

  running = 0;
  for (int i = 0; i < 256; i++) {
    running += histogram[i];
    if (running >= highTarget) {
      high = i;
      break;
    }
  }

  // A flat image (blank page, lens cap) has no range to stretch. Returning
  // identity avoids a divide-by-zero that would otherwise produce pure noise.
  if (high <= low) {
    return List<int>.generate(256, (int i) => i);
  }

  final double scale = 255.0 / (high - low);
  return List<int>.generate(
    256,
    (int i) => ((i - low) * scale).round().clamp(0, 255),
  );
}

/// Otsu's method: the threshold maximising between-class variance.
int _otsuThreshold(img.Image grayscaleImage) {
  final List<int> histogram = List<int>.filled(256, 0);
  for (final img.Pixel pixel in grayscaleImage) {
    histogram[pixel.r.toInt().clamp(0, 255)]++;
  }

  final int total = grayscaleImage.width * grayscaleImage.height;
  if (total == 0) {
    return 128;
  }

  double sum = 0;
  for (int i = 0; i < 256; i++) {
    sum += i * histogram[i];
  }

  double sumBackground = 0;
  int weightBackground = 0;
  double maxVariance = -1;
  int threshold = 128;

  for (int i = 0; i < 256; i++) {
    weightBackground += histogram[i];
    if (weightBackground == 0) {
      continue;
    }
    final int weightForeground = total - weightBackground;
    if (weightForeground == 0) {
      break;
    }

    sumBackground += i * histogram[i];

    final double meanBackground = sumBackground / weightBackground;
    final double meanForeground = (sum - sumBackground) / weightForeground;
    final double delta = meanBackground - meanForeground;
    final double variance =
        weightBackground * weightForeground * delta * delta;

    if (variance > maxVariance) {
      maxVariance = variance;
      threshold = i;
    }
  }

  // Documents are mostly background, which biases Otsu's split toward paper.
  // Nudging down recovers thin strokes that would otherwise drop out.
  return math.max(0, threshold - 8);
}

final Provider<FilterService> filterServiceProvider = Provider<FilterService>(
  (Ref ref) => const FilterService(),
);
