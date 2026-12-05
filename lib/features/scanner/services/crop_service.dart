import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:drivescan/core/exceptions/app_exception.dart';
import 'package:drivescan/features/scanner/domain/entities/crop_points.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image/image.dart' as img;

/// Perspective correction: maps a photographed quadrilateral onto a true
/// rectangle.
///
/// The mapping is a full projective homography, not the corner-lerp that
/// simple croppers use. The difference is not cosmetic — under a lerp,
/// straight lines inside the document stay bent and text lines converge,
/// because a bilinear blend of the four corners is an affine-per-row
/// approximation of what is genuinely a projective transform. Solving the 8
/// coefficients properly is about forty lines and makes a photo taken at 40°
/// come out square.
class CropService {
  const CropService();

  /// Longest edge of the corrected output, in pixels.
  ///
  /// 2400px on the long edge is ~300 DPI across A4, which is past what any PDF
  /// reader or OCR pass benefits from. The cap matters because warp cost is
  /// linear in output pixels: uncapped, a 108MP phone camera would spend tens
  /// of seconds resampling detail that gets thrown away at export.
  static const int maxOutputDimension = 2400;

  /// Warps [imageBytes] so that [points] becomes the full frame.
  ///
  /// Runs on an isolate; the caller's frame budget is untouched. Throws
  /// [ImageProcessingException] if the image cannot be decoded or the quad is
  /// degenerate.
  Future<Uint8List> warpToRectangle({
    required Uint8List imageBytes,
    required CropPoints points,
    int jpegQuality = 92,
  }) async {
    if (!points.isValid) {
      throw const ImageProcessingException(
        'Crop quad is degenerate or self-intersecting',
        code: 'invalid_quad',
      );
    }

    final List<double> quad = <double>[
      for (final NormalizedPoint p in points.corners) ...<double>[p.x, p.y],
    ];

    try {
      return await Isolate.run(
        () => _warpInIsolate(imageBytes, quad, jpegQuality),
      );
    } on ImageProcessingException {
      rethrow;
    } on Object catch (error, stackTrace) {
      throw ImageProcessingException(
        'Perspective correction failed',
        cause: error,
        stackTrace: stackTrace,
      );
    }
  }
}

// -----------------------------------------------------------------------------
// Isolate body
//
// Top-level so it carries no reference to the enclosing instance — a closure
// over `this` would drag the whole provider graph across the isolate boundary
// and fail to send.
// -----------------------------------------------------------------------------

Uint8List _warpInIsolate(
  Uint8List imageBytes,
  List<double> normalizedQuad,
  int jpegQuality,
) {
  final img.Image? decoded = img.decodeImage(imageBytes);
  if (decoded == null) {
    throw const ImageProcessingException(
      'Could not decode image',
      code: 'decode_failed',
    );
  }

  // Camera files carry an EXIF orientation flag that decode does not apply.
  // Skipping this is the classic "crop landed sideways" bug: the quad was
  // picked against a preview the framework had already auto-rotated.
  final img.Image source = img.bakeOrientation(decoded);

  final double sw = source.width.toDouble();
  final double sh = source.height.toDouble();

  // Denormalise the quad into source pixel space.
  final List<double> src = <double>[
    for (int i = 0; i < 8; i += 2) ...<double>[
      normalizedQuad[i] * sw,
      normalizedQuad[i + 1] * sh,
    ],
  ];

  final (int outWidth, int outHeight) = _outputSize(src);

  // Destination corners, in the same clockwise order as CropPoints.corners.
  final List<double> dst = <double>[
    0,
    0,
    outWidth - 1,
    0,
    outWidth - 1,
    outHeight - 1,
    0,
    outHeight - 1,
  ];

  final List<double>? h = _solveHomography(dst, src);
  if (h == null) {
    throw const ImageProcessingException(
      'Crop quad produced an unsolvable transform',
      code: 'singular_matrix',
    );
  }

  final img.Image out = img.Image(width: outWidth, height: outHeight);

  final int maxX = source.width - 1;
  final int maxY = source.height - 1;

  for (int y = 0; y < outHeight; y++) {
    final double yd = y.toDouble();
    for (int x = 0; x < outWidth; x++) {
      final double xd = x.toDouble();

      final double denom = h[6] * xd + h[7] * yd + 1.0;
      if (denom == 0) {
        continue;
      }
      final double u = (h[0] * xd + h[1] * yd + h[2]) / denom;
      final double v = (h[3] * xd + h[4] * yd + h[5]) / denom;

      if (u < 0 || v < 0 || u > maxX || v > maxY) {
        // Outside the source: leave black. Only reachable when a corner was
        // dragged beyond the image bounds.
        continue;
      }

      _sampleBilinear(source, u, v, maxX, maxY, out, x, y);
    }
  }

  return Uint8List.fromList(img.encodeJpg(out, quality: jpegQuality));
}

