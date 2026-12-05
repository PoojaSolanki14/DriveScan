import 'dart:math' as math;
import 'dart:ui' show PathMetric;

import 'package:drivescan/core/widgets/motion.dart';
import 'package:flutter/material.dart';

/// A circle that pops in, then a tick that draws itself.
///
/// The one moment of celebration in the app: it plays after a PDF is saved,
/// so the person knows the job is done without reading anything. Plays once
/// and stops; honours the system "reduce motion" setting by jumping to the
/// finished frame.
class AnimatedCheck extends StatefulWidget {
  const AnimatedCheck({
    super.key,
    this.size = 120,
    this.color,
    this.onColor,
    this.delay = Duration.zero,
  });

  final double size;

  /// Circle colour. Defaults to the palette's success colour.
  final Color? color;

  /// Tick colour. Defaults to white.
  final Color? onColor;

  final Duration delay;

  @override
  State<AnimatedCheck> createState() => _AnimatedCheckState();
}

class _AnimatedCheckState extends State<AnimatedCheck>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );

  late final Animation<double> _circle = CurvedAnimation(
    parent: _controller,
    curve: const Interval(0, 0.45, curve: Curves.easeOutBack),
  );
  late final Animation<double> _tick = CurvedAnimation(
    parent: _controller,
    curve: const Interval(0.4, 0.85, curve: Curves.easeOutCubic),
  );
  late final Animation<double> _ring = CurvedAnimation(
    parent: _controller,
    curve: const Interval(0.3, 1, curve: Curves.easeOut),
  );

  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) {
      return;
    }
    _started = true;
    if (Motion.reduced(context)) {
      _controller.value = 1;
    } else {
      Future<void>.delayed(widget.delay, () {
        if (mounted) {
          _controller.forward();
        }
      });
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final Color color = widget.color ?? const Color(0xFF10B981);
    final Color onColor = widget.onColor ?? Colors.white;

    return Semantics(
      label: 'Done',
      child: SizedBox(
        width: widget.size,
        height: widget.size,
        child: AnimatedBuilder(
          animation: _controller,
          builder: (BuildContext context, _) => CustomPaint(
            painter: _CheckPainter(
              circle: _circle.value,
              tick: _tick.value,
              ring: _ring.value,
              color: color,
              onColor: onColor,
            ),
          ),
        ),
      ),
    );
  }
}

class _CheckPainter extends CustomPainter {
  const _CheckPainter({
    required this.circle,
    required this.tick,
    required this.ring,
    required this.color,
    required this.onColor,
  });

  final double circle;
  final double tick;
  final double ring;
  final Color color;
  final Color onColor;

  @override
  void paint(Canvas canvas, Size size) {
    final Offset centre = size.center(Offset.zero);
    final double radius = size.shortestSide / 2;

    // A soft ring expands and fades behind the disc, which reads as a
    // "pop" without any particle effects.
    if (ring > 0 && ring < 1) {
      canvas.drawCircle(
        centre,
        radius * (0.8 + ring * 0.45),
        Paint()
          ..color = color.withValues(alpha: (1 - ring) * 0.35)
          ..style = PaintingStyle.stroke
          ..strokeWidth = radius * 0.12 * (1 - ring),
      );
    }

    canvas.drawCircle(
      centre,
      radius * 0.8 * math.max(0, circle),
      Paint()..color = color,
    );

    if (tick <= 0) {
      return;
    }
    final Path path = Path()
      ..moveTo(size.width * 0.30, size.height * 0.52)
      ..lineTo(size.width * 0.44, size.height * 0.66)
      ..lineTo(size.width * 0.71, size.height * 0.37);
    final Paint paint = Paint()
      ..color = onColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = radius * 0.14
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    for (final PathMetric metric in path.computeMetrics()) {
      canvas.drawPath(metric.extractPath(0, metric.length * tick), paint);
    }
  }

  @override
  bool shouldRepaint(_CheckPainter old) =>
      old.circle != circle || old.tick != tick || old.ring != ring;
}
