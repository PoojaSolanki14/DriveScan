import 'dart:async';

import 'package:camera/camera.dart';
import 'package:drivescan/core/errors/failure.dart';
import 'package:drivescan/features/scanner/domain/entities/camera_state.dart';
import 'package:drivescan/features/scanner/domain/entities/scan_page.dart';
import 'package:drivescan/features/scanner/presentation/providers/camera_providers.dart';
import 'package:drivescan/features/scanner/presentation/providers/scanner_providers.dart';
import 'package:drivescan/features/scanner/presentation/screens/crop_screen.dart';
import 'package:drivescan/features/scanner/presentation/widgets/camera_overlay.dart';
import 'package:drivescan/features/scanner/presentation/widgets/capture_button.dart';
import 'package:drivescan/features/scanner/presentation/widgets/permission_card.dart';
import 'package:drivescan/features/scanner/services/camera_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The in-app capture screen, used by [CameraScannerEngine].
///
/// Pops with `true` once the user is finished, so the caller can move on to
/// the multi-page editor.
///
/// The camera itself is released when this screen goes away: the camera
/// providers are auto-disposing and this screen is their only listener.
class CameraScreen extends ConsumerStatefulWidget {
  const CameraScreen({
    super.key,
    this.replacePageId,
    this.confirmDiscardOnExit = false,
  });

  /// When set, the next capture replaces this page instead of appending —
  /// the "retake" path, which must preserve the page's position.
  final String? replacePageId;

  /// Whether leaving without "Done" throws the captured pages away.
  ///
  /// True only when this screen *starts* a scan: `startScan` discards the
  /// session when it pops without `true`. There, system back or ✕ with pages
  /// captured asks first — it used to delete every page silently, which is
  /// the most expensive mis-tap in the app. Opened from the editor ("add
  /// page", retake) nothing is discarded on exit, so nothing is asked.
  final bool confirmDiscardOnExit;

  @override
  ConsumerState<CameraScreen> createState() => _CameraScreenState();
}

