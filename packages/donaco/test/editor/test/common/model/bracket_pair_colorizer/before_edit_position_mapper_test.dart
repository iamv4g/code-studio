// Upstream: src/vs/editor/test/common/model/bracketPairColorizer/beforeEditPositionMapper.test.ts

import 'package:donaco/src/base/common/strings.dart';
import 'package:donaco/src/editor/common/core/edits/text_edit.dart';
import 'package:donaco/src/editor/common/core/range.dart';
import 'package:donaco/src/editor/common/core/text/abstract_text.dart';
import 'package:donaco/src/editor/common/model/bracket_pairs_text_model_part/bracket_pairs_tree/before_edit_position_mapper.dart';
import 'package:donaco/src/editor/common/model/bracket_pairs_text_model_part/bracket_pairs_tree/length.dart';
import 'package:donaco/src/editor/common/model/mirror_text_model.dart';
import 'package:test/test.dart';

import '../../../../../base/test/common/utils.dart';

void main() {
  group('Bracket Pair Colorizer - BeforeEditPositionMapper', () {
    ensureNoDisposablesAreLeakedInTestSuite();

    test('Single-Line 1', () {
      expect(
        compute(
          ['0123456789'],
          [(const Length(0, 4), const Length(0, 7), 'xy')],
        ),
        [
          '0  1  2  3  x  y  7  8  9  ', // The line

          '0  0  0  0  0  0  0  0  0  0  ', // the old line numbers
          '0  1  2  3  4  5  7  8  9  10 ', // the old columns

          '0  0  0  0  0  0  ∞  ∞  ∞  ∞  ', // line count until next change
          '4  3  2  1  0  0  ∞  ∞  ∞  ∞  ', // column count until next change
        ],
      );
    });

    test('Single-Line 2', () {
      expect(
        compute(
          ['0123456789'],
          [
            (const Length(0, 2), const Length(0, 4), 'xxxx'),
            (const Length(0, 6), const Length(0, 6), 'yy'),
          ],
        ),
        [
          '0  1  x  x  x  x  4  5  y  y  6  7  8  9  ',

          '0  0  0  0  0  0  0  0  0  0  0  0  0  0  0  ',
          '0  1  2  3  4  5  4  5  6  7  6  7  8  9  10 ',

          '0  0  0  0  0  0  0  0  0  0  ∞  ∞  ∞  ∞  ∞  ',
          '2  1  0  0  0  0  2  1  0  0  ∞  ∞  ∞  ∞  ∞  ',
        ],
      );
    });

    test('Multi-Line Replace 1', () {
      expect(
        compute(
          ['₀₁₂₃₄₅₆₇₈₉', '0123456789', '⁰¹²³⁴⁵⁶⁷⁸⁹'],
          [(const Length(0, 3), const Length(1, 3), 'xy')],
        ),
        [
          '₀  ₁  ₂  x  y  3  4  5  6  7  8  9  ',

          '0  0  0  0  0  1  1  1  1  1  1  1  1  ',
          '0  1  2  3  4  3  4  5  6  7  8  9  10 ',

          '0  0  0  0  0  ∞  ∞  ∞  ∞  ∞  ∞  ∞  ∞  ',
          '3  2  1  0  0  ∞  ∞  ∞  ∞  ∞  ∞  ∞  ∞  ',
          // ------------------
          '⁰  ¹  ²  ³  ⁴  ⁵  ⁶  ⁷  ⁸  ⁹  ',

          '2  2  2  2  2  2  2  2  2  2  2  ',
          '0  1  2  3  4  5  6  7  8  9  10 ',

          '∞  ∞  ∞  ∞  ∞  ∞  ∞  ∞  ∞  ∞  ∞  ',
          '∞  ∞  ∞  ∞  ∞  ∞  ∞  ∞  ∞  ∞  ∞  ',
        ],
      );
    });

    test('Multi-Line Replace 2', () {
      expect(
        compute(
          ['₀₁₂₃₄₅₆₇₈₉', '012345678', '⁰¹²³⁴⁵⁶⁷⁸⁹'],
          [
            (const Length(0, 3), const Length(1, 0), 'ab'),
            (const Length(1, 5), const Length(1, 7), 'c'),
          ],
        ),
        [
          '₀  ₁  ₂  a  b  0  1  2  3  4  c  7  8  ',

          '0  0  0  0  0  1  1  1  1  1  1  1  1  1  ',
          '0  1  2  3  4  0  1  2  3  4  5  7  8  9  ',

          '0  0  0  0  0  0  0  0  0  0  0  ∞  ∞  ∞  ',
          '3  2  1  0  0  5  4  3  2  1  0  ∞  ∞  ∞  ',
          // ------------------
          '⁰  ¹  ²  ³  ⁴  ⁵  ⁶  ⁷  ⁸  ⁹  ',

          '2  2  2  2  2  2  2  2  2  2  2  ',
          '0  1  2  3  4  5  6  7  8  9  10 ',

          '∞  ∞  ∞  ∞  ∞  ∞  ∞  ∞  ∞  ∞  ∞  ',
          '∞  ∞  ∞  ∞  ∞  ∞  ∞  ∞  ∞  ∞  ∞  ',
        ],
      );
    });

    test('Multi-Line Replace 3', () {
      expect(
        compute(
          ['₀₁₂₃₄₅₆₇₈₉', '012345678', '⁰¹²³⁴⁵⁶⁷⁸⁹'],
          [
            (const Length(0, 3), const Length(1, 0), 'ab'),
            (const Length(1, 5), const Length(1, 7), 'c'),
            (const Length(1, 8), const Length(2, 4), 'd'),
          ],
        ),
        [
          '₀  ₁  ₂  a  b  0  1  2  3  4  c  7  d  ⁴  ⁵  ⁶  ⁷  ⁸  ⁹  ',

          '0  0  0  0  0  1  1  1  1  1  1  1  1  2  2  2  2  2  2  2  ',
          '0  1  2  3  4  0  1  2  3  4  5  7  8  4  5  6  7  8  9  10 ',

          '0  0  0  0  0  0  0  0  0  0  0  0  0  ∞  ∞  ∞  ∞  ∞  ∞  ∞  ',
          '3  2  1  0  0  5  4  3  2  1  0  1  0  ∞  ∞  ∞  ∞  ∞  ∞  ∞  ',
        ],
      );
    });

    test('Multi-Line Insert 1', () {
      expect(
        compute(
          ['012345678'],
          [(const Length(0, 3), const Length(0, 5), 'a\nb')],
        ),
        [
          '0  1  2  a  ',

          '0  0  0  0  0  ',
          '0  1  2  3  4  ',

          '0  0  0  0  0  ',
          '3  2  1  0  0  ',
          // ------------------
          'b  5  6  7  8  ',

          '1  0  0  0  0  0  ',
          '0  5  6  7  8  9  ',

          '0  ∞  ∞  ∞  ∞  ∞  ',
          '0  ∞  ∞  ∞  ∞  ∞  ',
        ],
      );
    });

    test('Multi-Line Insert 2', () {
      expect(
        compute(
          ['012345678'],
          [
            (const Length(0, 3), const Length(0, 5), 'a\nb'),
            (const Length(0, 7), const Length(0, 8), 'x\ny'),
          ],
        ),
        [
          '0  1  2  a  ',

          '0  0  0  0  0  ',
          '0  1  2  3  4  ',

          '0  0  0  0  0  ',
          '3  2  1  0  0  ',
          // ------------------
          'b  5  6  x  ',

          '1  0  0  0  0  ',
          '0  5  6  7  8  ',

          '0  0  0  0  0  ',
          '0  2  1  0  0  ',
          // ------------------
          'y  8  ',

          '1  0  0  ',
          '0  8  9  ',

          '0  ∞  ∞  ',
          '0  ∞  ∞  ',
        ],
      );
    });

    test('Multi-Line Replace/Insert 1', () {
      expect(
        compute(
          ['₀₁₂₃₄₅₆₇₈₉', '012345678', '⁰¹²³⁴⁵⁶⁷⁸⁹'],
          [(const Length(0, 3), const Length(1, 1), 'aaa\nbbb')],
        ),
        [
          '₀  ₁  ₂  a  a  a  ',
          '0  0  0  0  0  0  0  ',
          '0  1  2  3  4  5  6  ',

          '0  0  0  0  0  0  0  ',
          '3  2  1  0  0  0  0  ',
          // ------------------
          'b  b  b  1  2  3  4  5  6  7  8  ',

          '1  1  1  1  1  1  1  1  1  1  1  1  ',
          '0  1  2  1  2  3  4  5  6  7  8  9  ',

          '0  0  0  ∞  ∞  ∞  ∞  ∞  ∞  ∞  ∞  ∞  ',
          '0  0  0  ∞  ∞  ∞  ∞  ∞  ∞  ∞  ∞  ∞  ',
          // ------------------
          '⁰  ¹  ²  ³  ⁴  ⁵  ⁶  ⁷  ⁸  ⁹  ',

          '2  2  2  2  2  2  2  2  2  2  2  ',
          '0  1  2  3  4  5  6  7  8  9  10 ',

          '∞  ∞  ∞  ∞  ∞  ∞  ∞  ∞  ∞  ∞  ∞  ',
          '∞  ∞  ∞  ∞  ∞  ∞  ∞  ∞  ∞  ∞  ∞  ',
        ],
      );
    });

    test('Multi-Line Replace/Insert 2', () {
      expect(
        compute(
          ['₀₁₂₃₄₅₆₇₈₉', '012345678', '⁰¹²³⁴⁵⁶⁷⁸⁹'],
          [
            (const Length(0, 3), const Length(1, 1), 'aaa\nbbb'),
            (const Length(1, 5), const Length(1, 5), 'x\ny'),
            (const Length(1, 7), const Length(2, 4), 'k\nl'),
          ],
        ),
        [
          '₀  ₁  ₂  a  a  a  ',

          '0  0  0  0  0  0  0  ',
          '0  1  2  3  4  5  6  ',

          '0  0  0  0  0  0  0  ',
          '3  2  1  0  0  0  0  ',
          // ------------------
          'b  b  b  1  2  3  4  x  ',

          '1  1  1  1  1  1  1  1  1  ',
          '0  1  2  1  2  3  4  5  6  ',

          '0  0  0  0  0  0  0  0  0  ',
          '0  0  0  4  3  2  1  0  0  ',
          // ------------------
          'y  5  6  k  ',

          '2  1  1  1  1  ',
          '0  5  6  7  8  ',

          '0  0  0  0  0  ',
          '0  2  1  0  0  ',
          // ------------------
          'l  ⁴  ⁵  ⁶  ⁷  ⁸  ⁹  ',

          '2  2  2  2  2  2  2  2  ',
          '0  4  5  6  7  8  9  10 ',

          '0  ∞  ∞  ∞  ∞  ∞  ∞  ∞  ',
          '0  ∞  ∞  ∞  ∞  ∞  ∞  ∞  ',
        ],
      );
    });
  });

  group('TextEditInfo', () {
    test('fromModelContentChanges', () {
      final edits = TextEditInfo.fromModelContentChanges([
        ModelContentChange(
          range: const Range(3, 2, 4, 5),
          rangeOffset: 20,
          rangeLength: 10,
          text: 'a\r\nbc',
        ),
        ModelContentChange(
          range: const Range(1, 4, 1, 6),
          rangeOffset: 3,
          rangeLength: 2,
          text: '',
        ),
      ]);
      expect(edits.map((edit) => '$edit'), [
        '[0,3...0,5) -> 0,0',
        '[2,1...3,4) -> 1,2',
      ]);
    });
  });
}

