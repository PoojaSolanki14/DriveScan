import 'dart:async';
import 'dart:io';

import 'package:drivescan/features/scanner/domain/entities/crop_points.dart';
import 'package:drivescan/features/scanner/domain/entities/scan_page.dart';
import 'package:drivescan/features/scanner/presentation/providers/scanner_providers.dart';
import 'package:drivescan/features/scanner/presentation/widgets/edge_painter.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Manual four-corner crop, followed by a perspective warp.
///
/// The quad is held in *normalised* image coordinates throughout, converted to
/// screen space only for painting and hit-testing. Keeping screen pixels out
/// of the model is what makes the crop survive a rotation, a keyboard opening,
/// or a fold/unfold without drifting off the document.
class CropScreen extends ConsumerStatefulWidget {
  const CropScreen({required this.pageId, super.key});

  final String pageId;

  @override
  ConsumerState<CropScreen> createState() => _CropScreenState();
}

class _CropScreenState extends ConsumerState<CropScreen> {
  CropPoints? _points;
  int? _activeCorner;
  Offset? _touchPosition;
  bool _isApplying = false;

  /// Set once the page has been found missing, so the pop below is
  /// scheduled once rather than on every rebuild.
  bool _leavingForMissingPage = false;

  ScanPage? get _page {
    final List<ScanPage> pages = ref.read(scanPagesProvider);
    for (final ScanPage page in pages) {
      if (page.id == widget.pageId) {
        return page;
      }
    }
    return null;
  }

  CropPoints get _current =>
      _points ??= _page?.cropPoints ?? CropPoints.inset();

  /// Maps the widget box to where the image is actually drawn under
  /// `BoxFit.contain`.
  Rect _imageRect(Size widgetSize, Size imageSize) {
    if (imageSize.isEmpty || widgetSize.isEmpty) {
      return Offset.zero & widgetSize;
    }
    final double scale =
        (widgetSize.width / imageSize.width) <
            (widgetSize.height / imageSize.height)
        ? widgetSize.width / imageSize.width
        : widgetSize.height / imageSize.height;

    final double width = imageSize.width * scale;
    final double height = imageSize.height * scale;
    return Rect.fromLTWH(
      (widgetSize.width - width) / 2,
      (widgetSize.height - height) / 2,
      width,
      height,
    );
  }

  NormalizedPoint _toNormalized(Offset canvasPoint, Rect imageRect) =>
      NormalizedPoint(
        x: (canvasPoint.dx - imageRect.left) / imageRect.width,
        y: (canvasPoint.dy - imageRect.top) / imageRect.height,
      ).clamped();

  void _onPanStart(Offset local, Rect imageRect) {
    final List<NormalizedPoint> corners = _current.corners;
    int? nearest;
    double nearestDistance = double.infinity;

    for (int i = 0; i < corners.length; i++) {
      final Offset canvasCorner = Offset(
        imageRect.left + corners[i].x * imageRect.width,
        imageRect.top + corners[i].y * imageRect.height,
      );
      final double distance = (canvasCorner - local).distance;
      if (distance < nearestDistance) {
        nearestDistance = distance;
        nearest = i;
      }
    }

    // Only grab a handle if the touch was genuinely near one; otherwise the
    // gesture is a stray tap and moving the closest corner across the screen
    // would be destructive.
    if (nearest != null && nearestDistance <= EdgePainter.touchRadius) {
      unawaited(HapticFeedback.selectionClick());
      setState(() {
        _activeCorner = nearest;
        _touchPosition = local;
      });
    }
  }

  void _onPanUpdate(Offset local, Rect imageRect) {
    final int? corner = _activeCorner;
    if (corner == null) {
      return;
    }
    setState(() {
      _touchPosition = local;
      _points = _current.withCorner(corner, _toNormalized(local, imageRect));
    });
  }

  void _onPanEnd() {
    setState(() {
      _activeCorner = null;
      _touchPosition = null;
    });
  }