class _CameraScreenState extends ConsumerState<CameraScreen>
    with WidgetsBindingObserver {
  /// Drives the white flash on capture.
  double _flashOpacity = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Deferred to after the first frame: `start()` mutates provider state, and
    // doing that during initState throws in Riverpod.
    WidgetsBinding.instance.addPostFrameCallback((_) => _bootstrap());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    // No explicit camera release here: `ref` may not be used during dispose,
    // and it is not needed — this screen was the only listener of the
    // auto-disposing camera providers, whose teardown closes the controller
    // (and with it the torch).
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Android revokes the camera from a backgrounded app. Holding the
    // controller across that produces a dead preview on return, so the
    // hardware is released and reopened deliberately.
    switch (state) {
      case AppLifecycleState.inactive:
      case AppLifecycleState.paused:
      case AppLifecycleState.hidden:
      case AppLifecycleState.detached:
        unawaited(ref.read(cameraSessionProvider.notifier).suspend());
      case AppLifecycleState.resumed:
        unawaited(_onResumed());
    }
  }

  /// Re-reads permission before reopening the camera.
  ///
  /// Returning from system settings is the only way a permanent denial gets
  /// reversed, and nothing else would notice: the permission card stayed up
  /// with "Open settings" even after the user had done exactly that.
  Future<void> _onResumed() async {
    final CameraPermission? permission = await ref
        .read(cameraPermissionProvider.notifier)
        .refresh();
    if (!mounted) {
      return;
    }
    // null means a permission dialog is mid-flight; its own completion
    // starts the camera.
    if (permission == CameraPermission.granted) {
      await ref.read(cameraSessionProvider.notifier).resume();
    }
  }

  Future<void> _bootstrap() => _requestPermissionAndStart();

  /// Asks for the camera and, once granted, opens it.
  ///
  /// Shared by first launch and the permission card's "Allow" button. The
  /// card used to call `request()` alone, so granting from the card swapped
  /// it for a camera view that never started — a black screen.
  Future<void> _requestPermissionAndStart() async {
    final CameraPermission permission = await ref
        .read(cameraPermissionProvider.notifier)
        .request();
    if (permission == CameraPermission.granted && mounted) {
      await ref.read(cameraSessionProvider.notifier).resume();
    }
  }

  bool _exitNeedsConfirmation(int pageCount) =>
      widget.confirmDiscardOnExit && pageCount > 0;

  /// ✕ and system back both end up here.
  Future<void> _requestExit() async {
    final int pageCount = ref.read(scanPagesProvider).length;
    if (!_exitNeedsConfirmation(pageCount)) {
      Navigator.of(context).pop(false);
      return;
    }

    final _ExitChoice? choice = await showDialog<_ExitChoice>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: Text(
          'Discard $pageCount page${pageCount == 1 ? '' : 's'}?',
        ),
        content: const Text(
          'Leaving now deletes what you have captured. Review keeps the '
          'pages and opens the editor.',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(_ExitChoice.discard),
            style: TextButton.styleFrom(
              foregroundColor: Theme.of(context).colorScheme.error,
            ),
            child: const Text('Discard'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(_ExitChoice.stay),
            child: const Text('Keep scanning'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(_ExitChoice.review),
            child: const Text('Review'),
          ),
        ],
      ),
    );

    if (!mounted) {
      return;
    }
    switch (choice) {
      case _ExitChoice.discard:
        Navigator.of(context).pop(false);
      case _ExitChoice.review:
        Navigator.of(context).pop(true);
      case _ExitChoice.stay:
      case null:
        break;
    }
  }

  Future<void> _capture() async {
    final String? path = await ref.read(cameraSessionProvider.notifier).capture();
    if (path == null || !mounted) {
      return;
    }

    unawaited(HapticFeedback.mediumImpact());
    setState(() => _flashOpacity = 0.85);
    // Long enough to register, short enough not to delay the crop screen.
    Future<void>.delayed(const Duration(milliseconds: 90), () {
      if (mounted) {
        setState(() => _flashOpacity = 0);
      }
    });

    final ScannerSessionController controller = ref.read(
      scannerSessionProvider.notifier,
    );

    final String? replaceId = widget.replacePageId;
    if (replaceId != null) {
      await controller.replacePage(
        pageId: replaceId,
        temporaryImagePath: path,
      );
      if (mounted) {
        Navigator.of(context).pop(true);
      }
      return;
    }

    final ScanPage? page = await controller.addCapture(path);
    if (page == null || !mounted) {
      return;
    }

    // Straight into manual crop. This engine has no automatic perspective
    // correction, so skipping the crop would hand the user an uncorrected
    // photo and quietly make the scan worse than a plain camera shot.
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => CropScreen(pageId: page.id),
      ),
    );
  }

  Future<void> _importFromGallery() async {
    final int added = await ref
        .read(scannerSessionProvider.notifier)
        .importFromGallery();
    if (added > 0 && mounted) {
      Navigator.of(context).pop(true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final AsyncValue<CameraPermission> permission = ref.watch(
      cameraPermissionProvider,
    );
    final CameraState camera = ref.watch(cameraSessionProvider);
    final int pageCount = ref.watch(scanPagesProvider).length;
    final Failure? failure = ref.watch(scannerFailureProvider);

    // Pops that bypass this — "Done", a finished import, a retake — use
    // Navigator.pop directly, which PopScope does not intercept.
    return PopScope<bool>(
      canPop: !_exitNeedsConfirmation(pageCount),
      onPopInvokedWithResult: (bool didPop, bool? _) {
        if (!didPop) {
          unawaited(_requestExit());
        }
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        body: switch (permission) {
          AsyncData<CameraPermission>(value: CameraPermission.granted) =>
            _buildCamera(camera, pageCount, failure),
          AsyncData<CameraPermission>(:final CameraPermission value) =>
            SafeArea(
              child: Stack(
                children: <Widget>[
                  PermissionCard(
                    permission: value,
                    onRequest: () => unawaited(_requestPermissionAndStart()),
                    onOpenSettings: () => ref
                        .read(cameraPermissionProvider.notifier)
                        .openSettings(),
                  ),
                  // The camera's own top bar is not shown here, so without
                  // this the only way out of a denied camera was system back.
                  Positioned(
                    left: 8,
                    top: 4,
                    child: _CircleAction(
                      icon: Icons.close_rounded,
                      tooltip: 'Close scanner',
                      onPressed: () => unawaited(_requestExit()),
                    ),
                  ),
                ],
              ),
            ),
          _ => const Center(
            child: CircularProgressIndicator(color: Colors.white),
          ),
        },
      ),
    );
  }

  Widget _buildCamera(CameraState camera, int pageCount, Failure? failure) {
    // Watched, not read: the service provider auto-disposes, and a bare read
    // is not a subscription.
    final CameraController? controller = ref
        .watch(cameraServiceProvider)
        .controller;

    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        if (controller != null && controller.value.isInitialized)
          _PreviewSurface(controller: controller)
        else
          const ColoredBox(color: Colors.black),

        if (camera.isReady)
          const CameraOverlay(hint: 'Fit the document inside the guides'),

        // Capture flash.
        IgnorePointer(
          child: AnimatedOpacity(
            opacity: _flashOpacity,
            duration: const Duration(milliseconds: 90),
            child: const ColoredBox(color: Colors.white),
          ),
        ),

        if (camera.status == CameraStatus.initialising)
          const Center(child: CircularProgressIndicator(color: Colors.white)),

        _TopBar(camera: camera, onClose: () => unawaited(_requestExit())),

        if (failure != null)
          Positioned(
            left: 16,
            right: 16,
            bottom: 190,
            child: _CameraErrorPill(failure: failure),
          ),

        _BottomBar(
          camera: camera,
          pageCount: pageCount,
          isRetake: widget.replacePageId != null,
          onCapture: _capture,
          onImport: _importFromGallery,
          onDone: () => Navigator.of(context).pop(true),
        ),
      ],
    );
  }
}

