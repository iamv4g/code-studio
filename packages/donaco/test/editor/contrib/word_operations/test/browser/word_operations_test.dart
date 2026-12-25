// Upstream: src/vs/editor/contrib/wordOperations/test/browser/wordOperations.test.ts
import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/browser/core_commands.dart';
import 'package:donaco/src/editor/common/config/editor_options.dart';
import 'package:donaco/src/editor/common/editor_common.dart';
import 'package:donaco/src/editor/common/languages/language_configuration.dart';
import 'package:donaco/src/editor/contrib/word_operations/browser/word_operations.dart';
import 'package:test/test.dart';

import '../../../../test/browser/test_code_editor.dart';
import 'word_test_utils.dart';

void cursorWordLeft(TestCodeEditor editor, {bool inSelectionMode = false}) =>
    (inSelectionMode
            ? WordCommands.cursorWordLeftSelect
            : WordCommands.cursorWordLeft)
        .execute(editor);

void cursorWordAccessibilityLeft(
  TestCodeEditor editor, {
  bool inSelectionMode = false,
}) =>
    (inSelectionMode
            ? WordCommands.cursorWordAccessibilityLeftSelect
            : WordCommands.cursorWordAccessibilityLeft)
        .execute(editor);

void cursorWordAccessibilityRight(
  TestCodeEditor editor, {
  bool inSelectionMode = false,
}) =>
    (inSelectionMode
            ? WordCommands.cursorWordAccessibilityRightSelect
            : WordCommands.cursorWordAccessibilityRight)
        .execute(editor);

void cursorWordStartLeft(
  TestCodeEditor editor, {
  bool inSelectionMode = false,
}) =>
    (inSelectionMode
            ? WordCommands.cursorWordStartLeftSelect
            : WordCommands.cursorWordStartLeft)
        .execute(editor);

void cursorWordEndLeft(TestCodeEditor editor, {bool inSelectionMode = false}) =>
    (inSelectionMode
            ? WordCommands.cursorWordEndLeftSelect
            : WordCommands.cursorWordEndLeft)
        .execute(editor);

void cursorWordRight(TestCodeEditor editor, {bool inSelectionMode = false}) =>
    (inSelectionMode
            ? WordCommands.cursorWordRightSelect
            : WordCommands.cursorWordRight)
        .execute(editor);

void cursorWordEndRight(
  TestCodeEditor editor, {
  bool inSelectionMode = false,
}) =>
    (inSelectionMode
            ? WordCommands.cursorWordEndRightSelect
            : WordCommands.cursorWordEndRight)
        .execute(editor);

void cursorWordStartRight(
  TestCodeEditor editor, {
  bool inSelectionMode = false,
}) =>
    (inSelectionMode
            ? WordCommands.cursorWordStartRightSelect
            : WordCommands.cursorWordStartRight)
        .execute(editor);

void deleteWordLeft(TestCodeEditor editor) =>
    WordCommands.deleteWordLeft.execute(editor);

void deleteWordStartLeft(TestCodeEditor editor) =>
    WordCommands.deleteWordStartLeft.execute(editor);

void deleteWordEndLeft(TestCodeEditor editor) =>
    WordCommands.deleteWordEndLeft.execute(editor);

void deleteWordRight(TestCodeEditor editor) =>
    WordCommands.deleteWordRight.execute(editor);

void deleteWordStartRight(TestCodeEditor editor) =>
    WordCommands.deleteWordStartRight.execute(editor);

void deleteWordEndRight(TestCodeEditor editor) =>
    WordCommands.deleteWordEndRight.execute(editor);

void deleteInsideWord(TestCodeEditor editor, [Object? arguments]) =>
    WordCommands.deleteInsideWord.executeJson(editor, arguments);

