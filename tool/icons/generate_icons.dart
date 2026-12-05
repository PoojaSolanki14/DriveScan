// Generates every launcher icon from `AppMarkPainter`.
//
// Run from the project root:
//
//     flutter test tool/icons/generate_icons.dart
//
// It is a test file only because `dart:ui` needs the Flutter engine, and the
// test runner is the simplest headless engine there is. The output is
// deterministic, so re-running after a change to the mark is the whole
// workflow — no design tool, no exported PNGs to keep in sync.
//
// Android:
//   mipmap-*/ic_launcher.png             legacy (API < 26), full icon
//   mipmap-*/ic_launcher_foreground.png  adaptive foreground, 108dp canvas
//   mipmap-*/ic_launcher_monochrome.png  Android 13 themed icon
//   (background + adaptive XML are hand-written resources)
// iOS:
//   every entry in AppIcon.appiconset/Contents.json, opaque and square
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:drivescan/core/widgets/app_mark.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

const Map<String, double> _androidDensities = <String, double>{
  'mdpi': 1,
  'hdpi': 1.5,
  'xhdpi': 2,
  'xxhdpi': 3,
  'xxxhdpi': 4,
};

const String _androidRes = 'android/app/src/main/res';
const String _iosIconSet = 'ios/Runner/Assets.xcassets/AppIcon.appiconset';

void main() {
  testWidgets('generate launcher icons', (WidgetTester tester) async {
    int written = 0;

    Future<void> write(String path, Widget icon, int px) async {
      final Uint8List png = await _render(tester, icon, px);
      final File file = File(path);
      file.parent.createSync(recursive: true);
      file.writeAsBytesSync(png);
      written++;
    }

    // --- Android ---------------------------------------------------------
    for (final MapEntry<String, double> density in _androidDensities.entries) {
      final String dir = '$_androidRes/mipmap-${density.key}';
      await write(
        '$dir/ic_launcher.png',
        const _FullIcon(rounded: true),
        (48 * density.value).round(),
      );
      await write(
        '$dir/ic_launcher_foreground.png',
        const _AdaptiveForeground(),
        (108 * density.value).round(),
      );
      await write(
        '$dir/ic_launcher_monochrome.png',
        const _AdaptiveForeground(monochrome: true),
        (108 * density.value).round(),
      );
    }

    // --- iOS -------------------------------------------------------------
    final Map<String, dynamic> contents =
        jsonDecode(File('$_iosIconSet/Contents.json').readAsStringSync())
            as Map<String, dynamic>;
    final Set<String> done = <String>{};
    for (final dynamic entry in contents['images'] as List<dynamic>) {
      final Map<String, dynamic> image = entry as Map<String, dynamic>;
      final String filename = image['filename'] as String;
      if (!done.add(filename)) {
        continue; // iPhone and iPad share some files.
      }
      final double points = double.parse(
        (image['size'] as String).split('x').first,
      );
      final int scale = int.parse(
        (image['scale'] as String).replaceAll('x', ''),
      );
      await write(
        '$_iosIconSet/$filename',
        const _FullIcon(rounded: false),
        (points * scale).round(),
      );
    }

    // A 1024 px preview beside the generator, handy for store listings and
    // for checking the design without installing anything.
    await write(
      'tool/icons/preview_1024.png',
      const _FullIcon(rounded: true),
      1024,
    );

    expect(written, greaterThan(30));
  });
}

/// Renders [child] into an exactly [px] × [px] PNG at a 1:1 pixel ratio.
Future<Uint8List> _render(WidgetTester tester, Widget child, int px) async {
  final GlobalKey key = GlobalKey();
  final double side = px.toDouble();
  tester.view.devicePixelRatio = 1;
  await tester.binding.setSurfaceSize(Size(side, side));

  await tester.pumpWidget(
    Directionality(
      textDirection: TextDirection.ltr,
      child: Center(
        child: RepaintBoundary(
          key: key,
          child: SizedBox(width: side, height: side, child: child),
        ),
      ),
    ),
  );
  await tester.pump();

  late Uint8List bytes;
  await tester.runAsync(() async {
    final RenderRepaintBoundary boundary =
        key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final ui.Image image = await boundary.toImage();
    final ByteData? data = await image.toByteData(
      format: ui.ImageByteFormat.png,
    );
    image.dispose();
    bytes = data!.buffer.asUint8List();
  });
  return bytes;
}

/// Gradient background with the mark: iOS icons (square, iOS masks them) and
/// the Android legacy icon (pre-rounded, since old launchers do not).
class _FullIcon extends StatelessWidget {
  const _FullIcon({required this.rounded});

  final bool rounded;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints box) {
        final double s = box.biggest.shortestSide;
        return BrandBackdrop(
          borderRadius: rounded ? BorderRadius.circular(s * 0.22) : null,
          child: Padding(
            padding: EdgeInsets.all(s * 0.10),
            child: CustomPaint(painter: AppMarkPainter(shadow: s >= 40)),
          ),
        );
      },
    );
  }
}

/// The adaptive-icon foreground: transparent 108dp canvas, mark kept inside
/// the 66dp safe zone so no launcher mask clips the brackets.
class _AdaptiveForeground extends StatelessWidget {
  const _AdaptiveForeground({this.monochrome = false});

  final bool monochrome;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints box) {
        final double s = box.biggest.shortestSide;
        // Safe zone is the central 66/108 = 61%; the painter already keeps
        // its brackets 14% in from its own edge, so a 17% pad lands the
        // outermost stroke at about 26% — inside, with room for the glow.
        return Padding(
          padding: EdgeInsets.all(s * 0.17),
          child: CustomPaint(
            painter: AppMarkPainter(
              monochrome: monochrome,
              frameColor: monochrome ? Colors.black : Colors.white,
              sheetColor: monochrome ? Colors.black : Colors.white,
              shadow: !monochrome,
            ),
          ),
        );
      },
    );
  }
}