  Future<void> _apply() async {
    final CropPoints points = _current;
    if (!points.isValid) {
      return;
    }

    setState(() => _isApplying = true);
    await ref
        .read(scannerSessionProvider.notifier)
        .applyCrop(pageId: widget.pageId, points: points);

    if (mounted) {
      setState(() => _isApplying = false);
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    // Watched so a deletion (or a discarded session) while this screen is
    // open rebuilds it; `_page` itself reads.
    ref.watch(scanPagesProvider);
    final ScanPage? page = _page;
    if (page == null) {
      // The page was deleted from under us — nothing to crop. This used to
      // show a spinner forever; leave instead, and say why in case the pop
      // is blocked (it is scheduled, not done during build).
      if (!_leavingForMissingPage) {
        _leavingForMissingPage = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) {
            unawaited(Navigator.of(context).maybePop());
          }
        });
      }
      return Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(
          backgroundColor: Colors.black,
          foregroundColor: Colors.white,
        ),
        body: const Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Text(
              'This page is no longer in the scan.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.white70),
            ),
          ),
        ),
      );
    }

    final ColorScheme scheme = Theme.of(context).colorScheme;
    final bool isValid = _current.isValid;

    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: const Text('Straighten the page'),
        actions: <Widget>[
          TextButton(
            onPressed: _isApplying
                ? null
                : () => setState(() => _points = CropPoints.full),
            child: const Text('Reset'),
          ),
        ],
      ),
      body: Column(
        children: <Widget>[
          Expanded(
            child: _CropCanvas(
              // Crop always targets the untouched source: the corners are
              // meaningless against an already-warped image.
              imageFile: File(page.sourcePath),
              points: _current,
              isValid: isValid,
              activeCorner: _activeCorner,
              touchPosition: _touchPosition,
              scheme: scheme,
              imageRectFor: _imageRect,
              onPanStart: _onPanStart,
              onPanUpdate: _onPanUpdate,
              onPanEnd: _onPanEnd,
            ),
          ),
          _CropActions(
            isValid: isValid,
            isApplying: _isApplying,
            onSkip: _isApplying ? null : () => Navigator.of(context).pop(),
            onApply: _isApplying || !isValid ? null : _apply,
          ),
        ],
      ),
    );
  }
}

class _CropCanvas extends StatefulWidget {
  const _CropCanvas({
    required this.imageFile,
    required this.points,
    required this.isValid,
    required this.activeCorner,
    required this.touchPosition,
    required this.scheme,
    required this.imageRectFor,
    required this.onPanStart,
    required this.onPanUpdate,
    required this.onPanEnd,
  });

  final File imageFile;
  final CropPoints points;
  final bool isValid;
  final int? activeCorner;
  final Offset? touchPosition;
  final ColorScheme scheme;
  final Rect Function(Size widgetSize, Size imageSize) imageRectFor;
  final void Function(Offset local, Rect imageRect) onPanStart;
  final void Function(Offset local, Rect imageRect) onPanUpdate;
  final VoidCallback onPanEnd;

  @override
  State<_CropCanvas> createState() => _CropCanvasState();
}

class _CropCanvasState extends State<_CropCanvas> {
  /// Long-edge bound for the on-screen decode.
  ///
  /// The source is the untouched capture — 12 MP or more, ~48 MB decoded —
  /// and it was being decoded at full size twice (once to measure, once to
  /// paint) for a view a few hundred points wide. Everything here works in
  /// *normalised* coordinates, so only the aspect ratio of the decoded image
  /// matters and a downsampled decode is exact enough: the platform codec
  /// subsamples during decode, so the full-size bitmap never exists. 2048
  /// still covers a large tablet at full density.
  static const int _decodeBound = 2048;

  late ImageProvider _image;
  Size? _imageSize;

  @override
  void initState() {
    super.initState();
    _image = _providerFor(widget.imageFile);
    _resolveImageSize();
  }

