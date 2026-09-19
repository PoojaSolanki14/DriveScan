import 'dart:math' as math;

import 'package:freezed_annotation/freezed_annotation.dart';

part 'crop_points.freezed.dart';
part 'crop_points.g.dart';

/// A point in unit space: `0..1` on each axis, relative to the image.
///
/// Normalised rather than pixel-based so the same quad is valid against the
/// on-screen preview, the full-resolution original, and any thumbnail — no
/// rescaling bugs when the display size differs from the source, which is the
/// usual way crop overlays end up misaligned.
@freezed
abstract class NormalizedPoint with _$NormalizedPoint {
  const factory NormalizedPoint({required double x, required double y}) =
      _NormalizedPoint;

  const NormalizedPoint._();

  factory NormalizedPoint.fromJson(Map<String, dynamic> json) =>
      _$NormalizedPointFromJson(json);

  /// Keeps the point inside the image.
  NormalizedPoint clamped() =>
      NormalizedPoint(x: x.clamp(0.0, 1.0), y: y.clamp(0.0, 1.0));

  NormalizedPoint operator +(NormalizedPoint other) =>
      NormalizedPoint(x: x + other.x, y: y + other.y);

  double distanceTo(NormalizedPoint other) {
    final double dx = x - other.x;
    final double dy = y - other.y;
    return math.sqrt(dx * dx + dy * dy);
  }
}

/// The four corners of a document within an image, in clockwise order from the
/// top-left as the user sees it.
///
/// Corner *order* is the contract every consumer relies on — the perspective
/// warp maps `topLeft → (0,0)`, `topRight → (w,0)` and so on, so a quad whose
/// corners are stored out of order produces a mirrored or rotated result
/// rather than an error. [normalized] restores the ordering after a drag.
@freezed
abstract class CropPoints with _$CropPoints {
  const factory CropPoints({
    required NormalizedPoint topLeft,
    required NormalizedPoint topRight,
    required NormalizedPoint bottomRight,
    required NormalizedPoint bottomLeft,
  }) = _CropPoints;

  const CropPoints._();

  factory CropPoints.fromJson(Map<String, dynamic> json) =>
      _$CropPointsFromJson(json);

  /// The whole image, uncropped.
  static const CropPoints full = CropPoints(
    topLeft: NormalizedPoint(x: 0, y: 0),
    topRight: NormalizedPoint(x: 1, y: 0),
    bottomRight: NormalizedPoint(x: 1, y: 1),
    bottomLeft: NormalizedPoint(x: 0, y: 1),
  );

  /// A quad inset from the edges, used as the opening position of the manual
  /// crop handles when no detection is available.
  ///
  /// Starting slightly inside the frame rather than exactly on it makes the
  /// handles visibly grabbable — corners sitting on the image border are
  /// easy to miss and hard to drag outward from.
  static CropPoints inset([double margin = 0.08]) {
    final double lo = margin;
    final double hi = 1 - margin;
    return CropPoints(
      topLeft: NormalizedPoint(x: lo, y: lo),
      topRight: NormalizedPoint(x: hi, y: lo),
      bottomRight: NormalizedPoint(x: hi, y: hi),
      bottomLeft: NormalizedPoint(x: lo, y: hi),
    );
  }

  List<NormalizedPoint> get corners => <NormalizedPoint>[
    topLeft,
    topRight,
    bottomRight,
    bottomLeft,
  ];

  /// True when the quad covers essentially the whole image, meaning the warp
  /// can be skipped entirely.
  bool get isFullFrame {
    const double epsilon = 0.005;
    return topLeft.distanceTo(CropPoints.full.topLeft) < epsilon &&
        topRight.distanceTo(CropPoints.full.topRight) < epsilon &&
        bottomRight.distanceTo(CropPoints.full.bottomRight) < epsilon &&
        bottomLeft.distanceTo(CropPoints.full.bottomLeft) < epsilon;
  }

  /// Rejects quads that would produce a degenerate or self-intersecting warp.
  ///
  /// A user can drag one corner past another; without this the warp produces a
  /// bow-tie and the output is unusable.
  bool get isValid {
    const double minSide = 0.05;
    if (_signedArea().abs() < 0.01) {
      return false;
    }
    final List<NormalizedPoint> pts = corners;
    for (int i = 0; i < 4; i++) {
      if (pts[i].distanceTo(pts[(i + 1) % 4]) < minSide) {
        return false;
      }
    }
    // A simple (non-self-intersecting) quad has all cross products of
    // consecutive edges pointing the same way.
    bool? positive;
    for (int i = 0; i < 4; i++) {
      final NormalizedPoint a = pts[i];
      final NormalizedPoint b = pts[(i + 1) % 4];
      final NormalizedPoint c = pts[(i + 2) % 4];
      final double cross =
          (b.x - a.x) * (c.y - b.y) - (b.y - a.y) * (c.x - b.x);
      if (cross == 0) {
        continue;
      }
      positive ??= cross > 0;
      if (positive != cross > 0) {
        return false;
      }
    }
    return true;
  }

