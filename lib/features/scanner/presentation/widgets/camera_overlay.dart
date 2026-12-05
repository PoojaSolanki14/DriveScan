import 'package:flutter/material.dart';

/// Framing guides drawn over the live preview.
///
/// This is a *composition aid*, not a detection result. The in-app engine has
/// no live document detection (see [CameraScannerEngine]), and drawing a
/// confident-looking box that does not track the page would be worse than
/// drawing nothing: users trust an overlay that appears to be detecting, then
/// blame the app when the crop is wrong. Static corner brackets say "line the
/// page up roughly here" and promise nothing they cannot deliver.
class CameraOverlay extends StatelessWidget {
  const CameraOverlay({super.key, this.hint});

  /// Short instruction shown under the frame.
  final String? hint;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: LayoutBuilder(
        builder: (BuildContext context, BoxConstraints constraints) {
          return Stack(
            children: <Widget>[
              Positioned.fill(
                child: CustomPaint(painter: _FrameGuidePainter()),
              ),
              if (hint != null)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 24,
                  child: Center(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.55),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 8,
                        ),
                        child: Text(
                          hint!,
                          style: Theme.of(
                            context,
                          ).textTheme.bodySmall?.copyWith(color: Colors.white),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _FrameGuidePainter extends CustomPainter {
  /// Fraction of the shorter edge used as an inset, roughly matching A4 held
  /// at arm's length.
  static const double _insetFactor = 0.06;

  /// Length of each corner bracket arm.
  static const double _armLength = 28;

  @override
  void paint(Canvas canvas, Size size) {
    final double inset = size.shortestSide * _insetFactor;
    final Rect frame = Rect.fromLTRB(
      inset,
      inset * 2,
      size.width - inset,
      size.height - inset * 2,
    );

    final Paint paint = Paint()
      ..color = Colors.white.withValues(alpha: 0.85)
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;

    // Brackets only — a full rectangle reads as a crop boundary the app will
    // enforce, which it will not.
    final Path path = Path()
      ..moveTo(frame.left, frame.top + _armLength)
      ..lineTo(frame.left, frame.top)
      ..lineTo(frame.left + _armLength, frame.top)
      ..moveTo(frame.right - _armLength, frame.top)
      ..lineTo(frame.right, frame.top)
      ..lineTo(frame.right, frame.top + _armLength)
      ..moveTo(frame.right, frame.bottom - _armLength)
      ..lineTo(frame.right, frame.bottom)
      ..lineTo(frame.right - _armLength, frame.bottom)
      ..moveTo(frame.left + _armLength, frame.bottom)
      ..lineTo(frame.left, frame.bottom)
      ..lineTo(frame.left, frame.bottom - _armLength);

    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(_FrameGuidePainter oldDelegate) => false;
}