  @override
  void didUpdateWidget(_CropCanvas oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.imageFile.path != widget.imageFile.path) {
      _image = _providerFor(widget.imageFile);
      _imageSize = null;
      _resolveImageSize();
    }
  }

  /// One provider for both measuring and painting, so they share a single
  /// cached decode. `fit` keeps the aspect ratio and never upscales.
  ImageProvider _providerFor(File file) => ResizeImage(
    FileImage(file),
    width: _decodeBound,
    height: _decodeBound,
    policy: ResizeImagePolicy.fit,
  );

  /// The intrinsic *aspect* is needed before the first paint so the quad
  /// lands on the image rather than the letterbox.
  void _resolveImageSize() {
    final ImageStream stream = _image.resolve(ImageConfiguration.empty);

    late final ImageStreamListener listener;
    listener = ImageStreamListener((ImageInfo info, bool _) {
      if (mounted) {
        setState(() {
          _imageSize = Size(
            info.image.width.toDouble(),
            info.image.height.toDouble(),
          );
        });
      }
      info.image.dispose();
      stream.removeListener(listener);
    });
    stream.addListener(listener);
  }

  @override
  Widget build(BuildContext context) {
    final Size? imageSize = _imageSize;
    if (imageSize == null) {
      return const Center(
        child: CircularProgressIndicator(color: Colors.white),
      );
    }

    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final Size widgetSize = Size(
          constraints.maxWidth,
          constraints.maxHeight,
        );
        final Rect imageRect = widget.imageRectFor(widgetSize, imageSize);

        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onPanStart: (DragStartDetails d) =>
              widget.onPanStart(d.localPosition, imageRect),
          onPanUpdate: (DragUpdateDetails d) =>
              widget.onPanUpdate(d.localPosition, imageRect),
          onPanEnd: (_) => widget.onPanEnd(),
          onPanCancel: widget.onPanEnd,
          child: Stack(
            children: <Widget>[
              Positioned.fromRect(
                rect: imageRect,
                child: Image(image: _image, fit: BoxFit.fill),
              ),
              Positioned.fill(
                child: CustomPaint(
                  painter: EdgePainter(
                    points: widget.points,
                    imageRect: imageRect,
                    isValid: widget.isValid,
                    validColor: const Color(0xFF34D07F),
                    invalidColor: widget.scheme.error,
                    handleFillColor: Colors.white.withValues(alpha: 0.22),
                    activeCornerIndex: widget.activeCorner,
                  ),
                ),
              ),
              if (!widget.isValid)
                Positioned(
                  left: 16,
                  right: 16,
                  top: 16,
                  child: _InvalidQuadNotice(scheme: widget.scheme),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _InvalidQuadNotice extends StatelessWidget {
  const _InvalidQuadNotice({required this.scheme});

  final ColorScheme scheme;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: scheme.errorContainer,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Row(
          children: <Widget>[
            Icon(
              Icons.warning_amber_rounded,
              size: 18,
              color: scheme.onErrorContainer,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'The corners are tangled. Drag them so the shape has four clear sides.',
                style: Theme.of(
                  context,
                ).textTheme.bodySmall?.copyWith(color: scheme.onErrorContainer),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CropActions extends StatelessWidget {
  const _CropActions({
    required this.isValid,
    required this.isApplying,
    required this.onSkip,
    required this.onApply,
  });

  final bool isValid;
  final bool isApplying;
  final VoidCallback? onSkip;
  final VoidCallback? onApply;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: Colors.black,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          child: Row(
            children: <Widget>[
              Expanded(
                child: OutlinedButton(
                  onPressed: onSkip,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.white,
                    side: const BorderSide(color: Colors.white24),
                  ),
                  child: const Text('Keep as is'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                flex: 2,
                child: FilledButton.icon(
                  onPressed: onApply,
                  icon: isApplying
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.crop_free_rounded),
                  label: Text(isApplying ? 'Working…' : 'Done'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
