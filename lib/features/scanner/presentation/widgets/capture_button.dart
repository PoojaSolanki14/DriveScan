import 'package:flutter/material.dart';

/// The shutter.
///
/// Sized at 76dp against a 48dp minimum because it is pressed one-handed,
/// often while the other hand steadies a document, and frequently without
/// looking directly at it. The concentric-ring form is the near-universal
/// camera idiom — recognisable without a label, which is why it carries none.
class CaptureButton extends StatefulWidget {
  const CaptureButton({
    required this.onPressed,
    super.key,
    this.isEnabled = true,
    this.isBusy = false,
  });

  final VoidCallback onPressed;
  final bool isEnabled;

  /// A capture is in flight. The ring dims and the tap target goes inert, but
  /// the button keeps its size so the layout never jumps under a finger.
  final bool isBusy;

  static const double diameter = 76;

  @override
  State<CaptureButton> createState() => _CaptureButtonState();
}

class _CaptureButtonState extends State<CaptureButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 110),
    upperBound: 0.12,
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  bool get _interactive => widget.isEnabled && !widget.isBusy;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;

    return Semantics(
      button: true,
      enabled: _interactive,
      label: widget.isBusy ? 'Capturing' : 'Capture page',
      excludeSemantics: true,
      child: GestureDetector(
        onTapDown: _interactive ? (_) => _controller.forward() : null,
        onTapUp: _interactive ? (_) => _controller.reverse() : null,
        onTapCancel: _interactive ? _controller.reverse : null,
        onTap: _interactive ? widget.onPressed : null,
        behavior: HitTestBehavior.opaque,
        child: AnimatedBuilder(
          animation: _controller,
          builder: (BuildContext context, Widget? child) => Transform.scale(
            scale: 1 - _controller.value,
            child: child,
          ),
          child: SizedBox(
            width: CaptureButton.diameter,
            height: CaptureButton.diameter,
            child: Stack(
              alignment: Alignment.center,
              children: <Widget>[
                // Outer ring: always visible against a dark preview.
                Container(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: Colors.white.withValues(
                        alpha: _interactive ? 0.9 : 0.4,
                      ),
                      width: 3.5,
                    ),
                  ),
                ),
                AnimatedContainer(
                  duration: const Duration(milliseconds: 160),
                  width: widget.isBusy ? 34 : 58,
                  height: widget.isBusy ? 34 : 58,
                  decoration: BoxDecoration(
                    // Rounding the inner disc while busy reads as "working"
                    // without adding a spinner that would compete with the
                    // capture flash.
                    borderRadius: BorderRadius.circular(
                      widget.isBusy ? 10 : 29,
                    ),
                    color: _interactive
                        ? Colors.white
                        : Colors.white.withValues(alpha: 0.45),
                  ),
                ),
                if (widget.isBusy)
                  SizedBox(
                    width: CaptureButton.diameter - 12,
                    height: CaptureButton.diameter - 12,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.5,
                      color: scheme.primary,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
