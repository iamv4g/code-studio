// Upstream: src/vs/editor/contrib/cursorUndo/test/browser/cursorUndo.test.ts
import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/browser/core_commands.dart';
import 'package:test/test.dart';

import '../../../../../base/test/common/utils.dart';
import '../../../../test/browser/test_code_editor.dart';
import '../../../../test/browser/whole_editor.dart';

void main() {
  ensureNoErrorsAreReportedInTestSuite();

  const undo = CursorUndoCommands.cursorUndo;
  const redo = CursorUndoCommands.cursorRedo;

  Selection at(int column) => .new(1, column, 1, column);

  // upstream's name of the suite
  group('FindController', () {
    test('issue #82535: Edge case with cursorUndo', () {
      final editor = createWholeEditor('');
      // type hello
      editor.viewModel.type('hello', 'test');
      // press left
      CoreNavigationCommands.cursorLeft.executeJson(editor);
      // press Delete
      CoreEditingCommands.deleteRight.executeJson(editor);
      expect(editor.text.getValue(), 'hell');
      expect(editor.selections, [at(5)]);
      // press left
      CoreNavigationCommands.cursorLeft.executeJson(editor);
      expect(editor.selections, [at(4)]);
      // press Ctrl+U
      undo.execute(editor, null);
      expect(editor.selections, [at(5)]);
    });

    test('issue #82535: Edge case with cursorUndo (reverse)', () {
      final editor = createWholeEditor('');
      // type hello
      editor.viewModel
        ..type('hell', 'test')
        ..type('o', 'test');
      expect(editor.text.getValue(), 'hello');
      expect(editor.selections, [at(6)]);
      // press Ctrl+U
      undo.execute(editor, null);
      expect(editor.selections, [at(6)]);
    });
  });

  test('goes back and forth with all cursors and their selections', () {
    final editor = createWholeEditor('abcdef');
    final places = [
      [at(1)],
      [const Selection(1, 2, 1, 4), at(6)],
      [const Selection(1, 4, 1, 2), at(6)],
      [at(3)],
    ];
    for (final selections in places.skip(1)) {
      editor.selections = selections;
    }
    for (final selections in places.reversed.skip(1)) {
      undo.execute(editor, null);
      expect(editor.selections, selections);
    }
    undo.execute(editor, null);
    expect(editor.selections, places.first);
    for (final selections in places.skip(1)) {
      redo.execute(editor, null);
      expect(editor.selections, selections);
    }
    redo.execute(editor, null);
    expect(editor.selections, places.last);

    undo.execute(editor, null);
    editor.selections = [at(5)];
    redo.execute(editor, null);
    expect(editor.selections, [at(5)], reason: 'it went another way');
    undo.execute(editor, null);
    expect(editor.selections, places[2]);
  });

  test('shows the part of the text that was in view', () {
    final editor = createWholeEditor('aaaa\n' * 100);
    editor.viewModel.viewLayout.maxLineWidth = 3000;
    editor.scrollTo(top: 100, left: 700);
    editor
      ..position = const Position(50, 1)
      ..scrollTo(top: 900, left: 0);
    undo.execute(editor, null);
    expect((editor.scrollTop, editor.scrollLeft), (100, 700));
    expect(editor.position, const Position(1, 1));
    redo.execute(editor, null);
    expect((editor.scrollTop, editor.scrollLeft), (900, 0));
    expect(editor.position, const Position(50, 1));
  });

  test('does not keep a place twice', () {
    final editor = createWholeEditor('abcdef')
      ..selections = [at(2)]
      ..selections = [at(3)];
    // Who hears that the cursor is back at 2 moves it to 1, where it was before.
    late final IDisposable listener;
    listener = editor.onDidChangeCursor.listen((_) {
      listener.dispose();
      editor.selections = [at(1)];
    });
    undo.execute(editor, null);
    expect(editor.selections, [at(1)]);
    editor.selections = [at(5)];
    undo.execute(editor, null);
    undo.execute(editor, null);
    expect(editor.selections, [at(1)]);
    redo.execute(editor, null);
    expect(editor.selections, [at(5)]);
  });

  test('keeps the last 50 places', () {
    final editor = createWholeEditor('x' * 60);
    for (var column = 2; column <= 60; column++) {
      editor.selections = [at(column)];
    }
    for (var column = 59; column >= 10; column--) {
      undo.execute(editor, null);
      expect(editor.selections, [at(column)]);
    }
    undo.execute(editor, null);
    expect(editor.selections, [at(10)]);
  });

  test(
    'forgets them when the text changes, or the editor gets another one',
    () {
      final services = createTestServices();
      final editor = createWholeEditor('abc', services: services);
      final other = services.createText('abc');
      addTearDown(other.dispose);
      void move() {
        editor.selections = [at(2)];
        editor.selections = [at(3)];
        undo.execute(editor, null);
        expect(editor.selections, [at(2)]);
      }

      for (final change in [
        () => editor.text.applyEdits([
          const SingleEditOperation(range: Range(1, 4, 1, 4), text: 'd'),
        ]),
        () => editor.setText(other),
      ]) {
        move();
        change();
        final now = editor.selections;
        undo.execute(editor, null);
        expect(editor.selections, now);
        redo.execute(editor, null);
        expect(editor.selections, now);
      }
    },
  );

  test('each editor of a text has its own', () {
    final services = createTestServices();
    final one = createWholeEditor('abc', services: services);
    final other = CodeEditor(services, text: one.text);
    addTearDown(other.dispose);
    one.selections = [at(2)];
    other.selections = [at(3)];
    undo.execute(one, null);
    expect(one.selections, [at(1)]);
    expect(other.selections, [at(3)]);
  });

  test('has its commands and one key, unless an application left it out', () {
    final editor = createWholeEditor('');
    final without = createWholeEditor(
      '',
      services: createTestServices(contributions: const []),
    );
    expect(
      [for (final command in CursorUndoCommands.all) command.id],
      ['cursorUndo', 'cursorRedo'],
    );
    for (final command in CursorUndoCommands.all) {
      expect(command.canRun(editor), true, reason: 'also with nothing to do');
      expect(command.canRun(without), false);
      command.execute(without, null);
    }
    withTestCodeEditor('', (editor) => expect(undo.canRun(editor), false));
    final KeyBinding(:command, :keys, :mac, :linux, :weight) =
        CursorUndoCommands.keyBindings.single;
    expect(command, undo);
    expect(keys, const [KeyPress(.keyU, ctrlCmd: true)]);
    expect((mac, linux, weight), (null, null, KeyBindingWeight.editorContrib));
    expect(
      EditorServices.defaultKeyBindings,
      contains(CursorUndoCommands.keyBindings.single),
    );
  });
}
