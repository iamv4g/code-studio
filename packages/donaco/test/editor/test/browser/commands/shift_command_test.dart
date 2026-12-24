// Upstream: src/vs/editor/test/browser/commands/shiftCommand.test.ts

import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/commands/shift_command.dart';
import 'package:donaco/src/editor/common/languages/auto_indent.dart';
import 'package:donaco/src/editor/common/languages/language_configuration.dart';
import 'package:donaco/src/editor/common/languages/language_configuration_registry.dart';
import 'package:test/test.dart';

import '../../common/modes/supports/on_enter_rules.dart';
import '../../common/modes/test_language_configuration_service.dart';
import '../../common/test_text_model.dart';
import '../test_code_editor.dart';
import '../test_command.dart';

final _docBlockComment = LanguageConfiguration(
  brackets: const [
    (open: '(', close: ')'),
    (open: '{', close: '}'),
    (open: '[', close: ']'),
  ],
  onEnterRules: javascriptOnEnterRules,
);

void Function(
  List<String> lines,
  bool useTabStops,
  Selection selection,
  List<String> expectedLines,
  Selection expectedSelection, {
  LanguageConfiguration? configuration,
})
_test({required bool isUnshift}) =>
    (
      lines,
      useTabStops,
      selection,
      expectedLines,
      expectedSelection, {
      configuration,
    }) => testCommand(
      lines,
      selection,
      (configurations, selection) => ShiftCommand(
        selection,
        configurations,
        isUnshift: isUnshift,
        indentConverter: const IndentConverter(
          tabSize: 4,
          indentSize: 4,
          insertSpaces: false,
        ),
        useTabStops: useTabStops,
        autoIndent: .full,
      ),
      expectedLines,
      expectedSelection,
      configuration: configuration,
    );

final testShiftCommand = _test(isUnshift: false);
final testUnshiftCommand = _test(isUnshift: true);

