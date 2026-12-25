// Upstream: src/vs/editor/test/common/viewLayout/lineHeights.test.ts
import 'dart:math';

import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/coordinates_converter.dart';
import 'package:donaco/src/editor/common/model.dart';
import 'package:donaco/src/editor/common/model/text_model.dart';
import 'package:donaco/src/editor/common/view_layout/line_heights.dart';
import 'package:test/test.dart';

import '../../../../base/test/common/utils.dart';

void main() {
  group('Editor ViewLayout - LineHeightsManager', () {
    ensureNoDisposablesAreLeakedInTestSuite();

    test('default line height is used when no custom heights exist', () {
      final manager = LineHeightsManager(10, []);

      // Check individual line heights
      expect(manager.heightForLineNumber(1), 10);
      expect(manager.heightForLineNumber(5), 10);
      expect(manager.heightForLineNumber(100), 10);

      // Check accumulated heights
      expect(manager.getAccumulatedLineHeightsIncludingLineNumber(1), 10);
      expect(manager.getAccumulatedLineHeightsIncludingLineNumber(5), 50);
      expect(manager.getAccumulatedLineHeightsIncludingLineNumber(10), 100);
    });

    test('can change default line height', () {
      final manager = LineHeightsManager(10, []);
      manager.defaultLineHeight = 20;

      // Check individual line heights
      expect(manager.heightForLineNumber(1), 20);
      expect(manager.heightForLineNumber(5), 20);

      // Check accumulated heights
      expect(manager.getAccumulatedLineHeightsIncludingLineNumber(1), 20);
      expect(manager.getAccumulatedLineHeightsIncludingLineNumber(5), 100);
    });

    test('can add single custom line height', () {
      final manager = LineHeightsManager(10, []);
      manager.insertOrChangeCustomLineHeight(
        'dec1',
        startLineNumber: 3,
        endLineNumber: 3,
        lineHeight: 20,
      );

      // Check individual line heights
      expect(manager.heightForLineNumber(1), 10);
      expect(manager.heightForLineNumber(2), 10);
      expect(manager.heightForLineNumber(3), 20);
      expect(manager.heightForLineNumber(4), 10);

      // Check accumulated heights
      expect(manager.getAccumulatedLineHeightsIncludingLineNumber(1), 10);
      expect(manager.getAccumulatedLineHeightsIncludingLineNumber(2), 20);
      expect(manager.getAccumulatedLineHeightsIncludingLineNumber(3), 40);
      expect(manager.getAccumulatedLineHeightsIncludingLineNumber(4), 50);
    });

    test('lists custom line heights once per line, as the same array until they change', () {
      final manager = LineHeightsManager(10, []);
      manager.insertOrChangeCustomLineHeight(
        'dec1',
        startLineNumber: 3,
        endLineNumber: 4,
        lineHeight: 20,
      );
      manager.insertOrChangeCustomLineHeight(
        'dec2',
        startLineNumber: 4,
        endLineNumber: 4,
        lineHeight: 30,
      );
      final heights = manager.getCustomLineHeights();
      expect(heights, [
        (lineNumber: 3, height: 20),
        (lineNumber: 4, height: 30),
      ]);
      expect(manager.getCustomLineHeights(), same(heights));

      manager.onLinesInserted(1, 2);
      expect(manager.getCustomLineHeights(), [
        (lineNumber: 5, height: 20),
        (lineNumber: 6, height: 30),
      ]);
      manager.removeCustomLineHeight('dec2');
      expect(manager.getCustomLineHeights(), [
        (lineNumber: 5, height: 20),
        (lineNumber: 6, height: 20),
      ]);
    });

    test('can add multiple custom line heights', () {
      final manager = LineHeightsManager(10, []);
      manager.insertOrChangeCustomLineHeight(
        'dec1',
        startLineNumber: 2,
        endLineNumber: 2,
        lineHeight: 15,
      );
      manager.insertOrChangeCustomLineHeight(
        'dec2',
        startLineNumber: 4,
        endLineNumber: 4,
        lineHeight: 25,
      );

      // Check individual line heights
      expect(manager.heightForLineNumber(1), 10);
      expect(manager.heightForLineNumber(2), 15);
      expect(manager.heightForLineNumber(3), 10);
      expect(manager.heightForLineNumber(4), 25);
      expect(manager.heightForLineNumber(5), 10);

      // Check accumulated heights
      expect(manager.getAccumulatedLineHeightsIncludingLineNumber(1), 10);
      expect(manager.getAccumulatedLineHeightsIncludingLineNumber(2), 25);
      expect(manager.getAccumulatedLineHeightsIncludingLineNumber(3), 35);
      expect(manager.getAccumulatedLineHeightsIncludingLineNumber(4), 60);
      expect(manager.getAccumulatedLineHeightsIncludingLineNumber(5), 70);
    });

    test('can add range of custom line heights', () {
      final manager = LineHeightsManager(10, []);
      manager.insertOrChangeCustomLineHeight(
        'dec1',
        startLineNumber: 2,
        endLineNumber: 4,
        lineHeight: 15,
      );

      // Check individual line heights
      expect(manager.heightForLineNumber(1), 10);
      expect(manager.heightForLineNumber(2), 15);
      expect(manager.heightForLineNumber(3), 15);
      expect(manager.heightForLineNumber(4), 15);
      expect(manager.heightForLineNumber(5), 10);

      // Check accumulated heights
      expect(manager.getAccumulatedLineHeightsIncludingLineNumber(1), 10);
      expect(manager.getAccumulatedLineHeightsIncludingLineNumber(2), 25);
      expect(manager.getAccumulatedLineHeightsIncludingLineNumber(3), 40);
      expect(manager.getAccumulatedLineHeightsIncludingLineNumber(4), 55);
      expect(manager.getAccumulatedLineHeightsIncludingLineNumber(5), 65);
    });

    test('can change existing custom line height', () {
      final manager = LineHeightsManager(10, []);
      manager.insertOrChangeCustomLineHeight(
        'dec1',
        startLineNumber: 3,
        endLineNumber: 3,
        lineHeight: 20,
      );
      expect(manager.heightForLineNumber(3), 20);

      manager.insertOrChangeCustomLineHeight(
        'dec1',
        startLineNumber: 3,
        endLineNumber: 3,
        lineHeight: 30,
      );
      expect(manager.heightForLineNumber(3), 30);

      // Check accumulated heights after change
      expect(manager.getAccumulatedLineHeightsIncludingLineNumber(3), 50);
      expect(manager.getAccumulatedLineHeightsIncludingLineNumber(4), 60);
    });

    test('can remove custom line height', () {
      final manager = LineHeightsManager(10, []);
      manager.insertOrChangeCustomLineHeight(
        'dec1',
        startLineNumber: 3,
        endLineNumber: 3,
        lineHeight: 20,
      );
      expect(manager.heightForLineNumber(3), 20);

      manager.removeCustomLineHeight('dec1');
      expect(manager.heightForLineNumber(3), 10);

      // Check accumulated heights after removal
      expect(manager.getAccumulatedLineHeightsIncludingLineNumber(3), 30);
      expect(manager.getAccumulatedLineHeightsIncludingLineNumber(4), 40);
    });

    test('handles overlapping custom line heights (last one wins)', () {
      final manager = LineHeightsManager(10, []);
      manager.insertOrChangeCustomLineHeight(
        'dec1',
        startLineNumber: 3,
        endLineNumber: 5,
        lineHeight: 20,
      );
      manager.insertOrChangeCustomLineHeight(
        'dec2',
        startLineNumber: 4,
        endLineNumber: 6,
        lineHeight: 30,
      );

      expect(manager.heightForLineNumber(2), 10);
      expect(manager.heightForLineNumber(3), 20);
      expect(manager.heightForLineNumber(4), 30);
      expect(manager.heightForLineNumber(5), 30);
      expect(manager.heightForLineNumber(6), 30);
      expect(manager.heightForLineNumber(7), 10);
    });

    test('handles deleting lines before custom line heights', () {
      final manager = LineHeightsManager(10, []);
      manager.insertOrChangeCustomLineHeight(
        'dec1',
        startLineNumber: 10,
        endLineNumber: 12,
        lineHeight: 20,
      );

      manager.onLinesDeleted(5, 7); // Delete lines 5-7

      expect(manager.heightForLineNumber(7), 20); // Was line 10
      expect(manager.heightForLineNumber(8), 20); // Was line 11
      expect(manager.heightForLineNumber(9), 20); // Was line 12
      expect(manager.heightForLineNumber(10), 10);
    });

    test('handles deleting lines overlapping with custom line heights', () {
      final manager = LineHeightsManager(10, []);
      manager.insertOrChangeCustomLineHeight(
        'dec1',
        startLineNumber: 5,
        endLineNumber: 10,
        lineHeight: 20,
      );

      manager.onLinesDeleted(
        7,
        12,
      ); // Delete lines 7-12, including part of decoration

      expect(manager.heightForLineNumber(5), 20);
      expect(manager.heightForLineNumber(6), 20);
      expect(manager.heightForLineNumber(7), 10);
    });

    test(
      'handles deleting lines containing custom line heights completely',
      () {
        final manager = LineHeightsManager(10, []);
        manager.insertOrChangeCustomLineHeight(
          'dec1',
          startLineNumber: 5,
          endLineNumber: 7,
          lineHeight: 20,
        );

        manager.onLinesDeleted(
          4,
          8,
        ); // Delete lines 4-8, completely contains decoration

        // The decoration collapses to a single line which matches the behavior in the text buffer
        expect(manager.heightForLineNumber(3), 10);
        expect(manager.heightForLineNumber(4), 20);
        expect(manager.heightForLineNumber(5), 10);
      },
    );

    test('handles deleting lines at the very beginning', () {
      final manager = LineHeightsManager(10, []);
      manager.insertOrChangeCustomLineHeight(
        'decA',
        startLineNumber: 1,
        endLineNumber: 1,
        lineHeight: 40,
      );

      manager.onLinesDeleted(
        2,
        4,
      ); // Delete lines 2-4 after the variable line height

      // Check individual line heights
      expect(manager.heightForLineNumber(1), 40);
    });

    test('handles inserting lines before custom line heights', () {
      final manager = LineHeightsManager(10, []);
      manager.insertOrChangeCustomLineHeight(
        'dec1',
        startLineNumber: 5,
        endLineNumber: 7,
        lineHeight: 20,
      );

      manager.onLinesInserted(3, 4); // Insert 2 lines at line 3

      expect(manager.heightForLineNumber(5), 10);
      expect(manager.heightForLineNumber(6), 10);
      expect(manager.heightForLineNumber(7), 20); // Was line 5
      expect(manager.heightForLineNumber(8), 20); // Was line 6
      expect(manager.heightForLineNumber(9), 20); // Was line 7
    });

    test('handles inserting lines inside custom line heights range', () {
      final manager = LineHeightsManager(10, []);
      manager.insertOrChangeCustomLineHeight(
        'dec1',
        startLineNumber: 5,
        endLineNumber: 7,
        lineHeight: 20,
      );

      manager.onLinesInserted(6, 7); // Insert 2 lines at line 6

      expect(manager.heightForLineNumber(5), 20);
      expect(manager.heightForLineNumber(6), 20);
      expect(manager.heightForLineNumber(7), 20);
      expect(manager.heightForLineNumber(8), 20);
      expect(manager.heightForLineNumber(9), 20);
    });

    test('changing decoration id maintains custom line height', () {
      final manager = LineHeightsManager(10, []);
      manager.insertOrChangeCustomLineHeight(
        'dec1',
        startLineNumber: 5,
        endLineNumber: 7,
        lineHeight: 20,
      );

      manager.removeCustomLineHeight('dec1');
      manager.insertOrChangeCustomLineHeight(
        'dec2',
        startLineNumber: 5,
        endLineNumber: 7,
        lineHeight: 20,
      );

      expect(manager.heightForLineNumber(5), 20);
      expect(manager.heightForLineNumber(6), 20);
      expect(manager.heightForLineNumber(7), 20);
    });

    test('accumulates heights correctly with complex setup', () {
      final manager = LineHeightsManager(10, []);
      manager.insertOrChangeCustomLineHeight(
        'dec1',
        startLineNumber: 3,
        endLineNumber: 3,
        lineHeight: 15,
      );
      manager.insertOrChangeCustomLineHeight(
        'dec2',
        startLineNumber: 5,
        endLineNumber: 7,
        lineHeight: 20,
      );
      manager.insertOrChangeCustomLineHeight(
        'dec3',
        startLineNumber: 10,
        endLineNumber: 10,
        lineHeight: 30,
      );

      // Check accumulated heights
      expect(manager.getAccumulatedLineHeightsIncludingLineNumber(1), 10);
      expect(manager.getAccumulatedLineHeightsIncludingLineNumber(2), 20);
      expect(manager.getAccumulatedLineHeightsIncludingLineNumber(3), 35);
      expect(manager.getAccumulatedLineHeightsIncludingLineNumber(4), 45);
      expect(manager.getAccumulatedLineHeightsIncludingLineNumber(5), 65);
      expect(manager.getAccumulatedLineHeightsIncludingLineNumber(7), 105);
      expect(manager.getAccumulatedLineHeightsIncludingLineNumber(9), 125);
      expect(manager.getAccumulatedLineHeightsIncludingLineNumber(10), 155);
    });

    test('partial deletion with multiple lines for the same decoration ID', () {
      final manager = LineHeightsManager(10, []);
      manager.insertOrChangeCustomLineHeight(
        'decSame',
        startLineNumber: 5,
        endLineNumber: 5,
        lineHeight: 20,
      );
      manager.insertOrChangeCustomLineHeight(
        'decSame',
        startLineNumber: 6,
        endLineNumber: 6,
        lineHeight: 25,
      );

      // Delete one line that partially intersects the same decoration
      manager.onLinesDeleted(6, 6);

      // Check individual line heights
      expect(manager.heightForLineNumber(5), 10);
      expect(manager.heightForLineNumber(6), 25);
    });

    test('overlapping decorations use maximum line height', () {
      final manager = LineHeightsManager(10, []);
      manager.insertOrChangeCustomLineHeight(
        'decA',
        startLineNumber: 3,
        endLineNumber: 5,
        lineHeight: 40,
      );
      manager.insertOrChangeCustomLineHeight(
        'decB',
        startLineNumber: 4,
        endLineNumber: 6,
        lineHeight: 30,
      );

      // Check individual line heights
      expect(manager.heightForLineNumber(3), 40);
      expect(manager.heightForLineNumber(4), 40);
      expect(manager.heightForLineNumber(5), 40);
      expect(manager.heightForLineNumber(6), 30);
    });

    test('onLinesInserted with same decoration ID extending to inserted line', () {
      final manager = LineHeightsManager(10, []);
      // Set up a special line at line 1 with decoration 'decA'
      manager.insertOrChangeCustomLineHeight(
        'decA',
        startLineNumber: 1,
        endLineNumber: 1,
        lineHeight: 30,
      );

      expect(manager.heightForLineNumber(1), 30);
      expect(manager.heightForLineNumber(2), 10);

      // Insert line 2 to line 2, with the same decoration ID 'decA' covering line 2
      manager.onLinesInserted(2, 2);
      manager.insertOrChangeCustomLineHeight(
        'decA',
        startLineNumber: 2,
        endLineNumber: 2,
        lineHeight: 30,
      );

      // After insertion, the decoration 'decA' now covers line 2
      // Since insertOrChangeCustomLineHeight removes the old decoration first,
      // line 1 no longer has the custom height, and line 2 gets it
      expect(manager.heightForLineNumber(1), 10);
      expect(manager.heightForLineNumber(2), 30);
      expect(manager.heightForLineNumber(3), 10);
    });
  });

  group('Editor ViewLayout - LineHeightsManager (auto-commit on read)', () {
    ensureNoDisposablesAreLeakedInTestSuite();

    // --- Auto-commit on read: reads without explicit commit() ---

    test('read after single insert without commit', () {
      final manager = LineHeightsManager(10, []);
      manager.insertOrChangeCustomLineHeight(
        'dec1',
        startLineNumber: 3,
        endLineNumber: 3,
        lineHeight: 20,
      );
      // No commit() call — read should still work
      expect(manager.heightForLineNumber(1), 10);
      expect(manager.heightForLineNumber(3), 20);
      expect(manager.heightForLineNumber(4), 10);
      expect(manager.getAccumulatedLineHeightsIncludingLineNumber(3), 40);
      expect(manager.getAccumulatedLineHeightsIncludingLineNumber(4), 50);
    });

    test('read after multiple inserts without commit', () {
      final manager = LineHeightsManager(10, []);
      manager.insertOrChangeCustomLineHeight(
        'dec1',
        startLineNumber: 2,
        endLineNumber: 2,
        lineHeight: 15,
      );
      manager.insertOrChangeCustomLineHeight(
        'dec2',
        startLineNumber: 4,
        endLineNumber: 4,
        lineHeight: 25,
      );
      // No commit() call
      expect(manager.heightForLineNumber(2), 15);
      expect(manager.heightForLineNumber(3), 10);
      expect(manager.heightForLineNumber(4), 25);
      expect(manager.getAccumulatedLineHeightsIncludingLineNumber(4), 60);
      expect(manager.getAccumulatedLineHeightsIncludingLineNumber(5), 70);
    });

    test('read after remove without commit', () {
      final manager = LineHeightsManager(10, []);
      manager.insertOrChangeCustomLineHeight(
        'dec1',
        startLineNumber: 3,
        endLineNumber: 3,
        lineHeight: 20,
      );
      expect(manager.heightForLineNumber(3), 20);

      manager.removeCustomLineHeight('dec1');
      // No commit() call
      expect(manager.heightForLineNumber(3), 10);
      expect(manager.getAccumulatedLineHeightsIncludingLineNumber(3), 30);
    });

    test('insert then remove same decoration without commit', () {
      final manager = LineHeightsManager(10, []);
      manager.insertOrChangeCustomLineHeight(
        'dec1',
        startLineNumber: 3,
        endLineNumber: 3,
        lineHeight: 20,
      );
      manager.removeCustomLineHeight('dec1');
      // No commit() call — should see default height
      expect(manager.heightForLineNumber(3), 10);
      expect(manager.getAccumulatedLineHeightsIncludingLineNumber(3), 30);
    });

    test('insert same decoration ID twice without commit replaces first', () {
      final manager = LineHeightsManager(10, []);
      manager.insertOrChangeCustomLineHeight(
        'dec1',
        startLineNumber: 3,
        endLineNumber: 3,
        lineHeight: 20,
      );
      manager.insertOrChangeCustomLineHeight(
        'dec1',
        startLineNumber: 5,
        endLineNumber: 5,
        lineHeight: 30,
      );
      // No commit() — second call should replace first
      expect(manager.heightForLineNumber(3), 10);
      expect(manager.heightForLineNumber(5), 30);
      expect(manager.getAccumulatedLineHeightsIncludingLineNumber(5), 70);
    });

    test('interleaved callers: remove must cancel queued inserts before first flush', () {
      final manager = LineHeightsManager(10, []);

      // Caller A queues decoration insert.
      manager.insertOrChangeCustomLineHeight(
        'decA',
        startLineNumber: 3,
        endLineNumber: 3,
        lineHeight: 20,
      );
      // Caller B queues independent insert.
      manager.insertOrChangeCustomLineHeight(
        'decB',
        startLineNumber: 4,
        endLineNumber: 4,
        lineHeight: 30,
      );
      // Caller A removes its decoration before any flush occurs.
      manager.removeCustomLineHeight('decA');
      // Caller B triggers a structural change that causes queue flush in the middle of commit.
      manager.onLinesInserted(1, 1);

      // decA must stay removed. If queued inserts are not canceled on remove, decA incorrectly survives.
      expect(manager.heightForLineNumber(4), 10);
      expect(manager.heightForLineNumber(5), 30);
      expect(manager.getAccumulatedLineHeightsIncludingLineNumber(5), 70);
    });

    test('interleaved callers: remove must cancel queued inserts before delete flush', () {
      final manager = LineHeightsManager(10, []);

      manager.insertOrChangeCustomLineHeight(
        'decA',
        startLineNumber: 3,
        endLineNumber: 3,
        lineHeight: 20,
      );
      manager.insertOrChangeCustomLineHeight(
        'decB',
        startLineNumber: 5,
        endLineNumber: 5,
        lineHeight: 30,
      );
      manager.removeCustomLineHeight('decA');
      manager.onLinesDeleted(1, 1);

      // After deleting line 1, decB shifts from line 5 to line 4.
      // decA must remain removed even though its insert was queued before the remove.
      expect(manager.heightForLineNumber(2), 10);
      expect(manager.heightForLineNumber(3), 10);
      expect(manager.heightForLineNumber(4), 30);
      expect(manager.getAccumulatedLineHeightsIncludingLineNumber(4), 60);
    });

    // --- Interleaved operations ---

    test('interleaved: insert, insert, onLinesInserted, onLinesDeleted, remove, remove, insert, insert, read', () {
      final manager = LineHeightsManager(10, []);
      // Step 1-2: two inserts
      manager.insertOrChangeCustomLineHeight(
        'dec1',
        startLineNumber: 2,
        endLineNumber: 2,
        lineHeight: 20,
      );
      manager.insertOrChangeCustomLineHeight(
        'dec2',
        startLineNumber: 5,
        endLineNumber: 5,
        lineHeight: 30,
      );
      // Step 3: insert 2 lines at line 3 (shifts dec2 from line 5 → 7)
      manager.onLinesInserted(3, 4);
      // Step 4: delete line 1 (shifts dec1 from line 2 → 1, dec2 from line 7 → 6)
      manager.onLinesDeleted(1, 1);
      // Step 5-6: remove the two decorations
      manager.removeCustomLineHeight('dec1');
      manager.removeCustomLineHeight('dec2');
      // Step 7-8: two inserts
      manager.insertOrChangeCustomLineHeight(
        'dec3',
        startLineNumber: 3,
        endLineNumber: 3,
        lineHeight: 40,
      );
      manager.insertOrChangeCustomLineHeight(
        'dec4',
        startLineNumber: 5,
        endLineNumber: 5,
        lineHeight: 50,
      );
      // Read — no explicit commit
      expect(manager.heightForLineNumber(1), 10);
      expect(manager.heightForLineNumber(3), 40);
      expect(manager.heightForLineNumber(4), 10);
      expect(manager.heightForLineNumber(5), 50);
      expect(manager.heightForLineNumber(6), 10);
    });

    test('interleaved: insert, onLinesInserted, remove, read', () {
      final manager = LineHeightsManager(10, []);
      manager.insertOrChangeCustomLineHeight(
        'dec1',
        startLineNumber: 3,
        endLineNumber: 3,
        lineHeight: 20,
      );
      // Insert 1 line at line 1 → dec1 shifts from 3 → 4
      manager.onLinesInserted(1, 1);
      manager.removeCustomLineHeight('dec1');
      // Read — no explicit commit
      expect(manager.heightForLineNumber(3), 10);
      expect(manager.heightForLineNumber(4), 10);
    });

    test('interleaved: onLinesDeleted, insert, read', () {
      final manager = LineHeightsManager(10, []);
      manager.insertOrChangeCustomLineHeight(
        'dec1',
        startLineNumber: 5,
        endLineNumber: 5,
        lineHeight: 20,
      );
      // Delete lines 1-2 → dec1 shifts from 5 → 3
      manager.onLinesDeleted(1, 2);
      // Insert a decoration
      manager.insertOrChangeCustomLineHeight(
        'dec2',
        startLineNumber: 1,
        endLineNumber: 1,
        lineHeight: 30,
      );
      // Read — no explicit commit
      expect(manager.heightForLineNumber(1), 30);
      expect(manager.heightForLineNumber(2), 10);
      expect(manager.heightForLineNumber(3), 20);
    });

    test('interleaved: insert, onLinesDeleted, insert, read', () {
      final manager = LineHeightsManager(10, []);
      manager.insertOrChangeCustomLineHeight(
        'dec1',
        startLineNumber: 3,
        endLineNumber: 3,
        lineHeight: 20,
      );
      // Delete line 1 → dec1 should shift from 3 → 2
      manager.onLinesDeleted(1, 1);
      // Add another decoration
      manager.insertOrChangeCustomLineHeight(
        'dec2',
        startLineNumber: 5,
        endLineNumber: 5,
        lineHeight: 30,
      );
      // Read — no explicit commit
      expect(manager.heightForLineNumber(1), 10);
      expect(manager.heightForLineNumber(2), 20);
      expect(manager.heightForLineNumber(5), 30);
      expect(manager.getAccumulatedLineHeightsIncludingLineNumber(5), 80);
    });

    // --- Edge cases ---

    test('onLinesInserted then onLinesDeleted without reads between', () {
      final manager = LineHeightsManager(10, []);
      manager.insertOrChangeCustomLineHeight(
        'dec1',
        startLineNumber: 3,
        endLineNumber: 3,
        lineHeight: 20,
      );
      // Insert 2 lines at line 1 → dec1 moves from 3 → 5
      manager.onLinesInserted(1, 2);
      // Delete line 1 → dec1 moves from 5 → 4
      manager.onLinesDeleted(1, 1);
      // Read
      expect(manager.heightForLineNumber(4), 20);
      expect(manager.heightForLineNumber(3), 10);
      expect(manager.getAccumulatedLineHeightsIncludingLineNumber(4), 50);
    });

    test('multiple onLinesInserted without reads between', () {
      final manager = LineHeightsManager(10, []);
      manager.insertOrChangeCustomLineHeight(
        'dec1',
        startLineNumber: 3,
        endLineNumber: 3,
        lineHeight: 20,
      );
      // Insert 1 line at line 1 → dec1 at 3 → 4
      manager.onLinesInserted(1, 1);
      // Insert 1 line at line 1 → dec1 at 4 → 5
      manager.onLinesInserted(1, 1);
      // Read
      expect(manager.heightForLineNumber(5), 20);
      expect(manager.heightForLineNumber(3), 10);
      expect(manager.heightForLineNumber(4), 10);
    });

    test('multiple onLinesDeleted without reads between', () {
      final manager = LineHeightsManager(10, []);
      manager.insertOrChangeCustomLineHeight(
        'dec1',
        startLineNumber: 10,
        endLineNumber: 10,
        lineHeight: 20,
      );
      // Delete lines 1-2 → dec1 at 10 → 8
      manager.onLinesDeleted(1, 2);
      // Delete lines 1-2 → dec1 at 8 → 6
      manager.onLinesDeleted(1, 2);
      // Read
      expect(manager.heightForLineNumber(6), 20);
      expect(manager.heightForLineNumber(7), 10);
    });

    test('pending insert then onLinesDeleted affecting that line', () {
      final manager = LineHeightsManager(10, []);
      // Insert a decoration at line 3 (pending, not committed)
      manager.insertOrChangeCustomLineHeight(
        'dec1',
        startLineNumber: 3,
        endLineNumber: 3,
        lineHeight: 20,
      );
      // Delete line 3 — should remove/collapse the pending decoration
      manager.onLinesDeleted(3, 3);
      // Read — the decoration was on the deleted line
      // The decoration collapses to line 3 (fromLineNumber) per onLinesDeleted behavior
      expect(manager.heightForLineNumber(3), 20);
    });

    test('pending insert then onLinesInserted shifting that line', () {
      final manager = LineHeightsManager(10, []);
      // Insert a decoration at line 3 (pending, not committed)
      manager.insertOrChangeCustomLineHeight(
        'dec1',
        startLineNumber: 3,
        endLineNumber: 3,
        lineHeight: 20,
      );
      // Insert 2 lines before it at line 1 → should shift dec1 from 3 → 5
      manager.onLinesInserted(1, 2);
      // Read
      expect(manager.heightForLineNumber(3), 10);
      expect(manager.heightForLineNumber(5), 20);
    });

    test(
      'accumulated heights correct after interleaved ops without commit',
      () {
        final manager = LineHeightsManager(10, []);
        manager.insertOrChangeCustomLineHeight(
          'dec1',
          startLineNumber: 2,
          endLineNumber: 2,
          lineHeight: 15,
        );
        manager.insertOrChangeCustomLineHeight(
          'dec2',
          startLineNumber: 4,
          endLineNumber: 4,
          lineHeight: 25,
        );
        // No commit — verify accumulated heights
        expect(manager.getAccumulatedLineHeightsIncludingLineNumber(1), 10);
        expect(manager.getAccumulatedLineHeightsIncludingLineNumber(2), 25);
        expect(manager.getAccumulatedLineHeightsIncludingLineNumber(3), 35);
        expect(manager.getAccumulatedLineHeightsIncludingLineNumber(4), 60);
        expect(manager.getAccumulatedLineHeightsIncludingLineNumber(5), 70);
      },
    );

    test('constructor with initial data works without explicit commit', () {
      final data = [
        const CustomLineHeightData(
          'dec1',
          startLineNumber: 2,
          endLineNumber: 4,
          lineHeight: 20,
        ),
        const CustomLineHeightData(
          'dec2',
          startLineNumber: 6,
          endLineNumber: 6,
          lineHeight: 30,
        ),
      ];
      final manager = LineHeightsManager(10, data);
      expect(manager.heightForLineNumber(1), 10);
      expect(manager.heightForLineNumber(2), 20);
      expect(manager.heightForLineNumber(3), 20);
      expect(manager.heightForLineNumber(4), 20);
      expect(manager.heightForLineNumber(5), 10);
      expect(manager.heightForLineNumber(6), 30);
      expect(manager.getAccumulatedLineHeightsIncludingLineNumber(6), 110);
    });

    test('deleting line 2 with lineHeightsRemoved re-adding at line 1 moves special line to line 1', () {
      final manager = LineHeightsManager(10, []);
      manager.insertOrChangeCustomLineHeight(
        'dec1',
        startLineNumber: 2,
        endLineNumber: 2,
        lineHeight: 20,
      );
      expect(manager.heightForLineNumber(2), 20);
      manager.onLinesDeleted(2, 2);
      manager.insertOrChangeCustomLineHeight(
        'dec1',
        startLineNumber: 1,
        endLineNumber: 1,
        lineHeight: 20,
      );
      expect(manager.heightForLineNumber(1), 20);
    });
  });

  // VS Code gives some of these lines another height, see
  // port/notes/view_model.md. The numbers are worked out by hand.
  group('not in upstream', () {
    /// 30 lines or more, of 10 pixels where nothing else is said.
    LineHeightsManager create(List<(String, int, int, double)> heights) =>
        LineHeightsManager(10, [
          for (final (id, start, end, height) in heights)
            CustomLineHeightData(
              id,
              startLineNumber: start,
              endLineNumber: end,
              lineHeight: height,
            ),
        ]);
    void expectHeights(LineHeightsManager manager, Map<int, int> heights) {
      expect({
        for (final (:lineNumber, :height) in manager.getCustomLineHeights())
          lineNumber: height,
      }, heights);
      var sum = 0;
      for (var line = 1; line <= 30; line++) {
        final height = heights[line] ?? manager.defaultLineHeight;
        expect(manager.heightForLineNumber(line), height, reason: '$line');
        expect(
          manager.getAccumulatedLineHeightsIncludingLineNumber(line),
          sum += height,
          reason: 'up to $line',
        );
      }
    }

    test('a line behind the deleted ones keeps its height', () {
      for (final (from, to, heights) in [
        // Line 8 has no height of its own.
        (4, 8, {4: 20, 15: 30}),
        // Line 5 has one.
        (4, 5, {4: 20, 18: 30}),
        (5, 5, {5: 20, 19: 30}),
        // No line with a height of its own is deleted.
        (10, 12, {5: 20, 17: 30}),
        // Both are.
        (5, 20, {5: 30}),
      ]) {
        final manager = create([('a', 5, 5, 20), ('b', 20, 20, 30)])
          ..onLinesDeleted(from, to);
        expectHeights(manager, heights);
      }
      final manager = create([('a', 5, 5, 20), ('b', 20, 20, 30)])
        ..onLinesDeleted(4, 8);
      expect(manager.getAccumulatedLineHeightsIncludingLineNumber(25), 280);
    });

    test('a decoration that comes to a line gives it its own height', () {
      // The first one ends at line 4 then.
      expectHeights(
        create([('a', 3, 5, 50), ('b', 5, 5, 20)])..onLinesDeleted(5, 5),
        {3: 50, 4: 50, 5: 20},
      );
      // Line 6 becomes line 5, on which the first one stays.
      for (final (first, second) in [(20.0, 30.0), (30.0, 20.0)]) {
        expectHeights(
          create([('a', 5, 5, first), ('b', 6, 6, second)])
            ..onLinesDeleted(5, 5),
          {5: 30},
        );
      }
    });

    test('without the highest decoration a line gets the next height', () {
      for (final heights in [
        [('tall', 5, 5, 40.0), ('low', 5, 5, 20.0)],
        [('low', 5, 5, 20.0), ('tall', 5, 5, 40.0)],
      ]) {
        final manager = create(heights);
        expectHeights(manager, {5: 40});
        manager.removeCustomLineHeight('tall');
        expectHeights(manager, {5: 20});
        manager.removeCustomLineHeight('low');
        expectHeights(manager, {});
      }
    });

    test('a decoration that is added to two others can be the highest', () {
      final manager = create([('a', 4, 6, 20), ('b', 5, 6, 30)]);
      expectHeights(manager, {4: 20, 5: 30, 6: 30});
      manager.insertOrChangeCustomLineHeight(
        'c',
        startLineNumber: 5,
        endLineNumber: 5,
        lineHeight: 40,
      );
      expectHeights(manager, {4: 20, 5: 40, 6: 30});
    });

    test(
      'a lower range appears when the last line of a higher one is deleted',
      () {
        final manager = create([('a', 5, 15, 30), ('b', 15, 15, 20)]);
        expect(manager.heightForLineNumber(15), 30);
        manager.onLinesDeleted(15, 15);
        expect(manager.heightForLineNumber(14), 30);
        expect(manager.heightForLineNumber(15), 20);
        expect(manager.heightForLineNumber(16), 10);
        // At its start it stays hidden.
        final other = create([('a', 5, 15, 30), ('b', 5, 5, 20)]);
        expect(other.heightForLineNumber(5), 30);
        other.onLinesDeleted(5, 5);
        expect(other.heightForLineNumber(5), 30);
        expect(other.heightForLineNumber(14), 30);
        expect(other.heightForLineNumber(15), 10);
      },
    );

    test('all lines follow another default height', () {
      final manager = create([('a', 20, 20, 30)]);
      expectHeights(manager, {20: 30});
      manager.defaultLineHeight = 20;
      expect(manager.getAccumulatedLineHeightsIncludingLineNumber(19), 380);
      expect(manager.getAccumulatedLineHeightsIncludingLineNumber(24), 490);
      expectHeights(manager, {20: 30});
    });

    test('a range without lines gives no height', () {
      final manager = create([('a', 5, 4, 30)]);
      expectHeights(manager, {});
      manager
        ..insertOrChangeCustomLineHeight(
          'a',
          startLineNumber: 5,
          endLineNumber: 6,
          lineHeight: 30,
        )
        ..insertOrChangeCustomLineHeight(
          'a',
          startLineNumber: 5,
          endLineNumber: 4,
          lineHeight: 30,
        );
      expectHeights(manager, {});
    });

    test('moving the heights gives the same as computing them anew', () {
      for (final (what, heights, change, expected)
          in <
            (
              String,
              List<(String, int, int, double)>,
              void Function(LineHeightsManager),
              Map<int, int>,
            )
          >[
            (
              'inserted before',
              [('a', 5, 6, 30)],
              (manager) => manager.onLinesInserted(5, 6),
              {7: 30, 8: 30},
            ),
            (
              'inserted inside',
              [('a', 5, 6, 30), ('b', 9, 9, 40)],
              (manager) => manager.onLinesInserted(6, 7),
              {5: 30, 6: 30, 7: 30, 8: 30, 11: 40},
            ),
            (
              'inserted behind',
              [('a', 5, 6, 30), ('b', 9, 9, 40)],
              (manager) => manager.onLinesInserted(7, 7),
              {5: 30, 6: 30, 10: 40},
            ),
            (
              'between two that end and begin there',
              [('a', 5, 6, 30), ('b', 7, 7, 40)],
              (manager) => manager.onLinesInserted(7, 8),
              {5: 30, 6: 30, 9: 40},
            ),
            (
              'inside of the lower one, behind the higher one',
              [('low', 5, 8, 30), ('high', 5, 6, 40)],
              (manager) => manager.onLinesInserted(7, 7),
              {5: 40, 6: 40, 7: 30, 8: 30, 9: 30},
            ),
            (
              'inside of the lower one, between two higher ones',
              [('low', 5, 8, 15), ('b', 5, 6, 40), ('c', 7, 8, 50)],
              (manager) => manager.onLinesInserted(7, 7),
              {5: 40, 6: 40, 7: 15, 8: 50, 9: 50},
            ),
            (
              'inside of a removed one',
              [('a', 5, 8, 30), ('b', 5, 6, 20)],
              (manager) => manager
                ..removeCustomLineHeight('a')
                ..onLinesInserted(6, 6),
              {5: 20, 6: 20, 7: 20},
            ),
            (
              'deleted before',
              [('a', 5, 6, 30)],
              (manager) => manager.onLinesDeleted(3, 4),
              {3: 30, 4: 30},
            ),
            (
              'deleted inside',
              [('a', 5, 9, 30), ('b', 12, 12, 40)],
              (manager) => manager.onLinesDeleted(6, 8),
              {5: 30, 6: 30, 9: 40},
            ),
            (
              'the first line deleted',
              [('a', 5, 9, 30)],
              (manager) => manager.onLinesDeleted(5, 5),
              {5: 30, 6: 30, 7: 30, 8: 30},
            ),
            (
              'the last line deleted, on which a lower one stays',
              [('high', 5, 7, 30), ('low', 7, 7, 20)],
              (manager) => manager.onLinesDeleted(7, 7),
              {5: 30, 6: 30, 7: 20},
            ),
          ]) {
        for (final isAsked in [false, true]) {
          final manager = create(heights);
          if (isAsked) {
            manager.getCustomLineHeights();
          }
          change(manager);
          printOnFailure('$what, asked before: $isAsked');
          expectHeights(manager, expected);
        }
      }
    });

    test('many changes give the same, asked after each one or at the end', () {
      final random = Random(1);
      for (var round = 0; round < 300; round++) {
        final asked = create([]);
        final other = create([]);
        for (var step = 0; step < 12; step++) {
          final from = 1 + random.nextInt(15);
          final to = from + random.nextInt(4);
          final id = 'd${random.nextInt(6)}';
          final height = 5.0 * random.nextInt(6);
          final kind = random.nextInt(5);
          for (final manager in [asked, other]) {
            switch (kind) {
              case 0:
                manager.removeCustomLineHeight(id);
              case 1 || 2:
                manager.insertOrChangeCustomLineHeight(
                  id,
                  startLineNumber: from,
                  endLineNumber: to,
                  lineHeight: height,
                );
              case 3:
                manager.onLinesInserted(from, to);
              case 4:
                manager.onLinesDeleted(from, to);
            }
          }
          asked.getCustomLineHeights();
        }
        expectHeights(other, {
          for (final (:lineNumber, :height) in asked.getCustomLineHeights())
            lineNumber: height,
        });
        expect(
          asked.getAccumulatedLineHeightsIncludingLineNumber(40),
          other.getAccumulatedLineHeightsIncludingLineNumber(40),
        );
      }
    });

    test('the same height again changes nothing', () {
      final manager = create([('a', 5, 6, 30)]);
      final heights = manager.getCustomLineHeights();
      void change(int start, int end, double height) =>
          manager.insertOrChangeCustomLineHeight(
            'a',
            startLineNumber: start,
            endLineNumber: end,
            lineHeight: height,
          );
      change(5, 6, 30.2);
      expect(manager.getCustomLineHeights(), same(heights));
      change(5, 7, 30);
      expectHeights(manager, {5: 30, 6: 30, 7: 30});
      change(6, 7, 30);
      expectHeights(manager, {6: 30, 7: 30});
      change(6, 7, 31);
      expectHeights(manager, {6: 31, 7: 31});
    });

    test('a decoration gives its height to its lines in the view', () {
      final decoration = ModelDecoration(
        id: 'id',
        ownerId: 1,
        range: const Range(2, 3, 4, 1),
        options: ModelDecorationOptions(description: '', lineHeight: 1.25),
      );
      final CustomLineHeightData(
        :decorationId,
        :startLineNumber,
        :endLineNumber,
        :lineHeight,
      ) = .ofDecoration(
        decoration,
        const _TwoLinesForEachConverter(),
        defaultLineHeight: 20,
      );
      expect(
        (decorationId, startLineNumber, endLineNumber, lineHeight),
        ('id', 3, 8, 25.0),
      );
      expect(
        CustomLineHeightData.ofDecoration(
          ModelDecoration(
            id: 'id',
            ownerId: 1,
            range: const Range(2, 3, 4, 1),
            options: ModelDecorationOptions(description: ''),
          ),
          const _TwoLinesForEachConverter(),
          defaultLineHeight: 20,
        ).lineHeight,
        0,
      );
    });
  });
}

/// Each line of the text has two in the view.
class const _TwoLinesForEachConverter() implements ICoordinatesConverter {
  @override
  Range convertModelRangeToViewRange(
    Range modelRange, {
    PositionAffinity? affinity,
  }) => Range(
    2 * modelRange.startLineNumber - 1,
    modelRange.startColumn,
    2 * modelRange.endLineNumber,
    modelRange.endColumn,
  );

  @override
  Object? noSuchMethod(Invocation invocation) => throw UnimplementedError();
}
