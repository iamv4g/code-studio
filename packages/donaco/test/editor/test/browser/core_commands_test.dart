import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/browser/core_commands.dart';
import 'package:donaco/src/editor/browser/editor_extensions.dart';
import 'package:donaco/src/editor/browser/key_binding.dart';
import 'package:donaco/src/editor/common/config/editor_options.dart';
import 'package:donaco/src/editor/common/cursor/cursor_move_commands.dart';
import 'package:donaco/src/editor/common/cursor_events.dart';
import 'package:test/test.dart';

import 'test_code_editor.dart';

/// The keys on every system: the key, the command and its weight if it is not 0.
/// This is what the registry of upstream has after loading `coreCommands.ts`.
const _kKeysOfAll = {
  'escape: cancelSelection',
  'shift+escape: cancelSelection',
  'shift+downArrow: cursorColumnSelectDown 1',
  'shift+leftArrow: cursorColumnSelectLeft 1',
  'shift+pageDown: cursorColumnSelectPageDown 1',
  'shift+pageUp: cursorColumnSelectPageUp 1',
  'shift+rightArrow: cursorColumnSelectRight 1',
  'shift+upArrow: cursorColumnSelectUp 1',
  'downArrow: cursorDown',
  'shift+downArrow: cursorDownSelect',
  'end: cursorEnd',
  'shift+end: cursorEndSelect',
  'home: cursorHome',
  'shift+home: cursorHomeSelect',
  'leftArrow: cursorLeft',
  'shift+leftArrow: cursorLeftSelect',
  'pageDown: cursorPageDown',
  'shift+pageDown: cursorPageDownSelect',
  'pageUp: cursorPageUp',
  'shift+pageUp: cursorPageUpSelect',
  'rightArrow: cursorRight',
  'shift+rightArrow: cursorRightSelect',
  'upArrow: cursorUp',
  'shift+upArrow: cursorUpSelect',
  'ctrlCmd+keyA: editor.action.selectAll',
  'escape: removeSecondaryCursors 1',
  'shift+escape: removeSecondaryCursors 1',
};

/// The keys that are not the same on every system.
const _kKeysOf = <OperatingSystem, Set<String>>{
  .windows: {
    'ctrlCmd+end: cursorBottom',
    'ctrlCmd+shift+end: cursorBottomSelect',
    'ctrlCmd+shift+alt+downArrow: cursorColumnSelectDown',
    'ctrlCmd+shift+alt+leftArrow: cursorColumnSelectLeft',
    'ctrlCmd+shift+alt+pageDown: cursorColumnSelectPageDown',
    'ctrlCmd+shift+alt+pageUp: cursorColumnSelectPageUp',
    'ctrlCmd+shift+alt+rightArrow: cursorColumnSelectRight',
    'ctrlCmd+shift+alt+upArrow: cursorColumnSelectUp',
    'ctrlCmd+shift+downArrow: cursorDownSelect',
    'ctrlCmd+home: cursorTop',
    'ctrlCmd+shift+home: cursorTopSelect',
    'ctrlCmd+shift+upArrow: cursorUpSelect',
  },
  .macintosh: {
    'ctrlCmd+downArrow: cursorBottom',
    'ctrlCmd+shift+downArrow: cursorBottomSelect',
    'ctrlCmd+shift+alt+downArrow: cursorColumnSelectDown',
    'ctrlCmd+shift+alt+leftArrow: cursorColumnSelectLeft',
    'ctrlCmd+shift+alt+pageDown: cursorColumnSelectPageDown',
    'ctrlCmd+shift+alt+pageUp: cursorColumnSelectPageUp',
    'ctrlCmd+shift+alt+rightArrow: cursorColumnSelectRight',
    'ctrlCmd+shift+alt+upArrow: cursorColumnSelectUp',
    'winCtrl+keyN: cursorDown',
    'ctrlCmd+rightArrow: cursorEnd',
    'ctrlCmd+shift+rightArrow: cursorEndSelect',
    'ctrlCmd+leftArrow: cursorHome',
    'ctrlCmd+shift+leftArrow: cursorHomeSelect',
    'winCtrl+keyB: cursorLeft',
    'winCtrl+keyE: cursorLineEnd',
    'winCtrl+shift+keyE: cursorLineEndSelect',
    'winCtrl+keyA: cursorLineStart',
    'winCtrl+shift+keyA: cursorLineStartSelect',
    'winCtrl+keyF: cursorRight',
    'ctrlCmd+upArrow: cursorTop',
    'ctrlCmd+shift+upArrow: cursorTopSelect',
    'winCtrl+keyP: cursorUp',
  },
  .linux: {
    'ctrlCmd+end: cursorBottom',
    'ctrlCmd+shift+end: cursorBottomSelect',
    'ctrlCmd+home: cursorTop',
    'ctrlCmd+shift+home: cursorTopSelect',
  },
};

