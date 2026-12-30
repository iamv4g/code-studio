import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/browser/key_binding.dart';
import 'package:donaco/src/editor/common/encoded_token_attributes.dart';
import 'package:donaco/src/editor/contrib/indentation/common/indent_utils.dart';
import 'package:donaco/src/editor/contrib/lines_operations/browser/lines_operations.dart';
import 'package:test/test.dart';

import '../../../../test/browser/test_code_editor.dart';
import '../../../../test/common/test_tokenization_support.dart';

/// What each command makes of `' a'`, `' b'` with the cursor in the second line.
const _kResults = {
  'editor.action.copyLinesUpAction': (' a\n b\n b', Position(2, 2)),
  'editor.action.copyLinesDownAction': (' a\n b\n b', Position(3, 2)),
  'editor.action.duplicateSelection': (' a\n b\n b', Position(3, 2)),
  'editor.action.moveLinesUpAction': (' b\n a', Position(1, 2)),
  'editor.action.moveLinesDownAction': (' a\n b', Position(2, 2)),
  'editor.action.indentLines': (' a\n    b', Position(2, 5)),
  'editor.action.outdentLines': (' a\nb', Position(2, 1)),
  'editor.action.insertLineBefore': (' a\n \n b', Position(2, 2)),
  'editor.action.insertLineAfter': (' a\n b\n ', Position(3, 2)),
};

/// Those after which typing goes on in the same step to undo.
const _kGoesOn = {
  'editor.action.insertLineBefore',
  'editor.action.insertLineAfter',
};

/// The command of each key, and its keys on macOS and on Linux if they are others.
const _kKeys = <(KeyPress, String, {KeyPress? mac, KeyPress? linux})>[
  (
    KeyPress(.upArrow, alt: true, shift: true),
    'editor.action.copyLinesUpAction',
    mac: null,
    linux: KeyPress(.upArrow, ctrlCmd: true, alt: true, shift: true),
  ),
  (
    KeyPress(.downArrow, alt: true, shift: true),
    'editor.action.copyLinesDownAction',
    mac: null,
    linux: KeyPress(.downArrow, ctrlCmd: true, alt: true, shift: true),
  ),
  (
    KeyPress(.upArrow, alt: true),
    'editor.action.moveLinesUpAction',
    mac: null,
    linux: null,
  ),
  (
    KeyPress(.downArrow, alt: true),
    'editor.action.moveLinesDownAction',
    mac: null,
    linux: null,
  ),
  (
    KeyPress(.enter, ctrlCmd: true, shift: true),
    'editor.action.insertLineBefore',
    mac: null,
    linux: null,
  ),
  (
    KeyPress(.enter, ctrlCmd: true),
    'editor.action.insertLineAfter',
    mac: null,
    linux: null,
  ),
];