/// Runs [action] again and again from [start], and compares where it stopped
/// with the signs `|` in [expected].
void _expectStops(
  List<String> expected,
  Position start,
  void Function(TestCodeEditor editor) action,
  bool Function(TestCodeEditor editor) isDone, {
  bool recordsDeleted = false,
  EditorOptions? options,
}) {
  final marked = expected.join('\n');
  final (text, _) = deserializePipePositions(marked);
  final stops = testRepeatedActionAndExtractPositions(
    text,
    start,
    action,
    // What is deleted behind the cursor tells how far it went.
    (editor) => recordsDeleted
        ? Position(1, text.length - editor.value.length + 1)
        : editor.position,
    isDone,
    options: options,
  );
  expect(serializePipePositions(text, stops), marked);
}

/// What `Intl.Segmenter` finds for Japanese in the text of the tests.
Iterable<WordSegment> _segment(String line) => [
  for (final match in RegExp('これ|は|テスト|です|.').allMatches(line))
    WordSegment(
      segment: match[0]!,
      index: match.start,
      isWordLike: match[0]!.codeUnitAt(0) > 0x3000,
    ),
];

void main() {
  setUp(() {
    WordCharacterClassifier.createSegmenter = (locales) =>
        locales.single == 'ja' ? _segment : null;
  });
  tearDown(() => WordCharacterClassifier.createSegmenter = null);

  test('cursorWordLeft - simple', () {
    _expectStops(
      [
        '|    \t|My |First |Line\t ',
        '|\t|My |Second |Line',
        '|    |Third |Line🐶',
        '|',
        '|1',
      ],
      const Position(1000, 1000),
      (ed) => cursorWordLeft(ed),
      (ed) => ed.position == const Position(1, 1),
    );
  });

  test('cursorWordLeft - with selection', () {
    withTestCodeEditor(
      [
        '    \tMy First Line\t ',
        '\tMy Second Line',
        '    Third Line🐶',
        '',
        '1',
      ].join('\n'),
      (editor) {
        editor.position = const Position(5, 2);
        cursorWordLeft(editor, inSelectionMode: true);
        expect(editor.selection, const Selection(5, 2, 5, 1));
      },
    );
  });

  test('cursorWordLeft - issue #832', () {
    _expectStops(
      ['|   |/* |Just |some   |more   |text |a|+= |3 |+|5-|3 |+ |7 |*/  '],
      const Position(1000, 1000),
      (ed) => cursorWordLeft(ed),
      (ed) => ed.position == const Position(1, 1),
    );
  });

  test(
    'cursorWordLeft - issue #48046: Word selection doesn\'t work as usual',
    () {
      _expectStops(
        ['|deep.|object.|property'],
        const Position(1, 21),
        (ed) => cursorWordLeft(ed),
        (ed) => ed.position == const Position(1, 1),
      );
    },
  );

  test('cursorWordLeft - Recognize words', () {
    _expectStops(
      ['|/* |これ|は|テスト|です |/*'],
      const Position(1000, 1000),
      (ed) => cursorWordLeft(ed, inSelectionMode: true),
      (ed) => ed.position == const Position(1, 1),
      options: EditorOptions(wordSegmenterLocales: ['ja']),
    );
  });

  test('cursorWordLeft - Does not recognize words', () {
    _expectStops(
      ['|/* |これはテストです |/*'],
      const Position(1000, 1000),
      (ed) => cursorWordLeft(ed, inSelectionMode: true),
      (ed) => ed.position == const Position(1, 1),
      options: EditorOptions(wordSegmenterLocales: []),
    );
  });

  test('cursorWordLeft - issue #169904: cursors out of sync', () {
    withTestCodeEditor(
      [
        '.grid1 {',
        '  display: grid;',
        '  grid-template-columns:',
        '    [full-start] minmax(1em, 1fr)',
        '    [main-start] minmax(0, 40em) [main-end]',
        '    minmax(1em, 1fr) [full-end];',
        '}',
        '.grid2 {',
        '  display: grid;',
        '  grid-template-columns:',
        '    [full-start] minmax(1em, 1fr)',
        '    [main-start] minmax(0, 40em) [main-end] minmax(1em, 1fr) [full-end];',
        '}',
      ].join('\n'),
      (editor) {
        editor.selections = const [
          Selection(5, 44, 5, 44),
          Selection(6, 32, 6, 32),
          Selection(12, 44, 12, 44),
          Selection(12, 72, 12, 72),
        ];
        cursorWordLeft(editor);
        expect(editor.selections, const [
          Selection(5, 43, 5, 43),
          Selection(6, 31, 6, 31),
          Selection(12, 43, 12, 43),
          Selection(12, 71, 12, 71),
        ]);
      },
    );
  });

  test('cursorWordLeftSelect - issue #74369: cursorWordLeft and cursorWordLeftSelect do not behave consistently', () {
    _expectStops(
      ['|this.|is.|a.|test'],
      const Position(1, 15),
      (ed) => cursorWordLeft(ed, inSelectionMode: true),
      (ed) => ed.position == const Position(1, 1),
    );
  });

  test('cursorWordStartLeft', () {
    // This is the behaviour observed in Visual Studio, please do not touch test
    _expectStops(
      ['|   |/* |Just |some   |more   |text |a|+= |3 |+|5|-|3 |+ |7 |*/  '],
      const Position(1000, 1000),
      (ed) => cursorWordStartLeft(ed),
      (ed) => ed.position == const Position(1, 1),
    );
  });

  test('cursorWordStartLeft - issue #51119: regression makes VS compatibility impossible', () {
    // This is the behaviour observed in Visual Studio, please do not touch test
    _expectStops(
      ['|this|.|is|.|a|.|test'],
      const Position(1000, 1000),
      (ed) => cursorWordStartLeft(ed),
      (ed) => ed.position == const Position(1, 1),
    );
  });

  test(
    'issue #51275 - cursorWordStartLeft does not push undo/redo stack element',
    () {
      void type(TestCodeEditor editor, String text) {
        for (final char in text.split('')) {
          editor.viewModel.type(char, kKeyboardSource);
        }
      }

      withTestCodeEditor('', (editor) {
        type(editor, 'foo bar baz');
        expect(editor.value, 'foo bar baz');

        cursorWordStartLeft(editor);
        cursorWordStartLeft(editor);
        type(editor, 'q');
        expect(editor.value, 'foo qbar baz');

        CoreEditingCommands.undo.execute(editor);
        expect(editor.value, 'foo bar baz');
      });
    },
  );

  test('cursorWordEndLeft', () {
    _expectStops(
      ['|   /*| Just| some|   more|   text| a|+=| 3| +|5|-|3| +| 7| */|  '],
      const Position(1000, 1000),
      (ed) => cursorWordEndLeft(ed),
      (ed) => ed.position == const Position(1, 1),
    );
  });

  test('cursorWordRight - simple', () {
    _expectStops(
      [
        '    \tMy| First| Line|\t |',
        '\tMy| Second| Line|',
        '    Third| Line🐶|',
        '|',
        '1|',
      ],
      const Position(1, 1),
      (ed) => cursorWordRight(ed),
      (ed) => ed.position == const Position(5, 2),
    );
  });

  test('cursorWordRight - selection', () {
    withTestCodeEditor(
      [
        '    \tMy First Line\t ',
        '\tMy Second Line',
        '    Third Line🐶',
        '',
        '1',
      ].join('\n'),
      (editor) {
        editor.position = const Position(1, 1);
        cursorWordRight(editor, inSelectionMode: true);
        expect(editor.selection, const Selection(1, 1, 1, 8));
      },
    );
  });

  test('cursorWordRight - issue #832', () {
    _expectStops(
      ['   /*| Just| some|   more|   text| a|+=| 3| +5|-3| +| 7| */|  |'],
      const Position(1, 1),
      (ed) => cursorWordRight(ed),
      (ed) => ed.position == const Position(1, 50),
    );
  });

  test('cursorWordRight - issue #41199', () {
    _expectStops(
      ['console|.log|(err|)|'],
      const Position(1, 1),
      (ed) => cursorWordRight(ed),
      (ed) => ed.position == const Position(1, 17),
    );
  });

  test('cursorWordRight - Recognize words', () {
    _expectStops(
      ['/*| これ|は|テスト|です|/*|'],
      const Position(1, 1),
      (ed) => cursorWordRight(ed),
      (ed) => ed.position == const Position(1, 14),
      options: EditorOptions(wordSegmenterLocales: ['ja']),
    );
  });

  test('cursorWordRight - Does not recognize words', () {
    _expectStops(
      ['/*| これはテストです|/*|'],
      const Position(1, 1),
      (ed) => cursorWordRight(ed),
      (ed) => ed.position == const Position(1, 14),
      options: EditorOptions(wordSegmenterLocales: []),
    );
  });

  test('moveWordEndRight', () {
    _expectStops(
      ['   /*| Just| some|   more|   text| a|+=| 3| +5|-3| +| 7| */|  |'],
      const Position(1, 1),
      (ed) => cursorWordEndRight(ed),
      (ed) => ed.position == const Position(1, 50),
    );
  });

  test('moveWordStartRight', () {
    // This is the behaviour observed in Visual Studio, please do not touch test
    _expectStops(
      ['   |/* |Just |some   |more   |text |a|+= |3 |+|5|-|3 |+ |7 |*/  |'],
      const Position(1, 1),
      (ed) => cursorWordStartRight(ed),
      (ed) => ed.position == const Position(1, 50),
    );
  });

  test('issue #51119: cursorWordStartRight regression makes VS compatibility impossible', () {
    // This is the behaviour observed in Visual Studio, please do not touch test
    _expectStops(
      ['this|.|is|.|a|.|test|'],
      const Position(1, 1),
      (ed) => cursorWordStartRight(ed),
      (ed) => ed.position == const Position(1, 15),
    );
  });

  test('issue #64810: cursorWordStartRight skips first word after newline', () {
    // This is the behaviour observed in Visual Studio, please do not touch test
    _expectStops(
      ['Hello |World|', '|Hei |mailman|'],
      const Position(1, 1),
      (ed) => cursorWordStartRight(ed),
      (ed) => ed.position == const Position(2, 12),
    );
  });

  test('cursorWordAccessibilityLeft', () {
    _expectStops(
      ['|   /* |Just |some   |more   |text |a+= |3 +|5-|3 + |7 */  '],
      const Position(1000, 1000),
      (ed) => cursorWordAccessibilityLeft(ed),
      (ed) => ed.position == const Position(1, 1),
    );
  });

  test('cursorWordAccessibilityRight', () {
    _expectStops(
      ['   /* |Just |some   |more   |text |a+= |3 +|5-|3 + |7 */  |'],
      const Position(1, 1),
      (ed) => cursorWordAccessibilityRight(ed),
      (ed) => ed.position == const Position(1, 50),
    );
  });

  test('deleteWordLeft for non-empty selection', () {
    withTestCodeEditor(
      [
        '    \tMy First Line\t ',
        '\tMy Second Line',
        '    Third Line🐶',
        '',
        '1',
      ].join('\n'),
      (editor) {
        editor.selection = const Selection(3, 7, 3, 9);
        deleteWordLeft(editor);
        expect(editor.model.getLineContent(3), '    Thd Line🐶');
        expect(editor.position, const Position(3, 7));
      },
    );
  });

  test('deleteWordLeft for cursor at beginning of document', () {
    withTestCodeEditor(
      [
        '    \tMy First Line\t ',
        '\tMy Second Line',
        '    Third Line🐶',
        '',
        '1',
      ].join('\n'),
      (editor) {
        editor.position = const Position(1, 1);
        deleteWordLeft(editor);
        expect(editor.model.getLineContent(1), '    \tMy First Line\t ');
        expect(editor.position, const Position(1, 1));
      },
    );
  });

  test('deleteWordLeft for cursor at end of whitespace', () {
    withTestCodeEditor(
      [
        '    \tMy First Line\t ',
        '\tMy Second Line',
        '    Third Line🐶',
        '',
        '1',
      ].join('\n'),
      (editor) {
        editor.position = const Position(3, 11);
        deleteWordLeft(editor);
        expect(editor.model.getLineContent(3), '    Line🐶');
        expect(editor.position, const Position(3, 5));
      },
    );
  });

  test('deleteWordLeft for cursor just behind a word', () {
    withTestCodeEditor(
      [
        '    \tMy First Line\t ',
        '\tMy Second Line',
        '    Third Line🐶',
        '',
        '1',
      ].join('\n'),
      (editor) {
        editor.position = const Position(2, 11);
        deleteWordLeft(editor);
        expect(editor.model.getLineContent(2), '\tMy  Line');
        expect(editor.position, const Position(2, 5));
      },
    );
  });

  test('deleteWordLeft for cursor inside of a word', () {
    withTestCodeEditor(
      [
        '    \tMy First Line\t ',
        '\tMy Second Line',
        '    Third Line🐶',
        '',
        '1',
      ].join('\n'),
      (editor) {
        editor.position = const Position(1, 12);
        deleteWordLeft(editor);
        expect(editor.model.getLineContent(1), '    \tMy st Line\t ');
        expect(editor.position, const Position(1, 9));
      },
    );
  });

  test('deleteWordRight for non-empty selection', () {
    withTestCodeEditor(
      [
        '    \tMy First Line\t ',
        '\tMy Second Line',
        '    Third Line🐶',
        '',
        '1',
      ].join('\n'),
      (editor) {
        editor.selection = const Selection(3, 7, 3, 9);
        deleteWordRight(editor);
        expect(editor.model.getLineContent(3), '    Thd Line🐶');
        expect(editor.position, const Position(3, 7));
      },
    );
  });

  test('deleteWordRight for cursor at end of document', () {
    withTestCodeEditor(
      [
        '    \tMy First Line\t ',
        '\tMy Second Line',
        '    Third Line🐶',
        '',
        '1',
      ].join('\n'),
      (editor) {
        editor.position = const Position(5, 3);
        deleteWordRight(editor);
        expect(editor.model.getLineContent(5), '1');
        expect(editor.position, const Position(5, 2));
      },
    );
  });

  test('deleteWordRight for cursor at beggining of whitespace', () {
    withTestCodeEditor(
      [
        '    \tMy First Line\t ',
        '\tMy Second Line',
        '    Third Line🐶',
        '',
        '1',
      ].join('\n'),
      (editor) {
        editor.position = const Position(3, 1);
        deleteWordRight(editor);
        expect(editor.model.getLineContent(3), 'Third Line🐶');
        expect(editor.position, const Position(3, 1));
      },
    );
  });

  test('deleteWordRight for cursor just before a word', () {
    withTestCodeEditor(
      [
        '    \tMy First Line\t ',
        '\tMy Second Line',
        '    Third Line🐶',
        '',
        '1',
      ].join('\n'),
      (editor) {
        editor.position = const Position(2, 5);
        deleteWordRight(editor);
        expect(editor.model.getLineContent(2), '\tMy  Line');
        expect(editor.position, const Position(2, 5));
      },
    );
  });

  test('deleteWordRight for cursor inside of a word', () {
    withTestCodeEditor(
      [
        '    \tMy First Line\t ',
        '\tMy Second Line',
        '    Third Line🐶',
        '',
        '1',
      ].join('\n'),
      (editor) {
        editor.position = const Position(1, 11);
        deleteWordRight(editor);
        expect(editor.model.getLineContent(1), '    \tMy Fi Line\t ');
        expect(editor.position, const Position(1, 11));
      },
    );
  });

  test('deleteWordLeft - issue #832', () {
    _expectStops(
      ['|   |/* |Just |some |text |a|+= |3 |+|5 |*/|  '],
      const Position(1000, 10000),
      (ed) => deleteWordLeft(ed),
      (ed) => ed.value.isEmpty,
    );
  });

  test('deleteWordStartLeft', () {
    _expectStops(
      ['|   |/* |Just |some |text |a|+= |3 |+|5 |*/  '],
      const Position(1000, 10000),
      (ed) => deleteWordStartLeft(ed),
      (ed) => ed.value.isEmpty,
    );
  });

  test('deleteWordEndLeft', () {
    _expectStops(
      ['|   /*| Just| some| text| a|+=| 3| +|5| */|  '],
      const Position(1000, 10000),
      (ed) => deleteWordEndLeft(ed),
      (ed) => ed.value.isEmpty,
    );
  });

  test('deleteWordLeft - issue #24947', () {
    withTestCodeEditor(['{', '}'].join('\n'), (editor) {
      editor.position = const Position(2, 1);
      deleteWordLeft(editor);
      expect(editor.model.getLineContent(1), '{}');
    });
    withTestCodeEditor(['{', '}'].join('\n'), (editor) {
      editor.position = const Position(2, 1);
      deleteWordStartLeft(editor);
      expect(editor.model.getLineContent(1), '{}');
    });
    withTestCodeEditor(['{', '}'].join('\n'), (editor) {
      editor.position = const Position(2, 1);
      deleteWordEndLeft(editor);
      expect(editor.model.getLineContent(1), '{}');
    });
  });

  test('deleteWordRight - issue #832', () {
    _expectStops(
      ['   |/*| |Just| |some| |text| |a|+=| |3| |+|5|-|3| |*/|  |'],
      const Position(1, 1),
      (ed) => deleteWordRight(ed),
      (ed) => ed.value.isEmpty,
      recordsDeleted: true,
    );
  });

  test('deleteWordRight - issue #3882', () {
    withTestCodeEditor(
      ['public void Add( int x,', '                 int y )'].join('\n'),
      (editor) {
        editor.position = const Position(1, 24);
        deleteWordRight(editor);
        expect(
          editor.model.getLineContent(1),
          'public void Add( int x,int y )',
        );
      },
    );
  });

  test('deleteWordStartRight - issue #3882', () {
    withTestCodeEditor(
      ['public void Add( int x,', '                 int y )'].join('\n'),
      (editor) {
        editor.position = const Position(1, 24);
        deleteWordStartRight(editor);
        expect(
          editor.model.getLineContent(1),
          'public void Add( int x,int y )',
        );
      },
    );
  });

  test('deleteWordEndRight - issue #3882', () {
    withTestCodeEditor(
      ['public void Add( int x,', '                 int y )'].join('\n'),
      (editor) {
        editor.position = const Position(1, 24);
        deleteWordEndRight(editor);
        expect(
          editor.model.getLineContent(1),
          'public void Add( int x,int y )',
        );
      },
    );
  });

  test('deleteWordStartRight', () {
    _expectStops(
      ['   |/* |Just |some |text |a|+= |3 |+|5|-|3 |*/  |'],
      const Position(1, 1),
      (ed) => deleteWordStartRight(ed),
      (ed) => ed.value.isEmpty,
      recordsDeleted: true,
    );
  });

  test('deleteWordEndRight', () {
    _expectStops(
      ['   /*| Just| some| text| a|+=| 3| +|5|-|3| */|  |'],
      const Position(1, 1),
      (ed) => deleteWordEndRight(ed),
      (ed) => ed.value.isEmpty,
      recordsDeleted: true,
    );
  });

  test('deleteWordRight - issue #3882 (1): Ctrl+Delete removing entire line when used at the end of line', () {
    withTestCodeEditor(['A line with text.', '   And another one'].join('\n'), (
      editor,
    ) {
      editor.position = const Position(1, 18);
      deleteWordRight(editor);
      expect(
        editor.model.getLineContent(1),
        'A line with text.And another one',
      );
    });
  });

  test('deleteWordLeft - issue #3882 (2): Ctrl+Delete removing entire line when used at the end of line', () {
    withTestCodeEditor(['A line with text.', '   And another one'].join('\n'), (
      editor,
    ) {
      editor.position = const Position(2, 1);
      deleteWordLeft(editor);
      expect(
        editor.model.getLineContent(1),
        'A line with text.   And another one',
      );
    });
  });

  test('deleteWordLeft - issue #91855: Matching (quote, bracket, paren) doesn\'t get deleted when hitting Ctrl+Backspace', () {
    withTestCodeEditor(
      'a ""',
      configuration: const LanguageConfiguration(
        autoClosingPairs: [AutoClosingPairConditional(open: '"', close: '"')],
      ),
      options: EditorOptions(autoClosingDelete: .always),
      (editor) {
        editor.position = const Position(1, 4);
        deleteWordLeft(editor);
        expect(editor.model.getLineContent(1), 'a ');
      },
    );
  });

  test('deleteInsideWord - empty line', () {
    withTestCodeEditor(['Line1', '', 'Line2'].join('\n'), (editor) {
      editor.position = const Position(2, 1);
      deleteInsideWord(editor);
      expect(editor.value, 'Line1\nLine2');
    });
  });

  test('deleteInsideWord - in whitespace 1', () {
    withTestCodeEditor(['Just  some text.'].join('\n'), (editor) {
      editor.position = const Position(1, 6);
      deleteInsideWord(editor);
      expect(editor.value, 'Justsome text.');
    });
  });

  test('deleteInsideWord - in whitespace 2', () {
    withTestCodeEditor(['Just     some text.'].join('\n'), (editor) {
      editor.position = const Position(1, 6);
      deleteInsideWord(editor);
      expect(editor.value, 'Justsome text.');
    });
  });

  test('deleteInsideWord - in whitespace 3', () {
    withTestCodeEditor(['Just     "some text.'].join('\n'), (editor) {
      editor.position = const Position(1, 6);
      deleteInsideWord(editor);
      expect(editor.value, 'Just"some text.');
      deleteInsideWord(editor);
      expect(editor.value, '"some text.');
      deleteInsideWord(editor);
      expect(editor.value, 'some text.');
      deleteInsideWord(editor);
      expect(editor.value, 'text.');
      deleteInsideWord(editor);
      expect(editor.value, '.');
      deleteInsideWord(editor);
      expect(editor.value, '');
      deleteInsideWord(editor);
      expect(editor.value, '');
    });
  });

  test('deleteInsideWord - in non-words', () {
    withTestCodeEditor(['x=3+4+5+6'].join('\n'), (editor) {
      editor.position = const Position(1, 7);
      deleteInsideWord(editor);
      expect(editor.value, 'x=3+45+6');
      deleteInsideWord(editor);
      expect(editor.value, 'x=3++6');
      deleteInsideWord(editor);
      expect(editor.value, 'x=36');
      deleteInsideWord(editor);
      expect(editor.value, 'x=');
      deleteInsideWord(editor);
      expect(editor.value, 'x');
      deleteInsideWord(editor);
      expect(editor.value, '');
      deleteInsideWord(editor);
      expect(editor.value, '');
    });
  });

  test('deleteInsideWord - in words 1', () {
    withTestCodeEditor(['This is interesting'].join('\n'), (editor) {
      editor.position = const Position(1, 7);
      deleteInsideWord(editor);
      expect(editor.value, 'This interesting');
      deleteInsideWord(editor);
      expect(editor.value, 'This');
      deleteInsideWord(editor);
      expect(editor.value, '');
      deleteInsideWord(editor);
      expect(editor.value, '');
    });
  });

  test('deleteInsideWord - in words 2', () {
    withTestCodeEditor(['This  is  interesting'].join('\n'), (editor) {
      editor.position = const Position(1, 7);
      deleteInsideWord(editor);
      expect(editor.value, 'This  interesting');
      deleteInsideWord(editor);
      expect(editor.value, 'This');
      deleteInsideWord(editor);
      expect(editor.value, '');
      deleteInsideWord(editor);
      expect(editor.value, '');
    });
  });

  test(
    'deleteInsideWord - onlyWord: does not delete whitespace before last word',
    () {
      withTestCodeEditor(['hello world'].join('\n'), (editor) {
        editor.position = const Position(1, 9);
        deleteInsideWord(editor, {'onlyWord': true});
        expect(editor.value, 'hello ');
      });
    },
  );

  test(
    'deleteInsideWord - onlyWord: deletes just the word (leaves double spaces)',
    () {
      withTestCodeEditor(['This is interesting'].join('\n'), (editor) {
        editor.position = const Position(1, 7);
        deleteInsideWord(editor, {'onlyWord': true});
        expect(editor.value, 'This  interesting');
      });
    },
  );
}