/// The arguments of the commands that need some.
const _kArguments = <String, Object?>{
  'columnSelect': {
    'position': {'lineNumber': 1, 'column': 5},
    'viewPosition': {'lineNumber': 1, 'column': 5},
    'mouseColumn': 5,
  },
  'cursorMove': {'to': 'right', 'value': 2},
  'setSelection': {
    'selection': {
      'selectionStartLineNumber': 1,
      'selectionStartColumn': 2,
      'positionLineNumber': 3,
      'positionColumn': 1,
    },
  },
};

const _kPosition = {
  'position': {'lineNumber': 1, 'column': 5},
};

const _kText = 'ab cd ef\n  gh ij\nkl';

/// The primary cursor has a selection, the other one was added last.
const _kBefore = [Selection(2, 4, 2, 6), Selection(3, 2, 3, 2)];

String _describe(List<Selection> selections) => [
  for (final selection in selections)
    selection.isEmpty
        ? '${selection.selectionStart}'
        : '${selection.selectionStart}${selection.position}',
].join(' ');

/// The selections after each command, as their start and the cursor.
const _kAfter = {
  '_moveTo': '(1,5)',
  '_moveToSelect': '(2,4)(1,5)',
  'columnSelect': '(1,5)',
  'cursorColumnSelectLeft': '(2,4)(2,5)',
  'cursorColumnSelectRight': '(2,4)(2,7)',
  'cursorColumnSelectUp': '(2,4)(2,6) (1,4)(1,6)',
  'cursorColumnSelectPageUp': '(2,4)(2,6) (1,4)(1,6)',
  'cursorColumnSelectDown': '(2,4)(2,6)',
  'cursorColumnSelectPageDown': '(2,4)(2,6)',
  'cursorMove': '(2,6) (3,3)',
  'cursorLeft': '(2,4) (3,1)',
  'cursorLeftSelect': '(2,4)(2,5) (3,2)(3,1)',
  'cursorRight': '(2,6) (3,3)',
  'cursorRightSelect': '(2,4)(2,7) (3,2)(3,3)',
  'cursorUp': '(1,4) (2,2)',
  'cursorUpSelect': '(3,2)(1,6)',
  'cursorPageUp': '(1,1)',
  'cursorPageUpSelect': '(3,2)(1,1)',
  'cursorDown': '(3,3)',
  'cursorDownSelect': '(2,4)(3,3)',
  'cursorPageDown': '(3,3)',
  'cursorPageDownSelect': '(2,4)(3,3)',
  'createCursor': '(2,4)(2,6) (3,2) (1,5)',
  '_lastCursorMoveToSelect': '(3,2)(1,5)',
  'cursorHome': '(2,3) (3,1)',
  'cursorHomeSelect': '(2,4)(2,3) (3,2)(3,1)',
  'cursorLineStart': '(2,1) (3,1)',
  'cursorLineStartSelect': '(2,4)(2,1) (3,2)(3,1)',
  'cursorEnd': '(2,8) (3,3)',
  'cursorEndSelect': '(2,4)(2,8) (3,2)(3,3)',
  'cursorLineEnd': '(2,8) (3,3)',
  'cursorLineEndSelect': '(2,4)(2,8) (3,2)(3,3)',
  'cursorTop': '(1,1)',
  'cursorTopSelect': '(3,2)(1,1)',
  'cursorBottom': '(3,3)',
  'cursorBottomSelect': '(2,4)(3,3)',
  '_wordSelect': '(1,4)(1,6)',
  '_wordSelectDrag': '(2,4)(1,4)',
  'lastCursorWordSelect': '(2,4)(2,6) (1,4)(1,6)',
  '_lineSelect': '(1,1)(2,1)',
  '_lineSelectDrag': '(2,4)(1,1)',
  'lastCursorLineSelect': '(2,4)(2,6) (1,1)(2,1)',
  'lastCursorLineSelectDrag': '(3,2)(1,1)',
  'cancelSelection': '(2,6)',
  'removeSecondaryCursors': '(2,4)(2,6)',
  'editor.action.selectAll': '(1,1)(3,3)',
  'setSelection': '(1,2)(3,1)',
};

