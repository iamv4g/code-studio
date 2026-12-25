// Upstream: src/vs/editor/test/node/diffing/verifyLinesDiff.test.ts
import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/diff/default_lines_diff_computer/default_lines_diff_computer.dart';
import 'package:donaco/src/editor/common/diff/verify_lines_diff.dart';
import 'package:test/test.dart';

void main() {
  group('verifyLinesDiff', () {
    const original = ['a', '\tb', 'c'];
    const modified = ['a', '  B', 'c'];

    LinesDiff computeDiff({required bool ignoreTrimWhitespace}) =>
        const DefaultLinesDiffComputer().computeDiff(
          original,
          modified,
          LinesDiffComputerOptions(
            ignoreTrimWhitespace: ignoreTrimWhitespace,
            computeMoves: false,
          ),
        );

    LinesDiff singleChange(List<RangeMapping>? innerChanges) => LinesDiff(
      [
        DetailedLineRangeMapping(
          LineRange(2, 3),
          LineRange(2, 3),
          innerChanges,
        ),
      ],
      [],
      hitTimeout: false,
    );

    test('valid, invalid and unverified diffs', () {
      LinesDiffValidity verify(
        LinesDiff diff, {
        required bool ignoreTrimWhitespace,
      }) => verifyLinesDiff(
        diff,
        original,
        modified,
        ignoreTrimWhitespace: ignoreTrimWhitespace,
      );

      expect(
        {
          'correct': verify(
            computeDiff(ignoreTrimWhitespace: false),
            ignoreTrimWhitespace: false,
          ),
          'correctIgnoringTrimWhitespace': verify(
            computeDiff(ignoreTrimWhitespace: true),
            ignoreTrimWhitespace: true,
          ),
          // Ignoring trim whitespace drops the indentation change, so the text
          // is only reproduced up to trimming.
          'ignoringTrimWhitespaceCheckedStrictly': verify(
            computeDiff(ignoreTrimWhitespace: true),
            ignoreTrimWhitespace: false,
          ),
          // Deletes `b` instead of replacing it with `B`.
          'wrongEdit': verify(
            singleChange([
              const RangeMapping(Range(2, 2, 2, 3), Range(2, 3, 2, 3)),
            ]),
            ignoreTrimWhitespace: true,
          ),
          'noInnerChanges': verify(
            singleChange(null),
            ignoreTrimWhitespace: false,
          ),
        },
        {
          'correct': LinesDiffValidity.valid,
          'correctIgnoringTrimWhitespace': LinesDiffValidity.valid,
          'ignoringTrimWhitespaceCheckedStrictly': LinesDiffValidity.invalid,
          'wrongEdit': LinesDiffValidity.invalid,
          'noInnerChanges': LinesDiffValidity.unverified,
        },
      );
    });

    // Our own.
    test('positions outside of the texts are invalid', () {
      expect(
        verifyLinesDiff(
          singleChange([
            const RangeMapping(Range(9, 1, 9, 2), Range(2, 3, 2, 3)),
          ]),
          original,
          modified,
          ignoreTrimWhitespace: false,
        ),
        LinesDiffValidity.invalid,
      );
    });
  });
}
