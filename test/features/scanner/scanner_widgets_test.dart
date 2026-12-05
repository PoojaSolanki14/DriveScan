import 'package:drivescan/features/scanner/presentation/providers/camera_providers.dart';
import 'package:drivescan/features/scanner/presentation/widgets/capture_button.dart';
import 'package:drivescan/features/scanner/presentation/widgets/permission_card.dart';
import 'package:drivescan/features/scanner/presentation/widgets/scanner_toolbar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _wrap(Widget child) => MaterialApp(home: Scaffold(body: child));

void main() {
  group('CaptureButton', () {
    testWidgets('fires when enabled', (WidgetTester tester) async {
      int taps = 0;
      await tester.pumpWidget(_wrap(CaptureButton(onPressed: () => taps++)));

      await tester.tap(find.byType(CaptureButton));
      await tester.pumpAndSettle();

      expect(taps, 1);
    });

    testWidgets('ignores taps while a capture is in flight', (
      WidgetTester tester,
    ) async {
      // Double-capture is easy to trigger by accident and produces a duplicate
      // page the user then has to find and delete.
      int taps = 0;
      await tester.pumpWidget(
        _wrap(CaptureButton(onPressed: () => taps++, isBusy: true)),
      );

      await tester.tap(find.byType(CaptureButton));
      // pump, not pumpAndSettle: the busy state shows an indeterminate
      // progress indicator, which never stops animating and would hang
      // pumpAndSettle until it times out.
      await tester.pump(const Duration(milliseconds: 200));

      expect(taps, 0);
    });

    testWidgets('ignores taps when disabled', (WidgetTester tester) async {
      int taps = 0;
      await tester.pumpWidget(
        _wrap(CaptureButton(onPressed: () => taps++, isEnabled: false)),
      );

      await tester.tap(find.byType(CaptureButton));
      await tester.pumpAndSettle();

      expect(taps, 0);
    });

    testWidgets('keeps its size while busy so the layout cannot shift', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(_wrap(CaptureButton(onPressed: () {})));
      final Size idle = tester.getSize(find.byType(CaptureButton));

      await tester.pumpWidget(
        _wrap(CaptureButton(onPressed: () {}, isBusy: true)),
      );
      // Past the 160ms inner-disc animation, but without settling — the busy
      // spinner animates indefinitely.
      await tester.pump(const Duration(milliseconds: 250));

      expect(tester.getSize(find.byType(CaptureButton)), idle);
    });
  });

  group('PermissionCard', () {
    testWidgets('offers a retry when the denial is recoverable', (
      WidgetTester tester,
    ) async {
      int requests = 0;
      int settings = 0;

      await tester.pumpWidget(
        _wrap(
          PermissionCard(
            permission: CameraPermission.denied,
            onRequest: () => requests++,
            onOpenSettings: () => settings++,
          ),
        ),
      );

      expect(find.text('Allow camera'), findsOneWidget);
      await tester.tap(find.text('Allow camera'));
      await tester.pumpAndSettle();

      expect(requests, 1);
      expect(settings, 0);
    });

    testWidgets('sends the user to settings once denial is permanent', (
      WidgetTester tester,
    ) async {
      // Re-requesting after a permanent denial is a silent no-op on Android,
      // so offering "Allow" here would be a button that provably does nothing.
      int requests = 0;
      int settings = 0;

      await tester.pumpWidget(
        _wrap(
          PermissionCard(
            permission: CameraPermission.permanentlyDenied,
            onRequest: () => requests++,
            onOpenSettings: () => settings++,
          ),
        ),
      );

      expect(find.text('Allow camera'), findsNothing);
      expect(find.text('Open settings'), findsOneWidget);

      await tester.tap(find.text('Open settings'));
      await tester.pumpAndSettle();

      expect(settings, 1);
      expect(requests, 0);
    });
  });

  group('ScannerToolbar', () {
    testWidgets('shows the common actions and folds the rest under More', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        _wrap(
          ScannerToolbar(
            onRotateLeft: () {},
            onRotateRight: () {},
            onCrop: () {},
            onRetake: () {},
            onDuplicate: () {},
            onDelete: () {},
          ),
        ),
      );

      for (final String label in <String>[
        'Rotate left',
        'Rotate right',
        'Crop',
        'More',
      ]) {
        expect(find.text(label), findsOneWidget, reason: label);
      }
      // The rarer, riskier actions are one tap further away, each with a
      // sentence saying what it does.
      expect(find.text('Delete'), findsNothing);

      await tester.tap(find.text('More'));
      await tester.pumpAndSettle();

      for (final String label in <String>['Retake', 'Duplicate', 'Delete']) {
        expect(find.text(label), findsOneWidget, reason: label);
      }
    });

    testWidgets('routes each action to its own callback', (
      WidgetTester tester,
    ) async {
      final List<String> fired = <String>[];

      await tester.pumpWidget(
        _wrap(
          ScannerToolbar(
            onRotateLeft: () => fired.add('left'),
            onRotateRight: () => fired.add('right'),
            onCrop: () => fired.add('crop'),
            onRetake: () => fired.add('retake'),
            onDuplicate: () => fired.add('duplicate'),
            onDelete: () => fired.add('delete'),
          ),
        ),
      );

      // Rotate left and right are adjacent and identical in size; a swapped
      // wiring is invisible by inspection but very obvious in use.
      await tester.tap(find.text('Rotate left'));
      await tester.tap(find.text('Rotate right'));
      await tester.tap(find.text('More'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();

      expect(fired, <String>['left', 'right', 'delete']);
    });

    testWidgets('disables every action when the toolbar is disabled', (
      WidgetTester tester,
    ) async {
      final List<String> fired = <String>[];

      await tester.pumpWidget(
        _wrap(
          ScannerToolbar(
            isEnabled: false,
            onRotateLeft: () => fired.add('left'),
            onRotateRight: () => fired.add('right'),
            onCrop: () => fired.add('crop'),
            onRetake: () => fired.add('retake'),
            onDuplicate: () => fired.add('duplicate'),
            onDelete: () => fired.add('delete'),
          ),
        ),
      );

      await tester.tap(find.text('Crop'));
      await tester.pumpAndSettle();

      expect(fired, isEmpty);
    });

    testWidgets('every action meets the 48dp touch target minimum', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        _wrap(
          ScannerToolbar(
            onRotateLeft: () {},
            onRotateRight: () {},
            onCrop: () {},
            onRetake: () {},
            onDuplicate: () {},
            onDelete: () {},
          ),
        ),
      );

      for (final String label in <String>['Rotate left', 'Crop', 'More']) {
        final Size size = tester.getSize(
          find
              .ancestor(of: find.text(label), matching: find.byType(InkWell))
              .first,
        );
        expect(size.width, greaterThanOrEqualTo(48), reason: label);
        expect(size.height, greaterThanOrEqualTo(48), reason: label);
      }
    });
  });
}
