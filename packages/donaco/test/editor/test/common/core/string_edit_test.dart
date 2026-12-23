// Upstream: src/vs/editor/test/common/core/stringEdit.test.ts

import 'dart:math' as math;

import 'package:donaco/src/editor/common/core/edits/array_edit.dart';
import 'package:donaco/src/editor/common/core/edits/string_edit.dart';
import 'package:donaco/src/editor/common/core/ranges/offset_range.dart';
import 'package:test/test.dart';

import 'random.dart';

void main() {
  group('Edit', () {
    const s0 = 'abcde\nfghij\nklmno\npqrst\n';

    group('StringEdit', () {
      test('basic', () {
        const arr = '0123456789';
        final edit = StringEdit.replace(OffsetRange(4, 6), 'xyz');
        expect(edit.apply(arr), '0123xyz6789');
      });

      group('inverse', () {
        for (var i = 0; i < 1000; i++) {
          test('case$i', () {
            final rng = Random(i);

            final e = getRandomEdit(s0, rng.nextIntRange(1, 4), rng);
            final eInv = e.inverse(s0);

            expect(eInv.apply(e.apply(s0)), s0);
          });
        }
      });

      group('compose', () {
        for (var i = 0; i < 1000; i++) {
          test('case$i', () {
            final rng = Random(i);

            final edits1 = getRandomEdit(s0, rng.nextIntRange(1, 4), rng);
            final s1 = edits1.apply(s0);

            final edits2 = getRandomEdit(s1, rng.nextIntRange(1, 4), rng);
            final s2 = edits2.apply(s1);

            final combinedEdits = edits1.compose(edits2);
            expect(combinedEdits.apply(s0), s2);
          });
        }
      });

      test('equals', () {
        final edit1 = StringEdit.replace(OffsetRange(4, 6), 'xyz');
        final edit2 = StringEdit.replace(OffsetRange(4, 6), 'xyz');
        final edit3 = StringEdit.replace(OffsetRange(5, 6), 'xyz');
        final edit4 = StringEdit.replace(OffsetRange(4, 6), 'xy');

        expect(edit1, edit1);
        expect(edit1, edit2);
        expect(edit2, edit1);

        expect(edit1, isNot(edit3));
        expect(edit1, isNot(edit4));
      });

      test('getNewRanges', () {
        final edit = StringEdit([
          StringReplacement(OffsetRange(4, 6), 'abcde'),
          StringReplacement(OffsetRange(7, 9), 'a'),
        ]);
        final ranges = edit.newRanges;
        expect(ranges, [OffsetRange(4, 9), OffsetRange(10, 11)]);
      });

      test('getJoinedReplaceRange', () {
        final edit = StringEdit([
          StringReplacement(OffsetRange(4, 6), 'abcde'),
          StringReplacement(OffsetRange(7, 9), 'a'),
        ]);
        final range = edit.joinedReplaceRange;
        expect(range, OffsetRange(4, 9));
      });

      test('getLengthDelta', () {
        final edit = StringEdit([
          StringReplacement(OffsetRange(4, 6), 'abcde'),
          StringReplacement(OffsetRange(7, 9), 'a'),
        ]);
        final delta = edit.lengthDelta;
        expect(delta, 2);
        expect(edit.replacements[0].lengthDelta, 3);
        expect(edit.replacements[1].lengthDelta, -1);
      });

      test('adjacent edit and insert should rebase successfully', () {
        // A replacement ending at X followed by an insert at X should not conflict
        final firstEdit = StringEdit([
          StringReplacement(
            OffsetRange(1826, 1838),
            'function fib(n: number): number {',
          ),
        ]);
        final followupEdit = StringEdit([
          StringReplacement(
            OffsetRange(1838, 1838),
            '\n\tif (n <= 1) {\n\t\treturn n;\n\t}\n\treturn fib(n - 1) + fib(n - 2);\n}',
          ),
        ]);
        final rebasedEdit = followupEdit.tryRebase(firstEdit);

        // Since firstEdit replaces [1826, 1838) with text of length 33,
        // the insert at 1838 should be rebased to 1826 + 33 = 1859
        expect(rebasedEdit, isNotNull);
        expect(rebasedEdit!.replacements[0].replaceRange.start, 1859);
        expect(rebasedEdit.replacements[0].replaceRange.endExclusive, 1859);
      });

      test('concurrent inserts at same position should conflict', () {
        // Two inserts at the exact same position conflict because order matters
        final firstEdit = StringEdit([
          StringReplacement(OffsetRange(1838, 1838), '1'),
        ]);
        final followupEdit = StringEdit([
          StringReplacement(OffsetRange(1838, 1838), '2'),
        ]);
        final rebasedEdit = followupEdit.tryRebase(firstEdit);

        // This should return null because both are inserts at the same position
        expect(rebasedEdit, null);
      });

      test('tryRebase should return undefined when rebasing would produce non-disjoint edits (negative offset case)', () {
        // ourEdit1: [100, 110) -> "A"
        // ourEdit2: [120, 120) -> "B"
        // baseEdit: [110, 125) -> "" (delete 15 chars, offset = -15)
        // After transformation, ourEdit2 at [105, 105) < ourEdit1 end (110)

        final ourEdit = StringEdit([
          StringReplacement(OffsetRange(100, 110), 'A'),
          StringReplacement(OffsetRange.emptyAt(120), 'B'),
        ]);

        final baseEdit = StringEdit([
          StringReplacement(OffsetRange(110, 125), ''),
        ]);

        final result = ourEdit.tryRebase(baseEdit);
        expect(result, null);
      });

      test('tryRebase should succeed when edits remain disjoint after rebasing', () {
        // ourEdit1: [100, 110) -> "A"
        // ourEdit2: [200, 210) -> "B"
        // baseEdit: [50, 60) -> "" (delete 10 chars, offset = -10)
        // After: ourEdit1 at [90, 100), ourEdit2 at [190, 200) - still disjoint

        final ourEdit = StringEdit([
          StringReplacement(OffsetRange(100, 110), 'A'),
          StringReplacement(OffsetRange(200, 210), 'B'),
        ]);

        final baseEdit = StringEdit([
          StringReplacement(OffsetRange(50, 60), ''),
        ]);

        final result = ourEdit.tryRebase(baseEdit);
        expect(result, isNotNull);
        expect(result!.replacements[0].replaceRange.start, 90);
        expect(result.replacements[1].replaceRange.start, 190);
      });

      test('rebaseSkipConflicting should skip edits that would produce non-disjoint results', () {
        final ourEdit = StringEdit([
          StringReplacement(OffsetRange(100, 110), 'A'),
          StringReplacement(OffsetRange.emptyAt(120), 'B'),
        ]);

        final baseEdit = StringEdit([
          StringReplacement(OffsetRange(110, 125), ''),
        ]);

        // Should not throw, and should skip the conflicting edit
        final result = ourEdit.rebaseSkipConflicting(baseEdit);
        expect(result.replacements.length, 1);
        expect(result.replacements[0].replaceRange.start, 100);
      });
    });

    group('ArrayEdit', () {
      test('basic', () {
        const arr = ['0', '1', '2', '3', '4', '5', '6', '7', '8', '9'];
        final edit = ArrayEdit.replace(OffsetRange(4, 6), ['x', 'y', 'z']);
        final result = edit.apply(arr);
        expect(result, ['0', '1', '2', '3', 'x', 'y', 'z', '6', '7', '8', '9']);
      });

      group('compose', () {
        ArrayEdit<String> toArrayEdit(StringEdit edit) => ArrayEdit([
          for (final r in edit.replacements)
            ArrayReplacement(r.replaceRange, r.newText.split('')),
        ]);

        for (var i = 0; i < 100; i++) {
          test('case$i', () {
            final rng = Random(i);

            final e1 = getRandomEdit(s0, rng.nextIntRange(1, 4), rng);
            final s1 = e1.apply(s0);

            final e2 = getRandomEdit(s1, rng.nextIntRange(1, 4), rng);

            final ae1 = toArrayEdit(e1);
            final ae2 = toArrayEdit(e2);
            final as0 = s0.split('');
            final as1 = ae1.apply(as0);
            final as2 = ae2.apply(as1);
            final aCombinedEdits = ae1.compose(ae2);

            expect(aCombinedEdits.apply(as0), as2);
          });
        }
      });
    });

    group('tryRebase invariants', () {
      for (var i = 0; i < 1000; i++) {
        test('case$i', () {
          final rng = Random(i);

          final e1 = getRandomEdit(s0, rng.nextIntRange(1, 4), rng);
          final e2 = getRandomEdit(s0, rng.nextIntRange(1, 4), rng);

          final e1RebasedOnE2 = e1.tryRebase(e2);
          final e2RebasedOnE1 = e2.tryRebase(e1);

          // Invariant 1: e1.rebase(e2) != null <=> e2.rebase(e1) != null
          expect(
            e1RebasedOnE2 != null,
            e2RebasedOnE1 != null,
            reason: 'Symmetry violated',
          );

          // Invariant 2: e1.rebase(e2) != null =>
          // e1.compose(e2.rebase(e1)) = e2.compose(e1.rebase(e2))
          if (e1RebasedOnE2 != null && e2RebasedOnE1 != null) {
            final path1 = e1.compose(e2RebasedOnE1);
            final path2 = e2.compose(e1RebasedOnE2);

            // Both paths should produce the same result when applied to s0
            expect(
              path1.apply(s0),
              path2.apply(s0),
              reason: 'Diamond property violated',
            );
          }

          // Invariant 3: empty.rebase(e) = empty
          final emptyRebasedOnE1 = StringEdit.empty.tryRebase(e1);
          expect(emptyRebasedOnE1, isNotNull);
          expect(emptyRebasedOnE1!.isEmpty, true);

          // Invariant 4: e.rebase(empty) = e
          final e1RebasedOnEmpty = e1.tryRebase(StringEdit.empty);
          expect(e1RebasedOnEmpty, isNotNull);
          expect(
            e1RebasedOnEmpty,
            e1,
            reason: 'e.rebase(empty) should equal e',
          );

          // Invariant 5 (TP2): T(T(e3, e1), T(e2, e1)) = T(T(e3, e2), T(e1, e2))
          // For 3+ concurrent operations, transformation order shouldn't matter
          final e3 = getRandomEdit(s0, rng.nextIntRange(1, 4), rng);

          final e3OnE1 = e3.tryRebase(e1);
          final e3OnE2 = e3.tryRebase(e2);

          if (e2RebasedOnE1 != null &&
              e1RebasedOnE2 != null &&
              e3OnE1 != null &&
              e3OnE2 != null) {
            // T(T(e3, e1), T(e2, e1))
            final path1 = e3OnE1.tryRebase(e2RebasedOnE1);
            // T(T(e3, e2), T(e1, e2))
            final path2 = e3OnE2.tryRebase(e1RebasedOnE2);

            if (path1 != null && path2 != null) {
              expect(
                path1,
                path2,
                reason: 'TP2 violated: transformation order matters',
              );
            }
          }
        });
      }
    });
  });
}

StringEdit getRandomEdit(String str, int count, Random rng) {
  final edits = <StringReplacement>[];
  var i = 0;
  for (var j = 0; j < count; j++) {
    if (i >= str.length) {
      break;
    }
    edits.add(_getRandomSingleEdit(str, i, rng));
    i = edits[j].replaceRange.endExclusive + 1;
  }
  return StringEdit(edits);
}

StringReplacement _getRandomSingleEdit(
  String str,
  int rangeOffsetStart,
  Random rng,
) {
  final offsetStart = rng.nextIntRange(rangeOffsetStart, str.length);
  final offsetEnd = rng.nextIntRange(offsetStart, str.length);

  final textStart = rng.nextIntRange(0, str.length);
  final textLen = rng.nextIntRange(0, math.min(7, str.length - textStart));

  return StringReplacement(
    OffsetRange(offsetStart, offsetEnd),
    str.substring(textStart, textStart + textLen),
  );
}
