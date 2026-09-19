import 'package:drivescan/app/constants.dart';
import 'package:flutter/material.dart';

/// Centres and width-caps a page's content.
///
/// Phones get the full width minus padding; tablets, desktops and unfolded
/// foldables get a centred column instead of a line of text stretched across
/// 10 inches. Every screen wraps its body in this rather than hard-coding
/// widths, which is what keeps the layout responsive without per-device
/// branching.
class AdaptivePageBody extends StatelessWidget {
  const AdaptivePageBody({
    required this.child,
    super.key,
    this.maxWidth = AppConstants.maxContentWidth,
    this.padding = const EdgeInsets.symmetric(
      horizontal: AppConstants.screenPadding,
    ),
  });

  final Widget child;
  final double maxWidth;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxWidth),
          child: Padding(padding: padding, child: child),
        ),
      ),
    );
  }
}
