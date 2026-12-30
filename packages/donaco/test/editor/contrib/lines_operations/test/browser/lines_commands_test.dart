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
  'editor.action.deleteLines': (' a', Position(1, 2)),
  'deleteAllLeft': (' a\nb', Position(2, 1)),
  'deleteAllRight': (' a\n ', Position(2, 2)),
  'editor.action.joinLines': (' a\n b', Position(2, 3)),
  'editor.action.reverseLines': (' b\n a', Position(1, 2)),
  'editor.action.removeDuplicateLines': (' a\n b', Position(2, 2)),
  'editor.action.transpose': (' a\nb ', Position(2, 3)),
  'editor.action.trimTrailingWhitespace': (' a\n b', Position(2, 2)),
  'editor.action.transformToUppercase': (' a\n B', Position(2, 2)),
  'editor.action.transformToLowercase': (' a\n b', Position(2, 2)),
  'editor.action.transformToTitlecase': (' a\n B', Position(2, 2)),
  'editor.action.transformToSnakecase': (' a\n b', Position(2, 2)),
  'editor.action.transformToCamelcase': (' a\n b', Position(2, 2)),
  'editor.action.transformToPascalcase': (' a\n B', Position(2, 2)),
  'editor.action.transformToKebabcase': (' a\n b', Position(2, 2)),
  'editor.action.sortLinesAscending': (' a\n b', Position(2, 2)),
  // The text is selected.
  'editor.action.sortLinesDescending': (' b\n a', Position(2, 4)),
};

/// Those after which typing goes on in the same step to undo.
const _kGoesOn = {
  'editor.action.insertLineBefore',
  'editor.action.insertLineAfter',
  // The lines are in order.
  'editor.action.sortLinesAscending',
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
  (
    KeyPress(.keyK, ctrlCmd: true, shift: true),
    'editor.action.deleteLines',
    mac: null,
    linux: null,
  ),
  // The same place on all systems, with Cmd on a Mac.
  (
    KeyPress(.bracketRight, ctrlCmd: true),
    'editor.action.indentLines',
    mac: null,
    linux: null,
  ),
  (
    KeyPress(.bracketLeft, ctrlCmd: true),
    'editor.action.outdentLines',
    mac: null,
    linux: null,
  ),
  (
    KeyPress(.keyK, ctrlCmd: true, then: KeyPress(.keyX, ctrlCmd: true)),
    'editor.action.trimTrailingWhitespace',
    mac: null,
    linux: null,
  ),
];