/// Runs [callback] with an editor that has the text and the cursors above.
void _withEditor(
  void Function(TestCodeEditor editor) callback, {
  EditorOptions? options,
}) => withTestCodeEditor(_kText, options: options, (editor) {
  editor
    ..selections = _kBefore
    ..viewModel.revealed.clear();
  callback(editor);
});

Object? _argumentsOf(EditorCommand<Object?> command) =>
    _kArguments[command.id] ?? _kPosition;

String _describeKey(KeyPress press) => [
  if (press.ctrlCmd) 'ctrlCmd',
  if (press.winCtrl) 'winCtrl',
  if (press.shift) 'shift',
  if (press.alt) 'alt',
  press.key.name,
].join('+');

void main() {
  test('every command', () {
    expect([
      for (final command in CoreNavigationCommands.all) command.id,
    ], unorderedEquals(_kAfter.keys));
    for (final command in CoreNavigationCommands.all) {
      _withEditor((editor) {
        final result = command.executeJson(editor, _argumentsOf(command));
        expect(result, (status: CommandStatus.ran, completion: null));
        expect(
          _describe(editor.selections),
          _kAfter[command.id],
          reason: command.id,
        );
      });
    }
  });

  test('every command says who asked for it, and most of them scroll', () {
    for (final command in CoreNavigationCommands.all) {
      _withEditor((editor) {
        command.executeJson(editor, _argumentsOf(command), 'mouse');
        final id = command.id;
        final source = id == 'editor.action.selectAll' ? 'keyboard' : 'mouse';
        expect(editor.viewModel.lastChange, (
          source,
          CursorChangeReason.explicit,
        ), reason: id);
        expect(editor.viewModel.revealed, [
          if (id.startsWith('cursorColumnSelect') || id == 'columnSelect')
            (id.endsWith('Up') ? 'top' : 'bottom', source)
          else if (!id.contains('ast') &&
              id != 'createCursor' &&
              id != 'setSelection' &&
              id != 'editor.action.selectAll')
            (
              'all',
              source,
              horizontally: !id.startsWith('_line'),
              minimally: id.startsWith('_'),
            ),
        ], reason: id);
      });
    }
  });

  test('a click does not scroll if it says so, or if nothing changes', () {
    const position = Position(1, 5);
    for (final (command, scrollsAgain) in [
      (CoreNavigationCommands.moveTo, false),
      (CoreNavigationCommands.wordSelect, true),
      (CoreNavigationCommands.lineSelect, true),
    ]) {
      _withEditor((editor) {
        final revealed = editor.viewModel.revealed;
        command.execute(
          editor,
          const MoveToArguments(position: position, reveals: false),
        );
        expect(revealed, isEmpty);
        command.execute(editor, const MoveToArguments(position: position));
        expect(revealed, hasLength(scrollsAgain ? 1 : 0), reason: command.id);
      });
    }
  });

  test('every key', () {
    final previous = operatingSystem;
    addTearDown(() => operatingSystem = previous);
    for (final system in OperatingSystem.values) {
      expect([
        for (final binding in CoreNavigationCommands.keyBindings)
          for (final key in binding.keysOn(system))
            [
              '${_describeKey(key)}:',
              binding.command.id,
              if (binding.weight != 0) '${binding.weight}',
            ].join(' '),
      ], unorderedEquals({..._kKeysOfAll, ..._kKeysOf[system]!}));
    }
  });

  test('the option columnSelection changes what Shift does', () {
    for (final selectsColumns in [false, true]) {
      _withEditor(options: EditorOptions(columnSelection: selectsColumns), (
        editor,
      ) {
        for (final (key, id, columnId) in const [
          (KeyCode.leftArrow, 'cursorLeftSelect', 'cursorColumnSelectLeft'),
          (KeyCode.rightArrow, 'cursorRightSelect', 'cursorColumnSelectRight'),
          (KeyCode.upArrow, 'cursorUpSelect', 'cursorColumnSelectUp'),
          (KeyCode.downArrow, 'cursorDownSelect', 'cursorColumnSelectDown'),
          (KeyCode.pageUp, 'cursorPageUpSelect', 'cursorColumnSelectPageUp'),
          (
            KeyCode.pageDown,
            'cursorPageDownSelect',
            'cursorColumnSelectPageDown',
          ),
        ]) {
          expect(
            findKeyBinding(
              CoreNavigationCommands.keyBindings,
              KeyPress(key, shift: true),
              editor,
            )?.command.id,
            selectsColumns ? columnId : id,
          );
        }
      });
    }
  });

  test('Escape removes the other cursors first, then the selection', () {
    _withEditor((editor) {
      EditorCommand<Object?>? press() {
        final command = findKeyBinding(
          CoreNavigationCommands.keyBindings,
          const KeyPress(.escape),
          editor,
        )?.command;
        command?.executeJson(editor);
        return command;
      }

      expect(press(), CoreNavigationCommands.removeSecondaryCursors);
      expect(editor.selections, [_kBefore.first]);
      expect(editor.announced, ['Removed secondary cursors']);
      expect(press(), CoreNavigationCommands.cancelSelection);
      expect(editor.selections, const [Selection(2, 6, 2, 6)]);
      // Now the key is free for others.
      expect(press(), null);
      expect(
        CoreNavigationCommands.cancelSelection.execute(editor).status,
        CommandStatus.disabled,
      );
      expect(editor.announced, hasLength(1));
    });
  });

  group('cursorMove', () {
    test('refuses what it does not understand', () {
      for (final json in <Object?>[
        null,
        'left',
        <String, Object?>{},
        {'to': null},
        {'to': 'nowhere'},
        {'to': 1},
        {'to': 'left', 'by': 1},
        {'to': 'left', 'value': '1'},
        {'to': 'left', 'value': double.infinity},
        {'to': 'left', 'select': 1},
        {'to': 'left', 'noHistory': 1},
      ]) {
        expect(
          CoreNavigationCommands.cursorMove.parseArguments(json),
          null,
          reason: '$json',
        );
      }
    });

    test('knows every direction and unit by the name of the settings', () {
      CursorMoveArguments? parse(Map<String, Object?> json) =>
          CoreNavigationCommands.cursorMove.parseArguments(json)?.arguments;
      expect(
        [for (final direction in CursorMoveDirection.values) direction.name],
        [
          ...['left', 'right', 'up', 'down', 'prevBlankLine', 'nextBlankLine'],
          ...['wrappedLineStart', 'wrappedLineFirstNonWhitespaceCharacter'],
          ...['wrappedLineColumnCenter', 'wrappedLineEnd'],
          ...['wrappedLineLastNonWhitespaceCharacter', 'viewPortTop'],
          ...['viewPortCenter', 'viewPortBottom', 'viewPortIfOutside'],
        ],
      );
      expect(
        [for (final unit in CursorMoveUnit.values) unit.name],
        ['line', 'wrappedLine', 'character', 'halfLine', 'foldedLine'],
      );
      for (final direction in CursorMoveDirection.values) {
        expect(parse({'to': direction.name})?.to, direction);
      }
      for (final unit in CursorMoveUnit.values) {
        expect(parse({'to': 'up', 'by': unit.name})?.by, unit);
      }
      // As upstream, it moves by the usual unit then.
      expect(parse({'to': 'up', 'by': 'something'})?.by, null);
      expect(parse({'to': 'up', 'value': 0})?.value, 1);
      expect(parse({'to': 'up', 'value': 3})?.value, 3);
    });

    test('leaves the history of the navigation alone if asked to', () {
      for (final noHistory in [false, true]) {
        _withEditor((editor) {
          CoreNavigationCommands.cursorMove.executeJson(editor, {
            'to': 'left',
            'noHistory': noHistory,
          });
          expect(
            editor.viewModel.lastChange?.$1,
            noHistory ? 'api' : 'keyboard',
          );
        });
      }
      _withEditor((editor) {
        CoreNavigationCommands.cursorMove.execute(
          editor,
          const CursorMoveArguments(to: .left),
        );
        expect(editor.viewModel.lastChange?.$1, 'keyboard');
      });
    });

    test('goes to the left in text from right to left with left', () {
      _withEditor((editor) {
        editor.viewModel.rtlLines = {3};
        CoreNavigationCommands.cursorLeft.execute(editor);
        expect(_describe(editor.selections), '(2,4) (3,3)');
        CoreNavigationCommands.cursorRight.execute(editor);
        expect(_describe(editor.selections), '(2,5) (3,2)');
      });
    });

    test('stays in the text for lines that are not there', () {
      for (final (to, value, line) in [
        ('viewPortTop', -5, 1),
        ('viewPortBottom', -5, 3),
      ]) {
        _withEditor((editor) {
          editor.viewModel.completelyVisibleViewRange = const Range(1, 1, 3, 3);
          final result = CoreNavigationCommands.cursorMove.executeJson(editor, {
            'to': to,
            'value': value,
          });
          expect(result.status, CommandStatus.ran);
          expect(_describe(editor.selections), '($line,1)');
        });
      }
    });

    test('moves only the cursors that cannot be seen', () {
      _withEditor((editor) {
        editor.viewModel.completelyVisibleViewRange = const Range(1, 1, 3, 3);
        CoreNavigationCommands.cursorMove.executeJson(editor, {
          'to': 'viewPortIfOutside',
        });
        // The last line of the range does not count, as upstream.
        expect(_describe(editor.selections), '(2,4)(2,6) (2,2)');
        editor.viewModel.completelyVisibleViewRange = const Range(3, 1, 3, 3);
        CoreNavigationCommands.cursorMove.executeJson(editor, {
          'to': 'viewPortIfOutside',
        });
        expect(_describe(editor.selections), '(3,3) (3,2)');
      });
    });
  });

  test('cursorEnd can stay at the end of longer lines', () {
    for (final (json, expected) in <(Object?, String)>[
      (null, '(1,8)'),
      ({'sticky': false}, '(1,8)'),
      ({'sticky': true}, '(1,9)'),
    ]) {
      withTestCodeEditor(_kText, (editor) {
        editor.position = const Position(2, 3);
        CoreNavigationCommands.cursorEnd.executeJson(editor, json);
        CoreNavigationCommands.cursorUp.execute(editor);
        expect(_describe(editor.selections), expected, reason: '$json');
      });
    }
  });

  test('a page has as many lines as the arguments say', () {
    for (final (json, line) in <(Object?, int)>[
      (null, 4),
      ({'pageSize': 0}, 4),
      ({'pageSize': 2}, 3),
    ]) {
      withTestCodeEditor('\n' * 9, (editor) {
        CoreNavigationCommands.cursorPageDown.executeJson(editor, json);
        expect(editor.position, Position(line, 1), reason: '$json');
      });
    }
  });

  test('commands of the mouse refuse arguments without a place', () {
    for (final command in const <EditorCommand<Object?>>[
      CoreNavigationCommands.moveTo,
      CoreNavigationCommands.createCursor,
      CoreNavigationCommands.lastCursorMoveToSelect,
      CoreNavigationCommands.columnSelect,
      CoreNavigationCommands.setSelection,
    ]) {
      for (final json in <Object?>[
        null,
        {'position': 1},
        {'selection': <String, Object?>{}},
      ]) {
        expect(
          command.parseArguments(json),
          null,
          reason: '${command.id} $json',
        );
      }
    }
  });

  test('a position without a number has 1 there, as in the model', () {
    for (final (json, position) in <(Object?, Position)>[
      ({'lineNumber': 2}, const Position(2, 1)),
      ({'column': 3}, const Position(1, 3)),
      ({'lineNumber': 2, 'column': double.nan}, const Position(2, 1)),
      ({'lineNumber': '2', 'column': 3.7}, const Position(1, 3)),
      (<String, Object?>{}, const Position(1, 1)),
    ]) {
      expect(
        CoreNavigationCommands.moveTo
            .parseArguments({'position': json})
            ?.arguments
            .position,
        position,
        reason: '$json',
      );
    }
  });

  test('createCursor takes away the cursor that is there', () {
    _withEditor((editor) {
      void click(int line, int column, {bool wholeLine = false}) =>
          CoreNavigationCommands.createCursor.execute(
            editor,
            CreateCursorArguments(
              position: Position(line, column),
              wholeLine: wholeLine,
            ),
          );
      click(2, 5);
      expect(_describe(editor.selections), '(3,2)');
      // The last cursor stays.
      click(3, 2);
      expect(_describe(editor.selections), '(3,2)');
      click(1, 5, wholeLine: true);
      expect(_describe(editor.selections), '(3,2) (1,1)(2,1)');
    });
  });

  test('a cursor selects its line, and columns go on, only if asked', () {
    _withEditor((editor) {
      for (final (position, selections) in const [
        (Position(1, 2), '(1,2)'),
        (Position(2, 4), '(2,4)'),
      ]) {
        CoreNavigationCommands.columnSelect.execute(
          editor,
          ColumnSelectArguments(
            position: position,
            viewPosition: position,
            mouseColumn: position.column,
          ),
        );
        expect(_describe(editor.selections), selections);
      }
      CoreNavigationCommands.createCursor.execute(
        editor,
        const CreateCursorArguments(position: Position(1, 2)),
      );
      expect(_describe(editor.selections), '(2,4) (1,2)');
    });
  });

  test('columnSelect goes on where it started', () {
    _withEditor((editor) {
      void drag(int line, int mouseColumn, {bool continues = true}) =>
          CoreNavigationCommands.columnSelect.execute(
            editor,
            ColumnSelectArguments(
              position: Position(line, mouseColumn),
              viewPosition: Position(line, mouseColumn),
              mouseColumn: mouseColumn,
              continues: continues,
            ),
          );
      drag(1, 2, continues: false);
      expect(_describe(editor.selections), '(1,2)');
      drag(2, 4);
      expect(_describe(editor.selections), '(1,2)(1,4) (2,2)(2,4)');
      expect(editor.viewModel.cursorColumnSelectData.isReal, true);
      CoreNavigationCommands.cursorColumnSelectRight.execute(editor);
      expect(_describe(editor.selections), '(1,2)(1,5) (2,2)(2,5)');
    });
  });
}
