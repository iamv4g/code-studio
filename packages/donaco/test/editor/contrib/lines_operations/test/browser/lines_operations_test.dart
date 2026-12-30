// The tests of linesOperations.test.ts for the commands that are ported so far.

import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/browser/core_commands.dart';
import 'package:donaco/src/editor/common/model/text_model.dart';
import 'package:donaco/src/editor/contrib/lines_operations/browser/lines_operations.dart';
import 'package:test/test.dart';

import '../../../../test/browser/test_code_editor.dart';

void main() {
  test('InsertLineBeforeAction', () {
    void testInsertLineBefore(
      int lineNumber,
      int column,
      void Function(TextModel model, TestViewModel viewModel) callback,
    ) {
      const lines = ['First line', 'Second line', 'Third line'];
      withTestCodeEditor(lines.join('\n'), (editor) {
        editor.position = Position(lineNumber, column);

        LinesCommands.insertLineBefore.execute(editor);
        callback(editor.model, editor.viewModel);
      });
    }

    testInsertLineBefore(1, 3, (model, viewModel) {
      expect(viewModel.selections.first, const Selection(1, 1, 1, 1));
      expect(model.getLineContent(1), '');
      expect(model.getLineContent(2), 'First line');
      expect(model.getLineContent(3), 'Second line');
      expect(model.getLineContent(4), 'Third line');
    });

    testInsertLineBefore(2, 3, (model, viewModel) {
      expect(viewModel.selections.first, const Selection(2, 1, 2, 1));
      expect(model.getLineContent(1), 'First line');
      expect(model.getLineContent(2), '');
      expect(model.getLineContent(3), 'Second line');
      expect(model.getLineContent(4), 'Third line');
    });

    testInsertLineBefore(3, 3, (model, viewModel) {
      expect(viewModel.selections.first, const Selection(3, 1, 3, 1));
      expect(model.getLineContent(1), 'First line');
      expect(model.getLineContent(2), 'Second line');
      expect(model.getLineContent(3), '');
      expect(model.getLineContent(4), 'Third line');
    });
  });

  test('InsertLineAfterAction', () {
    void testInsertLineAfter(
      int lineNumber,
      int column,
      void Function(TextModel model, TestViewModel viewModel) callback,
    ) {
      const lines = ['First line', 'Second line', 'Third line'];
      withTestCodeEditor(lines.join('\n'), (editor) {
        editor.position = Position(lineNumber, column);

        LinesCommands.insertLineAfter.execute(editor);
        callback(editor.model, editor.viewModel);
      });
    }

    testInsertLineAfter(1, 3, (model, viewModel) {
      expect(viewModel.selections.first, const Selection(2, 1, 2, 1));
      expect(model.getLineContent(1), 'First line');
      expect(model.getLineContent(2), '');
      expect(model.getLineContent(3), 'Second line');
      expect(model.getLineContent(4), 'Third line');
    });

    testInsertLineAfter(2, 3, (model, viewModel) {
      expect(viewModel.selections.first, const Selection(3, 1, 3, 1));
      expect(model.getLineContent(1), 'First line');
      expect(model.getLineContent(2), 'Second line');
      expect(model.getLineContent(3), '');
      expect(model.getLineContent(4), 'Third line');
    });

    testInsertLineAfter(3, 3, (model, viewModel) {
      expect(viewModel.selections.first, const Selection(4, 1, 4, 1));
      expect(model.getLineContent(1), 'First line');
      expect(model.getLineContent(2), 'Second line');
      expect(model.getLineContent(3), 'Third line');
      expect(model.getLineContent(4), '');
    });
  });

  test('Bug 18276:[editor] Indentation broken when selection is empty', () {
    withTestCodeEditor('function baz() {', (editor) {
      editor.model.updateOptions(insertSpaces: false);
      final model = editor.model;
      editor.position = const Position(1, 2);

      LinesCommands.indentLines.execute(editor);
      expect(model.getLineContent(1), '\tfunction baz() {');
      expect(editor.selection, const Selection(1, 3, 1, 3));

      CoreEditingCommands.tab.execute(editor);
      expect(model.getLineContent(1), '\tf\tunction baz() {');
    });
  });

  test('issue #80736: Indenting while the cursor is at the start of a line of text causes the added spaces or tab to be selected', () {
    withTestCodeEditor('Some text', (editor) {
      editor.model.updateOptions(insertSpaces: false);
      final model = editor.model;
      editor.position = const Position(1, 1);

      LinesCommands.indentLines.execute(editor);
      expect(model.getLineContent(1), '\tSome text');
      expect(editor.selection, const Selection(1, 2, 1, 2));
    });
  });

  test('Indenting on empty line should move cursor', () {
    withTestCodeEditor('', options: EditorOptions(useTabStops: false), (
      editor,
    ) {
      final model = editor.model;
      editor.position = const Position(1, 1);

      LinesCommands.indentLines.execute(editor);
      expect(model.getLineContent(1), '    ');
      expect(editor.selection, const Selection(1, 5, 1, 5));
    });
  });
}
