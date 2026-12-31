// The tests of upstream's multicursor.test.ts whose code is there. The others come with the
// session of the next match and with SelectionHighlighter.
import 'package:donaco/donaco.dart';
import 'package:test/test.dart';

import '../../../../../base/test/common/utils.dart';
import '../../../../test/browser/whole_editor.dart';

void main() {
  ensureNoErrorsAreReportedInTestSuite();

  group('Multicursor', () {
    test('issue #26393: Multiple cursors + Word wrap', () {
      final editor = createWholeEditor(
        ['a' * 20, 'a' * 20].join('\n'),
        options: EditorOptions(wordWrap: .wordWrapColumn, wordWrapColumn: 10),
      );
      List<int> viewLines() => [
        for (final state in editor.viewModel.cursorStates)
          state.viewState.position.lineNumber,
      ];
      AddCursorCommands.insertCursorBelow.executeJson(editor);
      expect(viewLines(), [1, 3]);

      editor.position = const Position(4, 1);
      AddCursorCommands.insertCursorAbove.executeJson(editor);
      expect(viewLines(), [4, 2]);
    });

    test('issue #2205: Multi-cursor pastes in reverse order', () {
      final editor = createWholeEditor('abc\ndef')
        ..selection = const Selection(2, 1, 2, 1);
      AddCursorCommands.insertCursorAbove.executeJson(editor);
      expect(editor.selections, hasLength(2));

      editor.paste('1\n2', pasteOnNewLine: false, multicursorText: ['1', '2']);
      expect(editor.text.getLineContent(1), '1abc');
      expect(editor.text.getLineContent(2), '2def');
    });

    test('issue #1336: Insert cursor below on last line adds a cursor to the '
        'end of the current line', () {
      final editor = createWholeEditor('abc');
      AddCursorCommands.insertCursorBelow.executeJson(editor);
      expect(editor.selections, hasLength(1));
    });
  });
}
