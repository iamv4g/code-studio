// Upstream has no test file for offsetRange.ts.

import 'package:donaco/src/base/common/errors.dart';
import 'package:donaco/src/editor/common/core/ranges/offset_range.dart';
import 'package:test/test.dart';

Matcher throwsBug(String message) => throwsA(
  isA<BugIndicatingError>().having((e) => e.message, 'message', message),
);

void main() {
  group('OffsetRange', () {
    // The test `addRange` of upstream's textModelTokens.test.ts.
    test('addTo', () {
      final ranges = <OffsetRange>[];
      List<String> add(int start, int end) {
        OffsetRange(start, end).addTo(ranges);
        return [for (final range in ranges) '$range'];
      }

      add(0, 2);
      add(10, 13);
      expect(add(20, 24), ['[0, 2)', '[10, 13)', '[20, 24)']);
      expect(add(2, 10), ['[0, 13)', '[20, 24)']);
      expect(add(14, 19), ['[0, 13)', '[14, 19)', '[20, 24)']);
      expect(add(10, 22), ['[0, 24)']);
      expect(add(-1, 29), ['[-1, 29)']);
      expect(add(-10, -5), ['[-10, -5)', '[-1, 29)']);
    });

    test('rejects reversed ends', () {
      expect(() => OffsetRange(2, 1), throwsBug('Invalid range: [2, 1)'));
      expect(OffsetRange.tryCreate(2, 1), isNull);
      expect(OffsetRange.tryCreate(1, 1), OffsetRange.emptyAt(1));
    });

    test('is a value', () {
      expect(OffsetRange(1, 3), OffsetRange.ofStartAndLength(1, 2));
      expect(OffsetRange(1, 3).hashCode, OffsetRange(1, 3).hashCode);
      expect(OffsetRange(1, 3), isNot(OffsetRange(1, 4)));
      expect(OffsetRange(1, 3), isNot(OffsetRange(0, 3)));
      expect({OffsetRange(0, 2), OffsetRange.ofLength(2)}, hasLength(1));
      expect({
        for (var i = 0; i < 9; i++) OffsetRange(i, 9).hashCode,
      }, hasLength(greaterThan(1)));
    });

    test('slice counts negative offsets from the end', () {
      const list = [0, 1, 2, 3];
      expect(OffsetRange(1, 3).slice(list), [1, 2]);
      expect(OffsetRange(2, 9).slice(list), [2, 3]);
      expect(OffsetRange(7, 9).slice(list), isEmpty);
      expect(OffsetRange(-2, -1).slice(list), [2]);
      expect(OffsetRange(-9, -3).slice(list), [0]);
      expect(OffsetRange(-1, 2).slice(list), isEmpty);
      // Always a new list.
      expect(OffsetRange(0, 4).slice(list), isNot(same(list)));
    });

    test('substring cuts offsets outside of the text', () {
      expect(OffsetRange(1, 3).substring('abcd'), 'bc');
      expect(OffsetRange(-3, 2).substring('abcd'), 'ab');
      expect(OffsetRange(2, 9).substring('abcd'), 'cd');
      expect(OffsetRange(7, 9).substring('abcd'), '');
      // Half of a surrogate pair, as upstream.
      expect(OffsetRange(0, 1).substring('😀').codeUnits, [0xd83d]);
    });

    test('clip and clipCyclic', () {
      final range = OffsetRange(5, 10);
      expect(
        [
          for (final v in [4, 5, 9, 10]) range.clip(v),
        ],
        [5, 5, 9, 9],
      );
      expect(
        [
          for (final v in [10, 11, 4, 7]) range.clipCyclic(v),
        ],
        [5, 6, 9, 7],
      );
      // Outside of the range, as upstream.
      expect(range.clipCyclic(0), 10);

      final empty = OffsetRange.emptyAt(5);
      const message = 'Invalid clipping range: [5, 5)';
      expect(() => empty.clip(5), throwsBug(message));
      expect(() => empty.clipCyclic(5), throwsBug(message));
    });

    test('joinRightTouching rejects a range that does not touch', () {
      final range = OffsetRange(5, 10);
      expect(range.joinRightTouching(OffsetRange(10, 15)), OffsetRange(5, 15));
      expect(
        () => range.joinRightTouching(OffsetRange(11, 15)),
        throwsBug('Invalid join: [5, 10) and [11, 15)'),
      );
    });
  });

  group('OffsetRangeSet', () {
    test('hands out a copy of its ranges', () {
      final set = OffsetRangeSet()..addRange(OffsetRange(0, 2));
      set.ranges.clear();
      expect('$set', '[0, 2)');
    });

    test('a range that only touches does not intersect strictly', () {
      final set = OffsetRangeSet()
        ..addRange(OffsetRange(0, 2))
        ..addRange(OffsetRange(5, 8));
      expect(set.intersectsStrict(OffsetRange(2, 5)), false);
      expect(set.intersectsStrict(OffsetRange(2, 6)), true);
      expect('${set.intersectWithRange(OffsetRange(1, 6))}', '[1, 2), [5, 6)');
      expect(set.intersectWithRangeLength(OffsetRange(1, 6)), 2);
      expect(set.length, 5);
    });
  });
}
