import 'package:donaco/donaco.dart';
import 'package:test/test.dart';

import '../../../../test/browser/test_code_editor.dart';

void main() {
  test('what each command does', () {
    const results = {
      'cursorWordPartLeft': ('fooBarBaz', Selection(1, 4, 1, 4)),
      'cursorWordPartLeftSelect': ('fooBarBaz', Selection(1, 6, 1, 4)),
      'cursorWordPartRight': ('fooBarBaz', Selection(1, 7, 1, 7)),
      'cursorWordPartRightSelect': ('fooBarBaz', Selection(1, 6, 1, 7)),
      'deleteWordPartLeft': ('foorBaz', Selection(1, 4, 1, 4)),
      'deleteWordPartRight': ('fooBaBaz', Selection(1, 6, 1, 6)),
      'cursorWordPartStartLeft': ('fooBarBaz', Selection(1, 4, 1, 4)),
      'cursorWordPartStartLeftSelect': ('fooBarBaz', Selection(1, 6, 1, 4)),
    };
    expect([
      for (final command in WordPartCommands.all) command.id,
    ], unorderedEquals(results.keys));
    for (final command in WordPartCommands.all) {
      withTestCodeEditor('fooBarBaz', (editor) {
        editor.position = const Position(1, 6);
        expect(command.executeJson(editor).status, CommandStatus.ran);
        expect(
          (editor.value, editor.selection),
          results[command.id],
          reason: command.id,
        );
      });
    }
  });

  test('white space of more than one character is deleted alone', () {
    for (final (command, column) in const [
      (WordPartCommands.deleteWordPartLeft, 4),
      (WordPartCommands.deleteWordPartRight, 2),
    ]) {
      withTestCodeEditor('a  b', (editor) {
        editor.position = Position(1, column);
        command.execute(editor, null);
        expect(editor.value, 'ab', reason: command.id);
      });
    }
  });

  test('only those that delete are off in a read-only editor', () {
    withTestCodeEditor('a b', options: EditorOptions(readOnly: true), (editor) {
      for (final command in WordPartCommands.all) {
        expect(
          command.canRun(editor),
          !command.id.startsWith('delete'),
          reason: command.id,
        );
      }
    });
  });

  test('an editor has the keys, which are there only on macOS', () {
    expect(
      EditorServices.defaultKeyBindings,
      containsAll(WordPartCommands.keyBindings),
    );
    expect(
      {
        for (final KeyBinding(:command, :keys, :mac, :linux, :weight)
            in WordPartCommands.keyBindings)
          command.id: (keys.length, mac?.single, linux, weight),
      },
      {
        for (final (id, key) in const [
          (
            'cursorWordPartLeft',
            KeyPress(.leftArrow, winCtrl: true, alt: true),
          ),
          (
            'cursorWordPartLeftSelect',
            KeyPress(.leftArrow, winCtrl: true, alt: true, shift: true),
          ),
          (
            'cursorWordPartRight',
            KeyPress(.rightArrow, winCtrl: true, alt: true),
          ),
          (
            'cursorWordPartRightSelect',
            KeyPress(.rightArrow, winCtrl: true, alt: true, shift: true),
          ),
          (
            'deleteWordPartLeft',
            KeyPress(.backspace, winCtrl: true, alt: true),
          ),
          ('deleteWordPartRight', KeyPress(.delete, winCtrl: true, alt: true)),
        ])
          id: (0, key, null, KeyBindingWeight.editorContrib),
      },
    );
  });
}
