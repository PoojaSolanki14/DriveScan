import 'package:flutter/material.dart';

/// The app's document mark.
///
/// Drawn from theme colours rather than shipped as a bitmap so it adapts to
/// light, dark, and the user's Material You palette without extra assets. A
/// real logo replaces this before release.
///
/// Lives in core rather than beside the splash because the login screen shows
/// it too, and one feature importing another's screen file couples them.
class AppMark extends StatelessWidget {
  const AppMark({super.key, this.size = 72});

  final double size;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: scheme.primaryContainer,
        borderRadius: BorderRadius.circular(size * 0.28),
      ),
      alignment: Alignment.center,
      child: Icon(
        Icons.document_scanner_outlined,
        size: size * 0.5,
        color: scheme.onPrimaryContainer,
      ),
    );
  }
}