List<String> compute(
  List<String> lines,
  List<(Length startOffset, Length endOffset, String newText)> edits,
) {
  final newLines = splitLines(
    TextEdit([
      for (final (startOffset, endOffset, newText) in edits)
        TextReplacement(startOffset.toRange(endOffset), newText),
    ]).apply(StringText(lines.join('\n'))),
  );

  final mapper = BeforeEditPositionMapper([
    for (final (startOffset, endOffset, newText) in edits)
      TextEditInfo(startOffset, endOffset, .ofString(newText)),
  ]);

  final result = <String>[];
  for (final (lineIndex, line) in newLines.indexed) {
    final lineText = StringBuffer();
    final oldLines = StringBuffer();
    final oldColumns = StringBuffer();
    final lineDistances = StringBuffer();
    final columnDistances = StringBuffer();

    for (var column = 0; column <= line.length; column++) {
      final offset = Length(lineIndex, column);
      final before = mapper.getOffsetBeforeChange(offset);
      if (column < line.length) {
        lineText.write(line[column].padRight(3));
      }
      oldLines.write('${before.lineCount}'.padRight(3));
      oldColumns.write('${before.columnCount}'.padRight(3));

      final distance = mapper.getDistanceToNextChange(offset);
      lineDistances.write('${distance?.lineCount ?? '∞'}'.padRight(3));
      columnDistances.write('${distance?.columnCount ?? '∞'}'.padRight(3));
    }
    result.addAll([
      for (final row in [
        lineText,
        oldLines,
        oldColumns,
        lineDistances,
        columnDistances,
      ])
        '$row',
    ]);
  }
  return result;
}
