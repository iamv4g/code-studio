// Upstream: src/vs/editor/test/browser/controller/cursorMoveCommand.test.ts
import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/browser/core_commands.dart';
import 'package:donaco/src/editor/browser/editor_extensions.dart';
import 'package:test/test.dart';

import '../test_code_editor.dart';

void main() {
  group('Cursor move command test', () {
    const text = [
      '    \tMy First Line\t ',
      '\tMy Second Line',
      '    Third Line🐶',
      '',
      '1',
    ];

    void executeTest(void Function(TestCodeEditor editor) callback) =>
        withTestCodeEditor(text.join('\n'), callback);

    test('move left should move to left character', () {
      executeTest((editor) {
        moveTo(editor, 1, 8);
        moveLeft(editor);
        cursorEqual(editor, 1, 7);
      });
    });

    test('move left should move to left by n characters', () {
      executeTest((editor) {
        moveTo(editor, 1, 8);
        moveLeft(editor, 3);
        cursorEqual(editor, 1, 5);
      });
    });

    test('move left should move to left by half line', () {
      executeTest((editor) {
        moveTo(editor, 1, 8);
        moveLeft(editor, 1, 'halfLine');
        cursorEqual(editor, 1, 1);
      });
    });

    test('move left moves to previous line', () {
      executeTest((editor) {
        moveTo(editor, 2, 3);
        moveLeft(editor, 10);
        cursorEqual(editor, 1, 21);
      });
    });

    test('move right should move to right character', () {
      executeTest((editor) {
        moveTo(editor, 1, 5);
        moveRight(editor);
        cursorEqual(editor, 1, 6);
      });
    });

    test('move right should move to right by n characters', () {
      executeTest((editor) {
        moveTo(editor, 1, 2);
        moveRight(editor, 6);
        cursorEqual(editor, 1, 8);
      });
    });

    test('move right should move to right by half line', () {
      executeTest((editor) {
        moveTo(editor, 1, 4);
        moveRight(editor, 1, 'halfLine');
        cursorEqual(editor, 1, 14);
      });
    });

    test('move right moves to next line', () {
      executeTest((editor) {
        moveTo(editor, 1, 8);
        moveRight(editor, 100);
        cursorEqual(editor, 2, 1);
      });
    });

    test('move to first character of line from middle', () {
      executeTest((editor) {
        moveTo(editor, 1, 8);
        moveToLineStart(editor);
        cursorEqual(editor, 1, 1);
      });
    });

    test(
      'move to first character of line from first non white space character',
      () {
        executeTest((editor) {
          moveTo(editor, 1, 6);
          moveToLineStart(editor);
          cursorEqual(editor, 1, 1);
        });
      },
    );

    test('move to first character of line from first character', () {
      executeTest((editor) {
        moveTo(editor, 1, 1);
        moveToLineStart(editor);
        cursorEqual(editor, 1, 1);
      });
    });

    test('move to first non white space character of line from middle', () {
      executeTest((editor) {
        moveTo(editor, 1, 8);
        moveToLineFirstNonWhitespaceCharacter(editor);
        cursorEqual(editor, 1, 6);
      });
    });

    test('move to first non white space character of line from first non white space character', () {
      executeTest((editor) {
        moveTo(editor, 1, 6);
        moveToLineFirstNonWhitespaceCharacter(editor);
        cursorEqual(editor, 1, 6);
      });
    });

    test(
      'move to first non white space character of line from first character',
      () {
        executeTest((editor) {
          moveTo(editor, 1, 1);
          moveToLineFirstNonWhitespaceCharacter(editor);
          cursorEqual(editor, 1, 6);
        });
      },
    );

    test('move to end of line from middle', () {
      executeTest((editor) {
        moveTo(editor, 1, 8);
        moveToLineEnd(editor);
        cursorEqual(editor, 1, 21);
      });
    });

    test('move to end of line from last non white space character', () {
      executeTest((editor) {
        moveTo(editor, 1, 19);
        moveToLineEnd(editor);
        cursorEqual(editor, 1, 21);
      });
    });

    test('move to end of line from line end', () {
      executeTest((editor) {
        moveTo(editor, 1, 21);
        moveToLineEnd(editor);
        cursorEqual(editor, 1, 21);
      });
    });

    test('move to last non white space character from middle', () {
      executeTest((editor) {
        moveTo(editor, 1, 8);
        moveToLineLastNonWhitespaceCharacter(editor);
        cursorEqual(editor, 1, 19);
      });
    });

    test('move to last non white space character from last non white space character', () {
      executeTest((editor) {
        moveTo(editor, 1, 19);
        moveToLineLastNonWhitespaceCharacter(editor);
        cursorEqual(editor, 1, 19);
      });
    });

    test('move to last non white space character from line end', () {
      executeTest((editor) {
        moveTo(editor, 1, 21);
        moveToLineLastNonWhitespaceCharacter(editor);
        cursorEqual(editor, 1, 19);
      });
    });

    test('move to center of line not from center', () {
      executeTest((editor) {
        moveTo(editor, 1, 8);
        moveToLineCenter(editor);
        cursorEqual(editor, 1, 11);
      });
    });

    test('move to center of line from center', () {
      executeTest((editor) {
        moveTo(editor, 1, 11);
        moveToLineCenter(editor);
        cursorEqual(editor, 1, 11);
      });
    });

    test('move to center of line from start', () {
      executeTest((editor) {
        moveToLineStart(editor);
        moveToLineCenter(editor);
        cursorEqual(editor, 1, 11);
      });
    });

    test('move to center of line from end', () {
      executeTest((editor) {
        moveToLineEnd(editor);
        moveToLineCenter(editor);
        cursorEqual(editor, 1, 11);
      });
    });

    test('move up by cursor move command', () {
      executeTest((editor) {
        moveTo(editor, 3, 5);
        cursorEqual(editor, 3, 5);

        moveUp(editor, 2);
        cursorEqual(editor, 1, 5);

        moveUp(editor);
        cursorEqual(editor, 1, 1);
      });
    });

    test('move up by model line cursor move command', () {
      executeTest((editor) {
        moveTo(editor, 3, 5);
        cursorEqual(editor, 3, 5);

        moveUpByModelLine(editor, 2);
        cursorEqual(editor, 1, 5);

        moveUpByModelLine(editor);
        cursorEqual(editor, 1, 1);
      });
    });

    test('move down by model line cursor move command', () {
      executeTest((editor) {
        moveTo(editor, 3, 5);
        cursorEqual(editor, 3, 5);

        moveDownByModelLine(editor, 2);
        cursorEqual(editor, 5, 2);

        moveDownByModelLine(editor);
        cursorEqual(editor, 5, 2);
      });
    });

    test('move up with selection by cursor move command', () {
      executeTest((editor) {
        moveTo(editor, 3, 5);
        cursorEqual(editor, 3, 5);

        moveUp(editor, 1, true);
        cursorEqual(editor, 2, 2, 3, 5);

        moveUp(editor, 1, true);
        cursorEqual(editor, 1, 5, 3, 5);
      });
    });

    test('move up and down with tabs by cursor move command', () {
      executeTest((editor) {
        moveTo(editor, 1, 5);
        cursorEqual(editor, 1, 5);

        moveDown(editor, 4);
        cursorEqual(editor, 5, 2);

        moveUp(editor);
        cursorEqual(editor, 4, 1);

        moveUp(editor);
        cursorEqual(editor, 3, 5);

        moveUp(editor);
        cursorEqual(editor, 2, 2);

        moveUp(editor);
        cursorEqual(editor, 1, 5);
      });
    });

    test('move up and down with end of lines starting from a long one by cursor move command', () {
      executeTest((editor) {
        moveToEndOfLine(editor);
        cursorEqual(editor, 1, 21);

        moveToEndOfLine(editor);
        cursorEqual(editor, 1, 21);

        moveDown(editor, 2);
        cursorEqual(editor, 3, 17);

        moveDown(editor);
        cursorEqual(editor, 4, 1);

        moveDown(editor);
        cursorEqual(editor, 5, 2);

        moveUp(editor, 4);
        cursorEqual(editor, 1, 21);
      });
    });

    test(
      'move to view top line moves to first visible line if it is first line',
      () {
        executeTest((editor) {
          editor.viewModel.completelyVisibleViewRange = const Range(
            1,
            1,
            10,
            1,
          );

          moveTo(editor, 2, 2);
          moveToTop(editor);

          cursorEqual(editor, 1, 6);
        });
      },
    );

    test('move to view top line moves to top visible line when first line is not visible', () {
      executeTest((editor) {
        editor.viewModel.completelyVisibleViewRange = const Range(2, 1, 10, 1);

        moveTo(editor, 4, 1);
        moveToTop(editor);

        cursorEqual(editor, 2, 2);
      });
    });

    test('move to view top line moves to nth line from top', () {
      executeTest((editor) {
        editor.viewModel.completelyVisibleViewRange = const Range(1, 1, 10, 1);

        moveTo(editor, 4, 1);
        moveToTop(editor, 3);

        cursorEqual(editor, 3, 5);
      });
    });

    test('move to view top line moves to last line if n is greater than last visible line number', () {
      executeTest((editor) {
        editor.viewModel.completelyVisibleViewRange = const Range(1, 1, 3, 1);

        moveTo(editor, 2, 2);
        moveToTop(editor, 4);

        cursorEqual(editor, 3, 5);
      });
    });

    test('move to view center line moves to the center line', () {
      executeTest((editor) {
        editor.viewModel.completelyVisibleViewRange = const Range(3, 1, 3, 1);

        moveTo(editor, 2, 2);
        moveToCenter(editor);

        cursorEqual(editor, 3, 5);
      });
    });

    test(
      'move to view bottom line moves to last visible line if it is last line',
      () {
        executeTest((editor) {
          editor.viewModel.completelyVisibleViewRange = const Range(1, 1, 5, 1);

          moveTo(editor, 2, 2);
          moveToBottom(editor);

          cursorEqual(editor, 5, 1);
        });
      },
    );

    test('move to view bottom line moves to last visible line when last line is not visible', () {
      executeTest((editor) {
        editor.viewModel.completelyVisibleViewRange = const Range(2, 1, 3, 1);

        moveTo(editor, 2, 2);
        moveToBottom(editor);

        cursorEqual(editor, 3, 5);
      });
    });

    test('move to view bottom line moves to nth line from bottom', () {
      executeTest((editor) {
        editor.viewModel.completelyVisibleViewRange = const Range(1, 1, 5, 1);

        moveTo(editor, 4, 1);
        moveToBottom(editor, 3);

        cursorEqual(editor, 3, 5);
      });
    });

    test('move to view bottom line moves to first line if n is lesser than first visible line number', () {
      executeTest((editor) {
        editor.viewModel.completelyVisibleViewRange = const Range(2, 1, 5, 1);

        moveTo(editor, 4, 1);
        moveToBottom(editor, 5);

        cursorEqual(editor, 2, 2);
      });
    });
  });

  group('Cursor move by blankline test', () {
    const text = [
      '    \tMy First Line\t ',
      '\tMy Second Line',
      '    Third Line🐶',
      '',
      '1',
      '2',
      '3',
      '',
      '         ',
      'a',
      'b',
    ];

    void executeTest(void Function(TestCodeEditor editor) callback) =>
        withTestCodeEditor(text.join('\n'), callback);

    test('move down should move to start of next blank line', () {
      executeTest((editor) {
        moveDownByBlankLine(editor, select: false);
        cursorEqual(editor, 4, 1);
      });
    });

    test('move up should move to start of previous blank line', () {
      executeTest((editor) {
        moveTo(editor, 7, 1);
        moveUpByBlankLine(editor, select: false);
        cursorEqual(editor, 4, 1);
      });
    });

    test('move down should skip over whitespace if already on blank line', () {
      executeTest((editor) {
        moveTo(editor, 8, 1);
        moveDownByBlankLine(editor, select: false);
        cursorEqual(editor, 11, 1);
      });
    });

    test('move up should skip over whitespace if already on blank line', () {
      executeTest((editor) {
        moveTo(editor, 9, 1);
        moveUpByBlankLine(editor, select: false);
        cursorEqual(editor, 4, 1);
      });
    });

    test('move up should go to first column of first line if not empty', () {
      executeTest((editor) {
        moveTo(editor, 2, 1);
        moveUpByBlankLine(editor, select: false);
        cursorEqual(editor, 1, 1);
      });
    });

    test('move down should go to first column of last line if not empty', () {
      executeTest((editor) {
        moveTo(editor, 10, 1);
        moveDownByBlankLine(editor, select: false);
        cursorEqual(editor, 11, 1);
      });
    });

    test('select down should select to start of next blank line', () {
      executeTest((editor) {
        moveDownByBlankLine(editor, select: true);
        cursorEqual(editor, 4, 1, 1, 1);
      });
    });

    test('select up should select to start of previous blank line', () {
      executeTest((editor) {
        moveTo(editor, 7, 1);
        moveUpByBlankLine(editor, select: true);
        cursorEqual(editor, 4, 1, 7, 1);
      });
    });
  });

  // Tests for 'foldedLine' unit: moves by model lines but treats each fold as a single step.
  // This is the semantics required by vim's j/k: move through visible lines, skip hidden ones.

  group('Cursor move command - foldedLine unit', () {
    void executeFoldTest(void Function(TestCodeEditor editor) callback) =>
        withTestCodeEditor('line1\nline2\nline3\nline4\nline5', callback);

    test('move down by foldedLine skips a fold below the cursor', () {
      executeFoldTest((editor) {
        // Line 4 is hidden (folded under line 3 as header)
        editor.viewModel.hiddenAreas = const [Range(4, 1, 4, 1)];
        moveTo(editor, 2, 1);
        // j from line 2 → line 3 (visible fold header)
        moveDownByFoldedLine(editor);
        cursorEqual(editor, 3, 1);
        // j from line 3 (fold header) → line 4 is hidden, lands on line 5
        moveDownByFoldedLine(editor);
        cursorEqual(editor, 5, 1);
      });
    });

    test('move up by foldedLine skips a fold above the cursor', () {
      executeFoldTest((editor) {
        // Line 3 is hidden (folded under line 2 as header)
        editor.viewModel.hiddenAreas = const [Range(3, 1, 3, 1)];
        moveTo(editor, 4, 1);
        // k from line 4: line 3 is hidden, lands on line 2 (fold header)
        moveUpByFoldedLine(editor);
        cursorEqual(editor, 2, 1);
        // k from line 2 → line 1
        moveUpByFoldedLine(editor);
        cursorEqual(editor, 1, 1);
      });
    });

    test('move down by foldedLine with count treats each fold as one step', () {
      executeFoldTest((editor) {
        // Line 3 is hidden
        editor.viewModel.hiddenAreas = const [Range(3, 1, 3, 1)];
        moveTo(editor, 1, 1);
        // 3j from line 1: step1→2, step2→3(hidden)→4, step3→5
        moveDownByFoldedLine(editor, 3);
        cursorEqual(editor, 5, 1);
      });
    });

    test('move down by foldedLine skips a multi-line fold as one step', () {
      executeFoldTest((editor) {
        // Lines 2-4 are hidden (folded under line 1 as header)
        editor.viewModel.hiddenAreas = const [Range(2, 1, 4, 1)];
        moveTo(editor, 1, 1);
        // j from line 1: lines 2-4 are all hidden, lands directly on line 5
        moveDownByFoldedLine(editor);
        cursorEqual(editor, 5, 1);
      });
    });

    test('move down by foldedLine at last line stays at last line', () {
      executeFoldTest((editor) {
        moveTo(editor, 5, 1);
        moveDownByFoldedLine(editor);
        cursorEqual(editor, 5, 1);
      });
    });

    test('move up by foldedLine at first line stays at first line', () {
      executeFoldTest((editor) {
        moveTo(editor, 1, 1);
        moveUpByFoldedLine(editor);
        cursorEqual(editor, 1, 1);
      });
    });

    test('move down by foldedLine with count clamps to last visible line after fold', () {
      executeFoldTest((editor) {
        // Lines 2-4 are hidden. Visible lines are 1 and 5.
        editor.viewModel.hiddenAreas = const [Range(2, 1, 4, 1)];
        moveTo(editor, 1, 1);
        // 2j should land on line 5 and clamp there.
        moveDownByFoldedLine(editor, 2);
        cursorEqual(editor, 5, 1);
      });
    });

    test('move up by foldedLine with count clamps to first visible line before fold', () {
      executeFoldTest((editor) {
        // Lines 2-4 are hidden. Visible lines are 1 and 5.
        editor.viewModel.hiddenAreas = const [Range(2, 1, 4, 1)];
        moveTo(editor, 5, 1);
        // 2k should land on line 1 and clamp there.
        moveUpByFoldedLine(editor, 2);
        cursorEqual(editor, 1, 1);
      });
    });
  });
}