  /// Reorders corners so they are labelled correctly after a drag.
  ///
  /// Two separate questions, answered separately:
  ///
  ///  1. **Cyclic order.** Sorting by angle about the centroid yields the
  ///     corners clockwise around the quad, which also repairs a drag that
  ///     crossed two corners into a bow-tie. Angle sorting is only trustworthy
  ///     for the *cycle*, though — not for where the cycle starts.
  ///  2. **Which corner is top-left.** The previous version took whichever
  ///     point had the smallest `atan2` angle, i.e. the first one clockwise
  ///     from due-left of the centroid. For a document photographed at ~45°
  ///     a corner sits almost exactly due-left, so a one-pixel nudge moved it
  ///     from angle −π to +π, from first to last, and the warp output
  ///     silently rotated by 90°. Instead, each of the four rotations of the
  ///     cycle is scored by how far its corners sit from the image's own
  ///     corners and the closest wins. That score is continuous in the
  ///     points, so the labelling can only change where the quad genuinely is
  ///     ambiguous — around 45° — rather than wherever a corner happens to
  ///     cross the centroid's horizontal.
  ///
  /// Near that tie the labelling the user already had is kept (within
  /// [_labelHysteresis]), so dragging a handle a pixel either side of 45°
  /// cannot flip the output — the handles the user sees are the handles the
  /// warp uses. With no usable existing labelling (a bow-tie or a mirrored,
  /// anticlockwise quad) an exact tie goes to the corner nearest the top-left
  /// by `x + y`, then the leftmost, which is deterministic rather than
  /// dependent on sort stability.
  CropPoints normalized() {
    final List<NormalizedPoint> input = corners
        .map((NormalizedPoint p) => p.clamped())
        .toList();

    final double cx =
        input
            .map((NormalizedPoint p) => p.x)
            .reduce((double a, double b) => a + b) /
        4;
    final double cy =
        input
            .map((NormalizedPoint p) => p.y)
            .reduce((double a, double b) => a + b) /
        4;

    // Indices into [input], so ties can be broken by original position
    // rather than by List.sort's (unspecified) stability.
    final List<int> cycle = <int>[0, 1, 2, 3]
      ..sort((int a, int b) {
        final double angleA = math.atan2(input[a].y - cy, input[a].x - cx);
        final double angleB = math.atan2(input[b].y - cy, input[b].x - cx);
        final int byAngle = angleA.compareTo(angleB);
        return byAngle != 0 ? byAngle : a.compareTo(b);
      });

    const List<NormalizedPoint> targets = <NormalizedPoint>[
      NormalizedPoint(x: 0, y: 0),
      NormalizedPoint(x: 1, y: 0),
      NormalizedPoint(x: 1, y: 1),
      NormalizedPoint(x: 0, y: 1),
    ];

    double costOf(int shift) {
      double cost = 0;
      for (int i = 0; i < 4; i++) {
        final NormalizedPoint p = input[cycle[(i + shift) % 4]];
        final double dx = p.x - targets[i].x;
        final double dy = p.y - targets[i].y;
        cost += dx * dx + dy * dy;
      }
      return cost;
    }

    // Deterministic fallback start: smallest x + y, then smallest x.
    int fallbackShift = 0;
    for (int shift = 1; shift < 4; shift++) {
      final NormalizedPoint candidate = input[cycle[shift]];
      final NormalizedPoint best = input[cycle[fallbackShift]];
      final double sumDelta =
          (candidate.x + candidate.y) - (best.x + best.y);
      if (sumDelta < -_tieEpsilon ||
          (sumDelta.abs() <= _tieEpsilon && candidate.x < best.x)) {
        fallbackShift = shift;
      }
    }

    // The shift that reproduces the caller's own labelling, if the caller's
    // quad was already a clockwise cycle.
    int? currentShift;
    for (int shift = 0; shift < 4; shift++) {
      bool matches = true;
      for (int i = 0; i < 4; i++) {
        if (cycle[(i + shift) % 4] != i) {
          matches = false;
          break;
        }
      }
      if (matches) {
        currentShift = shift;
        break;
      }
    }

    int bestShift = fallbackShift;
    double bestCost = costOf(fallbackShift);
    for (int shift = 0; shift < 4; shift++) {
      final double cost = costOf(shift);
      if (cost < bestCost - _tieEpsilon) {
        bestShift = shift;
        bestCost = cost;
      }
    }
    if (currentShift != null &&
        costOf(currentShift) <= bestCost + _labelHysteresis) {
      bestShift = currentShift;
    }

    NormalizedPoint at(int i) => input[cycle[(i + bestShift) % 4]];

    // atan2 measures from the +x axis with +y pointing down, so ascending
    // angle runs clockwise on screen — the order the fields are declared in.
    return CropPoints(
      topLeft: at(0),
      topRight: at(1),
      bottomRight: at(2),
      bottomLeft: at(3),
    );
  }

  /// Below this, two candidate labellings are treated as equally good.
  /// Normalised coordinates come from touch positions, so anything finer is
  /// noise rather than intent.
  static const double _tieEpsilon = 1e-9;

  /// How much worse (in summed squared distance to the image corners) the
  /// user's own labelling may score before it is overridden.
  ///
  /// For a typical inset quad the gap between the right labelling and one
  /// rotated by 90° is about 3.2 when the document is square to the frame and
  /// falls to zero at 45°; 0.25 therefore keeps the user's labelling within
  /// roughly ±2° of the diagonal and nowhere else. That band is where jitter
  /// lives; outside it the geometry is unambiguous and wins.
  static const double _labelHysteresis = 0.25;

  /// Replaces one corner, identified by position in [corners].
  CropPoints withCorner(int index, NormalizedPoint point) {
    final NormalizedPoint p = point.clamped();
    return switch (index) {
      0 => copyWith(topLeft: p),
      1 => copyWith(topRight: p),
      2 => copyWith(bottomRight: p),
      3 => copyWith(bottomLeft: p),
      _ => this,
    };
  }

  double _signedArea() {
    final List<NormalizedPoint> pts = corners;
    double sum = 0;
    for (int i = 0; i < 4; i++) {
      final NormalizedPoint a = pts[i];
      final NormalizedPoint b = pts[(i + 1) % 4];
      sum += a.x * b.y - b.x * a.y;
    }
    return sum / 2;
  }
}
