// Upstream: src/vs/editor/test/common/core/range.test.ts

/*---------------------------------------------------------------------------------------------
 *  Copyright (c) Microsoft Corporation. All rights reserved.
 *  Licensed under the MIT License. See NOTICE in the project root for license information.
 *--------------------------------------------------------------------------------------------*/

import 'package:donaco/src/editor/common/core/position.dart';
import 'package:donaco/src/editor/common/core/range.dart';
import 'package:test/test.dart';

void main() {
  group('Editor Core - Range', () {
    test('empty range', () {
      final s = Range(1, 1, 1, 1);
      expect(s.startLineNumber, 1);
      expect(s.startColumn, 1);
      expect(s.endLineNumber, 1);
      expect(s.endColumn, 1);
      expect(s.isEmpty(), true);
    });

    test('swap start and stop same line', () {
      final s = Range(1, 2, 1, 1);
      expect(s.startLineNumber, 1);
      expect(s.startColumn, 1);
      expect(s.endLineNumber, 1);
      expect(s.endColumn, 2);
      expect(s.isEmpty(), false);
    });

    test('swap start and stop', () {
      final s = Range(2, 1, 1, 2);
      expect(s.startLineNumber, 1);
      expect(s.startColumn, 2);
      expect(s.endLineNumber, 2);
      expect(s.endColumn, 1);
      expect(s.isEmpty(), false);
    });

    test('no swap same line', () {
      final s = Range(1, 1, 1, 2);
      expect(s.startLineNumber, 1);
      expect(s.startColumn, 1);
      expect(s.endLineNumber, 1);
      expect(s.endColumn, 2);
      expect(s.isEmpty(), false);
    });

    test('no swap', () {
      final s = Range(1, 1, 2, 1);
      expect(s.startLineNumber, 1);
      expect(s.startColumn, 1);
      expect(s.endLineNumber, 2);
      expect(s.endColumn, 1);
      expect(s.isEmpty(), false);
    });

    test('compareRangesUsingEnds', () {
      Range a, b;

      a = Range(1, 1, 1, 3);
      b = Range(1, 2, 1, 4);
      expect(
        Range.compareRangesUsingEnds(a, b),
        lessThan(0),
        reason: 'a.start < b.start, a.end < b.end',
      );

      a = Range(1, 1, 1, 3);
      b = Range(1, 1, 1, 4);
      expect(
        Range.compareRangesUsingEnds(a, b),
        lessThan(0),
        reason: 'a.start = b.start, a.end < b.end',
      );

      a = Range(1, 2, 1, 3);
      b = Range(1, 1, 1, 4);
      expect(
        Range.compareRangesUsingEnds(a, b),
        lessThan(0),
        reason: 'a.start > b.start, a.end < b.end',
      );

      a = Range(1, 1, 1, 4);
      b = Range(1, 2, 1, 4);
      expect(
        Range.compareRangesUsingEnds(a, b),
        lessThan(0),
        reason: 'a.start < b.start, a.end = b.end',
      );

      a = Range(1, 1, 1, 4);
      b = Range(1, 1, 1, 4);
      expect(
        Range.compareRangesUsingEnds(a, b),
        0,
        reason: 'a.start = b.start, a.end = b.end',
      );

      a = Range(1, 2, 1, 4);
      b = Range(1, 1, 1, 4);
      expect(
        Range.compareRangesUsingEnds(a, b),
        greaterThan(0),
        reason: 'a.start > b.start, a.end = b.end',
      );

      a = Range(1, 1, 1, 5);
      b = Range(1, 2, 1, 4);
      expect(
        Range.compareRangesUsingEnds(a, b),
        greaterThan(0),
        reason: 'a.start < b.start, a.end > b.end',
      );

      a = Range(1, 1, 2, 4);
      b = Range(1, 1, 1, 4);
      expect(
        Range.compareRangesUsingEnds(a, b),
        greaterThan(0),
        reason: 'a.start = b.start, a.end > b.end',
      );

      a = Range(1, 2, 5, 1);
      b = Range(1, 1, 1, 4);
      expect(
        Range.compareRangesUsingEnds(a, b),
        greaterThan(0),
        reason: 'a.start > b.start, a.end > b.end',
      );
    });

    test('containsPosition', () {
      expect(Range(2, 2, 5, 10).containsPosition(Position(1, 3)), false);
      expect(Range(2, 2, 5, 10).containsPosition(Position(2, 1)), false);
      expect(Range(2, 2, 5, 10).containsPosition(Position(2, 2)), true);
      expect(Range(2, 2, 5, 10).containsPosition(Position(2, 3)), true);
      expect(Range(2, 2, 5, 10).containsPosition(Position(3, 1)), true);
      expect(Range(2, 2, 5, 10).containsPosition(Position(5, 9)), true);
      expect(Range(2, 2, 5, 10).containsPosition(Position(5, 10)), true);
      expect(Range(2, 2, 5, 10).containsPosition(Position(5, 11)), false);
      expect(Range(2, 2, 5, 10).containsPosition(Position(6, 1)), false);
    });

    test('containsRange', () {
      expect(Range(2, 2, 5, 10).containsRange(Range(1, 3, 2, 2)), false);
      expect(Range(2, 2, 5, 10).containsRange(Range(2, 1, 2, 2)), false);
      expect(Range(2, 2, 5, 10).containsRange(Range(2, 2, 5, 11)), false);
      expect(Range(2, 2, 5, 10).containsRange(Range(2, 2, 6, 1)), false);
      expect(Range(2, 2, 5, 10).containsRange(Range(5, 9, 6, 1)), false);
      expect(Range(2, 2, 5, 10).containsRange(Range(5, 10, 6, 1)), false);
      expect(Range(2, 2, 5, 10).containsRange(Range(2, 2, 5, 10)), true);
      expect(Range(2, 2, 5, 10).containsRange(Range(2, 3, 5, 9)), true);
      expect(Range(2, 2, 5, 10).containsRange(Range(3, 100, 4, 100)), true);
    });

    test('areIntersecting', () {
      expect(
        Range.areIntersecting(Range(2, 2, 3, 2), Range(4, 2, 5, 2)),
        false,
      );
      expect(
        Range.areIntersecting(Range(4, 2, 5, 2), Range(2, 2, 3, 2)),
        false,
      );
      expect(
        Range.areIntersecting(Range(4, 2, 5, 2), Range(5, 2, 6, 2)),
        false,
      );
      expect(
        Range.areIntersecting(Range(5, 2, 6, 2), Range(4, 2, 5, 2)),
        false,
      );
      expect(Range.areIntersecting(Range(2, 2, 2, 7), Range(2, 4, 2, 6)), true);
      expect(Range.areIntersecting(Range(2, 2, 2, 7), Range(2, 4, 2, 9)), true);
      expect(Range.areIntersecting(Range(2, 4, 2, 9), Range(2, 2, 2, 7)), true);
    });
  });
}