/// Picks the output size from the quad's own edge lengths, so a document
/// photographed at an angle keeps its real aspect ratio instead of being
/// stretched to the bounding box.
(int, int) _outputSize(List<double> src) {
  double dist(int a, int b) {
    final double dx = src[a * 2] - src[b * 2];
    final double dy = src[a * 2 + 1] - src[b * 2 + 1];
    return math.sqrt(dx * dx + dy * dy);
  }

  // Opposite edges differ under perspective; the longer one is the edge
  // nearer the camera and preserves the most detail.
  final double width = math.max(dist(0, 1), dist(3, 2));
  final double height = math.max(dist(0, 3), dist(1, 2));

  double w = width;
  double h = height;

  final double longest = math.max(w, h);
  if (longest > CropService.maxOutputDimension) {
    final double scale = CropService.maxOutputDimension / longest;
    w *= scale;
    h *= scale;
  }

  return (math.max(1, w.round()), math.max(1, h.round()));
}

/// Solves `H` such that destination `(x, y)` maps to source `(u, v)`.
///
/// Eight unknowns from four point correspondences, by Gaussian elimination
/// with partial pivoting. `h8` is fixed at 1, which is the standard
/// normalisation and is why the system is 8×8 rather than 9×9.
List<double>? _solveHomography(List<double> dst, List<double> src) {
  final List<List<double>> m = List<List<double>>.generate(
    8,
    (_) => List<double>.filled(9, 0),
  );

  for (int i = 0; i < 4; i++) {
    final double x = dst[i * 2];
    final double y = dst[i * 2 + 1];
    final double u = src[i * 2];
    final double v = src[i * 2 + 1];

    m[i * 2] = <double>[x, y, 1, 0, 0, 0, -x * u, -y * u, u];
    m[i * 2 + 1] = <double>[0, 0, 0, x, y, 1, -x * v, -y * v, v];
  }

  for (int col = 0; col < 8; col++) {
    int pivot = col;
    for (int row = col + 1; row < 8; row++) {
      if (m[row][col].abs() > m[pivot][col].abs()) {
        pivot = row;
      }
    }
    if (m[pivot][col].abs() < 1e-10) {
      return null; // Singular: the four points are collinear or coincident.
    }
    if (pivot != col) {
      final List<double> swap = m[col];
      m[col] = m[pivot];
      m[pivot] = swap;
    }

    final double diag = m[col][col];
    for (int k = col; k < 9; k++) {
      m[col][k] /= diag;
    }

    for (int row = 0; row < 8; row++) {
      if (row == col) {
        continue;
      }
      final double factor = m[row][col];
      if (factor == 0) {
        continue;
      }
      for (int k = col; k < 9; k++) {
        m[row][k] -= factor * m[col][k];
      }
    }
  }

  return <double>[for (int i = 0; i < 8; i++) m[i][8]];
}

/// Bilinear resample. Nearest-neighbour here produces visible stair-stepping
/// on text edges, which is exactly what a document scan must not have.
void _sampleBilinear(
  img.Image source,
  double u,
  double v,
  int maxX,
  int maxY,
  img.Image out,
  int outX,
  int outY,
) {
  final int x0 = u.floor();
  final int y0 = v.floor();
  final int x1 = math.min(x0 + 1, maxX);
  final int y1 = math.min(y0 + 1, maxY);

  final double fx = u - x0;
  final double fy = v - y0;
  final double fx1 = 1.0 - fx;
  final double fy1 = 1.0 - fy;

  final img.Pixel p00 = source.getPixel(x0, y0);
  final img.Pixel p10 = source.getPixel(x1, y0);
  final img.Pixel p01 = source.getPixel(x0, y1);
  final img.Pixel p11 = source.getPixel(x1, y1);

  final double w00 = fx1 * fy1;
  final double w10 = fx * fy1;
  final double w01 = fx1 * fy;
  final double w11 = fx * fy;

  out.setPixelRgb(
    outX,
    outY,
    (p00.r * w00 + p10.r * w10 + p01.r * w01 + p11.r * w11).round(),
    (p00.g * w00 + p10.g * w10 + p01.g * w01 + p11.g * w11).round(),
    (p00.b * w00 + p10.b * w10 + p01.b * w01 + p11.b * w11).round(),
  );
}

final Provider<CropService> cropServiceProvider = Provider<CropService>(
  (Ref ref) => const CropService(),
);
