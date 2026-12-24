import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/browser/editor_extensions.dart';
import 'package:donaco/src/editor/browser/key_binding.dart';
import 'package:donaco/src/editor/common/config/editor_options.dart';
import 'package:donaco/src/editor/common/cursor_events.dart';
import 'package:donaco/src/editor/common/editor_common.dart';
import 'package:donaco/src/editor/common/languages/language_configuration.dart';
import 'package:donaco/src/editor/contrib/word_operations/browser/word_operations.dart';
import 'package:test/test.dart';

import '../../../../test/browser/test_code_editor.dart';

/// [text] with a sign `|` at the cursor and one `^` where its selection starts.
String _mark(TestCodeEditor editor) {
  final Selection(:selectionStart, :position) = editor.selection;
  final marks = [
    (position.column, '|'),
    if (selectionStart != position) (selectionStart.column, '^'),
  ]..sort((a, b) => b.$1 - a.$1);
  var text = editor.value;
  for (final (column, mark) in marks) {
    text = text.replaceRange(column - 1, column - 1, mark);
  }
  return text;
}

/// Runs a command with the cursor at the sign `|` of [marked].
String _run(
  EditorCommand<Object?> command,
  String marked, {
  String? separators,
}) {
  late String result;
  withTestCodeEditor(
    marked.replaceFirst('|', ''),
    options: EditorOptions(wordSeparators: separators),
    (editor) {
      editor.position = Position(1, marked.indexOf('|') + 1);
      expect(command.executeJson(editor).status, CommandStatus.ran);
      result = _mark(editor);
    },
  );
  return result;
}

/// What each command does with the texts of the test. `^` is where the
/// selection starts.
const _kMoves = {
  'cursorWordStartLeft': ['a|.b', 'aa |.b'],
  'cursorWordEndLeft': ['a|.b', 'aa| .b'],
  'cursorWordLeft': ['|a.b', 'aa |.b'],
  'cursorWordStartLeftSelect': ['a|.^b', 'aa |.b^'],
  'cursorWordEndLeftSelect': ['a|.^b', 'aa| .b^'],
  'cursorWordLeftSelect': ['|a.^b', 'aa |.b^'],
  'cursorWordStartRight': ['a.|b c', 'a.b |c'],
  'cursorWordEndRight': ['a.b| c', 'a.b| c'],
  'cursorWordRight': ['a.b| c', 'a.b| c'],
  'cursorWordStartRightSelect': ['a^.|b c', '^a.b |c'],
  'cursorWordEndRightSelect': ['a^.b| c', '^a.b| c'],
  'cursorWordRightSelect': ['a^.b| c', '^a.b| c'],
  'cursorWordAccessibilityLeft': ['|a.b', 'aa .|b'],
  'cursorWordAccessibilityLeftSelect': ['|a.^b', 'aa .|b^'],
  'cursorWordAccessibilityRight': ['a.|b c', 'a.|b c'],
  'cursorWordAccessibilityRightSelect': ['a^.|b c', '^a.|b c'],
};

const _kDeletes = {
  'deleteWordStartLeft': ['aa |b', '|b'],
  'deleteWordEndLeft': ['aa|b', 'aa|b'],
  'deleteWordLeft': ['aa |b', 'aa|b'],
  'deleteWordStartRight': ['a|b', 'a|b'],
  'deleteWordEndRight': ['a| b', 'a|'],
  'deleteWordRight': ['a| b', 'a|b'],
  'deleteInsideWord': ['|. b', '|b'],
};

/// The command of each key, and its key on macOS.
const _kKeys = [
  (
    KeyPress(.leftArrow, ctrlCmd: true),
    KeyPress(.leftArrow, alt: true),
    'cursorWordLeft',
  ),
  (
    KeyPress(.leftArrow, ctrlCmd: true, shift: true),
    KeyPress(.leftArrow, alt: true, shift: true),
    'cursorWordLeftSelect',
  ),
  (
    KeyPress(.rightArrow, ctrlCmd: true),
    KeyPress(.rightArrow, alt: true),
    'cursorWordEndRight',
  ),
  (
    KeyPress(.rightArrow, ctrlCmd: true, shift: true),
    KeyPress(.rightArrow, alt: true, shift: true),
    'cursorWordEndRightSelect',
  ),
  (
    KeyPress(.backspace, ctrlCmd: true),
    KeyPress(.backspace, alt: true),
    'deleteWordLeft',
  ),
  (
    KeyPress(.delete, ctrlCmd: true),
    KeyPress(.delete, alt: true),
    'deleteWordRight',
  ),
];

