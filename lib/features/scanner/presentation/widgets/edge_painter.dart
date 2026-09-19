import 'dart:ui' as ui;

import 'package:drivescan/features/scanner/domain/entities/crop_points.dart';
import 'package:flutter/material.dart';

/// Draws the crop quad: a dimmed surround, the edges, and the corner handles.
///
/// Colour carries meaning. Green means the quad is a valid convex
/// quadrilateral that will warp cleanly; the theme's error colour means the
/// user has dragged a corner past another and the result would be a bow-tie.
/// Showing that during the drag — rather than refusing at the end — is what
/// keeps the manual crop from feeling arbitrary.
class EdgePainter extends CustomPainter {
  const EdgePainter({
    required this.points,
    required this.imageRect,
    required this.isValid,
    required this.validColor,
    required this.invalidColor,
    required this.handleFillColor,
    this.activeCornerIndex,
  });

  final CropPoints points;

  /// Where the image sits inside the widget, after `BoxFit.contain`
  /// letterboxing. The quad is normalised to the *image*, not the widget, so
  /// every conversion goes through this rect.
  final Rect imageRect;

  final bool isValid;
  final Color validColor;
  final Color invalidColor;
  final Color handleFillColor;

  /// Enlarged while dragged, so the handle stays visible under a fingertip.
  final int? activeCornerIndex;

  static const double handleRadius = 11;

  /// Radius of the invisible tap target. Larger than the visual handle because
  /// a fingertip is about 9mm and the drawn dot is far smaller than that.
  static const double touchRadius = 30;

  Offset _toCanvas(NormalizedPoint point) => Offset(
    imageRect.left + point.x * imageRect.width,
    imageRect.top + point.y * imageRect.height,
  );

  @override
  void paint(Canvas canvas, Size size) {
    final List<Offset> corners = points.corners.map(_toCanvas).toList();
    final Color lineColor = isValid ? validColor : invalidColor;

    final Path quad = Path()..addPolygon(corners, true);

    // Dim everything outside the selection so the eye goes to the document.
    final Path outside = Path.combine(
      PathOperation.difference,
      Path()..addRect(Offset.zero & size),
      quad,
    );
    canvas.drawPath(
      outside,
      Paint()..color = Colors.black.withValues(alpha: 0.55),
    );

    canvas.drawPath(
      quad,
      Paint()
        ..color = lineColor
        ..strokeWidth = 2.5
        ..style = PaintingStyle.stroke,
    );

    // Thirds guides inside the quad help align text blocks squarely.
    if (isValid) {
      final Paint guide = Paint()
        ..color = lineColor.withValues(alpha: 0.28)
        ..strokeWidth = 1;
      for (int i = 1; i < 3; i++) {
        final double t = i / 3;
        canvas.drawLine(
          Offset.lerp(corners[0], corners[3], t)!,
          Offset.lerp(corners[1], corners[2], t)!,
          guide,
        );
        canvas.drawLine(
          Offset.lerp(corners[0], corners[1], t)!,
          Offset.lerp(corners[3], corners[2], t)!,
          guide,
        );
      }
    }

    for (int i = 0; i < corners.length; i++) {
      final bool active = i == activeCornerIndex;
      final double radius = active ? handleRadius * 1.45 : handleRadius;

      canvas.drawCircle(
        corners[i],
        radius,
        Paint()..color = handleFillColor,
      );
      canvas.drawCircle(
        corners[i],
        radius,
        Paint()
          ..color = lineColor
          ..strokeWidth = active ? 3.5 : 2.5
          ..style = PaintingStyle.stroke,
      );
    }
  }

  @override
  bool shouldRepaint(EdgePainter oldDelegate) =>
      oldDelegate.points != points ||
      oldDelegate.imageRect != imageRect ||
      oldDelegate.isValid != isValid ||
      oldDelegate.activeCornerIndex != activeCornerIndex;
}

/// Magnifies the area under the dragged corner.
///
/// Without it the finger covers the exact pixels being positioned, which makes
/// precise placement on a document edge guesswork.
class CornerMagnifier extends StatelessWidget {
  const CornerMagnifier({
    required this.position,
    required this.child,
    super.key,
    this.size = 96,
    this.scale = 1.9,
  });

  final Offset position;
  final Widget child;
  final double size;
  final double scale;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: ClipOval(
        child: BackdropFilter(
          filter: ui.ImageFilter.matrix(
            (Matrix4.identity()
                  ..translateByDouble(
                    position.dx * (1 - scale),
                    position.dy * (1 - scale),
                    0,
                    1,
                  )
                  ..scaleByDouble(scale, scale, 1, 1))
                .storage,
          ),
          child: SizedBox(width: size, height: size, child: child),
        ),
      ),
    );
  }
}
