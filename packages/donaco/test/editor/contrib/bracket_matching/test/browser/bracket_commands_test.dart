import 'package:donaco/donaco.dart';
import 'package:test/test.dart';

import '../../../../test/browser/test_code_editor.dart';

void main() {
  const jump = BracketCommands.jumpToBracket;
  const select = BracketCommands.selectToBracket;
  const remove = BracketCommands.removeBrackets;

  void withBrackets(
    String text,
    void Function(TestCodeEditor editor) callback, {
    EditorOptions? options,
  }) => withTestCodeEditor(
    text,
    callback,
    options: options,
    languageId: 'test',
    configuration: const LanguageConfiguration(
      brackets: [(open: '(', close: ')'), (open: 'begin', close: 'end')],
    ),
  );

  Selection at(int column) => .new(1, column, 1, column);

  group('Go to a bracket', () {
    test('goes from between two brackets to the first one', () {
      withBrackets('x()', (editor) {
        editor.position = const Position(1, 3);
        jump.execute(editor, null);
        expect(editor.position, const Position(1, 2));
        jump.execute(editor, null);
        expect(editor.position, const Position(1, 3));
      });
    });

    test('has a target for each cursor, and one without stays', () {
      withBrackets('(a) zz begin b end\nzz', (editor) {
        editor.selections = [
          const Selection(2, 1, 2, 3),
          at(9),
          at(2),
          const Selection(1, 4, 1, 3),
        ];
        jump.execute(editor, null);
        expect(editor.selections, [
          const Selection(2, 1, 2, 1),
          at(16),
          at(3),
          at(1),
        ]);
      });
    });

    test('shows the first cursor, also in a wrapped line', () {
      final wraps = EditorOptions(wordWrap: .wordWrapColumn, wordWrapColumn: 4);
      withBrackets('aaaa(bb)', options: wraps, (editor) {
        editor.position = const Position(1, 5);
        jump.execute(editor, null);
        expect(editor.position, const Position(1, 8));
        expect(editor.viewModel.revealedRanges, const [
          (
            Range(2, 4, 2, 4),
            kProgramSource,
            verticalType: VerticalRevealType.simple,
            horizontally: true,
          ),
        ]);
      });
      withBrackets('(a) (b)', (editor) {
        editor.selections = [at(5), at(1)];
        jump.execute(editor, null);
        expect(editor.viewModel.revealedRanges, const [
          (
            Range(1, 7, 1, 7),
            kProgramSource,
            verticalType: VerticalRevealType.simple,
            horizontally: true,
          ),
        ]);
        expect(editor.viewModel.lastChange, (
          kProgramSource,
          CursorChangeReason.notSet,
        ));
      });
    });
  });

  test('A text that is too long for a tree of brackets', () {
    withBrackets('x() (a)${' ' * 5000000}', (editor) {
      for (final (from, to) in const [(2, 3), (3, 2), (4, 2), (6, 7), (8, 5)]) {
        editor.position = Position(1, from);
        jump.execute(editor, null);
        expect(editor.position, Position(1, to), reason: '$from');
      }
      editor.position = const Position(1, 6);
      select.execute(editor, true);
      expect(editor.selection, const Selection(1, 5, 1, 8));
      remove.execute(editor, null);
      expect(editor.model.getValueInRange(const Range(1, 1, 1, 7)), 'x() a ');
    });
  });

  group('Select to a bracket', () {
    test('keeps a cursor that has no brackets', () {
      withBrackets('(a) zz', (editor) {
        // VS Code drops the second one.
        editor.selections = [at(2), at(6)];
        select.execute(editor, true);
        expect(editor.selections, [const Selection(1, 1, 1, 4), at(6)]);
        expect(editor.viewModel.revealedRanges, hasLength(1));
      });
    });

    test('starts from the start of a selection', () {
      withBrackets('(a) (b)', (editor) {
        editor.selection = const Selection(1, 2, 1, 6);
        select.execute(editor, true);
        expect(editor.selection, const Selection(1, 1, 1, 4));
      });
    });

    test('does nothing without any bracket', () {
      withBrackets('zz', (editor) {
        editor.selection = const Selection(1, 2, 1, 1);
        select.execute(editor, true);
        expect(editor.selection, const Selection(1, 2, 1, 1));
        expect(editor.viewModel.revealedRanges, isEmpty);
      });
    });

    test('does nothing if the next bracket has no other one', () {
      withBrackets('zz (', (editor) {
        select.execute(editor, true);
        expect(editor.selection, at(1));
      });
    });

    test('can leave out the brackets, also backwards', () {
      withBrackets('x begin a end', (editor) {
        editor.position = const Position(1, 14);
        select.execute(editor, false);
        expect(editor.selection, const Selection(1, 11, 1, 8));
      });
    });

    test('takes its argument from JSON', () {
      for (final (json, withBrackets) in const [
        ({'selectBrackets': false}, false),
        ({'selectBrackets': true}, true),
        ({'selectBrackets': 0}, true),
        (null, true),
        ('x', true),
      ]) {
        expect(select.parseArguments(json), (arguments: withBrackets));
      }
    });
  });

  group('Remove brackets', () {
    test('removes the pair of each cursor', () {
      // VS Code makes `a(b)c` of it: the first edit moves the second pair.
      withBrackets('(a)(b)(c)', (editor) {
        editor.selections = [at(2), at(5)];
        remove.execute(editor, null);
        expect(editor.executed, ['editor.action.removeBrackets']);
        expect(editor.value, 'ab(c)');
        expect(editor.selections, [at(1), at(2)]);
      });
      withBrackets('begin (a) end', (editor) {
        editor.selections = [at(6), at(8)];
        remove.execute(editor, null);
        expect(editor.value, ' a ');
      });
    });

    test('removes a pair with two cursors once, in one step to undo', () {
      withBrackets('((aa) b) (c)', (editor) {
        editor.selections = [at(3), at(4), at(11)];
        remove.execute(editor, null);
        expect(editor.value, '(aa b) c');
        editor.model.undo();
        expect(editor.value, '((aa) b) (c)');
      });
    });

    test('can remove brackets that share a letter', () {
      // Only a text without a tree has them.
      withTestCodeEditor(
        'if ifi fi${' ' * 5000000}',
        languageId: 'test',
        configuration: const LanguageConfiguration(
          brackets: [(open: 'if', close: 'fi')],
        ),
        (editor) {
          editor.selections = [at(4), at(7), at(1)];
          remove.execute(editor, null);
          final left = editor.model.getValueInRange(const Range(1, 1, 1, 10));
          expect(left.trim(), isEmpty);
        },
      );
    });

    test('takes the end of a selection', () {
      withBrackets('(a) (b)', (editor) {
        editor.selection = const Selection(1, 2, 1, 6);
        remove.execute(editor, null);
        expect(editor.value, '(a) b');
      });
    });

    test('ends the step to undo before it, and only with brackets', () {
      withBrackets('', (editor) {
        void type(String text) => editor.model.pushEditOperations(null, [
          SingleEditOperation(range: const Range(1, 1, 1, 1), text: text),
        ], null);
        type('b');
        remove.execute(editor, null);
        type('(a)');
        editor.position = const Position(1, 2);
        remove.execute(editor, null);
        type('x');
        expect(editor.value, 'xab');
        for (final text in ['ab', '(a)b', '']) {
          editor.model.undo();
          expect(editor.value, text);
        }
      });
    });

    test('is not there in a text that cannot be changed', () {
      withBrackets('(a)', options: EditorOptions(readOnly: true), (editor) {
        expect(remove.canRun(editor), false);
        jump.execute(editor, null);
        expect(editor.position, const Position(1, 3));
      });
    });
  });

  test('an editor has them, and their keys', () {
    expect(
      [for (final command in BracketCommands.all) command.id],
      [
        'editor.action.selectToBracket',
        'editor.action.jumpToBracket',
        'editor.action.removeBrackets',
      ],
    );
    expect(
      EditorServices.defaultKeyBindings,
      containsAll(BracketCommands.keyBindings),
    );
    for (final (command, key) in const [
      (jump, KeyPress(.backslash, ctrlCmd: true, shift: true)),
      (remove, KeyPress(.backspace, ctrlCmd: true, alt: true)),
    ]) {
      final KeyBinding(:keys, :mac, :linux, :weight) = BracketCommands
          .keyBindings
          .singleWhere((binding) => binding.command == command);
      expect(
        (mac, linux, weight),
        (null, null, KeyBindingWeight.editorContrib),
      );
      expect(keys, [key]);
    }
  });
}
