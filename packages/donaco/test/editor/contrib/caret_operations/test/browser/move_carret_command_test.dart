// Upstream: src/vs/editor/contrib/caretOperations/test/browser/moveCarretCommand.test.ts
import 'package:donaco/donaco.dart';
import 'package:test/test.dart';

import '../../../../test/browser/test_code_editor.dart';

void _testMove(
  EditorCommand<void> command,
  String text,
  Selection selection,
  String expected,
  Selection expectedSelection,
) => withTestCodeEditor(text, (editor) {
  editor.selection = selection;
  command.execute(editor, null);
  expect(editor.value, expected);
  expect(editor.selection, expectedSelection);
});

void main() {
  test('move selection to left', () {
    _testMove(
      CaretCommands.moveSelectedTextLeft,
      '012345',
      const Selection(1, 3, 1, 5),
      '023145',
      const Selection(1, 2, 1, 4),
    );
  });

  test('move selection to right', () {
    _testMove(
      CaretCommands.moveSelectedTextRight,
      '012345',
      const Selection(1, 3, 1, 5),
      '014235',
      const Selection(1, 4, 1, 6),
    );
  });

  test('move selection to left - from first column - no change', () {
    _testMove(
      CaretCommands.moveSelectedTextLeft,
      '012345',
      const Selection(1, 1, 1, 1),
      '012345',
      const Selection(1, 1, 1, 1),
    );
  });

  test('move selection to right - from last column - no change', () {
    _testMove(
      CaretCommands.moveSelectedTextRight,
      '012345',
      const Selection(1, 5, 1, 7),
      '012345',
      const Selection(1, 5, 1, 7),
    );
  });
}
