import 'dart:async';
import 'dart:io';

import 'package:drivescan/core/errors/failure.dart';
import 'package:drivescan/core/exceptions/app_exception.dart';
import 'package:drivescan/core/utils/app_logger.dart';
import 'package:drivescan/features/scanner/data/repository/scanner_repository_impl.dart';
import 'package:drivescan/features/scanner/domain/entities/crop_points.dart';
import 'package:drivescan/features/scanner/domain/entities/scan_filter.dart';
import 'package:drivescan/features/scanner/domain/entities/scan_page.dart';
import 'package:drivescan/features/scanner/domain/entities/scanner_session.dart';
import 'package:drivescan/features/scanner/domain/repository/scanner_repository.dart';
import 'package:drivescan/features/scanner/services/camera_scanner_engine.dart';
import 'package:drivescan/features/scanner/services/crop_service.dart';
import 'package:drivescan/features/scanner/services/image_render_service.dart';
import 'package:drivescan/features/scanner/services/mlkit_scanner_engine.dart';
import 'package:drivescan/features/scanner/services/scanner_engine.dart';
import 'package:drivescan/features/scanner/services/scanner_session_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

// -----------------------------------------------------------------------------
// Engine selection
// -----------------------------------------------------------------------------

/// Picks the best engine this device can run.
///
/// ML Kit first because its detection quality is not something we can match;
/// the in-app camera is the fallback, not the preference. Nothing above this
/// provider knows which one won — screens branch on
/// [ScannerEngine.flow] and [ScannerEngine.capabilities], never on
/// `Platform.isAndroid`.
final FutureProvider<ScannerEngine> scannerEngineProvider =
    FutureProvider<ScannerEngine>((Ref ref) async {
      // Watched before the first await so the dependency is registered: when
      // ML Kit is found not to work, this provider rebuilds and every
      // dependant (repository, launcher, editor) moves to the camera engine.
      final bool mlKitUnavailable = ref.watch(mlKitUnavailableProvider);

      final MlKitScannerEngine mlKit = MlKitScannerEngine();
      ref.onDispose(() => unawaited(mlKit.dispose()));

      if (!mlKitUnavailable && await mlKit.isAvailable()) {
        AppLogger.i('Scanner engine: ${mlKit.kind.label}');
        return mlKit;
      }

      const CameraScannerEngine fallback = CameraScannerEngine();
      AppLogger.i('Scanner engine: ${fallback.kind.label}');
      return fallback;
    });

/// Set once ML Kit has failed to launch in this process.
///
/// `MlKitScannerEngine.isAvailable` cannot know in advance whether Play
/// services will actually run the scanner — the plugin has no capability
/// query, and this project deliberately adds no dependency just to ask
/// GoogleApiAvailability. The first real attempt is the only reliable probe,
/// so its failure is remembered here rather than letting every later tap on
/// "Scan" hit the same wall.
class MlKitAvailabilityController extends Notifier<bool> {
  @override
  bool build() => false;

  void markUnavailable() {
    if (!state) {
      AppLogger.w('ML Kit scanner failed to launch; using the in-app camera');
      state = true;
    }
  }
}

final NotifierProvider<MlKitAvailabilityController, bool>
mlKitUnavailableProvider = NotifierProvider<MlKitAvailabilityController, bool>(
  MlKitAvailabilityController.new,
);

/// The active engine's capabilities, or a conservative all-false set while the
/// engine is still resolving. Screens read this to decide which controls to
/// show.
final Provider<ScannerCapabilities?> scannerCapabilitiesProvider =
    Provider<ScannerCapabilities?>(
      (Ref ref) => ref.watch(scannerEngineProvider).value?.capabilities,
    );

// -----------------------------------------------------------------------------
// Repository
// -----------------------------------------------------------------------------

final FutureProvider<ScannerRepository> scannerRepositoryProvider =
    FutureProvider<ScannerRepository>((Ref ref) async {
      final ScannerEngine engine = await ref.watch(
        scannerEngineProvider.future,
      );
      return ScannerRepositoryImpl(
        engine: engine,
        sessionService: ref.watch(scannerSessionServiceProvider),
        cropService: ref.watch(cropServiceProvider),
        renderService: ref.watch(imageRenderServiceProvider),
      );
    });

// -----------------------------------------------------------------------------
// Session
// -----------------------------------------------------------------------------

