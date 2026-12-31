// Upstream: src/vs/editor/contrib/bracketMatching/test/browser/bracketMatching.test.ts
import 'package:donaco/donaco.dart';
import 'package:test/test.dart';

import '../../../../test/browser/test_code_editor.dart';

void main() {
  void withBrackets(
    String text,
    void Function(TestCodeEditor editor) callback,
  ) => withTestCodeEditor(
    text,
    callback,
    languageId: 'bracketMode',
    configuration: const LanguageConfiguration(
      brackets: [
        (open: '{', close: '}'),
        (open: '[', close: ']'),
        (open: '(', close: ')'),
      ],
    ),
  );

  group('bracket matching', () {
    test('issue #183: jump to matching bracket position', () {
      withBrackets('var x = (3 + (5-7)) + ((5+3)+5);', (editor) {
        // start on closing bracket
        editor.position = const Position(1, 20);
        BracketCommands.jumpToBracket.execute(editor, null);
        expect(editor.position, const Position(1, 9));
        BracketCommands.jumpToBracket.execute(editor, null);
        expect(editor.position, const Position(1, 19));
        BracketCommands.jumpToBracket.execute(editor, null);
        expect(editor.position, const Position(1, 9));

        // start on opening bracket
        editor.position = const Position(1, 23);
        BracketCommands.jumpToBracket.execute(editor, null);
        expect(editor.position, const Position(1, 31));
        BracketCommands.jumpToBracket.execute(editor, null);
        expect(editor.position, const Position(1, 23));
        BracketCommands.jumpToBracket.execute(editor, null);
        expect(editor.position, const Position(1, 31));
      });
    });

    test('Jump to next bracket', () {
      withBrackets('var x = (3 + (5-7)); y();', (editor) {
        // start position between brackets
        editor.position = const Position(1, 16);
        BracketCommands.jumpToBracket.execute(editor, null);
        expect(editor.position, const Position(1, 18));
        BracketCommands.jumpToBracket.execute(editor, null);
        expect(editor.position, const Position(1, 14));
        BracketCommands.jumpToBracket.execute(editor, null);
        expect(editor.position, const Position(1, 18));

        // skip brackets in comments
        editor.position = const Position(1, 21);
        BracketCommands.jumpToBracket.execute(editor, null);
        expect(editor.position, const Position(1, 23));
        BracketCommands.jumpToBracket.execute(editor, null);
        expect(editor.position, const Position(1, 24));
        BracketCommands.jumpToBracket.execute(editor, null);
        expect(editor.position, const Position(1, 23));

        // do not break if no brackets are available
        editor.position = const Position(1, 26);
        BracketCommands.jumpToBracket.execute(editor, null);
        expect(editor.position, const Position(1, 26));
      });
    });

    test('Select to next bracket', () {
      withBrackets('var x = (3 + (5-7)); y();', (editor) {
        // start position in open brackets
        editor.position = const Position(1, 9);
        BracketCommands.selectToBracket.execute(editor, true);
        expect(editor.position, const Position(1, 20));
        expect(editor.selection, const Selection(1, 9, 1, 20));

        // start position in close brackets (should select backwards)
        editor.position = const Position(1, 20);
        BracketCommands.selectToBracket.execute(editor, true);
        expect(editor.position, const Position(1, 9));
        expect(editor.selection, const Selection(1, 20, 1, 9));

        // start position between brackets
        editor.position = const Position(1, 16);
        BracketCommands.selectToBracket.execute(editor, true);
        expect(editor.position, const Position(1, 19));
        expect(editor.selection, const Selection(1, 14, 1, 19));

        // start position outside brackets
        editor.position = const Position(1, 21);
        BracketCommands.selectToBracket.execute(editor, true);
        expect(editor.position, const Position(1, 25));
        expect(editor.selection, const Selection(1, 23, 1, 25));

        // do not break if no brackets are available
        editor.position = const Position(1, 26);
        BracketCommands.selectToBracket.execute(editor, true);
        expect(editor.position, const Position(1, 26));
        expect(editor.selection, const Selection(1, 26, 1, 26));
      });
    });

    test('issue #1772: jump to enclosing brackets', () {
      withBrackets(
        const [
          'const x = {',
          '    something: [0, 1, 2],',
          '    another: true,',
          '    somethingmore: [0, 2, 4]',
          '};',
        ].join('\n'),
        (editor) {
          editor.position = const Position(3, 5);
          BracketCommands.jumpToBracket.execute(editor, null);
          expect(editor.selection, const Selection(5, 1, 5, 1));
        },
      );
    });

    test('issue #43371: argument to not select brackets', () {
      withBrackets(
        const [
          'const x = {',
          '    something: [0, 1, 2],',
          '    another: true,',
          '    somethingmore: [0, 2, 4]',
          '};',
        ].join('\n'),
        (editor) {
          editor.position = const Position(3, 5);
          BracketCommands.selectToBracket.execute(editor, false);
          expect(editor.selection, const Selection(1, 12, 5, 1));
        },
      );
    });

    test('issue #45369: Select to Bracket with multicursor', () {
      withBrackets('{  }   {   }   { }', (editor) {
        // cursors inside brackets become selections of the entire bracket contents
        editor.selections = const [
          Selection(1, 3, 1, 3),
          Selection(1, 10, 1, 10),
          Selection(1, 17, 1, 17),
        ];
        BracketCommands.selectToBracket.execute(editor, true);
        expect(editor.selections, const [
          Selection(1, 1, 1, 5),
          Selection(1, 8, 1, 13),
          Selection(1, 16, 1, 19),
        ]);

        // cursors to the left of bracket pairs become selections of the entire pair
        editor.selections = const [
          Selection(1, 1, 1, 1),
          Selection(1, 6, 1, 6),
          Selection(1, 14, 1, 14),
        ];
        BracketCommands.selectToBracket.execute(editor, true);
        expect(editor.selections, const [
          Selection(1, 1, 1, 5),
          Selection(1, 8, 1, 13),
          Selection(1, 16, 1, 19),
        ]);

        // cursors just right of a bracket pair become selections of the entire pair
        editor.selections = const [
          Selection(1, 5, 1, 5),
          Selection(1, 13, 1, 13),
          Selection(1, 19, 1, 19),
        ];
        BracketCommands.selectToBracket.execute(editor, true);
        expect(editor.selections, const [
          Selection(1, 5, 1, 1),
          Selection(1, 13, 1, 8),
          Selection(1, 19, 1, 16),
        ]);
      });
    });

    test('Removes brackets', () {
      withBrackets('var x = (3 + (5-7)); y();', (editor) {
        void removeBrackets() =>
            BracketCommands.removeBrackets.execute(editor, null);

        // position before the bracket
        editor.position = const Position(1, 9);
        removeBrackets();
        expect(editor.value, 'var x = 3 + (5-7); y();');
        editor.model.setValue('var x = (3 + (5-7)); y();');

        // position between brackets
        editor.position = const Position(1, 16);
        removeBrackets();
        expect(editor.value, 'var x = (3 + 5-7); y();');
        removeBrackets();
        expect(editor.value, 'var x = 3 + 5-7; y();');
        removeBrackets();
        expect(editor.value, 'var x = 3 + 5-7; y();');
      });
    });
  });
}
