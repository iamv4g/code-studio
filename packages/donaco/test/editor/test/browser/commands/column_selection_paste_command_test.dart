import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/commands/column_selection_paste_command.dart';
import 'package:test/test.dart';

import '../test_command.dart';

void main() {
  void check(
    List<String> lines,
    Selection selection,
    List<String> text,
    List<String> expectedLines,
    Position expectedPosition, {
    bool overtype = false,
  }) => testCommand(
    lines,
    selection,
    (_, selection) => ColumnSelectionPasteCommand(
      selection,
      text,
      tabSize: 4,
      overtype: overtype,
    ),
    expectedLines,
    Selection.fromPositions(expectedPosition),
  );

  test('pastes a block of the same width in each line', () {
    check(
      ['abcd', 'efgh', 'ijkl'],
      const Selection(1, 3, 1, 3),
      ['1', '23', ''],
      ['ab1 cd', 'ef23gh', 'ij  kl'],
      const Position(3, 5),
    );
  });

  test('replaces the selection', () {
    check(['abcd', 'efgh'], const Selection(1, 2, 1, 4), ['1', '2'], [
      'a1d',
      'e2fgh',
    ], const Position(2, 3));
  });

  test('fills short lines, and adds those that are missing', () {
    check(['abcd', 'e'], const Selection(1, 4, 1, 4), ['1', '2', '3', '4'], [
      'abc1d',
      'e  2',
      '   3',
      '   4',
    ], const Position(4, 5));
  });

  test('counts the columns that are seen', () {
    check(
      ['\ta', 'bcdefg', '日本語'],
      const Selection(1, 2, 1, 2),
      ['1', '2', '3'],
      ['\t1a', 'bcde2fg', '日本3語'],
      const Position(3, 4),
    );
  });

  test('takes the place of the text in overtype mode', () {
    check(
      ['abcd', 'efgh'],
      const Selection(1, 2, 1, 2),
      ['12', '3'],
      ['a12d', 'e3 h'],
      const Position(2, 4),
      overtype: true,
    );
    // An empty line is as wide as the block.
    check(
      ['abcdef', 'ghijkl', 'mnopqr'],
      const Selection(1, 2, 1, 4),
      ['XY', '', 'ZW'],
      ['aXYef', 'g  jkl', 'mZWpqr'],
      const Position(3, 4),
      overtype: true,
    );
    // Upstream throws for a block without any text.
    check(
      ['abcd', 'efgh'],
      const Selection(1, 2, 1, 3),
      ['', ''],
      ['acd', 'efgh'],
      const Position(1, 2),
      overtype: true,
    );
  });

  test('white space that is pasted stays', () {
    testKeepsWhitespace(
      (_, selection) => ColumnSelectionPasteCommand(
        selection,
        const ['  '],
        tabSize: 4,
        overtype: false,
      ),
      '  ',
    );
  });
}