// Move command

/// Runs the command with arguments as they are in the settings.
void _move(TestCodeEditor editor, Map<String, Object?> arguments) => expect(
  CoreNavigationCommands.cursorMove.executeJson(editor, arguments).status,
  CommandStatus.ran,
);

void moveToLineStart(TestCodeEditor editor) =>
    _move(editor, {'to': 'wrappedLineStart'});

void moveToLineFirstNonWhitespaceCharacter(TestCodeEditor editor) =>
    _move(editor, {'to': 'wrappedLineFirstNonWhitespaceCharacter'});

void moveToLineCenter(TestCodeEditor editor) =>
    _move(editor, {'to': 'wrappedLineColumnCenter'});

void moveToLineEnd(TestCodeEditor editor) =>
    _move(editor, {'to': 'wrappedLineEnd'});

void moveToLineLastNonWhitespaceCharacter(TestCodeEditor editor) =>
    _move(editor, {'to': 'wrappedLineLastNonWhitespaceCharacter'});

void moveLeft(TestCodeEditor editor, [int? value, String? by]) =>
    _move(editor, {'to': 'left', 'by': by, 'value': value});

void moveRight(TestCodeEditor editor, [int? value, String? by]) =>
    _move(editor, {'to': 'right', 'by': by, 'value': value});

