import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/commands/surround_selection_command.dart';
import 'package:test/test.dart';

import '../test_command.dart';

void main() {
  void check(
    Selection selection,
    (String, String) texts,
    List<String> expectedLines,
    Selection expectedSelection,
  ) => testCommand(
    ['one two', 'three'],
    selection,
    (_, selection) => SurroundSelectionCommand(selection, texts.$1, texts.$2),
    expectedLines,
    expectedSelection,
  );

  test('the text stays selected', () {
    check(
      const Selection(1, 5, 1, 8),
      ('(', ')'),
      ['one (two)', 'three'],
      const Selection(1, 6, 1, 9),
    );
    check(
      const Selection(2, 3, 1, 5),
      ('<b>', '</b>'),
      ['one <b>two', 'th</b>ree'],
      const Selection(1, 8, 2, 3),
    );
  });

  test('one of the texts can be empty', () {
    check(
      const Selection(1, 1, 1, 4),
      ('x', ''),
      ['xone two', 'three'],
      const Selection(1, 2, 1, 5),
    );
    check(
      const Selection(1, 1, 1, 4),
      ('', 'xy'),
      ['onexy two', 'three'],
      const Selection(1, 1, 1, 4),
    );
  });

  test('after a composition the composed text is selected', () {
    testCommand(
      ['one'],
      const Selection(1, 2, 1, 2),
      (_, selection) =>
          CompositionSurroundSelectionCommand(selection.position, 'ab', '"'),
      ['oab"ne'],
      const Selection(1, 2, 1, 4),
    );
  });

  test('white space around the selection stays', () {
    testKeepsWhitespace(
      (_, selection) => SurroundSelectionCommand(selection, ' ', '\t'),
      ' \t',
    );
    testKeepsWhitespace(
      (_, selection) =>
          CompositionSurroundSelectionCommand(selection.position, ' ', '\t'),
      ' \t',
    );
  });
}