/// The scan in progress.
///
/// `null` means no session has been started. Every mutation goes through here
/// so there is exactly one copy of the page list; screens hold no local state
/// beyond transient gesture positions.
class ScannerSessionController extends AsyncNotifier<ScannerSession?> {
  @override
  FutureOr<ScannerSession?> build() => null;

  ScannerSession? get _session => state.value;

  Future<ScannerRepository> get _repository =>
      ref.read(scannerRepositoryProvider.future);

  /// Bumped by [discard]. An action records the value when it is *requested*
  /// and compares it after every await: if it moved, the session the action
  /// was working on no longer exists and its result must be thrown away
  /// rather than written into whatever session is current now.
  int _generation = 0;

  /// Tail of the queue that file-producing actions run through, one at a
  /// time.
  ///
  /// Every action used to snapshot `state` before its first await and emit
  /// `snapshot.with…()` after it. Two of those in flight at once — a double
  /// tap on the shutter, a filter change while a crop was warping — each
  /// emitted from its own stale copy, and the last one to finish silently
  /// reverted the other: a lost page, or a filter change undone by a crop
  /// that finished later. Serialising removes page-list races between
  /// actions; re-reading `state` after each await and applying only the
  /// action's own delta protects the synchronous edits (rotate, filter,
  /// reorder, delete) that deliberately do *not* wait in this queue.
  Future<void> _tail = Future<void>.value();

  /// Starts a session, reusing the current one if it already exists.
  Future<ScannerSession> ensureSession() => _serialised(_ensureSession);

  /// Unserialised body of [ensureSession], for use *inside* queued actions —
  /// calling the public one from there would wait on itself forever.
  Future<ScannerSession> _ensureSession() async {
    final ScannerSession? existing = _session;
    if (existing != null) {
      return existing;
    }
    final int generation = _generation;
    final ScannerRepository repository = await _repository;
    final ScannerSession created = await repository.startSession();
    if (generation != _generation) {
      // Discarded while the directory was being created; do not leave it
      // behind for the stale-session purge to find twelve hours later.
      await repository.discardSession(created);
      throw StateError('Session discarded while it was being created');
    }
    state = AsyncValue<ScannerSession?>.data(created);
    return created;
  }

  /// Runs the engine's own capture UI and appends whatever it returns.
  ///
  /// Returns the number of pages added; zero means the user backed out, which
  /// callers must not treat as failure.
  ///
  /// A [ScannerEngineException] here means Google's scanner could not run at
  /// all (Play services missing, disabled or too old — something only
  /// discoverable by trying). That flips [mlKitUnavailableProvider] so the
  /// engine provider falls back to the in-app camera for the rest of the
  /// process, and callers can check it to route the user there straight
  /// away instead of leaving them at an error.
  Future<int> captureWithNativeFlow({int pageLimit = 20}) {
    return _run<int>((int generation) async {
      final ScannerSession session = await _ensureSession();
      final ScannerRepository repository = await _repository;
      final List<ScanPage> pages;
      try {
        pages = await repository.captureWithNativeFlow(
          session: session,
          pageLimit: pageLimit,
          allowGalleryImport: true,
        );
      } on ScannerEngineException catch (error) {
        if (error.code != 'wrong_flow') {
          ref.read(mlKitUnavailableProvider.notifier).markUnavailable();
        }
        rethrow;
      }

      if (pages.isEmpty) {
        return 0;
      }
      final ScannerSession? current = _live(generation, session);
      if (current == null) {
        await _deleteOrphans(repository, pages);
        return 0;
      }
      _emit(current.withAddedPages(pages));
      return pages.length;
    }, fallback: 0);
  }

  /// Adopts a photo taken by the in-app camera.
  Future<ScanPage?> addCapture(String temporaryImagePath) {
    return _run<ScanPage?>(
      (int generation) async {
        final ScannerSession session = await _ensureSession();
        final ScannerRepository repository = await _repository;
        final ScanPage page = await repository.addCapture(
          session: session,
          temporaryImagePath: temporaryImagePath,
        );
        final ScannerSession? current = _live(generation, session);
        if (current == null) {
          await _deleteOrphans(repository, <ScanPage>[page]);
          return null;
        }
        _emit(current.withAddedPages(<ScanPage>[page]));
        return page;
      },
      fallback: null,
      onStale: () => _deleteQuietly(temporaryImagePath),
    );
  }