/// Fills the screen with the preview without distorting it.
///
/// The sensor aspect ratio rarely matches the phone's, so the preview is
/// scaled to cover and the overflow is clipped. Letting `CameraPreview` letter-
/// box instead leaves black bars that make a full-screen scanner feel cheap;
/// stretching it would misalign what the user frames with what is captured.
class _PreviewSurface extends StatelessWidget {
  const _PreviewSurface({required this.controller});

  final CameraController controller;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final double previewRatio = controller.value.aspectRatio;
        final double screenRatio = constraints.maxWidth / constraints.maxHeight;

        return ClipRect(
          child: OverflowBox(
            maxWidth: double.infinity,
            maxHeight: double.infinity,
            child: SizedBox(
              width: screenRatio > 1 / previewRatio
                  ? constraints.maxWidth
                  : constraints.maxHeight / previewRatio,
              height: screenRatio > 1 / previewRatio
                  ? constraints.maxWidth * previewRatio
                  : constraints.maxHeight,
              child: CameraPreview(controller),
            ),
          ),
        );
      },
    );
  }
}

class _TopBar extends ConsumerWidget {
  const _TopBar({required this.camera, required this.onClose});

  final CameraState camera;

  /// Routed through the screen so ✕ gets the same discard confirmation as
  /// system back, rather than popping straight past it.
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        child: Row(
          children: <Widget>[
            _CircleAction(
              icon: Icons.close_rounded,
              tooltip: 'Close scanner',
              onPressed: onClose,
            ),
            const Spacer(),
            if (camera.hasFlash)
              _CircleAction(
                icon: switch (camera.flashMode) {
                  ScannerFlashMode.off => Icons.flash_off_rounded,
                  ScannerFlashMode.auto => Icons.flash_auto_rounded,
                  ScannerFlashMode.torch => Icons.flashlight_on_rounded,
                },
                tooltip: camera.flashMode.label,
                isActive: camera.flashMode != ScannerFlashMode.off,
                onPressed: () =>
                    ref.read(cameraSessionProvider.notifier).cycleFlash(),
              ),
            if (camera.canSwitchCamera) ...<Widget>[
              const SizedBox(width: 8),
              _CircleAction(
                icon: Icons.cameraswitch_rounded,
                tooltip: 'Switch camera',
                onPressed: () =>
                    ref.read(cameraSessionProvider.notifier).switchCamera(),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _BottomBar extends StatelessWidget {
  const _BottomBar({
    required this.camera,
    required this.pageCount,
    required this.isRetake,
    required this.onCapture,
    required this.onImport,
    required this.onDone,
  });

  final CameraState camera;
  final int pageCount;
  final bool isRetake;
  final VoidCallback onCapture;
  final VoidCallback onImport;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.bottomCenter,
      child: Container(
        padding: const EdgeInsets.only(top: 20, bottom: 12),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: <Color>[
              Colors.transparent,
              Colors.black.withValues(alpha: 0.75),
            ],
          ),
        ),
        child: SafeArea(
          top: false,
          child: Row(
            children: <Widget>[
              Expanded(
                child: Center(
                  child: _CircleAction(
                    icon: Icons.photo_library_outlined,
                    tooltip: 'Import from gallery',
                    onPressed: onImport,
                  ),
                ),
              ),
              CaptureButton(
                isEnabled: camera.canCapture,
                isBusy: camera.status == CameraStatus.capturing,
                onPressed: onCapture,
              ),
              Expanded(
                child: Center(
                  child: isRetake
                      ? const SizedBox(width: 48)
                      : _PageCounterAction(
                          pageCount: pageCount,
                          onPressed: onDone,
                        ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Doubles as the page counter and the way out to the editor.
///
/// One control rather than two: at this point in the flow "how many pages do I
/// have" and "let me look at them" are the same intent.
class _PageCounterAction extends StatelessWidget {
  const _PageCounterAction({required this.pageCount, required this.onPressed});

  final int pageCount;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    if (pageCount == 0) {
      return const SizedBox(width: 48);
    }

    return Semantics(
      button: true,
      label: '$pageCount page${pageCount == 1 ? '' : 's'} captured. Review.',
      excludeSemantics: true,
      child: InkWell(
        onTap: onPressed,
        borderRadius: BorderRadius.circular(24),
        child: Container(
          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          padding: const EdgeInsets.symmetric(horizontal: 14),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.primary,
            borderRadius: BorderRadius.circular(24),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(
                '$pageCount',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  color: Theme.of(context).colorScheme.onPrimary,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(width: 4),
              Icon(
                Icons.arrow_forward_rounded,
                size: 18,
                color: Theme.of(context).colorScheme.onPrimary,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CircleAction extends StatelessWidget {
  const _CircleAction({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.isActive = false,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;
  final bool isActive;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: isActive
            ? Theme.of(context).colorScheme.primary
            : Colors.black.withValues(alpha: 0.4),
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onPressed,
          child: SizedBox(
            // 48dp keeps every control at the accessibility minimum even
            // though the icon inside is 22.
            width: 48,
            height: 48,
            child: Icon(
              icon,
              color: isActive
                  ? Theme.of(context).colorScheme.onPrimary
                  : Colors.white,
              size: 22,
              semanticLabel: tooltip,
            ),
          ),
        ),
      ),
    );
  }
}

/// Answers to the "discard captured pages?" dialog.
enum _ExitChoice { discard, stay, review }

class _CameraErrorPill extends ConsumerWidget {
  const _CameraErrorPill({required this.failure});

  final Failure failure;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Material(
      color: Theme.of(context).colorScheme.errorContainer,
      borderRadius: BorderRadius.circular(14),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 6, 10),
        child: Row(
          children: <Widget>[
            Expanded(
              child: Text(
                failure.message,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onErrorContainer,
                ),
              ),
            ),
            IconButton(
              icon: const Icon(Icons.close_rounded, size: 18),
              tooltip: 'Dismiss',
              visualDensity: VisualDensity.compact,
              color: Theme.of(context).colorScheme.onErrorContainer,
              onPressed: () =>
                  ref.read(scannerFailureProvider.notifier).clear(),
            ),
          ],
        ),
      ),
    );
  }
}
