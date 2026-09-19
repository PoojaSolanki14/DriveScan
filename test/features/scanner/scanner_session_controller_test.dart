import 'dart:async';

import 'package:drivescan/features/scanner/domain/entities/crop_points.dart';
import 'package:drivescan/features/scanner/domain/entities/scan_filter.dart';
import 'package:drivescan/features/scanner/domain/entities/scan_page.dart';
import 'package:drivescan/features/scanner/domain/entities/scanner_session.dart';
import 'package:drivescan/features/scanner/domain/repository/scanner_repository.dart';
import 'package:drivescan/features/scanner/presentation/providers/scanner_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';

/// A repository whose slow operations block until the test releases them,
/// so interleavings that are timing-dependent on a device become
/// deterministic here.
class _FakeRepository implements ScannerRepository {
  int _sessions = 0;
  int _pages = 0;

  /// When non-null, addCapture waits on the next completer in this queue.
  final List<Completer<void>> captureGates = <Completer<void>>[];
  Completer<void>? cropGate;

  final List<String> deletedPageIds = <String>[];
  final List<String> discardedSessionIds = <String>[];
  int addCaptureCalls = 0;

  @override
  Future<ScannerSession> startSession() async => ScannerSession(
    id: 's${++_sessions}',
    createdAt: DateTime(2026),
    directoryPath: '/tmp/s$_sessions',
  );

  @override
  Future<ScanPage> addCapture({
    required ScannerSession session,
    required String temporaryImagePath,
  }) async {
    final int call = addCaptureCalls++;
    if (call < captureGates.length) {
      await captureGates[call].future;
    }
    final String id = 'p${++_pages}';
    return ScanPage(
      id: id,
      sourcePath: '${session.directoryPath}/${id}_src.jpg',
      capturedAt: DateTime(2026),
    );
  }

  @override
  Future<ScanPage> applyCrop({
    required ScanPage page,
    required CropPoints points,
  }) async {
    await cropGate?.future;
    return page.copyWith(
      croppedPath: '/tmp/${page.id}_crop_1.jpg',
      cropPoints: points,
    );
  }

  @override
  Future<void> deletePage(ScanPage page) async {
    deletedPageIds.add(page.id);
  }

  @override
  Future<void> discardSession(ScannerSession session) async {
    discardedSessionIds.add(session.id);
  }

  @override
  Future<List<ScanPage>> captureWithNativeFlow({
    required ScannerSession session,
    required int pageLimit,
    required bool allowGalleryImport,
  }) async => const <ScanPage>[];

  @override
  Future<List<ScanPage>> importFromGallery({
    required ScannerSession session,
  }) async => const <ScanPage>[];

  @override
  Future<ScanPage> duplicatePage({
    required ScannerSession session,
    required ScanPage page,
  }) async => page.copyWith(id: '${page.id}-copy');
}

void main() {
  late _FakeRepository repository;
  late ProviderContainer container;

  setUp(() {
    repository = _FakeRepository();
    container = ProviderContainer(
      overrides: <Override>[
        scannerRepositoryProvider.overrideWith((Ref ref) async => repository),
      ],
    );
    addTearDown(container.dispose);
  });

  ScannerSessionController controller() =>
      container.read(scannerSessionProvider.notifier);

  List<ScanPage> pages() =>
      container.read(scannerSessionProvider).value?.pages ??
      const <ScanPage>[];

  test('two overlapping captures both land (double shutter)', () async {
    // The first capture is still copying when the second arrives. Before the
    // fix each emitted from the session it had snapshotted, and the later one
    // overwrote the earlier: one page vanished.
    final Completer<void> first = Completer<void>();
    repository.captureGates.add(first);

    final Future<ScanPage?> a = controller().addCapture('/tmp/cam1.jpg');
    final Future<ScanPage?> b = controller().addCapture('/tmp/cam2.jpg');
    await pumpEventQueue();
    first.complete();

    await Future.wait(<Future<ScanPage?>>[a, b]);

    expect(pages().map((ScanPage p) => p.id), <String>['p1', 'p2']);
  });

  test('a crop finishing late keeps edits made while it ran', () async {
    await controller().addCapture('/tmp/cam1.jpg');
    final String id = pages().single.id;

    final Completer<void> gate = repository.cropGate = Completer<void>();
    final Future<void> crop = controller().applyCrop(
      pageId: id,
      points: CropPoints.inset(),
    );
    await pumpEventQueue();

    // Edits while the warp is "running".
    controller().setFilter(id, ScanFilter.blackWhite);
    controller().rotatePage(id);

    gate.complete();
    await crop;

    final ScanPage page = pages().single;
    expect(page.croppedPath, isNotNull);
    expect(page.filter, ScanFilter.blackWhite);
    expect(page.rotationQuarterTurns, 1);
  });

  test('discarding during a capture does not resurrect the session', () async {
    // Create the session up front so the capture's only await is the copy.
    await controller().ensureSession();
    final Completer<void> gate = Completer<void>();
    repository.captureGates.add(gate);

    final Future<ScanPage?> capture = controller().addCapture('/tmp/cam.jpg');
    await pumpEventQueue();

    await controller().discard();
    gate.complete();
    final ScanPage? result = await capture;

    expect(result, isNull);
    expect(container.read(scannerSessionProvider).value, isNull);
    // The page the capture produced belongs to nothing; its files must go.
    expect(repository.deletedPageIds, <String>['p1']);
    // And no failure banner for a scan the user just threw away.
    expect(container.read(scannerFailureProvider), isNull);
  });

  test('a crop of a page deleted mid-warp is dropped, not re-added', () async {
    await controller().addCapture('/tmp/cam1.jpg');
    await controller().addCapture('/tmp/cam2.jpg');
    final String id = pages().first.id;

    final Completer<void> gate = repository.cropGate = Completer<void>();
    final Future<void> crop = controller().applyCrop(
      pageId: id,
      points: CropPoints.inset(),
    );
    await pumpEventQueue();

    final Future<void> deletion = controller().deletePage(id);
    // The list updates immediately, not after the crop.
    expect(pages().map((ScanPage p) => p.id), <String>['p2']);

    gate.complete();
    await Future.wait(<Future<void>>[crop, deletion]);

    expect(pages().map((ScanPage p) => p.id), <String>['p2']);
  });

  test('retake keeps position, filter and rotation', () async {
    await controller().addCapture('/tmp/cam1.jpg');
    await controller().addCapture('/tmp/cam2.jpg');
    await controller().addCapture('/tmp/cam3.jpg');
    const String target = 'p2';
    controller().setFilter(target, ScanFilter.grayscale);
    controller().rotatePage(target, quarterTurns: -1);

    await controller().replacePage(
      pageId: target,
      temporaryImagePath: '/tmp/retake.jpg',
    );

    final List<ScanPage> result = pages();
    expect(result.map((ScanPage p) => p.id), <String>['p1', 'p4', 'p3']);
    expect(result[1].filter, ScanFilter.grayscale);
    expect(result[1].rotationQuarterTurns, 3);
    expect(repository.deletedPageIds, contains(target));
  });
}