void moveUp(TestCodeEditor editor, [int noOfLines = 1, bool? select]) => _move(
  editor,
  {'to': 'up', 'by': 'wrappedLine', 'value': noOfLines, 'select': select},
);

void moveUpByBlankLine(TestCodeEditor editor, {bool? select}) => _move(editor, {
  'to': 'prevBlankLine',
  'by': 'wrappedLine',
  'select': select,
});

void moveUpByModelLine(TestCodeEditor editor, [int noOfLines = 1]) =>
    _move(editor, {'to': 'up', 'value': noOfLines});

void moveDown(TestCodeEditor editor, [int noOfLines = 1]) =>
    _move(editor, {'to': 'down', 'by': 'wrappedLine', 'value': noOfLines});

void moveDownByBlankLine(TestCodeEditor editor, {bool? select}) => _move(
  editor,
  {'to': 'nextBlankLine', 'by': 'wrappedLine', 'select': select},
);

void moveDownByModelLine(TestCodeEditor editor, [int noOfLines = 1]) =>
    _move(editor, {'to': 'down', 'value': noOfLines});

void moveDownByFoldedLine(TestCodeEditor editor, [int noOfLines = 1]) =>
    _move(editor, {'to': 'down', 'by': 'foldedLine', 'value': noOfLines});