  Future<int> importFromGallery() {
    return _run<int>((int generation) async {
      final ScannerSession session = await _ensureSession();
      final ScannerRepository repository = await _repository;
      final List<ScanPage> pages = await repository.importFromGallery(
        session: session,
      );
      if (pages.isEmpty) {
        return 0;
      }
      final ScannerSession? current = _live(generation, session);
      if (current == null) {
        await _deleteOrphans(repository, pages);
        return 0;
      }
      _emit(current.withAddedPages(pages));
      return pages.length;
    }, fallback: 0);
  }

  Future<void> applyCrop({
    required String pageId,
    required CropPoints points,
  }) {
    return _run<void>((int generation) async {
      final ScannerSession? session = _session;
      final ScanPage? page = session?.pageById(pageId);
      if (session == null || page == null) {
        return;
      }
      final ScannerRepository repository = await _repository;
      final ScanPage updated = await repository.applyCrop(
        page: page,
        points: points,
      );

      final ScannerSession? current = _live(generation, session);
      final ScanPage? latest = current?.pageById(pageId);
      if (current == null || latest == null) {
        // The page was deleted (or the scan discarded) while warping. The new
        // warp belongs to nothing; the queued deletePage/discard handles the
        // rest of the page's files.
        await _deleteOrphans(repository, <ScanPage>[updated]);
        return;
      }
      // Only the crop is this action's to change. Rotation and filter are
      // taken from the page as it is *now*, so an edit made while the warp
      // ran is not reverted by it finishing.
      _emit(
        current.withUpdatedPage(
          latest.copyWith(
            croppedPath: updated.croppedPath,
            cropPoints: updated.cropPoints,
          ),
        ),
      );
    }, fallback: null);
  }

  /// Rotation and filter changes are local edits — no file is rewritten, only
  /// the render signature changes — so they apply synchronously and feel
  /// instant.
  void rotatePage(String pageId, {int quarterTurns = 1}) {
    final ScannerSession? session = _session;
    final ScanPage? page = session?.pageById(pageId);
    if (session == null || page == null) {
      return;
    }
    _emit(session.withUpdatedPage(page.rotatedBy(quarterTurns)));
  }

  void setFilter(String pageId, ScanFilter filter) {
    final ScannerSession? session = _session;
    final ScanPage? page = session?.pageById(pageId);
    if (session == null || page == null || page.filter == filter) {
      return;
    }
    _emit(session.withUpdatedPage(page.copyWith(filter: filter)));
  }

  /// Applies one filter to every page. Offered because a user who scans ten
  /// pages of the same document wants them to match.
  void setFilterForAllPages(ScanFilter filter) {
    final ScannerSession? session = _session;
    if (session == null) {
      return;
    }
    _emit(
      session.copyWith(
        pages: session.pages
            .map((ScanPage page) => page.copyWith(filter: filter))
            .toList(),
      ),
    );
  }

  void reorderPage(int oldIndex, int newIndex) {
    final ScannerSession? session = _session;
    if (session == null) {
      return;
    }
    _emit(session.withReorderedPage(oldIndex, newIndex));
  }

  /// Removes the page from the list immediately; its files are deleted
  /// through the action queue.
  ///
  /// The list update is not queued because the user should never wait on a
  /// crop of some other page to see a delete take effect. The file deletion
  /// *is* queued, so it cannot pull the source out from under an in-flight
  /// crop or duplicate of the same page — those notice the page is gone when
  /// they finish and discard their own output.
  Future<void> deletePage(String pageId) async {
    final ScannerSession? session = _session;
    final ScanPage? page = session?.pageById(pageId);
    if (session == null || page == null) {
      return;
    }
    _emit(session.withoutPage(pageId));
    await _run<void>(
      (int _) async => (await _repository).deletePage(page),
      fallback: null,
    );
  }

  Future<void> duplicatePage(String pageId) {
    return _run<void>((int generation) async {
      final ScannerSession? session = _session;
      final ScanPage? page = session?.pageById(pageId);
      if (session == null || page == null) {
        return;
      }
      final ScannerRepository repository = await _repository;
      final ScanPage copy = await repository.duplicatePage(
        session: session,
        page: page,
      );

      final ScannerSession? current = _live(generation, session);
      final int index = current?.indexOf(pageId) ?? -1;
      if (current == null || index == -1) {
        await _deleteOrphans(repository, <ScanPage>[copy]);
        return;
      }
      final ScanPage latest = current.pages[index];
      final List<ScanPage> pages = List<ScanPage>.of(current.pages)
        ..insert(
          index + 1,
          // The copy should match what the user sees now, including a filter
          // or rotation applied while the files were being copied.
          copy.copyWith(
            filter: latest.filter,
            rotationQuarterTurns: latest.rotationQuarterTurns,
          ),
        );
      _emit(current.copyWith(pages: pages));
    }, fallback: null);
  }