/// Those that have a key only on macOS.
final _kMacKeys = {
  const KeyPress(.backspace, ctrlCmd: true): 'deleteAllLeft',
  const KeyPress(.keyK, winCtrl: true): 'deleteAllRight',
  const KeyPress(.delete, ctrlCmd: true): 'deleteAllRight',
  const KeyPress(.keyJ, winCtrl: true): 'editor.action.joinLines',
};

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
        expect(editor.executed, [
          if (id != 'editor.action.sortLinesAscending') id,
        ]);
        final result = editor.value;
        type(editor);

        // Without steps that change nothing.
        final values = <String>[];
        while (editor.model.canUndo) {
          final before = editor.value;
          editor.model.undo();
          if (editor.value != before) values.add(editor.value);
        }
        expect(values, [
          if (!_kGoesOn.contains(id)) result,
          if (result != ' ax\n b') ' ax\n b',
          ' a\n b',
        ], reason: id);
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

  test('a selection that ends where another one takes the indentation', () {
    withTestCodeEditor(
      ' x\n\n    begin\n    end\n  end\n    begin',
      options: EditorOptions(
        autoIndent: .full,
        multiCursorMergeOverlapping: false,
      ),
      configuration: LanguageConfiguration(
        indentationRules: IndentationRule(
          decreaseIndentPattern: RegExp(r'^\s*end'),
          increaseIndentPattern: RegExp(r'begin$'),
        ),
      ),
      (editor) {
        editor.selections = const [
          Selection(4, 1, 6, 3),
          Selection(2, 1, 4, 3),
        ];
        LinesCommands.moveLinesUp.execute(editor);
        expect(editor.value, '\nend\n x\nend\nbegin\n    begin');
        // The end of the second one stays before the first character, as upstream.
        expect(editor.selections, const [
          Selection(2, 1, 5, 2),
          Selection(1, 1, 2, 1),
        ]);
      },
    );
  });

  test('only the last line says where a selection ends that loses it', () {
    withTestCodeEditor(
      'begin\n    begin\n        a\n    b',
      options: EditorOptions(autoIndent: .full),
      configuration: LanguageConfiguration(
        indentationRules: IndentationRule(
          decreaseIndentPattern: RegExp(r'^\s*end'),
          increaseIndentPattern: RegExp(r'begin$'),
        ),
      ),
      (editor) {
        editor.selections = const [Selection(3, 1, 4, 3)];
        LinesCommands.moveLinesUp.execute(editor);
        expect(editor.value, 'begin\n    a\nb\n    begin');
        // Behind the first character, as upstream.
        expect(editor.selections, const [Selection(2, 1, 3, 2)]);
      },
    );
  });

  test('an indentation is never less than nothing', () {
    for (final insertSpaces in [true, false]) {
      expect(generateIndent(-3, 4, insertSpaces: insertSpaces), '');
      expect(generateIndent(0, 4, insertSpaces: insertSpaces), '');
    }
    expect(generateIndent(6, 4, insertSpaces: false), '\t  ');
  });

  /// What [command] makes of [text], with or without selections inside of others.
  (String, List<Selection>) run(
    LineEditsCommand command,
    String text,
    List<Selection> selections, {
    bool merges = true,
  }) {
    late (String, List<Selection>) result;
    withTestCodeEditor(
      text,
      options: EditorOptions(multiCursorMergeOverlapping: merges),
      (editor) {
        editor.selections = selections;
        command.execute(editor);
        result = (editor.value, editor.selections);
      },
    );
    return result;
  }

  // From here to the letters VS Code does something else, see port/notes/cursor.md.
  test('a selection inside of another one does not end it', () {
    const selections = [Selection(1, 1, 5, 2), Selection(2, 1, 3, 2)];
    var (text, _) = run(
      LinesCommands.deleteLines,
      '1\n2\n3\n4\n5\n6',
      selections,
      merges: false,
    );
    expect(text, '6');
    (text, _) = run(
      LinesCommands.joinLines,
      '1\n2\n3\n4\n5\n6',
      selections,
      merges: false,
    );
    expect(text, '1 2 3 4 5\n6');
  });

  test('words in two lines after each other are joined', () {
    final (text, selections) = run(
      LinesCommands.joinLines,
      'aa\nbb\ncc',
      const [Selection(1, 1, 1, 3), Selection(2, 1, 2, 3)],
    );
    expect(text, 'aa bb\ncc');
    expect(selections, const [Selection(1, 1, 1, 6)]);
  });

  test('cursors go with the text when lines before them go away', () {
    var (text, selections) = run(
      LinesCommands.deleteAllRight,
      'a\nb\nc\nd\ne\nf',
      const [
        Selection(5, 2, 5, 2),
        Selection(1, 2, 1, 2),
        Selection(2, 2, 2, 2),
      ],
    );
    expect(text, 'abc\nd\nef');
    expect(selections, const [
      Selection(3, 2, 3, 2),
      Selection(1, 2, 1, 2),
      Selection(1, 3, 1, 3),
    ]);

    (text, selections) = run(
      LinesCommands.deleteAllLeft,
      'a\nb\nc\nd\ne',
      const [Selection(1, 2, 3, 1), Selection(5, 2, 5, 2)],
    );
    expect(text, 'c\nd\n');
    expect(selections, const [Selection(1, 1, 1, 1), Selection(3, 1, 3, 1)]);

    (text, selections) = run(
      LinesCommands.deleteDuplicateLines,
      'a\na\nx\nb\nb\nc',
      const [Selection(4, 1, 6, 2), Selection(1, 1, 2, 2)],
    );
    expect(text, 'a\nx\nb\nc');
    expect(selections, const [Selection(3, 1, 4, 2), Selection(1, 1, 1, 2)]);
  });

  test('selections with a line in common are one block', () {
    const both = [Selection(3, 2, 4, 2), Selection(1, 1, 3, 1)];
    const touching = [Selection(3, 2, 4, 2), Selection(1, 1, 3, 2)];
    var (text, selections) = run(
      LinesCommands.reverseLines,
      '1\n2\n3\n4',
      both,
    );
    expect(text, '2\n1\n4\n3');
    expect(selections, const [Selection(4, 2, 3, 2), Selection(2, 1, 3, 1)]);

    (text, selections) = run(
      LinesCommands.reverseLines,
      '1\n2\n3\n4\n5',
      touching,
    );
    expect(text, '4\n3\n2\n1\n5');

    (text, selections) = run(
      LinesCommands.deleteDuplicateLines,
      'a\nb\na\nb\na',
      [...touching],
    );
    expect(text, 'a\nb\na');
    expect(selections, const [Selection(1, 1, 2, 2)]);

    // Two cursors in one line are as one: all of the text.
    (text, selections) = run(LinesCommands.reverseLines, '1x\n2\n3', const [
      Selection(1, 1, 1, 1),
      Selection(1, 3, 1, 3),
    ]);
    expect(text, '3\n2\n1x');
    expect(selections, const [Selection(3, 1, 3, 1), Selection(3, 3, 3, 3)]);
  });

  test('what is selected does not turn around when lines are joined', () {
    // Upstream counts the white space that goes away.
    for (final (text, selection, joined, expected) in const [
      (
        'hello\n        world',
        Selection(1, 3, 2, 1),
        'hello world',
        Selection(1, 3, 1, 7),
      ),
      (
        'hello\n        world',
        Selection(1, 3, 2, 10),
        'hello world',
        Selection(1, 3, 1, 8),
      ),
      (
        'hello\n    \nx',
        Selection(1, 3, 2, 1),
        'hello\nx',
        Selection(1, 3, 1, 6),
      ),
      (
        'hello   \n world',
        Selection(1, 9, 2, 1),
        'hello world',
        Selection(1, 7, 1, 7),
      ),
    ]) {
      final (value, selections) = run(LinesCommands.joinLines, text, [
        selection,
      ]);
      expect(value, joined);
      expect(selections, [expected]);
    }
  });

  test('white space at the end of joined lines, wherever it comes from', () {
    for (final (text, joined, column) in [
      ('a \u00a0\t\n  b', 'a b', 3),
      ('a\u00a0\nb', 'a\u00a0 b', 3),
      ('a\u0085 \nb', 'a\u0085 b', 4),
      (' \nb', ' b', 2),
      ('\n b', 'b', 1),
      ('a\n \t', 'a', 2),
    ]) {
      final (value, selections) = run(LinesCommands.joinLines, text, const [
        Selection(1, 1, 1, 1),
      ]);
      expect(value, joined);
      expect(selections.single.position, Position(1, column), reason: text);
    }
    // The second line is nothing but white space for JavaScript.
    final (value, _) = run(LinesCommands.joinLines, 'a \n\u00a0 \nb', const [
      Selection(1, 1, 3, 1),
    ]);
    expect(value, 'a b');
  });

  test('a character of more than one unit is transposed as a whole', () {
    for (final (text, column, result, newColumn) in [
      ('x😀y', 2, '😀xy', 4),
      ('x😀y', 4, 'xy😀', 5),
      ('e\u0302a', 3, 'ae\u0302', 4),
      // The lower case of İ.
      ('-i\u0307', 2, 'i\u0307-', 4),
      ('😀', 1, '😀', 3),
    ]) {
      withTestCodeEditor(text, (editor) {
        editor.position = Position(1, column);
        LinesCommands.transposeLetters.execute(editor);
        expect(editor.value, result);
        expect(editor.position, Position(1, newColumn));
      });
    }
  });

  test('a line break of two units is transposed as a whole', () {
    withTestCodeEditor('ab\r\ncd', (editor) {
      editor.position = const Position(1, 3);
      LinesCommands.transposeLetters.execute(editor);
      expect(editor.value, 'a\r\nbcd');
      expect(editor.position, const Position(2, 2));
    });
  });

  test('a selection stays when letters are transposed', () {
    withTestCodeEditor('abcd\nabcd', (editor) {
      editor.selections = const [Selection(1, 1, 1, 3), Selection(2, 3, 2, 3)];
      LinesCommands.transposeLetters.execute(editor);
      expect(editor.value, 'abcd\nacbd');
      expect(editor.selections, const [
        Selection(1, 1, 1, 3),
        Selection(2, 4, 2, 4),
      ]);
    });
  });

  test('white space goes away, in strings as the setting says', () {
    const languageId = 'withoutTokensYet';
    final registration = tokenizationRegistry.register(
      languageId,
      TestTokenizationSupport((_, _) => throw UnimplementedError()),
    );
    addTearDown(registration.dispose);
    for (final (arguments, setting, expected) in [
      (null, null, 'a\nb\nc'),
      ({'reason': 'auto-save'}, null, 'a  \nb \nc'),
      ({'reason': 'other'}, true, 'a\nb\nc'),
      // The text has no tokens yet, so that it could be in a string.
      (null, false, 'a  \nb  \nc'),
      (null, 0, 'a  \nb  \nc'),
    ]) {
      withTestCodeEditor('a  \nb  \nc', languageId: languageId, (editor) {
        if (setting != null) {
          editor.settings['files.trimTrailingWhitespaceInRegexAndStrings'] =
              setting;
        }
        editor.selections = const [
          Selection(1, 4, 1, 4),
          Selection(2, 3, 2, 3),
        ];
        LinesCommands.trimTrailingWhitespace.executeJson(editor, arguments);
        expect(editor.value, expected, reason: '$arguments $setting');
        expect(editor.selections, hasLength(2));
      });
    }
  });

  test('the view follows the cursors only when lines are deleted', () {
    for (final command in LinesCommands.all.whereType<LineEditsCommand>()) {
      withTestCodeEditor('a\nb', (editor) {
        command.execute(editor);
        expect(editor.viewModel.revealed, [
          if (command == LinesCommands.deleteLines)
            ('all', kProgramSource, horizontally: true, minimally: false),
        ], reason: command.id);
      });
    }
  });

  test('nothing is deleted in an empty text', () {
    for (final command in [
      LinesCommands.deleteLines,
      LinesCommands.deleteDuplicateLines,
    ]) {
      withTestCodeEditor('', (editor) {
        command.execute(editor);
        expect(editor.model.canUndo, isFalse);
      });
    }
  });

  test('two cursors in a word change its case once', () {
    withTestCodeEditor('hello world\nhello world', (editor) {
      editor.selections = const [
        Selection(2, 8, 2, 8),
        Selection(1, 2, 1, 2),
        Selection(1, 4, 1, 4),
        // From the middle of a word on.
        Selection(1, 9, 1, 12),
        Selection(1, 8, 1, 8),
      ];
      LinesCommands.toUpperCase.execute(editor);
      expect(editor.value, 'HELLO WORLD\nhello WORLD');
    });
  });

  test('a case with more letters moves the cursors behind it', () {
    withTestCodeEditor('straße ﬁx ß', (editor) {
      editor.selections = const [
        Selection(1, 1, 1, 7),
        Selection(1, 8, 1, 10),
        Selection(1, 11, 1, 12),
      ];
      LinesCommands.toUpperCase.execute(editor);
      expect(editor.value, 'STRASSE FIX SS');
      expect(editor.selections, const [
        Selection(1, 1, 1, 8),
        Selection(1, 9, 1, 12),
        Selection(1, 13, 1, 15),
      ]);
    });
  });

  test('kebab case has a dash for every underscore between letters', () {
    withTestCodeEditor('a_b_c __init__ aB_c', (editor) {
      editor.selection = const Selection(1, 1, 1, 20);
      LinesCommands.toKebabCase.execute(editor);
      // Upstream: `a-b_c _-init-_ a-b-c`.
      expect(editor.value, 'a-b-c _-init-_ a-b-c');
    });
  });

  test('of several selections only those with something to sort change', () {
    withTestCodeEditor('b\na\n-\nc\nd', (editor) {
      const selections = [Selection(4, 1, 5, 2), Selection(1, 1, 2, 2)];
      editor.selections = selections;
      LinesCommands.sortLinesAscending.execute(editor);
      // VS Code does nothing at all.
      expect(editor.value, 'a\nb\n-\nc\nd');
      expect(editor.selections, selections);
    });
  });

  test('selections with a line in common are sorted together', () {
    withTestCodeEditor('d\nc\nb\na\n-', (editor) {
      editor.selections = const [Selection(3, 2, 4, 2), Selection(1, 1, 3, 1)];
      LinesCommands.sortLinesAscending.execute(editor);
      expect(editor.value, 'c\nd\na\nb\n-');

      // Now both have the third line.
      editor.selections = const [Selection(3, 2, 4, 2), Selection(1, 1, 3, 2)];
      LinesCommands.sortLinesAscending.execute(editor);
      expect(editor.value, 'a\nb\nc\nd\n-');
    });
  });

  test('several cursors in one line sort the text', () {
    withTestCodeEditor('b\na', (editor) {
      editor.selections = const [Selection(1, 1, 1, 1), Selection(1, 2, 1, 2)];
      LinesCommands.sortLinesAscending.execute(editor);
      expect(editor.value, 'a\nb');
      expect(editor.selections, const [Selection(1, 1, 2, 2)]);
    });
  });

  test('to sort what is in order does not end the step to undo', () {
    withTestCodeEditor('a\nb', (editor) {
      editor.viewModel.type('x');
      LinesCommands.sortLinesDescending.execute(editor);
      expect(editor.value, 'xa\nb');
      editor.viewModel.type('y');
      editor.model.undo();
      expect(editor.value, 'a\nb');
    });
  });

  test('an application can give another order', () {
    withTestCodeEditor('10\n9\n1', (editor) {
      SortLinesEditorCommand(
        'sortNumbers',
        isDescending: false,
        compare: (a, b) => int.parse(a) - int.parse(b),
      ).execute(editor);
      expect(editor.value, '1\n9\n10');
      LinesCommands.sortLinesAscending.execute(editor);
      expect(editor.value, '1\n10\n9');
    });
  });

  test('lines that are equal by the order stay in theirs', () {
    withTestCodeEditor('b\ne\u0301\n\u00e9\na', (editor) {
      LinesCommands.sortLinesAscending.execute(editor);
      expect(editor.value, 'a\nb\ne\u0301\n\u00e9');
      LinesCommands.sortLinesDescending.execute(editor);
      expect(editor.value, '\u00e9\ne\u0301\nb\na');
    });
  });

  test('the first of two keys waits for the second one alone', () {
    final previous = operatingSystem;
    addTearDown(() => operatingSystem = previous);
    const first = KeyPress(.keyK, ctrlCmd: true);
    withTestCodeEditor('', (editor) {
      KeyBinding? find(KeyPress keys) =>
          findKeyBinding(LinesCommands.keyBindings, keys, editor);
      for (final system in OperatingSystem.values) {
        operatingSystem = system;
        expect(find(first)?.command, LinesCommands.trimTrailingWhitespace);
        expect(find(first)?.keysOn(system), isNot(contains(first)));
        for (final second in const [
          KeyPress(.keyX),
          KeyPress(.keyC, ctrlCmd: true),
          KeyPress(.keyX, ctrlCmd: true, shift: true),
        ]) {
          expect(find(first.followedBy(second)), isNull, reason: '$system');
        }
      }
    });
  });

  test('every key', () {
    final previous = operatingSystem;
    addTearDown(() => operatingSystem = previous);
    expect(LinesCommands.keyBindings, hasLength(_kKeys.length + 3));
    withTestCodeEditor('', (editor) {
      for (final system in OperatingSystem.values) {
        operatingSystem = system;
        for (final MapEntry(:key, value: id) in _kMacKeys.entries) {
          expect(
            findKeyBinding(LinesCommands.keyBindings, key, editor)?.command.id,
            system == .macintosh ? id : isNull,
          );
        }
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
          expect(binding?.keysOn(system), [own ?? key], reason: '$system');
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
