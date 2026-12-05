import 'package:drivescan/core/errors/failure.dart';
import 'package:drivescan/features/scanner/presentation/providers/scanner_providers.dart';
import 'package:drivescan/features/scanner/presentation/screens/camera_screen.dart';
import 'package:drivescan/features/scanner/presentation/screens/multi_page_screen.dart';
import 'package:drivescan/features/scanner/services/scanner_engine.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Single entry point into the scanner.
///
/// The engine's [ScannerFlow] decides the route taken, and this is the only
/// place in the app that branches on it. Callers just say "start a scan".
///
/// Every screen is pushed on the root navigator: scanning is full-screen and
/// must cover the tab bar, whichever tab it was started from.
///
/// Both paths converge on [MultiPageScreen], and neither pushes it when no
/// pages were captured — landing a user in an empty editor because they backed
/// out of the camera is a dead end they then have to escape.
Future<void> startScan(BuildContext context, WidgetRef ref) async {
  final ScannerSessionController controller = ref.read(
    scannerSessionProvider.notifier,
  );

  // Any previous session's files are released before a new scan begins.
  await controller.discard();
  ref.read(scannerFailureProvider.notifier).clear();
  ref.read(selectedPageIndexProvider.notifier).select(0);

  final ScannerEngine engine;
  try {
    engine = await ref.read(scannerEngineProvider.future);
  } on Object {
    if (context.mounted) {
      ref
          .read(scannerFailureProvider.notifier)
          .set(const ScannerUnavailableFailure());
      _showFailure(context, const ScannerUnavailableFailure());
    }
    return;
  }

  if (!context.mounted) {
    return;
  }

  switch (engine.flow) {
    case ScannerFlow.native:
      final int added = await controller.captureWithNativeFlow();
      if (!context.mounted) {
        return;
      }
      if (added == 0) {
        // Google's scanner could not run at all (no or outdated Play
        // services). The controller has already switched the engine over;
        // take the user straight to the in-app camera rather than leaving
        // them at an error they can do nothing about — that is exactly what
        // the fallback engine exists for.
        if (ref.read(mlKitUnavailableProvider)) {
          ref.read(scannerFailureProvider.notifier).clear();
          await controller.discard();
          if (context.mounted) {
            await _runInAppFlow(context, ref, controller);
          }
          return;
        }
        // Otherwise zero pages means the user pressed Back inside Google's
        // activity.
        final Failure? failure = ref.read(scannerFailureProvider);
        if (failure != null) {
          _showFailure(context, failure);
        }
        await controller.discard();
        return;
      }
      await _openEditor(context);

    case ScannerFlow.inApp:
      await _runInAppFlow(context, ref, controller);
  }
}

Future<void> _runInAppFlow(
  BuildContext context,
  WidgetRef ref,
  ScannerSessionController controller,
) async {
  // confirmDiscardOnExit: popping without `true` below discards the session,
  // so the camera screen must ask before a back gesture does that to
  // captured pages.
  final bool? finished = await Navigator.of(context, rootNavigator: true)
      .push<bool>(
        MaterialPageRoute<bool>(
          builder: (_) => const CameraScreen(confirmDiscardOnExit: true),
        ),
      );
  if (!context.mounted) {
    return;
  }
  if (finished != true || ref.read(scanPagesProvider).isEmpty) {
    await controller.discard();
    return;
  }
  await _openEditor(context);
}

Future<void> _openEditor(BuildContext context) => Navigator.of(
  context,
  rootNavigator: true,
).push(MaterialPageRoute<void>(builder: (_) => const MultiPageScreen()));

void _showFailure(BuildContext context, Failure failure) {
  if (failure is CancelledFailure || failure.message.isEmpty) {
    return;
  }
  ScaffoldMessenger.of(
    context,
  ).showSnackBar(SnackBar(content: Text(failure.message)));
}
