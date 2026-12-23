// Upstream: src/vs/editor/test/common/core/lineRange.test.ts

import 'dart:convert';

import 'package:donaco/donaco.dart';
import 'package:test/test.dart';

Matcher throwsBug(String message) => throwsA(
  isA<BugIndicatingError>().having((e) => e.message, 'message', message),
);

void main() {
  group('LineRange', () {
    test('contains', () {
      final r = LineRange(2, 3);
      expect(r.contains(1), false);
      expect(r.contains(2), true);
      expect(r.contains(3), false);
      expect(r.contains(4), false);
    });
  });

  group('LineRangeSet', () {
    test('addRange', () {
      final set = LineRangeSet();
      set.addRange(LineRange(2, 3));
      set.addRange(LineRange(3, 4));
      set.addRange(LineRange(10, 20));
      expect(set.toString(), '[2,4), [10,20)');

      set.addRange(LineRange(3, 21));
      expect(set.toString(), '[2,21)');
    });

    test('getUnion', () {
      final set1 = LineRangeSet([
        LineRange(2, 3),
        LineRange(5, 7),
        LineRange(10, 20),
      ]);
      final set2 = LineRangeSet([
        LineRange(3, 4),
        LineRange(6, 8),
        LineRange(9, 11),
      ]);

      final union = set1.getUnion(set2);
      expect(union.toString(), '[2,4), [5,8), [9,20)');
    });

    test('intersects', () {
      final set1 = LineRangeSet([
        LineRange(2, 3),
        LineRange(5, 7),
        LineRange(10, 20),
      ]);

      expect(set1.intersects(LineRange(1, 2)), false);
      expect(set1.intersects(LineRange(1, 3)), true);
      expect(set1.intersects(LineRange(3, 5)), false);
    });
  });

  group('LineRange, not in upstream:', () {
    test('rejects reversed ends', () {
      expect(
        () => LineRange(3, 2),
        throwsBug('startLineNumber 3 cannot be after endLineNumberExclusive 2'),
      );
      expect(LineRange(2, 2).isEmpty, true);
    });

    test('is a value', () {
      expect(LineRange(1, 3), LineRange.ofLength(1, 2));
      expect(LineRange(1, 3).hashCode, LineRange(1, 3).hashCode);
      expect(LineRange(1, 3), isNot(LineRange(1, 4)));
      expect(LineRange(1, 3), isNot(LineRange(2, 3)));
    });

    test('joinAll needs a range', () {
      expect(
        () => LineRange.joinAll([]),
        throwsBug('lineRanges cannot be empty'),
      );
    });

    test('joinMany does not change its lists', () {
      final first = [LineRange(1, 2)];
      final joined = LineRange.joinMany([first]);
      expect(joined, first);
      expect(joined, isNot(same(first)));

      final joinedWithEmpty = LineRange.joinMany([[], first]);
      expect(joinedWithEmpty, first);
      expect(joinedWithEmpty, isNot(same(first)));
    });

    test('an inclusive range ends at the largest column', () {
      expect(
        LineRange(2, 4).toInclusiveRange(),
        const Range(2, 1, 3, 9007199254740991),
      );
      expect(LineRange(2, 2).toInclusiveRange(), isNull);
    });

    test('survives a trip through JSON', () {
      final saved = jsonEncode(LineRange(2, 5).serialize());
      expect(saved, '[2,5]');
      expect(
        LineRange.deserialize(jsonDecode(saved) as List<Object?>),
        LineRange(2, 5),
      );
    });

    test('compareByStart ignores the end', () {
      expect(LineRange.compareByStart(LineRange(1, 9), LineRange(1, 2)), 0);
      expect(
        LineRange.compareByStart(LineRange(1, 9), LineRange(2, 3)),
        isNegative,
      );
    });
  });

  test('a union with an empty set is the other set itself', () {
    final set = LineRangeSet([LineRange(1, 2)]);
    final empty = LineRangeSet();
    expect(set.getUnion(empty), same(set));
    expect(empty.getUnion(set), same(set));
  });

  test('LineRangeSet keeps the list it is given', () {
    final ranges = [LineRange(1, 2)];
    expect(LineRangeSet(ranges).ranges, same(ranges));
  });
}
