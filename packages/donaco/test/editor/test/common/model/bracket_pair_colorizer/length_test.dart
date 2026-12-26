// Upstream: src/vs/editor/test/common/model/bracketPairColorizer/length.test.ts

import 'package:donaco/src/editor/common/core/position.dart';
import 'package:donaco/src/editor/common/core/range.dart';
import 'package:donaco/src/editor/common/core/text/text_length.dart';
import 'package:donaco/src/editor/common/model/bracket_pairs_text_model_part/bracket_pairs_tree/length.dart';
import 'package:test/test.dart';

import '../../../../../base/test/common/utils.dart';

void main() {
  group('Bracket Pair Colorizer - Length', () {
    ensureNoDisposablesAreLeakedInTestSuite();

    String toStr(Length length) => length.toTextLength().toString();

    test('Basic', () {
      const l1 = Length(100, 10);
      expect(l1.toTextLength().lineCount, 100);
      expect(l1.toTextLength().columnCount, 10);

      expect(toStr(l1.add(const Length(100, 10))), '200,10');
      expect(toStr(l1.add(const Length(0, 10))), '100,20');
    });

    test('lengthDiffNonNeg', () {
      expect(
        toStr(
          const Length(100, 10).lengthDiffNonNegative(const Length(100, 20)),
        ),
        '0,10',
      );
      expect(
        toStr(
          const Length(100, 10).lengthDiffNonNegative(const Length(101, 20)),
        ),
        '1,20',
      );
      expect(
        toStr(
          const Length(101, 30).lengthDiffNonNegative(const Length(101, 20)),
        ),
        '0,0',
      );
      expect(
        toStr(
          const Length(102, 10).lengthDiffNonNegative(const Length(101, 20)),
        ),
        '0,0',
      );
    });
  });

  group('Length', () {
    /// 2^26 - 1, the largest number of lines and of columns.
    const max = 67108863;

    test('has room for 26 bits each', () {
      const length = Length(max, max);
      expect(length.toTextLength(), const TextLength(max, max));
      expect(
        const Length(max, 0).add(const Length(0, max)).toTextLength(),
        const TextLength(max, max),
      );
      expect(
        const Length(1, max).add(const Length(1, 0)).toTextLength(),
        const TextLength(2, 0),
      );
      expect(const Length(0, max).isLessThan(const Length(1, 0)), isTrue);
      expect(
        const Length(0, max).lengthDiffNonNegative(const Length(1, 0)),
        const Length(1, 0),
      );
    });

    test('gives the line and the column of each length', () {
      // From line 32 on a length has more than 31 bits, and more than the 32 of
      // the operators for bits on the web from line 64 on.
      for (final line in [0, 1, 31, 32, 33, 63, 64, 65, 1 << 25, max]) {
        for (final column in [0, 1, 1 << 25, max - 1, max]) {
          final length = Length(line, column);
          expect(length.columnCount, column, reason: '$line,$column');
          expect(length.lineCount, line, reason: '$line,$column');
        }
      }
    });

    test('between', () {
      Length between(int startLine, int startColumn, int endLine, int end) =>
          Length.between(
            startLineCount: startLine,
            startColumnCount: startColumn,
            endLineCount: endLine,
            endColumnCount: end,
          );
      expect(between(2, 3, 2, 7), const Length(0, 4));
      expect(between(2, 3, 5, 1), const Length(3, 1));
    });

    test('ofString', () {
      expect(Length.ofString(''), Length.zero);
      expect(Length.ofString('ab'), const Length(0, 2));
      expect(Length.ofString('a\nb\rc\r\nde'), const Length(3, 2));
      expect(Length.ofString('a\n'), const Length(1, 0));
    });

    test('positions and ranges', () {
      const length = Length(2, 3);
      expect(length.toPosition(), const Position(3, 4));
      expect(Length.fromPosition(const Position(3, 4)), length);
      expect(length.toRange(const Length(4, 0)), const Range(3, 4, 5, 1));
    });

    test('sum, max and isZero', () {
      expect(
        Length.sum(['a\nb', 'cd', 'e'], Length.ofString),
        const Length(1, 4),
      );
      expect(Length.sum(<String>[], Length.ofString), Length.zero);
      expect(
        Length.max(const Length(1, 0), const Length(0, 9)),
        const Length(1, 0),
      );
      expect(
        Length.max(const Length(1, 0), const Length(1, 1)),
        const Length(1, 1),
      );
      expect(Length.zero.isZero, isTrue);
      expect(const Length(0, 1).isZero, isFalse);
      expect(const Length(1, 0).isZero, isFalse);
    });

    test('columns past the limit count for the next line', () {
      // As in the number of upstream
      const line = 0x4000000;
      expect(const Length(0, line), const Length(1, 0));
      expect(const Length(2, line + 3), const Length(3, 3));
    });

    test('comparisons', () {
      const lengths = [Length(1, 5), Length(1, 6), Length(2, 0)];
      const length = Length(1, 6);
      expect(lengths.map((other) => other.isLessThan(length)), [
        true,
        false,
        false,
      ]);
      expect(lengths.map((other) => other.isLessThanOrEqualTo(length)), [
        true,
        true,
        false,
      ]);
      expect(lengths.map((other) => other.isGreaterThanOrEqualTo(length)), [
        false,
        true,
        true,
      ]);
      expect(lengths.map((other) => other.compareTo(length).sign), [-1, 0, 1]);
    });
  });
}