  /// Replaces a page's image while keeping its position in the document.
  ///
  /// This is "retake": the alternative — delete then add — appends to the end
  /// and forces the user to drag it back, which is exactly the friction a
  /// retake is supposed to avoid. The page's filter and rotation carry over
  /// for the same reason: a user who set "B&W, rotated right" on a page and
  /// retook it because it was blurry wants the new shot to look the same,
  /// not to redo their edits. The crop does not carry over — its corners were
  /// picked against the old photo and mean nothing on the new one.
  Future<void> replacePage({
    required String pageId,
    required String temporaryImagePath,
  }) {
    return _run<void>(
      (int generation) async {
        final ScannerSession? session = _session;
        final ScanPage? existing = session?.pageById(pageId);
        if (session == null || existing == null) {
          await _deleteQuietly(temporaryImagePath);
          return;
        }

        final ScannerRepository repository = await _repository;
        final ScanPage replacement = await repository.addCapture(
          session: session,
          temporaryImagePath: temporaryImagePath,
        );

        final ScannerSession? current = _live(generation, session);
        final int index = current?.indexOf(pageId) ?? -1;
        if (current == null || index == -1) {
          await _deleteOrphans(repository, <ScanPage>[replacement]);
          return;
        }
        final ScanPage latest = current.pages[index];
        final List<ScanPage> pages = List<ScanPage>.of(current.pages)
          ..[index] = replacement.copyWith(
            filter: latest.filter,
            rotationQuarterTurns: latest.rotationQuarterTurns,
          );
        _emit(current.copyWith(pages: pages));

        await repository.deletePage(latest);
      },
      fallback: null,
      onStale: () => _deleteQuietly(temporaryImagePath),
    );
  }

  /// Throws the session away and deletes its files.
  ///
  /// Not queued: discarding must take effect now, not after a crop of a page
  /// the user is abandoning. Anything still in flight sees the generation
  /// change when it resumes and throws its own output away.
  Future<void> discard() async {
    _generation++;
    final ScannerSession? session = _session;
    state = const AsyncValue<ScannerSession?>.data(null);
    if (session == null) {
      return;
    }
    try {
      await (await _repository).discardSession(session);
    } on Object catch (error, stackTrace) {
      AppLogger.w('Discarding session failed', error, stackTrace);
    }
  }

  void _emit(ScannerSession session) {
    state = AsyncValue<ScannerSession?>.data(session);
  }

  /// The current session if it is still the one an action started on, else
  /// `null`.
  ScannerSession? _live(int generation, ScannerSession startedOn) {
    final ScannerSession? current = _session;
    if (generation != _generation ||
        current == null ||
        current.id != startedOn.id) {
      return null;
    }
    return current;
  }

  Future<void> _deleteOrphans(
    ScannerRepository repository,
    List<ScanPage> pages,
  ) async {
    for (final ScanPage page in pages) {
      try {
        await repository.deletePage(page);
      } on Object catch (error, stackTrace) {
        AppLogger.w('Could not delete orphaned page files', error, stackTrace);
      }
    }
  }

  Future<void> _deleteQuietly(String path) async {
    try {
      final File file = File(path);
      if (file.existsSync()) {
        await file.delete();
      }
    } on Object catch (error, stackTrace) {
      AppLogger.w('Could not delete $path', error, stackTrace);
    }
  }

  /// Appends [action] to the queue; it starts once everything ahead of it
  /// has finished, successfully or not.
  Future<T> _serialised<T>(Future<T> Function() action) {
    final Future<T> result = _tail.then((_) => action());
    // The tail must never complete with an error, or one failed action would
    // poison every action queued after it.
    _tail = result.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    return result;
  }

  /// Queues [action] and runs it under [_guard].
  ///
  /// [onStale] runs instead of [action] when the session was discarded
  /// between the request and its turn in the queue — e.g. to delete the
  /// camera's temp file that would otherwise never be adopted.
  Future<T> _run<T>(
    Future<T> Function(int generation) action, {
    required T fallback,
    Future<void> Function()? onStale,
  }) {
    final int generation = _generation;
    return _serialised<T>(
      () => _guard<T>(
        () async {
          if (generation != _generation) {
            await onStale?.call();
            return fallback;
          }
          return action(generation);
        },
        fallback: fallback,
        generation: generation,
      ),
    );
  }