void main() {
  // --------- shift

  test('Bug 9503: Shifting without any selection', () {
    testShiftCommand(
      ['My First Line', '\t\tMy Second Line', '    Third Line', '', '123'],
      true,
      const Selection(1, 1, 1, 1),
      ['\tMy First Line', '\t\tMy Second Line', '    Third Line', '', '123'],
      const Selection(1, 2, 1, 2),
    );
  });

  test('shift on single line selection 1', () {
    testShiftCommand(
      ['My First Line', '\t\tMy Second Line', '    Third Line', '', '123'],
      true,
      const Selection(1, 3, 1, 1),
      ['\tMy First Line', '\t\tMy Second Line', '    Third Line', '', '123'],
      const Selection(1, 4, 1, 1),
    );
  });

  test('shift on single line selection 2', () {
    testShiftCommand(
      ['My First Line', '\t\tMy Second Line', '    Third Line', '', '123'],
      true,
      const Selection(1, 1, 1, 3),
      ['\tMy First Line', '\t\tMy Second Line', '    Third Line', '', '123'],
      const Selection(1, 1, 1, 4),
    );
  });

  test('simple shift', () {
    testShiftCommand(
      ['My First Line', '\t\tMy Second Line', '    Third Line', '', '123'],
      true,
      const Selection(1, 1, 2, 1),
      ['\tMy First Line', '\t\tMy Second Line', '    Third Line', '', '123'],
      const Selection(1, 1, 2, 1),
    );
  });

  test('shifting on two separate lines', () {
    testShiftCommand(
      ['My First Line', '\t\tMy Second Line', '    Third Line', '', '123'],
      true,
      const Selection(1, 1, 2, 1),
      ['\tMy First Line', '\t\tMy Second Line', '    Third Line', '', '123'],
      const Selection(1, 1, 2, 1),
    );

    testShiftCommand(
      ['\tMy First Line', '\t\tMy Second Line', '    Third Line', '', '123'],
      true,
      const Selection(2, 1, 3, 1),
      ['\tMy First Line', '\t\t\tMy Second Line', '    Third Line', '', '123'],
      const Selection(2, 1, 3, 1),
    );
  });

  test('shifting on two lines', () {
    testShiftCommand(
      ['My First Line', '\t\tMy Second Line', '    Third Line', '', '123'],
      true,
      const Selection(1, 2, 2, 2),
      ['\tMy First Line', '\t\t\tMy Second Line', '    Third Line', '', '123'],
      const Selection(1, 3, 2, 2),
    );
  });

  test('shifting on two lines again', () {
    testShiftCommand(
      ['My First Line', '\t\tMy Second Line', '    Third Line', '', '123'],
      true,
      const Selection(2, 2, 1, 2),
      ['\tMy First Line', '\t\t\tMy Second Line', '    Third Line', '', '123'],
      const Selection(2, 2, 1, 3),
    );
  });

  test('shifting at end of file', () {
    testShiftCommand(
      ['My First Line', '\t\tMy Second Line', '    Third Line', '', '123'],
      true,
      const Selection(4, 1, 5, 2),
      ['My First Line', '\t\tMy Second Line', '    Third Line', '', '\t123'],
      const Selection(4, 1, 5, 3),
    );
  });

  test(
    'issue #1120 TAB should not indent empty lines in a multi-line selection',
    () {
      testShiftCommand(
        ['My First Line', '\t\tMy Second Line', '    Third Line', '', '123'],
        true,
        const Selection(1, 1, 5, 2),
        [
          '\tMy First Line',
          '\t\t\tMy Second Line',
          '\t\tThird Line',
          '',
          '\t123',
        ],
        const Selection(1, 1, 5, 3),
      );

      testShiftCommand(
        ['My First Line', '\t\tMy Second Line', '    Third Line', '', '123'],
        true,
        const Selection(4, 1, 5, 1),
        ['My First Line', '\t\tMy Second Line', '    Third Line', '\t', '123'],
        const Selection(4, 1, 5, 1),
      );
    },
  );

  // --------- unshift

  test('unshift on single line selection 1', () {
    testShiftCommand(
      ['My First Line', '\t\tMy Second Line', '    Third Line', '', '123'],
      true,
      const Selection(2, 3, 2, 1),
      ['My First Line', '\t\t\tMy Second Line', '    Third Line', '', '123'],
      const Selection(2, 3, 2, 1),
    );
  });

  test('unshift on single line selection 2', () {
    testShiftCommand(
      ['My First Line', '\t\tMy Second Line', '    Third Line', '', '123'],
      true,
      const Selection(2, 1, 2, 3),
      ['My First Line', '\t\t\tMy Second Line', '    Third Line', '', '123'],
      const Selection(2, 1, 2, 3),
    );
  });

  test('simple unshift', () {
    testUnshiftCommand(
      ['My First Line', '\t\tMy Second Line', '    Third Line', '', '123'],
      true,
      const Selection(1, 1, 2, 1),
      ['My First Line', '\t\tMy Second Line', '    Third Line', '', '123'],
      const Selection(1, 1, 2, 1),
    );
  });

  test('unshifting on two lines 1', () {
    testUnshiftCommand(
      ['My First Line', '\t\tMy Second Line', '    Third Line', '', '123'],
      true,
      const Selection(1, 2, 2, 2),
      ['My First Line', '\tMy Second Line', '    Third Line', '', '123'],
      const Selection(1, 2, 2, 2),
    );
  });

  test('unshifting on two lines 2', () {
    testUnshiftCommand(
      ['My First Line', '\t\tMy Second Line', '    Third Line', '', '123'],
      true,
      const Selection(2, 3, 2, 1),
      ['My First Line', '\tMy Second Line', '    Third Line', '', '123'],
      const Selection(2, 2, 2, 1),
    );
  });

  test('unshifting at the end of the file', () {
    testUnshiftCommand(
      ['My First Line', '\t\tMy Second Line', '    Third Line', '', '123'],
      true,
      const Selection(4, 1, 5, 2),
      ['My First Line', '\t\tMy Second Line', '    Third Line', '', '123'],
      const Selection(4, 1, 5, 2),
    );
  });

  test('unshift many times + shift', () {
    testUnshiftCommand(
      ['My First Line', '\t\tMy Second Line', '    Third Line', '', '123'],
      true,
      const Selection(1, 1, 5, 4),
      ['My First Line', '\tMy Second Line', 'Third Line', '', '123'],
      const Selection(1, 1, 5, 4),
    );

    testUnshiftCommand(
      ['My First Line', '\tMy Second Line', 'Third Line', '', '123'],
      true,
      const Selection(1, 1, 5, 4),
      ['My First Line', 'My Second Line', 'Third Line', '', '123'],
      const Selection(1, 1, 5, 4),
    );

    testShiftCommand(
      ['My First Line', 'My Second Line', 'Third Line', '', '123'],
      true,
      const Selection(1, 1, 5, 4),
      ['\tMy First Line', '\tMy Second Line', '\tThird Line', '', '\t123'],
      const Selection(1, 1, 5, 5),
    );
  });

  test('Bug 9119: Unshift from first column doesn\'t work', () {
    testUnshiftCommand(
      ['My First Line', '\t\tMy Second Line', '    Third Line', '', '123'],
      true,
      const Selection(2, 1, 2, 1),
      ['My First Line', '\tMy Second Line', '    Third Line', '', '123'],
      const Selection(2, 1, 2, 1),
    );
  });

  test('issue #348: indenting around doc block comments', () {
    testShiftCommand(
      ['', '/**', ' * a doc comment', ' */', 'function hello() {}'],
      true,
      const Selection(1, 1, 5, 20),
      ['', '\t/**', '\t * a doc comment', '\t */', '\tfunction hello() {}'],
      const Selection(1, 1, 5, 21),
      configuration: _docBlockComment,
    );

    testUnshiftCommand(
      ['', '/**', ' * a doc comment', ' */', 'function hello() {}'],
      true,
      const Selection(1, 1, 5, 20),
      ['', '/**', ' * a doc comment', ' */', 'function hello() {}'],
      const Selection(1, 1, 5, 20),
      configuration: _docBlockComment,
    );

    testUnshiftCommand(
      ['\t', '\t/**', '\t * a doc comment', '\t */', '\tfunction hello() {}'],
      true,
      const Selection(1, 1, 5, 21),
      ['', '/**', ' * a doc comment', ' */', 'function hello() {}'],
      const Selection(1, 1, 5, 20),
      configuration: _docBlockComment,
    );
  });

  test('issue #1609: Wrong indentation of block comments', () {
    testShiftCommand(
      ['', '/**', ' * test', ' *', ' * @type {number}', ' */', 'var foo = 0;'],
      true,
      const Selection(1, 1, 7, 13),
      [
        '',
        '\t/**',
        '\t * test',
        '\t *',
        '\t * @type {number}',
        '\t */',
        '\tvar foo = 0;',
      ],
      const Selection(1, 1, 7, 14),
      configuration: _docBlockComment,
    );
  });

  test(
    'issue #1620: a) Line indent doesn\'t handle leading whitespace properly',
    () {
      testCommand(
        [
          '   Written | Numeric',
          '       one | 1',
          '       two | 2',
          '     three | 3',
          '      four | 4',
          '      five | 5',
          '       six | 6',
          '     seven | 7',
          '     eight | 8',
          '      nine | 9',
          '       ten | 10',
          '    eleven | 11',
          '',
        ],
        const Selection(1, 1, 13, 1),
        (configurations, selection) => ShiftCommand(
          selection,
          configurations,
          isUnshift: false,
          indentConverter: const IndentConverter(
            tabSize: 4,
            indentSize: 4,
            insertSpaces: true,
          ),
          useTabStops: false,
          autoIndent: .full,
        ),
        [
          '       Written | Numeric',
          '           one | 1',
          '           two | 2',
          '         three | 3',
          '          four | 4',
          '          five | 5',
          '           six | 6',
          '         seven | 7',
          '         eight | 8',
          '          nine | 9',
          '           ten | 10',
          '        eleven | 11',
          '',
        ],
        const Selection(1, 1, 13, 1),
      );
    },
  );

  test(
    'issue #1620: b) Line indent doesn\'t handle leading whitespace properly',
    () {
      testCommand(
        [
          '       Written | Numeric',
          '           one | 1',
          '           two | 2',
          '         three | 3',
          '          four | 4',
          '          five | 5',
          '           six | 6',
          '         seven | 7',
          '         eight | 8',
          '          nine | 9',
          '           ten | 10',
          '        eleven | 11',
          '',
        ],
        const Selection(1, 1, 13, 1),
        (configurations, selection) => ShiftCommand(
          selection,
          configurations,
          isUnshift: true,
          indentConverter: const IndentConverter(
            tabSize: 4,
            indentSize: 4,
            insertSpaces: true,
          ),
          useTabStops: false,
          autoIndent: .full,
        ),
        [
          '   Written | Numeric',
          '       one | 1',
          '       two | 2',
          '     three | 3',
          '      four | 4',
          '      five | 5',
          '       six | 6',
          '     seven | 7',
          '     eight | 8',
          '      nine | 9',
          '       ten | 10',
          '    eleven | 11',
          '',
        ],
        const Selection(1, 1, 13, 1),
      );
    },
  );

  test(
    'issue #1620: c) Line indent doesn\'t handle leading whitespace properly',
    () {
      testCommand(
        [
          '       Written | Numeric',
          '           one | 1',
          '           two | 2',
          '         three | 3',
          '          four | 4',
          '          five | 5',
          '           six | 6',
          '         seven | 7',
          '         eight | 8',
          '          nine | 9',
          '           ten | 10',
          '        eleven | 11',
          '',
        ],
        const Selection(1, 1, 13, 1),
        (configurations, selection) => ShiftCommand(
          selection,
          configurations,
          isUnshift: true,
          indentConverter: const IndentConverter(
            tabSize: 4,
            indentSize: 4,
            insertSpaces: false,
          ),
          useTabStops: false,
          autoIndent: .full,
        ),
        [
          '   Written | Numeric',
          '       one | 1',
          '       two | 2',
          '     three | 3',
          '      four | 4',
          '      five | 5',
          '       six | 6',
          '     seven | 7',
          '     eight | 8',
          '      nine | 9',
          '       ten | 10',
          '    eleven | 11',
          '',
        ],
        const Selection(1, 1, 13, 1),
      );
    },
  );

  test(
    'issue #1620: d) Line indent doesn\'t handle leading whitespace properly',
    () {
      testCommand(
        [
          '\t   Written | Numeric',
          '\t       one | 1',
          '\t       two | 2',
          '\t     three | 3',
          '\t      four | 4',
          '\t      five | 5',
          '\t       six | 6',
          '\t     seven | 7',
          '\t     eight | 8',
          '\t      nine | 9',
          '\t       ten | 10',
          '\t    eleven | 11',
          '',
        ],
        const Selection(1, 1, 13, 1),
        (configurations, selection) => ShiftCommand(
          selection,
          configurations,
          isUnshift: true,
          indentConverter: const IndentConverter(
            tabSize: 4,
            indentSize: 4,
            insertSpaces: true,
          ),
          useTabStops: false,
          autoIndent: .full,
        ),
        [
          '   Written | Numeric',
          '       one | 1',
          '       two | 2',
          '     three | 3',
          '      four | 4',
          '      five | 5',
          '       six | 6',
          '     seven | 7',
          '     eight | 8',
          '      nine | 9',
          '       ten | 10',
          '    eleven | 11',
          '',
        ],
        const Selection(1, 1, 13, 1),
      );
    },
  );

  test('issue microsoft/monaco-editor#443: Indentation of a single row deletes selected text in some cases', () {
    testCommand(
      ['Hello world!', 'another line'],
      const Selection(1, 1, 1, 13),
      (configurations, selection) => ShiftCommand(
        selection,
        configurations,
        isUnshift: false,
        indentConverter: const IndentConverter(
          tabSize: 4,
          indentSize: 4,
          insertSpaces: false,
        ),
        useTabStops: true,
        autoIndent: .full,
      ),
      ['\tHello world!', 'another line'],
      const Selection(1, 1, 1, 14),
    );
  });

  test('bug #16815:Shift+Tab doesn\'t go back to tabstop', () {
    for (final (line, expectedOnOutdent, expectedOnIndent) in const [
      ('', 0, 1),
      ('\t', 0, 2),
      (' ', 0, 1),
      (' \t', 0, 2),
      ('  ', 0, 1),
      ('  \t', 0, 2),
      ('   ', 0, 1),
      ('   \t', 0, 2),
      ('    ', 0, 2),
      ('\t\t', 1, 3),
      ('\t ', 1, 2),
      ('\t \t', 1, 3),
      ('\t  ', 1, 2),
      ('\t  \t', 1, 3),
      ('\t   ', 1, 2),
      ('\t   \t', 1, 3),
      ('\t    ', 1, 3),
      (' \t\t', 1, 3),
      (' \t ', 1, 2),
      (' \t \t', 1, 3),
      (' \t  ', 1, 2),
      (' \t  \t', 1, 3),
      (' \t   ', 1, 2),
      (' \t   \t', 1, 3),
      (' \t    ', 1, 3),
      ('  \t\t', 1, 3),
      ('  \t ', 1, 2),
      ('  \t \t', 1, 3),
      ('  \t  ', 1, 2),
      ('  \t  \t', 1, 3),
      ('  \t   ', 1, 2),
      ('  \t   \t', 1, 3),
      ('  \t    ', 1, 3),
      ('   \t\t', 1, 3),
      ('   \t ', 1, 2),
      ('   \t \t', 1, 3),
      ('   \t  ', 1, 2),
      ('   \t  \t', 1, 3),
      ('   \t   ', 1, 2),
      ('   \t   \t', 1, 3),
      ('   \t    ', 1, 3),
      ('    \t', 1, 3),
      ('     ', 1, 2),
      ('     \t', 1, 3),
      ('      ', 1, 2),
      ('      \t', 1, 3),
      ('       ', 1, 2),
      ('       \t', 1, 3),
      ('        ', 1, 3),
      ('         ', 2, 3),
    ]) {
      final configurations = TestLanguageConfigurationService();
      final model = createTextModel('${line}aaa');
      for (final (isUnshift, expected) in [
        (true, expectedOnOutdent),
        (false, expectedOnIndent),
      ]) {
        for (final insertSpaces in [true, false]) {
          expect(
            getEditOperations(
              model,
              ShiftCommand(
                const Selection(1, 1, 2, 1),
                configurations,
                isUnshift: isUnshift,
                indentConverter: IndentConverter(
                  tabSize: 4,
                  indentSize: 4,
                  insertSpaces: insertSpaces,
                ),
                useTabStops: true,
                autoIndent: .full,
              ),
            ),
            [
              if (!isUnshift || line.isNotEmpty)
                (
                  range: Range(1, 1, 1, line.length + 1),
                  text: (insertSpaces ? '    ' : '\t') * expected,
                  forceMoveMarkers: false,
                ),
            ],
          );
        }
      }
      model.dispose();
      configurations.dispose();
    }
  });

  group('own tests', () {
    void check(
      List<String> lines, {
      required int indentSize,
      required String expected,
    }) {
      final line = lines.length;
      testCommand(
        lines,
        Selection(line, 1, line, lines.last.length + 1),
        (configurations, selection) => ShiftCommand(
          selection,
          configurations,
          isUnshift: false,
          indentConverter: IndentConverter(
            tabSize: 4,
            indentSize: indentSize,
            insertSpaces: true,
          ),
          useTabStops: true,
          autoIndent: .full,
        ),
        [...lines.take(line - 1), expected],
        Selection(line, 1, line, expected.length + 1),
        configuration: _docBlockComment,
      );
    }

    test('the space before the star of a comment is not a part of a step', () {
      check(['/**', ' * a'], indentSize: 4, expected: '     * a');
      check(['x', ' * a'], indentSize: 4, expected: '    * a');
    });

    test('such spaces add up over the lines, from 0 to one step', () {
      for (final (indentSize, lines, expected) in [
        (
          2,
          ['/**', ' /**', ' /**', '     /**'],
          ['  /**', '   /**', '   /**', '      /**'],
        ),
        // The end of a comment takes a space away.
        (4, [' */', ' /**', ' * x'], ['    */', '    /**', '     * x']),
      ]) {
        testCommand(
          lines,
          Selection(1, 1, lines.length, lines.last.length + 1),
          (configurations, selection) => ShiftCommand(
            selection,
            configurations,
            isUnshift: false,
            indentConverter: IndentConverter(
              tabSize: 4,
              indentSize: indentSize,
              insertSpaces: true,
            ),
            useTabStops: true,
            autoIndent: .full,
          ),
          expected,
          Selection(1, 1, lines.length, expected.last.length + 1),
          configuration: _docBlockComment,
        );
      }
    });

    ShiftCommand shift(
      ILanguageConfigurationService configurations,
      Selection selection,
    ) => ShiftCommand(
      selection,
      configurations,
      isUnshift: false,
      indentConverter: const IndentConverter(
        tabSize: 4,
        indentSize: 4,
        insertSpaces: true,
      ),
      useTabStops: true,
      autoIndent: .full,
    );

    test('the indentation of an empty line stays', () {
      testKeepsWhitespace(shift, '    ');
    });

    test('the model joins the edits of very many lines', () {
      const count = 1100;
      withTestCodeEditor(List.filled(count, 'a').join('\n'), (editor) {
        late int changes;
        final listener = editor.model.onDidChangeContent.listen(
          (event) => changes = event.changes.length,
        );
        const selection = Selection(1, 1, count, 2);
        editor
          ..selections = [selection]
          ..executeCommands('tests', [shift(editor.configurations, selection)]);
        listener.dispose();
        expect(editor.value, List.filled(count, '    a').join('\n'));
        expect(editor.selection, const Selection(1, 1, count, 6));
        expect(changes, 1);
      });
    });
  });
}
