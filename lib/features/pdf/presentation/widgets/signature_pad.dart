import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

/// A canvas for drawing a signature with a finger or stylus.
///
/// Strokes are captured as point lists and rendered to a transparent PNG, so
/// the signature composites onto the page without a white box around it.
///
/// The scope is worth stating plainly: this is a *handwritten mark*, not a
/// cryptographic signature. It carries no proof of authorship and does not make
/// the document tamper-evident. It is the equivalent of signing a printout,
/// which is what most forms actually ask for.
class SignaturePad extends StatefulWidget {
  const SignaturePad({
    required this.controller,
    super.key,
    this.strokeWidth = 3.2,
  });

  final SignaturePadController controller;
  final double strokeWidth;

  @override
  State<SignaturePad> createState() => _SignaturePadState();
}

class _SignaturePadState extends State<SignaturePad> {
  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;

    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        widget.controller._canvasSize = Size(
          constraints.maxWidth,
          constraints.maxHeight,
        );

        return DecoratedBox(
          decoration: BoxDecoration(
            color: scheme.surfaceContainerLowest,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: scheme.outlineVariant),
          ),
          // A raw recognizer that claims the pointer on touch-down, instead of
          // a GestureDetector pan. The pad sits inside the export screen's
          // ListView, and a plain pan only wins the gesture arena after the
          // finger moves past the slop — by which point the list's vertical
          // drag recognizer has usually claimed it, so drawing the downstroke
          // of an "l" scrolled the page instead. Claiming eagerly means every
          // touch that *starts* on the pad draws; the page still scrolls from
          // anywhere else.
          child: RawGestureDetector(
            gestures: <Type, GestureRecognizerFactory>{
              _EagerPanGestureRecognizer:
                  GestureRecognizerFactoryWithHandlers<
                    _EagerPanGestureRecognizer
                  >(_EagerPanGestureRecognizer.new, (
                    _EagerPanGestureRecognizer recognizer,
                  ) {
                    recognizer
                      ..onStart = (DragStartDetails d) {
                        widget.controller._beginStroke(d.localPosition);
                        setState(() {});
                      }
                      ..onUpdate = (DragUpdateDetails d) {
                        widget.controller._extendStroke(d.localPosition);
                        setState(() {});
                      }
                      ..onEnd = (_) => widget.controller._endStroke();
                  }),
            },
            child: ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: CustomPaint(
                size: Size.infinite,
                painter: _SignaturePainter(
                  strokes: widget.controller._strokes,
                  color: scheme.onSurface,
                  strokeWidth: widget.strokeWidth,
                ),
                child: widget.controller.isEmpty
                    ? Center(
                        child: Text(
                          'Sign here',
                          style: Theme.of(context).textTheme.bodyMedium
                              ?.copyWith(color: scheme.outline),
                        ),
                      )
                    : const SizedBox.expand(),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Holds the strokes and turns them into PNG bytes.
class SignaturePadController extends ChangeNotifier {
  final List<List<Offset>> _strokes = <List<Offset>>[];
  Size _canvasSize = Size.zero;

  bool get isEmpty => _strokes.every((List<Offset> s) => s.length < 2);

  bool get isNotEmpty => !isEmpty;

  void _beginStroke(Offset point) {
    _strokes.add(<Offset>[point]);
    notifyListeners();
  }

  void _extendStroke(Offset point) {
    if (_strokes.isEmpty) {
      return;
    }
    _strokes.last.add(point);
    notifyListeners();
  }

  void _endStroke() => notifyListeners();

  void clear() {
    _strokes.clear();
    notifyListeners();
  }

  void undo() {
    if (_strokes.isNotEmpty) {
      _strokes.removeLast();
      notifyListeners();
    }
  }

  /// Renders the signature to a transparent PNG, cropped to the ink.
  ///
  /// Cropping matters: without it the exported image is the whole pad, so the
  /// visible signature ends up a fraction of the box the user positioned on
  /// the page and looks mysteriously small and off-centre.
  Future<Uint8List?> toPngBytes({
    double scale = 3.0,
    double padding = 12,
  }) async {
    if (isEmpty || _canvasSize == Size.zero) {
      return null;
    }

    Rect bounds = _inkBounds().inflate(padding);
    bounds = Rect.fromLTRB(
      bounds.left.clamp(0.0, _canvasSize.width),
      bounds.top.clamp(0.0, _canvasSize.height),
      bounds.right.clamp(0.0, _canvasSize.width),
      bounds.bottom.clamp(0.0, _canvasSize.height),
    );
    if (bounds.width <= 0 || bounds.height <= 0) {
      return null;
    }

    final ui.PictureRecorder recorder = ui.PictureRecorder();
    final Canvas canvas = Canvas(recorder);

    canvas
      ..scale(scale)
      ..translate(-bounds.left, -bounds.top);

    // Black ink regardless of app theme: the signature lands on a white page,
    // and a dark-mode signature would be invisible there.
    _SignaturePainter(
      strokes: _strokes,
      color: const Color(0xFF000000),
      strokeWidth: 3.2,
    ).paint(canvas, _canvasSize);

    final ui.Image image = await recorder.endRecording().toImage(
      (bounds.width * scale).ceil(),
      (bounds.height * scale).ceil(),
    );
    final ByteData? data = await image.toByteData(
      format: ui.ImageByteFormat.png,
    );
    image.dispose();

    return data?.buffer.asUint8List();
  }

  /// The aspect ratio of the cropped ink, so the placement box can match it.
  double get inkAspectRatio {
    final Rect bounds = _inkBounds();
    if (bounds.height <= 0) {
      return 3;
    }
    return bounds.width / bounds.height;
  }

  Rect _inkBounds() {
    double left = double.infinity;
    double top = double.infinity;
    double right = double.negativeInfinity;
    double bottom = double.negativeInfinity;

    for (final List<Offset> stroke in _strokes) {
      for (final Offset point in stroke) {
        left = point.dx < left ? point.dx : left;
        top = point.dy < top ? point.dy : top;
        right = point.dx > right ? point.dx : right;
        bottom = point.dy > bottom ? point.dy : bottom;
      }
    }

    if (left == double.infinity) {
      return Rect.zero;
    }
    return Rect.fromLTRB(left, top, right, bottom);
  }
}

class _SignaturePainter extends CustomPainter {
  const _SignaturePainter({
    required this.strokes,
    required this.color,
    required this.strokeWidth,
  });

  final List<List<Offset>> strokes;
  final Color color;
  final double strokeWidth;

  @override
  void paint(Canvas canvas, Size size) {
    final Paint paint = Paint()
      ..color = color
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;

    for (final List<Offset> stroke in strokes) {
      if (stroke.length < 2) {
        // A tap with no drag is a dot, not a line.
        if (stroke.length == 1) {
          canvas.drawCircle(
            stroke.first,
            strokeWidth / 2,
            paint..style = PaintingStyle.fill,
          );
          paint.style = PaintingStyle.stroke;
        }
        continue;
      }

      final Path path = Path()..moveTo(stroke.first.dx, stroke.first.dy);
      // Quadratic segments through stroke midpoints: joining raw touch samples
      // with straight lines makes handwriting look faceted at speed.
      for (int i = 1; i < stroke.length - 1; i++) {
        final Offset current = stroke[i];
        final Offset next = stroke[i + 1];
        path.quadraticBezierTo(
          current.dx,
          current.dy,
          (current.dx + next.dx) / 2,
          (current.dy + next.dy) / 2,
        );
      }
      path.lineTo(stroke.last.dx, stroke.last.dy);
      canvas.drawPath(path, paint);
    }
  }

  @override
  bool shouldRepaint(_SignaturePainter oldDelegate) => true;
}

/// A pan recognizer that wins the arena as soon as a pointer lands on it.
///
/// Declaring victory on pointer-down makes it the arena's eager winner, so an
/// enclosing scrollable never gets the drag. [DragStartBehavior.down] reports
/// the stroke from where the finger touched rather than from where it crossed
/// the slop, so the first few pixels of each stroke are not lost.
class _EagerPanGestureRecognizer extends PanGestureRecognizer {
  _EagerPanGestureRecognizer() {
    dragStartBehavior = DragStartBehavior.down;
  }

  @override
  void addAllowedPointer(PointerDownEvent event) {
    super.addAllowedPointer(event);
    resolve(GestureDisposition.accepted);
  }
}