void moveUpByFoldedLine(TestCodeEditor editor, [int noOfLines = 1]) =>
    _move(editor, {'to': 'up', 'by': 'foldedLine', 'value': noOfLines});

void moveToTop(TestCodeEditor editor, [int noOfLines = 1]) =>
    _move(editor, {'to': 'viewPortTop', 'value': noOfLines});

void moveToCenter(TestCodeEditor editor) =>
    _move(editor, {'to': 'viewPortCenter'});

void moveToBottom(TestCodeEditor editor, [int noOfLines = 1]) =>
    _move(editor, {'to': 'viewPortBottom', 'value': noOfLines});

/// Expects one cursor at a position, whose selection starts there or at another
/// one.
void cursorEqual(
  TestCodeEditor editor,
  int posLineNumber,
  int posColumn, [
  int? selLineNumber,
  int? selColumn,
]) => expect(editor.selections, [
  Selection(
    selLineNumber ?? posLineNumber,
    selColumn ?? posColumn,
    posLineNumber,
    posColumn,
  ),
]);

void moveTo(TestCodeEditor editor, int lineNumber, int column) =>
    CoreNavigationCommands.moveTo.execute(
      editor,
      MoveToArguments(position: Position(lineNumber, column)),
    );

void moveToEndOfLine(TestCodeEditor editor) =>
    CoreNavigationCommands.cursorEnd.execute(editor, false);
