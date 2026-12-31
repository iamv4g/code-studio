import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/contrib/find/browser/replace_all_command.dart';
import 'package:test/test.dart';

import '../../../../test/browser/test_code_editor.dart';
import '../../../../test/browser/test_command.dart';
import '../../../../test/common/test_text_model.dart';

/// Upstream tests it only with the find model.
void main() {
  test('keeps the cursor with its text', () {
    testCommand(
      const ['foo bar', 'foo'],
      const Selection(1, 5, 1, 8),
      (_, selection) => ReplaceAllCommand(selection, const [
        (range: Range(1, 1, 1, 4), text: 'a'),
        (range: Range(2, 1, 2, 4), text: 'b\nc'),
      ]),
      const ['a bar', 'b', 'c'],
      const Selection(1, 3, 1, 6),
    );
  });

  test('makes one edit of those that touch each other', () {
    final model = createTextModel('aaa b\ncc\nd');
    final edits = getEditOperations(
      model,
      ReplaceAllCommand(const Selection(1, 1, 1, 1), const [
        (range: Range(2, 1, 2, 3), text: '6'),
        (range: Range(1, 2, 1, 3), text: '2'),
        (range: Range(1, 1, 1, 2), text: '1'),
        (range: Range(1, 3, 1, 4), text: '3'),
        (range: Range(1, 5, 1, 6), text: '4'),
        (range: Range(1, 6, 2, 1), text: '5'),
        // The same column of another line.
        (range: Range(3, 3, 3, 3), text: '7'),
      ]),
    );
    model.dispose();
    expect(edits, [
      (range: const Range(1, 1, 1, 4), text: '123', forceMoveMarkers: false),
      (range: const Range(1, 5, 2, 3), text: '456', forceMoveMarkers: false),
      (range: const Range(3, 3, 3, 3), text: '7', forceMoveMarkers: false),
    ]);
  });

  test('makes one edit of those that touch each other at the end', () {
    testCommand(
      const ['abc'],
      const Selection(1, 1, 1, 1),
      (_, selection) => ReplaceAllCommand(selection, const [
        (range: Range(1, 2, 1, 3), text: '1'),
        (range: Range(1, 3, 1, 4), text: '2'),
      ]),
      const ['a12'],
      const Selection(1, 1, 1, 1),
    );
  });

  test('puts in white space that stays with the next edit', () {
    withTestCodeEditor('\nfoo', (editor) {
      editor
        ..position = const Position(2, 1)
        ..executeCommands('test', [
          ReplaceAllCommand(editor.selection, const [
            (range: Range(1, 1, 1, 1), text: '  '),
          ]),
        ])
        ..viewModel.type('x');
      expect(editor.value, '  \nxfoo');
    });
  });

  test('does nothing without replacements', () {
    testCommand(
      const ['foo'],
      const Selection(1, 2, 1, 3),
      (_, selection) => ReplaceAllCommand(selection, const []),
      const ['foo'],
      const Selection(1, 2, 1, 3),
    );
  });
}