/// Every command and every key of the contribution, whose work the other tests and
/// the comparison with upstream check.
void main() {
  test('every command is there once', () {
    expect([
      for (final command in LinesCommands.all) command.id,
    ], unorderedEquals(_kResults.keys));
  });

  test('every command is a step of its own to undo', () {
    void type(TestCodeEditor editor) => editor.model.pushEditOperations(null, [
      const SingleEditOperation(range: Range(1, 3, 1, 3), text: 'x'),
    ], null);
    for (final command in LinesCommands.all) {
      final MapEntry(key: id, value: (text, position)) = _kResults.entries
          .firstWhere((entry) => entry.key == command.id);
      withTestCodeEditor(' a\n b', (editor) {
        editor.position = const Position(2, 2);
        type(editor);
        expect(command.executeJson(editor).status, CommandStatus.ran);
        expect(editor.value.replaceFirst('x', ''), text, reason: id);
        expect(editor.position, position, reason: id);
        expect(editor.executed, [id]);
        final result = editor.value;
        type(editor);

        for (final value in {
          if (!_kGoesOn.contains(id)) result,
          if (id != 'editor.action.moveLinesDownAction') ' ax\n b',
          ' a\n b',
        }) {
          editor.model.undo();
          expect(editor.value, value, reason: id);
        }
      });
    }
  });

  test('no command runs in a read-only editor', () {
    withTestCodeEditor('a b', options: EditorOptions(readOnly: true), (editor) {
      for (final command in LinesCommands.all) {
        expect(command.canRun(editor), isFalse, reason: command.id);
      }
    });
  });

  test('cursors in one line copy it once', () {
    for (final (command, selections, expected) in [
      (
        LinesCommands.copyLinesDown,
        const [Selection(1, 2, 1, 2), Selection(1, 3, 1, 3)],
        const [Selection(2, 2, 2, 2), Selection(2, 3, 2, 3)],
      ),
      (
        LinesCommands.copyLinesUp,
        const [Selection(1, 2, 1, 2), Selection(1, 3, 1, 3)],
        const [Selection(1, 2, 1, 2), Selection(1, 3, 1, 3)],
      ),
    ]) {
      withTestCodeEditor('one\ntwo', (editor) {
        editor.selections = selections;
        command.execute(editor);
        expect(editor.value, 'one\none\ntwo');
        expect(editor.selections, expected);
      });
    }
  });

  test('the first cursor of the text is the primary one after a copy', () {
    withTestCodeEditor('one\ntwo', (editor) {
      editor.selections = const [Selection(2, 1, 2, 1), Selection(1, 1, 1, 1)];
      LinesCommands.copyLinesDown.execute(editor);
      expect(editor.value, 'one\none\ntwo\ntwo');
      expect(editor.selections, const [
        Selection(2, 1, 2, 1),
        Selection(4, 1, 4, 1),
      ]);
    });
  });

  test('a line that moves gets its indentation only with the option', () {
    for (final (autoIndent, text) in [
      (EditorAutoIndentStrategy.full, 'if {\n    x\n}'),
      (EditorAutoIndentStrategy.advanced, 'if {\nx\n}'),
    ]) {
      withTestCodeEditor(
        'x\nif {\n}',
        options: EditorOptions(autoIndent: autoIndent),
        configuration: LanguageConfiguration(
          indentationRules: IndentationRule(
            decreaseIndentPattern: RegExp(r'^\s*\}'),
            increaseIndentPattern: RegExp(r'\{$'),
          ),
        ),
        (editor) {
          LinesCommands.moveLinesDown.execute(editor);
          expect(editor.value, text);
        },
      );
    }
  });

  test(
    'of a rule for Enter that makes two lines only the first one counts',
    () {
      withTestCodeEditor(
        '  x\nif',
        options: EditorOptions(autoIndent: .full),
        configuration: LanguageConfiguration(
          // By these alone the line would get four spaces.
          indentationRules: IndentationRule(
            decreaseIndentPattern: RegExp(r'^\}'),
            increaseIndentPattern: RegExp(r'if$'),
          ),
          onEnterRules: [
            OnEnterRule(
              beforeText: RegExp(r'if$'),
              action: const EnterAction(
                indentAction: .indentOutdent,
                appendText: '* ',
              ),
            ),
          ],
        ),
        (editor) {
          LinesCommands.moveLinesDown.execute(editor);
          expect(editor.value, 'if\nx');
        },
      );
    },
  );

  test('the language where a line begins says how far it goes in', () {
    final outer = LanguageId.plainText.value;
    final other = LanguageId.nullLanguage.value;
    final registration = tokenizationRegistry.register(
      kPlaintextLanguageId,
      TestTokenizationSupport(
        (line, state) => (
          // Another language, without rules, from the second character on.
          tokens: [
            0,
            outer,
            if (line == '<x') ...[1, other],
          ],
          endState: state,
        ),
      ),
    );
    addTearDown(registration.dispose);
    for (final (command, text, line, expected) in [
      (LinesCommands.moveLinesUp, 'begin\nx\n<x', 3, 'begin\n    <x\nx'),
      (LinesCommands.moveLinesDown, 'x\nbegin\n<x', 1, 'begin\n    x\n<x'),
      (LinesCommands.moveLinesDown, 'begin\nx\n<x', 2, 'begin\n    <x\n    x'),
    ]) {
      withTestCodeEditor(
        text,
        options: EditorOptions(autoIndent: .full),
        configuration: LanguageConfiguration(
          indentationRules: IndentationRule(
            decreaseIndentPattern: RegExp(r'^\s*end'),
            increaseIndentPattern: RegExp(r'begin$'),
          ),
        ),
        (editor) {
          editor.model.tokenization.forceTokenization(3);
          editor.position = Position(line, 1);
          command.execute(editor);
          expect(editor.value, expected);
        },
      );
    }
  });

  test('an indentation is never less than nothing', () {
    for (final insertSpaces in [true, false]) {
      expect(generateIndent(-3, 4, insertSpaces: insertSpaces), '');
      expect(generateIndent(0, 4, insertSpaces: insertSpaces), '');
    }
    expect(generateIndent(6, 4, insertSpaces: false), '\t  ');
  });

  test('every key', () {
    final previous = operatingSystem;
    addTearDown(() => operatingSystem = previous);
    expect(LinesCommands.keyBindings, hasLength(_kKeys.length));
    withTestCodeEditor('', (editor) {
      for (final system in OperatingSystem.values) {
        operatingSystem = system;
        for (final (key, id, :mac, :linux) in _kKeys) {
          final own = switch (system) {
            .macintosh => mac,
            .linux => linux,
            .windows => null,
          };
          final binding = findKeyBinding(
            LinesCommands.keyBindings,
            own ?? key,
            editor,
          );
          expect(binding?.command.id, id, reason: '$system');
          expect(binding?.weight, 100);
          if (own != null) {
            expect(
              findKeyBinding(LinesCommands.keyBindings, key, editor),
              isNull,
            );
          }
        }
      }
    });
  });
}
