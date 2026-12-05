import 'package:drivescan/features/scanner/domain/entities/scan_filter.dart';
import 'package:drivescan/features/scanner/domain/entities/scan_page.dart';
import 'package:drivescan/features/scanner/domain/entities/scanner_session.dart';
import 'package:flutter_test/flutter_test.dart';

ScanPage _page(String id) => ScanPage(
  id: id,
  sourcePath: '/tmp/$id.jpg',
  capturedAt: DateTime(2026, 7, 27),
);

ScannerSession _session(List<String> ids) => ScannerSession(
  id: 's1',
  createdAt: DateTime(2026, 7, 27),
  directoryPath: '/tmp/s1',
  pages: ids.map(_page).toList(),
);

List<String> _ids(ScannerSession session) =>
    session.pages.map((ScanPage p) => p.id).toList();

void main() {
  group('page ordering', () {
    test('moves a page downward to the index the list reports', () {
      // onReorderItem gives the final index, so moving page "a" to index 2
      // must land it third — not second.
      final ScannerSession result = _session(<String>[
        'a',
        'b',
        'c',
        'd',
      ]).withReorderedPage(0, 2);

      expect(_ids(result), <String>['b', 'c', 'a', 'd']);
    });

    test('moves a page upward', () {
      final ScannerSession result = _session(<String>[
        'a',
        'b',
        'c',
      ]).withReorderedPage(2, 0);

      expect(_ids(result), <String>['c', 'a', 'b']);
    });

    test('ignores an out-of-range source index', () {
      final ScannerSession original = _session(<String>['a', 'b']);
      expect(_ids(original.withReorderedPage(5, 0)), <String>['a', 'b']);
    });

    test('clamps a target index past the end', () {
      final ScannerSession result = _session(<String>[
        'a',
        'b',
      ]).withReorderedPage(0, 99);
      expect(_ids(result), <String>['b', 'a']);
    });
  });

  group('page mutation', () {
    test('updates a page in place without moving it', () {
      final ScannerSession session = _session(<String>['a', 'b', 'c']);
      final ScanPage updated = session.pages[1].copyWith(
        filter: ScanFilter.magicColor,
      );

      final ScannerSession result = session.withUpdatedPage(updated);

      expect(_ids(result), <String>['a', 'b', 'c']);
      expect(result.pages[1].filter, ScanFilter.magicColor);
    });

    test('removing a page leaves the rest in order', () {
      final ScannerSession result = _session(<String>[
        'a',
        'b',
        'c',
      ]).withoutPage('b');

      expect(_ids(result), <String>['a', 'c']);
    });

    test('lookup by id returns null for an unknown page', () {
      expect(_session(<String>['a']).pageById('zz'), isNull);
      expect(_session(<String>['a']).indexOf('zz'), -1);
    });
  });

  group('ScanPage', () {
    test('rotation wraps in both directions', () {
      final ScanPage page = _page('a');

      expect(page.rotatedBy(1).rotationQuarterTurns, 1);
      expect(page.rotatedBy(4).rotationQuarterTurns, 0);
      expect(page.rotatedBy(5).rotationQuarterTurns, 1);
      // Anticlockwise from zero must land on 3, not -1 — a negative value
      // would index out of the render pipeline's rotation table.
      expect(page.rotatedBy(-1).rotationQuarterTurns, 3);
    });

    test('render signature changes with every visual input', () {
      final ScanPage page = _page('a');
      final String base = page.renderSignature;

      expect(
        page.copyWith(filter: ScanFilter.blackWhite).renderSignature,
        isNot(base),
      );
      expect(page.rotatedBy(1).renderSignature, isNot(base));
      expect(
        page.copyWith(croppedPath: '/tmp/a_crop.jpg').renderSignature,
        isNot(base),
      );
    });

    test('re-cropping changes the render signature', () {
      // Two successive crops of one page produce two differently stamped
      // files. If the signature only recorded "cropped or not", the render
      // cache (and FileImage, which caches by path) would keep serving the
      // first crop after the second was applied.
      final ScanPage first = _page(
        'a',
      ).copyWith(croppedPath: '/tmp/s1/a_crop_lx1.jpg');
      final ScanPage second = first.copyWith(
        croppedPath: '/tmp/s1/a_crop_lx2.jpg',
      );

      expect(second.renderSignature, isNot(first.renderSignature));
      expect(
        first.copyWith(croppedPath: null).renderSignature,
        isNot(first.renderSignature),
      );
    });

    test('render signature is filename-safe and keeps the page-id prefix', () {
      final ScanPage page = _page(
        'a',
      ).copyWith(croppedPath: r'C:\tmp\s1\a_crop-weird name.jpg');
      final String signature = page.renderSignature;

      expect(signature, startsWith('a-'));
      expect(signature, isNot(contains('/')));
      expect(signature, isNot(contains(r'\')));
      expect(signature, isNot(contains(' ')));
      // Exactly the four dash-separated fields: id, crop, rotation, filter.
      expect(signature.split('-'), hasLength(4));
    });

    test('renders from the cropped file once one exists', () {
      final ScanPage page = _page('a');
      expect(page.renderSourcePath, page.sourcePath);
      expect(page.isCropped, isFalse);

      final ScanPage cropped = page.copyWith(croppedPath: '/tmp/a_crop.jpg');
      expect(cropped.renderSourcePath, '/tmp/a_crop.jpg');
      expect(cropped.isCropped, isTrue);
    });
  });
}
