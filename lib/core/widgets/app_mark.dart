import 'dart:ui' as ui;

import 'package:drivescan/app/theme.dart';
import 'package:flutter/material.dart';

/// The Drive Scan mark: a sheet of paper inside viewfinder brackets, with a
/// scan line sweeping across it.
///
/// Drawn in code so that the launcher icon, the splash, the login hero and
/// the privacy shield all render the *same* artwork from one source. The
/// launcher PNGs are generated from this painter by
/// `tool/icons/generate_icons.dart`; change the mark here and re-run that.
///
/// Everything is in unit coordinates and scales with the canvas, so the same
/// painter produces a crisp 20 px iOS settings icon and a 1024 px store icon.
class AppMarkPainter extends CustomPainter {
  const AppMarkPainter({
    this.frameColor = Colors.white,
    this.sheetColor = Colors.white,
    this.foldColor = const Color(0xFFC7D2FE),
    this.lineColor = const Color(0xFF4F46E5),
    this.scanColor = const Color(0xFF22D3EE),
    this.monochrome = false,
    this.shadow = true,
  });

  /// Viewfinder bracket colour.
  final Color frameColor;

  /// Paper colour.
  final Color sheetColor;

  /// The folded corner, a tint of the brand colour.
  final Color foldColor;

  /// The "text" on the page.
  final Color lineColor;

  /// The scan line and its glow.
  final Color scanColor;

  /// Single-colour silhouette with the page details knocked out, for
  /// Android 13 themed icons, where the launcher supplies the colour.
  final bool monochrome;

  /// Soft shadow under the sheet; off for monochrome and tiny sizes.
  final bool shadow;

