// Upstream: src/vs/editor/contrib/linesOperations/test/browser/copyLinesCommand.test.ts

import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/contrib/lines_operations/browser/copy_lines_command.dart';
import 'package:donaco/src/editor/contrib/lines_operations/browser/lines_operations.dart';
import 'package:test/test.dart';

import '../../../../test/browser/test_code_editor.dart';
import '../../../../test/browser/test_command.dart';

void testCopyLinesDownCommand(
  List<String> lines,
  Selection selection,
  List<String> expectedLines,
  Selection expectedSelection,
) => testCommand(
  lines,
  selection,
  (_, selection) => CopyLinesCommand(selection, isCopyingDown: true),
  expectedLines,
  expectedSelection,
);

void testCopyLinesUpCommand(
  List<String> lines,
  Selection selection,
  List<String> expectedLines,
  Selection expectedSelection,
) => testCommand(
  lines,
  selection,
  (_, selection) => CopyLinesCommand(selection, isCopyingDown: false),
  expectedLines,
  expectedSelection,
);

void testDuplicateSelection(
  List<String> lines,
  List<Selection> selections,
  List<String> expectedLines,
  List<Selection> expectedSelections,
) => withTestCodeEditor(lines.join('\n'), (editor) {
  editor.selections = selections;
  LinesCommands.duplicateSelection.execute(editor);
  expect(editor.value, expectedLines.join('\n'));
  expect(editor.selections, expectedSelections);
});

void main() {
  group('Editor Contrib - Copy Lines Command', () {
    test('copy first line down', () {
      testCopyLinesDownCommand(
        ['first', 'second line', 'third line', 'fourth line', 'fifth'],
        const Selection(1, 3, 1, 1),
        ['first', 'first', 'second line', 'third line', 'fourth line', 'fifth'],
        const Selection(2, 3, 2, 1),
      );
    });

    test('copy first line up', () {
      testCopyLinesUpCommand(
        ['first', 'second line', 'third line', 'fourth line', 'fifth'],
        const Selection(1, 3, 1, 1),
        ['first', 'first', 'second line', 'third line', 'fourth line', 'fifth'],
        const Selection(1, 3, 1, 1),
      );
    });

    test('copy last line down', () {
      testCopyLinesDownCommand(
        ['first', 'second line', 'third line', 'fourth line', 'fifth'],
        const Selection(5, 3, 5, 1),
        ['first', 'second line', 'third line', 'fourth line', 'fifth', 'fifth'],
        const Selection(6, 3, 6, 1),
      );
    });

    test('copy last line up', () {
      testCopyLinesUpCommand(
        ['first', 'second line', 'third line', 'fourth line', 'fifth'],
        const Selection(5, 3, 5, 1),
        ['first', 'second line', 'third line', 'fourth line', 'fifth', 'fifth'],
        const Selection(5, 3, 5, 1),
      );
    });

    test('issue #1322: copy line up', () {
      testCopyLinesUpCommand(
        ['first', 'second line', 'third line', 'fourth line', 'fifth'],
        const Selection(3, 11, 3, 11),
        [
          'first',
          'second line',
          'third line',
          'third line',
          'fourth line',
          'fifth',
        ],
        const Selection(3, 11, 3, 11),
      );
    });

    test('issue #1322: copy last line up', () {
      testCopyLinesUpCommand(
        ['first', 'second line', 'third line', 'fourth line', 'fifth'],
        const Selection(5, 6, 5, 6),
        ['first', 'second line', 'third line', 'fourth line', 'fifth', 'fifth'],
        const Selection(5, 6, 5, 6),
      );
    });

    test('copy many lines up', () {
      testCopyLinesUpCommand(
        ['first', 'second line', 'third line', 'fourth line', 'fifth'],
        const Selection(4, 3, 2, 1),
        [
          'first',
          'second line',
          'third line',
          'fourth line',
          'second line',
          'third line',
          'fourth line',
          'fifth',
        ],
        const Selection(4, 3, 2, 1),
      );
    });

    test('ignore empty selection', () {
      testCopyLinesUpCommand(
        ['first', 'second line', 'third line', 'fourth line', 'fifth'],
        const Selection(2, 1, 1, 1),
        ['first', 'first', 'second line', 'third line', 'fourth line', 'fifth'],
        const Selection(2, 1, 1, 1),
      );
    });
  });

  group('Editor Contrib - Duplicate Selection', () {
    test('empty selection', () {
      testDuplicateSelection(
        ['first', 'second line', 'third line', 'fourth line', 'fifth'],
        [const Selection(2, 2, 2, 2), const Selection(3, 2, 3, 2)],
        [
          'first',
          'second line',
          'second line',
          'third line',
          'third line',
          'fourth line',
          'fifth',
        ],
        [const Selection(3, 2, 3, 2), const Selection(5, 2, 5, 2)],
      );
    });

    test('with selection', () {
      testDuplicateSelection(
        ['first', 'second line', 'third line', 'fourth line', 'fifth'],
        [const Selection(2, 1, 2, 4), const Selection(3, 1, 3, 4)],
        ['first', 'secsecond line', 'thithird line', 'fourth line', 'fifth'],
        [const Selection(2, 4, 2, 7), const Selection(3, 4, 3, 7)],
      );
    });
  });
}
