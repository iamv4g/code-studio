import 'package:donaco/donaco.dart';
import 'package:test/test.dart';

import '../../../../test/browser/test_code_editor.dart';

void main() {
  const command = LineSelectionCommands.expandLineSelection;

  test('selects the lines of each cursor and shows them', () {
    withTestCodeEditor('a\nb\nc\nd', options: EditorOptions(readOnly: true), (
      editor,
    ) {
      editor.selections = const [Selection(4, 1, 4, 1), Selection(1, 2, 2, 1)];
      command.execute(editor, null, 'test');
      expect(editor.selections, const [
        Selection(4, 1, 4, 2),
        Selection(1, 1, 3, 1),
      ]);
      expect(editor.viewModel.lastChange, (
        'test',
        CursorChangeReason.explicit,
      ));
      expect(editor.viewModel.revealed, [
        ('all', 'test', horizontally: true, minimally: false),
      ]);
    });
  });

  test('ends a step to undo', () {
    withTestCodeEditor('', (editor) {
      for (final text in ['x', 'y']) {
        editor.model.pushEditOperations(null, [
          SingleEditOperation(range: const Range(1, 1, 1, 1), text: text),
        ], null);
        command.execute(editor);
      }
      editor.model.undo();
      expect(editor.value, 'x');
    });
  });

  test('an editor has it, and its key', () {
    expect(LineSelectionCommands.all, [command]);
    expect(command.id, 'expandLineSelection');
    expect(
      EditorServices.defaultKeyBindings,
      containsAll(LineSelectionCommands.keyBindings),
    );
    final KeyBinding(:keys, :mac, :linux, :weight) =
        LineSelectionCommands.keyBindings.single;
    expect((mac, linux, weight), (null, null, KeyBindingWeight.editorCore));
    expect(keys, const [KeyPress(.keyL, ctrlCmd: true)]);
  });
}