  /// Runs [action], converting any failure into an error state without losing
  /// the pages already captured.
  ///
  /// Plain `AsyncValue.guard` would replace the whole state with an error and
  /// blank the editor — losing nothing on disk, but showing the user an empty
  /// screen after, say, one bad import. Keeping the session as the value and
  /// surfacing the failure separately is what makes the scanner recoverable.
  ///
  /// A failure from an action whose session was discarded mid-flight is not
  /// reported: it is almost always the discard itself (the directory it was
  /// writing into is gone), and a banner about a scan the user just threw
  /// away is noise.
  Future<T> _guard<T>(
    Future<T> Function() action, {
    required T fallback,
    required int generation,
  }) async {
    try {
      final T result = await action();
      if (ref.mounted) {
        ref.read(scannerFailureProvider.notifier).clear();
      }
      return result;
    } on Object catch (error, stackTrace) {
      if (generation != _generation || !ref.mounted) {
        AppLogger.d('Scanner action abandoned with its session: $error');
        return fallback;
      }
      final Failure failure = mapExceptionToFailure(error);
      AppLogger.e(
        'Scanner action failed: ${failure.debugDetail}',
        error,
        stackTrace,
      );
      ref.read(scannerFailureProvider.notifier).set(failure);
      return fallback;
    }
  }
}

final AsyncNotifierProvider<ScannerSessionController, ScannerSession?>
scannerSessionProvider =
    AsyncNotifierProvider<ScannerSessionController, ScannerSession?>(
      ScannerSessionController.new,
    );

/// The current session's pages, or empty.
final Provider<List<ScanPage>> scanPagesProvider = Provider<List<ScanPage>>(
  (Ref ref) => ref.watch(scannerSessionProvider).value?.pages ?? const <ScanPage>[],
);

/// The most recent recoverable failure, shown as a dismissible banner rather
/// than replacing the editor.
class ScannerFailureController extends Notifier<Failure?> {
  @override
  Failure? build() => null;

  void set(Failure failure) {
    // Cancellations are a normal outcome of a picker or a native flow.
    if (failure is CancelledFailure) {
      return;
    }
    state = failure;
  }

  void clear() {
    if (state != null) {
      state = null;
    }
  }
}

final NotifierProvider<ScannerFailureController, Failure?>
scannerFailureProvider =
    NotifierProvider<ScannerFailureController, Failure?>(
      ScannerFailureController.new,
    );

// -----------------------------------------------------------------------------
// Rendering
// -----------------------------------------------------------------------------

/// What to render, and how big.
///
/// A record rather than a class so it gets structural equality for free, which
/// is what lets Riverpod cache one provider instance per distinct render.
typedef PageRenderRequest = ({ScanPage page, int maxDimension});

/// The rendered file for a page at a given size.
///
/// Auto-disposing on purpose: a fifty-page session at two sizes would
/// otherwise pin a hundred provider instances alive for the whole session.
/// The disk cache underneath means a re-render after disposal is a file read,
/// not a recomputation.
final pageRenderProvider = FutureProvider.family<File, PageRenderRequest>((
      Ref ref,
      PageRenderRequest request,
    ) async {
      // Only the session *directory* matters here. Watching the whole
      // session made every render provider rebuild on every edit — rotating
      // page 3 re-ran (cache hit or not) the render for all fifty pages and
      // flashed each through a loading state. The page itself is part of the
      // family key, so an edit to *this* page already arrives as a new key.
      final String? directoryPath = ref.watch(
        scannerSessionProvider.select(
          (AsyncValue<ScannerSession?> session) =>
              session.value?.directoryPath,
        ),
      );
      if (directoryPath == null) {
        throw StateError('No active scan session');
      }

      return ref
          .watch(imageRenderServiceProvider)
          .render(
            page: request.page,
            cacheDirectoryPath: ref
                .watch(scannerSessionServiceProvider)
                .renderCachePathFor(directoryPath),
            maxDimension: request.maxDimension,
          );
    }, isAutoDispose: true);

/// Index of the page currently open in the editor.
class SelectedPageIndexController extends Notifier<int> {
  @override
  int build() => 0;

  void select(int index) {
    final int pageCount = ref.read(scanPagesProvider).length;
    if (pageCount == 0) {
      state = 0;
      return;
    }
    state = index.clamp(0, pageCount - 1);
  }
}

final NotifierProvider<SelectedPageIndexController, int>
selectedPageIndexProvider =
    NotifierProvider<SelectedPageIndexController, int>(
      SelectedPageIndexController.new,
    );