  @override
  void paint(Canvas canvas, Size size) {
    final double s = size.shortestSide;
    final Offset o = Offset((size.width - s) / 2, (size.height - s) / 2);
    Offset p(double x, double y) => o + Offset(x * s, y * s);

    if (monochrome) {
      // Everything in one colour; the knock-outs are made with `clear`, so
      // the whole mark must sit in its own layer or clear would punch
      // through whatever is painted underneath.
      canvas.saveLayer(Offset.zero & size, Paint());
    }

    // --- Viewfinder brackets ----------------------------------------------
    final Paint frame = Paint()
      ..color = monochrome ? frameColor : frameColor.withValues(alpha: 0.92)
      ..style = PaintingStyle.stroke
      ..strokeWidth = s * 0.06
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    const double inset = 0.14;
    const double arm = 0.15;
    const double far = 1 - inset;
    final Path brackets = Path()
      // Top left.
      ..moveTo(p(inset, inset + arm).dx, p(inset, inset + arm).dy)
      ..lineTo(p(inset, inset).dx, p(inset, inset).dy)
      ..lineTo(p(inset + arm, inset).dx, p(inset + arm, inset).dy)
      // Top right.
      ..moveTo(p(far - arm, inset).dx, p(far - arm, inset).dy)
      ..lineTo(p(far, inset).dx, p(far, inset).dy)
      ..lineTo(p(far, inset + arm).dx, p(far, inset + arm).dy)
      // Bottom right.
      ..moveTo(p(far, far - arm).dx, p(far, far - arm).dy)
      ..lineTo(p(far, far).dx, p(far, far).dy)
      ..lineTo(p(far - arm, far).dx, p(far - arm, far).dy)
      // Bottom left.
      ..moveTo(p(inset + arm, far).dx, p(inset + arm, far).dy)
      ..lineTo(p(inset, far).dx, p(inset, far).dy)
      ..lineTo(p(inset, far - arm).dx, p(inset, far - arm).dy);
    canvas.drawPath(brackets, frame);

    // --- The sheet ---------------------------------------------------------
    const double left = 0.315;
    const double right = 0.685;
    const double top = 0.235;
    const double bottom = 0.765;
    const double fold = 0.10;
    final double r = s * 0.045;

    final Path sheet = Path()
      ..moveTo(p(left, top).dx + r, p(left, top).dy)
      ..lineTo(p(right - fold, top).dx, p(right - fold, top).dy)
      ..lineTo(p(right, top + fold).dx, p(right, top + fold).dy)
      ..lineTo(p(right, bottom).dx, p(right, bottom).dy - r)
      ..arcToPoint(
        Offset(p(right, bottom).dx - r, p(right, bottom).dy),
        radius: Radius.circular(r),
      )
      ..lineTo(p(left, bottom).dx + r, p(left, bottom).dy)
      ..arcToPoint(
        Offset(p(left, bottom).dx, p(left, bottom).dy - r),
        radius: Radius.circular(r),
      )
      ..lineTo(p(left, top).dx, p(left, top).dy + r)
      ..arcToPoint(
        Offset(p(left, top).dx + r, p(left, top).dy),
        radius: Radius.circular(r),
      )
      ..close();

    if (shadow && !monochrome) {
      canvas.drawPath(
        sheet.shift(Offset(0, s * 0.025)),
        Paint()
          ..color = const Color(0xFF1E1B5E).withValues(alpha: 0.28)
          ..maskFilter = ui.MaskFilter.blur(ui.BlurStyle.normal, s * 0.03),
      );
    }
    canvas.drawPath(sheet, Paint()..color = sheetColor);

    // The folded corner, as a small triangle in a tint of the brand colour.
    if (!monochrome) {
      final Path corner = Path()
        ..moveTo(p(right - fold, top).dx, p(right - fold, top).dy)
        ..lineTo(p(right - fold, top + fold).dx, p(right - fold, top + fold).dy)
        ..lineTo(p(right, top + fold).dx, p(right, top + fold).dy)
        ..close();
      canvas.drawPath(corner, Paint()..color = foldColor);
    }

    // --- Text lines --------------------------------------------------------
    final Paint line = Paint()
      ..color = monochrome
          ? Colors.transparent
          : lineColor.withValues(alpha: 0.32)
      ..blendMode = monochrome ? BlendMode.clear : BlendMode.srcOver
      ..strokeWidth = s * 0.04
      ..strokeCap = StrokeCap.round;
    const double textLeft = left + 0.065;
    for (final (double y, double w) in <(double, double)>[
      (0.37, 0.20),
      (0.44, 0.15),
      (0.62, 0.22),
      (0.69, 0.13),
    ]) {
      canvas.drawLine(p(textLeft, y), p(textLeft + w, y), line);
    }

    // --- Scan line ---------------------------------------------------------
    const double scanY = 0.53;
    const double overhang = 0.045;
    if (!monochrome) {
      canvas.drawLine(
        p(left - overhang, scanY),
        p(right + overhang, scanY),
        Paint()
          ..color = scanColor.withValues(alpha: 0.75)
          ..strokeWidth = s * 0.075
          ..strokeCap = StrokeCap.round
          ..maskFilter = ui.MaskFilter.blur(ui.BlurStyle.normal, s * 0.035),
      );
    }
    canvas.drawLine(
      p(left - overhang, scanY),
      p(right + overhang, scanY),
      Paint()
        ..color = monochrome ? Colors.transparent : scanColor
        ..blendMode = monochrome ? BlendMode.clear : BlendMode.srcOver
        ..strokeWidth = s * 0.04
        ..strokeCap = StrokeCap.round,
    );

    if (monochrome) {
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(AppMarkPainter old) =>
      old.frameColor != frameColor ||
      old.sheetColor != sheetColor ||
      old.foldColor != foldColor ||
      old.lineColor != lineColor ||
      old.scanColor != scanColor ||
      old.monochrome != monochrome ||
      old.shadow != shadow;
}

/// The soft light that sits behind the mark on the brand gradient, so the
/// icon and the in-app tiles share the same depth.
class BrandBackdrop extends StatelessWidget {
  const BrandBackdrop({
    required this.child,
    super.key,
    this.borderRadius,
    this.gradient,
  });

  final Widget child;
  final BorderRadius? borderRadius;
  final LinearGradient? gradient;

  @override
  Widget build(BuildContext context) {
    final LinearGradient g = gradient ?? AppPalette.light.brandGradient;
    return ClipRRect(
      borderRadius: borderRadius ?? BorderRadius.zero,
      child: DecoratedBox(
        decoration: BoxDecoration(gradient: g),
        child: LayoutBuilder(
          builder: (BuildContext context, BoxConstraints box) {
            final double s = box.biggest.shortestSide;
            return Stack(
              fit: StackFit.expand,
              clipBehavior: Clip.none,
              children: <Widget>[
                Positioned(
                  right: -s * 0.28,
                  top: -s * 0.32,
                  child: _Glow(size: s * 0.95, opacity: 0.16),
                ),
                Positioned(
                  left: -s * 0.30,
                  bottom: -s * 0.38,
                  child: _Glow(size: s * 0.85, opacity: 0.10),
                ),
                child,
              ],
            );
          },
        ),
      ),
    );
  }
}

class _Glow extends StatelessWidget {
  const _Glow({required this.size, required this.opacity});

  final double size;
  final double opacity;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: Colors.white.withValues(alpha: opacity),
      ),
    );
  }
}

/// The app's mark as a rounded tile.
///
/// [onBrand] is the variant for placement *on* the brand gradient (splash,
/// login hero, privacy shield): frosted white glass behind the mark instead
/// of the gradient itself.
///
/// Lives in core rather than beside the splash because the login screen shows
/// it too, and one feature importing another's screen file couples them.
class AppMark extends StatelessWidget {
  const AppMark({super.key, this.size = 72, this.onBrand = false});

  final double size;
  final bool onBrand;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = AppPalette.of(context);
    final BorderRadius radius = BorderRadius.circular(size * 0.26);
    final Widget mark = Padding(
      padding: EdgeInsets.all(size * 0.08),
      child: CustomPaint(
        painter: AppMarkPainter(shadow: size >= 40),
        size: Size.square(size),
      ),
    );

    if (onBrand) {
      return Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.16),
          borderRadius: radius,
          border: Border.all(color: Colors.white.withValues(alpha: 0.28)),
        ),
        child: mark,
      );
    }

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: palette.brandGradient.colors.first.withValues(alpha: 0.35),
            blurRadius: size * 0.35,
            offset: Offset(0, size * 0.12),
          ),
        ],
      ),
      child: BrandBackdrop(
        borderRadius: radius,
        gradient: palette.brandGradient,
        child: mark,
      ),
    );
  }
}
