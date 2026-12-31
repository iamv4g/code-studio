import 'package:donaco/donaco.dart';
import 'package:test/test.dart';

import '../../../../test/browser/test_code_editor.dart';

void main() {
  const command = FinalNewLineCommands.insertFinalNewLine;

  test('ends the last line, and the cursors stay', () {
    const cursors = [
      Selection(2, 2, 2, 2),
      Selection(1, 1, 1, 1),
      Selection(2, 1, 1, 2),
    ];
    for (final (text, expected) in [
      ('a\nb', 'a\nb\n'),
      ('a\r\nb', 'a\r\nb\r\n'),
    ]) {
      withTestCodeEditor(
        text,
        options: EditorOptions(multiCursorMergeOverlapping: false),
        (editor) {
          editor.selections = cursors;
          command.execute(editor);
          expect(editor.value, expected);
          expect(editor.selections, cursors);
          expect(editor.executed, [command.id]);
        },
      );
    }
  });

  // VS Code adds another line, see port/notes/cursor.md.
  test('does nothing when there is nothing in the last line', () {
    for (final text in ['', 'a\n', 'a\n \t', ' ']) {
      withTestCodeEditor(text, (editor) {
        command.execute(editor);
        expect(editor.value, text);
        expect(editor.executed, isEmpty);
      });
    }
  });

  test('is a step of its own to undo', () {
    void write(TestCodeEditor editor) => editor.model.pushEditOperations(null, [
      const SingleEditOperation(range: Range(1, 1, 1, 1), text: 'x'),
    ], null);
    withTestCodeEditor('a', (editor) {
      write(editor);
      command.execute(editor);
      write(editor);
      for (final value in ['xa\n', 'xa', 'a']) {
        editor.model.undo();
        expect(editor.value, value);
      }
    });
  });

  test('is off in a read-only editor', () {
    withTestCodeEditor('a', options: EditorOptions(readOnly: true), (editor) {
      expect(command.canRun(editor), isFalse);
    });
  });

  test('its name', () {
    expect(FinalNewLineCommands.all, [command]);
    expect(command.id, 'editor.action.insertFinalNewLine');
  });
}
