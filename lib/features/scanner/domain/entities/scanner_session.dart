import 'package:drivescan/features/scanner/domain/entities/scan_page.dart';
import 'package:freezed_annotation/freezed_annotation.dart';

part 'scanner_session.freezed.dart';
part 'scanner_session.g.dart';

/// A scan in progress: the pages captured so far and the temp directory
/// holding their files.
///
/// Lives until the user exports (Phase 3) or discards. Everything under
/// [directoryPath] is deleted when the session ends, which is why every page
/// file must be written there rather than left wherever the camera or picker
/// put it.
@freezed
abstract class ScannerSession with _$ScannerSession {
  const factory ScannerSession({
    required String id,
    required DateTime createdAt,

    /// Absolute path to this session's scratch directory.
    required String directoryPath,

    @Default(<ScanPage>[]) List<ScanPage> pages,
  }) = _ScannerSession;

  const ScannerSession._();

  factory ScannerSession.fromJson(Map<String, dynamic> json) =>
      _$ScannerSessionFromJson(json);

  int get pageCount => pages.length;

  bool get isEmpty => pages.isEmpty;

  bool get isNotEmpty => pages.isNotEmpty;

  /// Position of a page, or `-1`.
  int indexOf(String pageId) =>
      pages.indexWhere((ScanPage page) => page.id == pageId);

  ScanPage? pageById(String pageId) {
    final int index = indexOf(pageId);
    return index == -1 ? null : pages[index];
  }

  /// Replaces a page in place, leaving order untouched.
  ScannerSession withUpdatedPage(ScanPage page) {
    final int index = indexOf(page.id);
    if (index == -1) {
      return this;
    }
    final List<ScanPage> next = List<ScanPage>.of(pages)..[index] = page;
    return copyWith(pages: next);
  }

  ScannerSession withAddedPages(Iterable<ScanPage> newPages) =>
      copyWith(pages: <ScanPage>[...pages, ...newPages]);

  ScannerSession withoutPage(String pageId) => copyWith(
    pages: pages.where((ScanPage page) => page.id != pageId).toList(),
  );

  /// Moves the page at [oldIndex] to [newIndex].
  ///
  /// [newIndex] is the *final* resting index, already accounting for the
  /// removal. This matches `ReorderableListView.onReorderItem`, which performs
  /// that adjustment itself — the older `onReorder` callback passed a raw
  /// index that had to be decremented when dragging downward, and applying
  /// that correction here as well would move the page one slot short.
  ScannerSession withReorderedPage(int oldIndex, int newIndex) {
    if (oldIndex < 0 || oldIndex >= pages.length) {
      return this;
    }
    final List<ScanPage> next = List<ScanPage>.of(pages);
    final ScanPage moved = next.removeAt(oldIndex);
    next.insert(newIndex.clamp(0, next.length), moved);
    return copyWith(pages: next);
  }
}