/// Every command and every key of the contribution, whose words the other test
/// and the comparison with upstream check.
void main() {
  test('every command is there once', () {
    expect([
      for (final command in WordCommands.all) command.id,
    ], unorderedEquals([..._kMoves.keys, ..._kDeletes.keys]));
  });

  test('every command that moves', () {
    for (final command in WordCommands.all) {
      final expected = _kMoves[command.id];
      if (expected == null) continue;
      final isLeft = command.id.contains('Left');
      expect(
        [
          _run(command, isLeft ? 'a.|b' : 'a|.b c'),
          // Only the comma separates words, but not for a screen reader.
          _run(command, isLeft ? 'aa .b|' : '|a.b c', separators: ','),
        ],
        expected,
        reason: command.id,
      );
    }
  });

  test('every command that deletes', () {
    for (final command in WordCommands.all) {
      final expected = _kDeletes[command.id];
      if (expected == null) continue;
      final isLeft = command.id.contains('Left');
      expect(
        [
          _run(command, isLeft ? 'aa .|b' : 'a|. b'),
          _run(command, isLeft ? 'aa  |b' : 'a|  b'),
        ],
        expected,
        reason: command.id,
      );
    }
  });

  test('commands that delete are off in a read-only editor', () {
    withTestCodeEditor('a b', options: EditorOptions(readOnly: true), (editor) {
      for (final command in WordCommands.all) {
        expect(
          command.isEnabled(editor),
          !_kDeletes.containsKey(command.id),
          reason: command.id,
        );
      }
    });
  });

  test('only one cursor is shown after a move', () {
    withTestCodeEditor('one two', (editor) {
      WordCommands.cursorWordRight.execute(editor);
      expect(editor.viewModel.revealed, [(const Position(1, 4), smooth: true)]);
      expect(editor.viewModel.lastChange, (
        'moveWordCommand',
        CursorChangeReason.explicit,
      ));
      editor
        ..viewModel.revealed.clear()
        ..selections = const [Selection(1, 1, 1, 1), Selection(1, 4, 1, 4)];
      WordCommands.cursorWordRight.execute(editor);
      expect(editor.viewModel.revealed, isEmpty);
    });
  });

  test('each command is a step of its own to undo', () {
    void write(TestCodeEditor editor) => editor.model.pushEditOperations(null, [
      const SingleEditOperation(range: Range(2, 1, 2, 1), text: 'x'),
    ], null);
    for (final command in WordCommands.all) {
      withTestCodeEditor('one two\n', (editor) {
        editor.position = const Position(1, 4);
        write(editor);
        command.executeJson(editor);
        final deleted = editor.value;
        write(editor);

        final deletes = _kDeletes.containsKey(command.id);
        expect(deleted, deletes ? isNot('one two\nx') : 'one two\nx');
        expect(editor.executed, [if (deletes) command.id]);
        for (final value in [deleted, if (deletes) 'one two\nx', 'one two\n']) {
          editor.model.undo();
          expect(editor.value, value, reason: command.id);
        }
      });
    }
  });

  test('deleteWordLeft deletes a pair only if the editor has closed it', () {
    for (final (closed, value) in [(false, 'a )'), (true, 'a ')]) {
      withTestCodeEditor(
        closed ? 'a ' : 'a ()',
        configuration: const LanguageConfiguration(
          autoClosingPairs: [AutoClosingPairConditional(open: '(', close: ')')],
        ),
        (editor) {
          editor.position = Position(1, closed ? 3 : 4);
          if (closed) editor.viewModel.type('(', kKeyboardSource);
          expect(editor.value, 'a ()');
          expect(editor.position, const Position(1, 4));
          WordCommands.deleteWordLeft.execute(editor);
          expect(editor.value, value);
        },
      );
    }
  });

  test('deleteInsideWord reads its argument as JavaScript does', () {
    for (final (json, onlyWord) in <(Object?, bool)>[
      (null, false),
      ('onlyWord', false),
      ({'other': true}, false),
      ({'onlyWord': false}, false),
      ({'onlyWord': null}, false),
      ({'onlyWord': 0}, false),
      ({'onlyWord': double.nan}, false),
      ({'onlyWord': ''}, false),
      ({'onlyWord': true}, true),
      ({'onlyWord': 1}, true),
      ({'onlyWord': 'false'}, true),
    ]) {
      expect(
        WordCommands.deleteInsideWord.parseArguments(json).arguments,
        onlyWord,
        reason: '$json',
      );
    }
  });

  test('every key', () {
    final previous = operatingSystem;
    addTearDown(() => operatingSystem = previous);
    expect(WordCommands.keyBindings, hasLength(_kKeys.length));
    withTestCodeEditor('', (editor) {
      for (final system in OperatingSystem.values) {
        operatingSystem = system;
        for (final (key, macKey, id) in _kKeys) {
          KeyBinding? find({bool hasScreenReader = false}) => findKeyBinding(
            WordCommands.keyBindings,
            system == .macintosh ? macKey : key,
            editor,
            hasScreenReader: hasScreenReader,
          );
          expect(find()?.command.id, id, reason: '$system');
          expect(find()?.weight, 100);
          expect(
            find(hasScreenReader: true)?.command.id,
            system == .windows && id.startsWith('cursor') ? isNull : id,
            reason: '$system $id',
          );
        }
      }
    });
  });

  test('several cursors all stop at a separator', () {
    withTestCodeEditor('a.b a.b', (editor) {
      editor.selections = const [Selection(1, 3, 1, 3), Selection(1, 7, 1, 7)];
      WordCommands.cursorWordLeft.execute(editor);
      expect(editor.selections, const [
        Selection(1, 2, 1, 2),
        Selection(1, 6, 1, 6),
      ]);
    });
  });
}
