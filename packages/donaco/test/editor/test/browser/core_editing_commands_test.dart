import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/browser/core_commands.dart';
import 'package:donaco/src/editor/browser/editor_extensions.dart';
import 'package:donaco/src/editor/browser/key_binding.dart';
import 'package:donaco/src/editor/common/commands/replace_command.dart';
import 'package:donaco/src/editor/common/config/editor_options.dart';
import 'package:donaco/src/editor/common/cursor_common.dart';
import 'package:test/test.dart';

import 'test_code_editor.dart';

/// The keys on every system, with the command.
/// This is what the registry of upstream has after loading `coreCommands.ts`.
const _kKeysOfAll = {
  'shift+tab: outdent',
  'tab: tab',
  'backspace: deleteLeft',
  'shift+backspace: deleteLeft',
  'delete: deleteRight',
  'ctrlCmd+keyZ: undo',
  'ctrlCmd+shift+keyZ: redo',
};

/// The keys that are not the same on every system.
const _kKeysOf = <OperatingSystem, Set<String>>{
  .windows: {'ctrlCmd+keyY: redo'},
  .macintosh: {
    'winCtrl+keyO: lineBreakInsert',
    'winCtrl+keyH: deleteLeft',
    'winCtrl+backspace: deleteLeft',
    'winCtrl+keyD: deleteRight',
    'winCtrl+delete: deleteRight',
  },
  .linux: {'ctrlCmd+keyY: redo'},
};

const _kText = 'ab\n    cd';

/// The text and the cursors after each command, with one cursor before "b" and
/// one before "cd".
const _kAfter = {
  'lineBreakInsert': ('a\nb\n    \n    cd', [(1, 2), (3, 5)]),
  'outdent': ('ab\ncd', [(1, 2), (2, 1)]),
  'tab': ('a   b\n        cd', [(1, 5), (2, 9)]),
  'deleteLeft': ('b\ncd', [(1, 1), (2, 1)]),
  'deleteRight': ('a\n    d', [(1, 2), (2, 5)]),
  'undo': ('b\n    cd', [(1, 1)]),
  'redo': (_kText, [(1, 2), (2, 5)]),
};

void _withEditor(
  void Function(TestCodeEditor editor) callback, {
  EditorOptions? options,
}) => withTestCodeEditor('b\n    cd', options: options, (editor) {
  // Something to undo
  editor.model.pushEditOperations(null, [
    SingleEditOperation.insert(const Position(1, 1), 'a'),
  ], null);
  editor.selections = const [Selection(1, 2, 1, 2), Selection(2, 5, 2, 5)];
  callback(editor);
});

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
      for (final command in CoreEditingCommands.all) command.id,
    ], unorderedEquals(_kAfter.keys));
    for (final command in CoreEditingCommands.all) {
      _withEditor((editor) {
        expect(command.executeJson(editor), (
          status: CommandStatus.ran,
          completion: null,
        ), reason: command.id);
        final (text, positions) = _kAfter[command.id]!;
        expect(editor.value, text, reason: command.id);
        if (command.id == 'undo') return;
        expect(
          [
            for (final Selection(:position) in editor.selections)
              (position.lineNumber, position.column),
          ],
          positions,
          reason: command.id,
        );
      });
    }
  });

  test('every key', () {
    final previous = operatingSystem;
    addTearDown(() => operatingSystem = previous);
    for (final system in OperatingSystem.values) {
      expect([
        for (final binding in CoreEditingCommands.keyBindings)
          for (final key in binding.keysOn(system))
            [
              '${_describeKey(key)}:',
              binding.command.id,
              if (binding.weight != 0) '${binding.weight}',
            ].join(' '),
      ], unorderedEquals({..._kKeysOfAll, ..._kKeysOf[system]!}));
    }
  });

  test('Tab leaves the text if the option says so', () {
    for (final movesFocus in [false, true]) {
      _withEditor(options: EditorOptions(tabFocusMode: movesFocus), (editor) {
        String? commandOf(KeyPress press) => findKeyBinding(
          CoreEditingCommands.keyBindings,
          press,
          editor,
        )?.command.id;
        expect(commandOf(const KeyPress(.tab)), movesFocus ? null : 'tab');
        expect(
          commandOf(const KeyPress(.tab, shift: true)),
          movesFocus ? null : 'outdent',
        );
        expect(commandOf(const KeyPress(.delete)), 'deleteRight');
      });
    }
  });

  test('nothing changes a text that is read-only', () {
    _withEditor(options: EditorOptions(readOnly: true), (editor) {
      for (final command in CoreEditingCommands.all) {
        // The keys that delete still say why nothing happens.
        final isTyping = command is TypeCommand;
        expect(
          command.executeJson(editor).status,
          isTyping ? CommandStatus.disabled : CommandStatus.ran,
          reason: command.id,
        );
        expect(editor.value, _kText, reason: command.id);
      }
      expect(editor.executed, ['deleteLeft', 'deleteRight']);
    });
  });

  group('steps to undo', () {
    /// The texts from the last to the first, after [callback] at the end of
    /// "abc".
    List<String> undoAll(void Function(TestCodeEditor editor) callback) {
      final texts = <String>[];
      withTestCodeEditor('abc', (editor) {
        editor.position = const Position(1, 4);
        callback(editor);
        while (editor.model.canUndo) {
          texts.add(editor.value);
          editor.model.undo();
        }
        expect(editor.value, 'abc');
      });
      return texts;
    }

    test('several characters that are deleted are one', () {
      expect(
        undoAll((editor) {
          for (var i = 0; i < 3; i++) {
            CoreEditingCommands.deleteLeft.execute(editor);
          }
          expect(
            editor.viewModel.prevEditOperationType,
            EditOperationType.deletingLeft,
          );
        }),
        [''],
      );
      expect(
        undoAll((editor) {
          editor.position = const Position(1, 1);
          CoreEditingCommands.deleteRight.execute(editor);
          CoreEditingCommands.deleteRight.execute(editor);
          expect(
            editor.viewModel.prevEditOperationType,
            EditOperationType.deletingRight,
          );
        }),
        ['c'],
      );
    });

    test('typing and deleting are two', () {
      expect(
        undoAll((editor) {
          editor.viewModel.type('x', 'keyboard');
          CoreEditingCommands.deleteLeft.execute(editor);
        }),
        ['abc', 'abcx'],
      );
    });

    test('Tab ends one, a line break leaves it open', () {
      for (final (command, texts) in const [
        (CoreEditingCommands.tab, ['yabcx    ', 'abcx    ', 'abcx']),
        (CoreEditingCommands.lineBreakInsert, ['yabcx\n', 'abcx']),
      ]) {
        expect(
          undoAll((editor) {
            editor.viewModel.type('x', 'keyboard');
            command.execute(editor);
            // It goes on in the step that is open.
            editor.viewModel.executeCommands([
              const ReplaceCommand(Range(1, 1, 1, 1), 'y'),
            ]);
          }),
          texts,
          reason: command.id,
        );
      }
    });

    test('moving the lines of a selection to the left is one of its own', () {
      withTestCodeEditor('    a', (editor) {
        editor.position = const Position(1, 6);
        editor.viewModel.type('x', 'keyboard');
        CoreEditingCommands.outdent.execute(editor);
        editor.viewModel.executeCommands([
          const ReplaceCommand(Range(1, 1, 1, 1), 'y'),
        ]);
        expect(editor.value, 'yax');
        editor.model.undo();
        expect(editor.value, 'ax');
        editor.model.undo();
        expect(editor.value, '    ax');
      });
    });
  });
}
