// Upstream: src/vs/editor/test/common/core/range.test.ts

import 'package:donaco/src/editor/common/core/position.dart';
import 'package:donaco/src/editor/common/core/range.dart';
import 'package:donaco/src/editor/common/core/selection.dart';
import 'package:test/test.dart';

void main() {
  group('Editor Core - Range', () {
    test('empty range', () {
      final s = const Range(1, 1, 1, 1);
      expect(s.startLineNumber, 1);
      expect(s.startColumn, 1);
      expect(s.endLineNumber, 1);
      expect(s.endColumn, 1);
      expect(s.isEmpty, true);
    });

    test('swap start and stop same line', () {
      final s = const Range(1, 2, 1, 1);
      expect(s.startLineNumber, 1);
      expect(s.startColumn, 1);
      expect(s.endLineNumber, 1);
      expect(s.endColumn, 2);
      expect(s.isEmpty, false);
    });

    test('swap start and stop', () {
      final s = const Range(2, 1, 1, 2);
      expect(s.startLineNumber, 1);
      expect(s.startColumn, 2);
      expect(s.endLineNumber, 2);
      expect(s.endColumn, 1);
      expect(s.isEmpty, false);
    });

    test('no swap same line', () {
      final s = const Range(1, 1, 1, 2);
      expect(s.startLineNumber, 1);
      expect(s.startColumn, 1);
      expect(s.endLineNumber, 1);
      expect(s.endColumn, 2);
      expect(s.isEmpty, false);
    });

    test('no swap', () {
      final s = const Range(1, 1, 2, 1);
      expect(s.startLineNumber, 1);
      expect(s.startColumn, 1);
      expect(s.endLineNumber, 2);
      expect(s.endColumn, 1);
      expect(s.isEmpty, false);
    });

    test('compareRangesUsingEnds', () {
      Range a, b;

      a = const Range(1, 1, 1, 3);
      b = const Range(1, 2, 1, 4);
      expect(
        Range.compareRangesUsingEnds(a, b),
        lessThan(0),
        reason: 'a.start < b.start, a.end < b.end',
      );

      a = const Range(1, 1, 1, 3);
      b = const Range(1, 1, 1, 4);
      expect(
        Range.compareRangesUsingEnds(a, b),
        lessThan(0),
        reason: 'a.start = b.start, a.end < b.end',
      );

      a = const Range(1, 2, 1, 3);
      b = const Range(1, 1, 1, 4);
      expect(
        Range.compareRangesUsingEnds(a, b),
        lessThan(0),
        reason: 'a.start > b.start, a.end < b.end',
      );

      a = const Range(1, 1, 1, 4);
      b = const Range(1, 2, 1, 4);
      expect(
        Range.compareRangesUsingEnds(a, b),
        lessThan(0),
        reason: 'a.start < b.start, a.end = b.end',
      );

      a = const Range(1, 1, 1, 4);
      b = const Range(1, 1, 1, 4);
      expect(
        Range.compareRangesUsingEnds(a, b),
        0,
        reason: 'a.start = b.start, a.end = b.end',
      );

      a = const Range(1, 2, 1, 4);
      b = const Range(1, 1, 1, 4);
      expect(
        Range.compareRangesUsingEnds(a, b),
        greaterThan(0),
        reason: 'a.start > b.start, a.end = b.end',
      );

      a = const Range(1, 1, 1, 5);
      b = const Range(1, 2, 1, 4);
      expect(
        Range.compareRangesUsingEnds(a, b),
        greaterThan(0),
        reason: 'a.start < b.start, a.end > b.end',
      );

      a = const Range(1, 1, 2, 4);
      b = const Range(1, 1, 1, 4);
      expect(
        Range.compareRangesUsingEnds(a, b),
        greaterThan(0),
        reason: 'a.start = b.start, a.end > b.end',
      );

      a = const Range(1, 2, 5, 1);
      b = const Range(1, 1, 1, 4);
      expect(
        Range.compareRangesUsingEnds(a, b),
        greaterThan(0),
        reason: 'a.start > b.start, a.end > b.end',
      );
    });

    test('containsPosition', () {
      expect(
        const Range(2, 2, 5, 10).containsPosition(const Position(1, 3)),
        false,
      );
      expect(
        const Range(2, 2, 5, 10).containsPosition(const Position(2, 1)),
        false,
      );
      expect(
        const Range(2, 2, 5, 10).containsPosition(const Position(2, 2)),
        true,
      );
      expect(
        const Range(2, 2, 5, 10).containsPosition(const Position(2, 3)),
        true,
      );
      expect(
        const Range(2, 2, 5, 10).containsPosition(const Position(3, 1)),
        true,
      );
      expect(
        const Range(2, 2, 5, 10).containsPosition(const Position(5, 9)),
        true,
      );
      expect(
        const Range(2, 2, 5, 10).containsPosition(const Position(5, 10)),
        true,
      );
      expect(
        const Range(2, 2, 5, 10).containsPosition(const Position(5, 11)),
        false,
      );
      expect(
        const Range(2, 2, 5, 10).containsPosition(const Position(6, 1)),
        false,
      );
    });

    test('containsRange', () {
      expect(
        const Range(2, 2, 5, 10).containsRange(const Range(1, 3, 2, 2)),
        false,
      );
      expect(
        const Range(2, 2, 5, 10).containsRange(const Range(2, 1, 2, 2)),
        false,
      );
      expect(
        const Range(2, 2, 5, 10).containsRange(const Range(2, 2, 5, 11)),
        false,
      );
      expect(
        const Range(2, 2, 5, 10).containsRange(const Range(2, 2, 6, 1)),
        false,
      );
      expect(
        const Range(2, 2, 5, 10).containsRange(const Range(5, 9, 6, 1)),
        false,
      );
      expect(
        const Range(2, 2, 5, 10).containsRange(const Range(5, 10, 6, 1)),
        false,
      );
      expect(
        const Range(2, 2, 5, 10).containsRange(const Range(2, 2, 5, 10)),
        true,
      );
      expect(
        const Range(2, 2, 5, 10).containsRange(const Range(2, 3, 5, 9)),
        true,
      );
      expect(
        const Range(2, 2, 5, 10).containsRange(const Range(3, 100, 4, 100)),
        true,
      );
    });

    test('areIntersecting', () {
      expect(
        const Range(2, 2, 3, 2).isIntersecting(const Range(4, 2, 5, 2)),
        false,
      );
      expect(
        const Range(4, 2, 5, 2).isIntersecting(const Range(2, 2, 3, 2)),
        false,
      );
      expect(
        const Range(4, 2, 5, 2).isIntersecting(const Range(5, 2, 6, 2)),
        false,
      );
      expect(
        const Range(5, 2, 6, 2).isIntersecting(const Range(4, 2, 5, 2)),
        false,
      );
      expect(
        const Range(2, 2, 2, 7).isIntersecting(const Range(2, 4, 2, 6)),
        true,
      );
      expect(
        const Range(2, 2, 2, 7).isIntersecting(const Range(2, 4, 2, 9)),
        true,
      );
      expect(
        const Range(2, 4, 2, 9).isIntersecting(const Range(2, 2, 2, 7)),
        true,
      );
    });
  });

  test('equality leaves out selections, equalsRange does not', () {
    const range = Range(1, 2, 3, 4);
    // Not constant, so that the two are different objects.
    final copy = const Range(0, 2, 2, 4).delta(1);
    expect(copy, isNot(same(range)));
    expect(copy, range);
    expect(copy.hashCode, range.hashCode);
    for (final other in const [
      Range(0, 2, 3, 4),
      Range(1, 0, 3, 4),
      Range(1, 2, 9, 4),
      Range(1, 2, 3, 9),
    ]) {
      expect(range, isNot(other));
      expect(range.equalsRange(other), isFalse);
    }

    const selection = Selection(1, 2, 3, 4);
    expect(range == selection, isFalse);
    expect(selection == range, isFalse);
    expect(range.equalsRange(selection), isTrue);
    expect(range.equalsRange(null), isFalse);
  });

  test('lift drops the direction of a selection', () {
    final range = Range.lift(const Selection(3, 4, 1, 2));
    expect(range, const Range(1, 2, 3, 4));
  });
}
