// Upstream: src/vs/editor/contrib/indentation/test/browser/indentation.test.ts

import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/encoded_token_attributes.dart';
import 'package:test/test.dart';

import '../../../../test/browser/test_code_editor.dart';
import '../../../../test/common/core/test_language_id_codec.dart';
import '../../../../test/common/modes/supports/indentation_rules.dart';
import '../../../../test/common/modes/supports/on_enter_rules.dart';
import '../../../../test/common/test_tokenization_support.dart';

const List<CharacterPair> _kBrackets = [
  (open: '{', close: '}'),
  (open: '[', close: ']'),
  (open: '(', close: ')'),
];

typedef _Language = ({String id, LanguageConfiguration configuration});

final _Language _typeScript = (
  id: 'ts-test',
  configuration: LanguageConfiguration(
    brackets: const [(open: r'\${', close: '}'), ..._kBrackets],
    autoClosingPairs: const [
      AutoClosingPairConditional(open: '{', close: '}'),
      AutoClosingPairConditional(open: '[', close: ']'),
      AutoClosingPairConditional(open: '(', close: ')'),
      AutoClosingPairConditional(
        open: "'",
        close: "'",
        notIn: ['string', 'comment'],
      ),
      AutoClosingPairConditional(open: '"', close: '"', notIn: ['string']),
      AutoClosingPairConditional(
        open: '`',
        close: '`',
        notIn: ['string', 'comment'],
      ),
      AutoClosingPairConditional(open: '/**', close: ' */', notIn: ['string']),
    ],
    indentationRules: javascriptIndentationRules,
    onEnterRules: javascriptOnEnterRules,
  ),
);

final _Language _ruby = (
  id: 'ruby-test',
  configuration: LanguageConfiguration(
    brackets: _kBrackets,
    indentationRules: rubyIndentationRules,
  ),
);

final _Language _php = (
  id: 'php-test',
  configuration: LanguageConfiguration(
    brackets: _kBrackets,
    indentationRules: phpIndentationRules,
    onEnterRules: phpOnEnterRules,
  ),
);

final _Language _visualBasic = (
  id: 'vb-test',
  configuration: LanguageConfiguration(
    brackets: _kBrackets,
    indentationRules: vbIndentationRules,
    onEnterRules: vbOnEnterRules,
  ),
);

/// What the rules for the indentation do while a user types. The tests of the
/// commands are in `indentation_test.dart`. Those that upstream skips are not here.
void main() {
  void withEditor(
    String text,
    _Language language,
    void Function(TestCodeEditor editor) callback, {
    EditorAutoIndentStrategy autoIndent = .full,
  }) => withTestCodeEditor(
    text,
    callback,
    options: EditorOptions(autoIndent: autoIndent),
    languageId: language.id,
    configuration: language.configuration,
  );

  /// Gives the lines that are tokenized from now on [lines], one after the other.
  void registerTokens(
    _Language language,
    List<List<(int start, StandardTokenType type)>> lines,
  ) {
    // The number that the codec of the model has for its only language.
    final languageId = TestLanguageIdCodec()
        .encodeLanguageId(language.id)
        .value;
    final rest = lines.iterator;
    final registration = tokenizationRegistry.register(
      language.id,
      TestTokenizationSupport((line, state) {
        rest.moveNext();
        return (
          tokens: [
            for (final (start, type) in rest.current) ...[
              start,
              languageId | type.index << kTokenTypeOffset,
            ],
          ],
          endState: state,
        );
      }),
    );
    addTearDown(registration.dispose);
  }

  group('Auto Indent On Type - TypeScript/JavaScript', () {
    test('issue #208215: indent after arrow function', () {
      withEditor('', _typeScript, (editor) {
        editor.viewModel.type('const add1 = (n) =>');
        editor.viewModel.type('\n', kKeyboardSource);
        expect(editor.value, ['const add1 = (n) =>', '    '].join('\n'));
      });
    });

    test('issue #208215: indent after arrow function 2', () {
      withEditor(
        ['const array = [1, 2, 3, 4, 5];', 'array.map(', '    v =>'].join('\n'),
        _typeScript,
        (editor) {
          editor.selection = const Selection(3, 9, 3, 9);
          editor.viewModel.type('\n', kKeyboardSource);
          expect(
            editor.value,
            [
              'const array = [1, 2, 3, 4, 5];',
              'array.map(',
              '    v =>',
              '        ',
            ].join('\n'),
          );
        },
      );
    });

    test('issue #116843: indent after arrow function', () {
      withEditor('', _typeScript, (editor) {
        editor.viewModel.type(['const add1 = (n) =>', '    n + 1;'].join('\n'));
        editor.viewModel.type('\n', kKeyboardSource);
        expect(
          editor.value,
          ['const add1 = (n) =>', '    n + 1;', ''].join('\n'),
        );
      });
    });

    test('issue #29755: do not add indentation on enter if indentation is already valid', () {
      withEditor(
        [
          'function f() {',
          '    const one = 1;',
          '    const two = 2;',
          '}',
        ].join('\n'),
        _typeScript,
        (editor) {
          editor.selection = const Selection(3, 1, 3, 1);
          editor.viewModel.type('\n', kKeyboardSource);
          expect(
            editor.value,
            [
              'function f() {',
              '    const one = 1;',
              '',
              '    const two = 2;',
              '}',
            ].join('\n'),
          );
        },
      );
    });

    test('issue #36090', () {
      withEditor(
        [
          'class ItemCtrl {',
          '    getPropertiesByItemId(id) {',
          '        return this.fetchItem(id)',
          '            .then(item => {',
          '                return this.getPropertiesOfItem(item);',
          '            });',
          '    }',
          '}',
        ].join('\n'),
        _typeScript,
        autoIndent: .advanced,
        (editor) {
          editor.selection = const Selection(7, 6, 7, 6);
          editor.viewModel.type('\n', kKeyboardSource);
          expect(
            editor.value,
            [
              'class ItemCtrl {',
              '    getPropertiesByItemId(id) {',
              '        return this.fetchItem(id)',
              '            .then(item => {',
              '                return this.getPropertiesOfItem(item);',
              '            });',
              '    }',
              '    ',
              '}',
            ].join('\n'),
          );
          expect(editor.selection, const Selection(8, 5, 8, 5));
        },
      );
    });

    test('issue #115304: indent block comment onEnter', () {
      withEditor(
        ['/** */', 'function f() {}'].join('\n'),
        _typeScript,
        autoIndent: .advanced,
        (editor) {
          editor.selection = const Selection(1, 4, 1, 4);
          editor.viewModel.type('\n', kKeyboardSource);
          expect(
            editor.value,
            ['/**', ' * ', ' */', 'function f() {}'].join('\n'),
          );
          expect(editor.selection, const Selection(2, 4, 2, 4));
        },
      );
    });

    test('issue #43244: indent when lambda arrow function is detected, outdent when end is reached', () {
      withEditor(
        ['const array = [1, 2, 3, 4, 5];', 'array.map(_)'].join('\n'),
        _typeScript,
        (editor) {
          editor.selection = const Selection(2, 12, 2, 12);
          editor.viewModel.type('\n', kKeyboardSource);
          expect(
            editor.value,
            [
              'const array = [1, 2, 3, 4, 5];',
              'array.map(_',
              '    ',
              ')',
            ].join('\n'),
          );
        },
      );
    });

    test(
      'issue #43244: incorrect indentation after if/for/while without braces',
      () {
        withEditor(
          ['function f() {', '    if (condition)', '}'].join('\n'),
          _typeScript,
          (editor) {
            editor.selection = const Selection(2, 19, 2, 19);
            editor.viewModel.type('\n', kKeyboardSource);
            expect(
              editor.value,
              [
                'function f() {',
                '    if (condition)',
                '        ',
                '}',
              ].join('\n'),
            );

            editor.viewModel.type('return;');
            editor.viewModel.type('\n', kKeyboardSource);
            expect(
              editor.value,
              [
                'function f() {',
                '    if (condition)',
                '        return;',
                '    ',
                '}',
              ].join('\n'),
            );
          },
        );
      },
    );

    test('issue #208232: incorrect indentation inside of comments', () {
      withEditor(
        ['/**', 'indentation done for {', '*/'].join('\n'),
        _typeScript,
        (editor) {
          registerTokens(_typeScript, const [
            [(0, .comment)],
            [(0, .comment)],
            [(0, .comment)],
          ]);
          editor.selection = const Selection(2, 23, 2, 23);
          editor.viewModel.type('\n', kKeyboardSource);
          expect(
            editor.value,
            ['/**', 'indentation done for {', '', '*/'].join('\n'),
          );
        },
      );
    });

    test('issue #209802: allman style braces in JavaScript', () {
      withEditor(['if (/*condition*/)'].join('\n'), _typeScript, (editor) {
        editor.selection = const Selection(1, 19, 1, 19);
        editor.viewModel.type('\n', kKeyboardSource);
        expect(editor.value, ['if (/*condition*/)', '    '].join('\n'));
        editor.viewModel.type('{', kKeyboardSource);
        expect(editor.value, ['if (/*condition*/)', '{}'].join('\n'));
        editor.selection = const Selection(2, 2, 2, 2);
        editor.viewModel.type('\n', kKeyboardSource);
        expect(
          editor.value,
          ['if (/*condition*/)', '{', '    ', '}'].join('\n'),
        );
      });
    });

    test(
      'issue #225916: surrounding with brackets works after arrow function',
      () {
        for (final (open, close) in const [
          ('{', '}'),
          ('[', ']'),
          ('(', ')'),
        ]) {
          withEditor(
            ['const fn = () =>', '    doSomething()'].join('\n'),
            _typeScript,
            (editor) {
              editor.selection = const Selection(2, 5, 2, 18);
              editor.viewModel.type(open, kKeyboardSource);
              expect(
                editor.value,
                [
                  'const fn = () =>',
                  '    ${open}doSomething()$close',
                ].join('\n'),
              );
            },
          );
        }
      },
    );

    test('closing brace after braceless if followed by another statement keeps block indentation', () {
      withEditor(
        [
          'function outer() {',
          '    if (cond) {',
          '        if (a)',
          '            doSomething();',
          '        doMore();',
          '        ',
        ].join('\n'),
        _typeScript,
        (editor) {
          editor.selection = const Selection(6, 9, 6, 9);
          editor.viewModel.type('}', kKeyboardSource);
          expect(editor.model.getLinesContent(), [
            'function outer() {',
            '    if (cond) {',
            '        if (a)',
            '            doSomething();',
            '        doMore();',
            '    }',
          ]);
        },
      );
    });
  });

  group('Auto Indent On Type - Ruby', () {
    test(
      'issue #198350: in or when incorrectly match non keywords for Ruby',
      () {
        withEditor('', _ruby, (editor) {
          editor.viewModel.type('def foo\n        i');
          editor.viewModel.type('n', kKeyboardSource);
          expect(editor.value, 'def foo\n        in');
          editor.viewModel.type(' ', kKeyboardSource);
          expect(editor.value, 'def foo\nin ');

          editor.model.setValue('');
          editor.viewModel.type('  # in');
          expect(editor.value, '  # in');
          editor.viewModel.type(' ', kKeyboardSource);
          expect(editor.value, '  # in ');
        });
      },
    );
  });

  group('Auto Indent On Type - PHP', () {
    test('issue #199050: should not indent after { detected in a string', () {
      withEditor("preg_replace('{');", _php, (editor) {
        registerTokens(_php, const [
          [(0, .other), (13, .string), (16, .other)],
        ]);
        editor.selection = const Selection(1, 54, 1, 54);
        editor.viewModel.type('\n', kKeyboardSource);
        expect(editor.value, ["preg_replace('{');", ''].join('\n'));
      });
    });
  });

  group('Auto Indent On Type - Visual Basic', () {
    test('issue #118932: no indentation in visual basic files', () {
      withEditor(
        ['If True Then', '    Some code', '    End I'].join('\n'),
        _visualBasic,
        (editor) {
          editor.selection = const Selection(3, 10, 3, 10);
          editor.viewModel.type('f', kKeyboardSource);
          expect(
            editor.value,
            ['If True Then', '    Some code', 'End If'].join('\n'),
          );
        },
      );
    });

    test('issue #118932: indent after Module declaration', () {
      withEditor('', _visualBasic, (editor) {
        editor.viewModel.type('Module Test');
        editor.viewModel.type('\n', kKeyboardSource);
        expect(editor.value, ['Module Test', '    '].join('\n'));
      });
    });

    test('issue #118932: indent after Sub declaration', () {
      withEditor(['Module Test', '    '].join('\n'), _visualBasic, (editor) {
        editor.selection = const Selection(2, 5, 2, 5);
        editor.viewModel.type('Sub Main()');
        editor.viewModel.type('\n', kKeyboardSource);
        expect(
          editor.value,
          ['Module Test', '    Sub Main()', '        '].join('\n'),
        );
      });
    });

    test('issue #118932: dedent on End Sub', () {
      withEditor(
        [
          'Module Test',
          '    Sub Main()',
          '        Console.WriteLine("Hello")',
          '        End Su',
        ].join('\n'),
        _visualBasic,
        (editor) {
          editor.selection = const Selection(4, 15, 4, 15);
          editor.viewModel.type('b', kKeyboardSource);
          expect(
            editor.value,
            [
              'Module Test',
              '    Sub Main()',
              '        Console.WriteLine("Hello")',
              '    End Sub',
            ].join('\n'),
          );
        },
      );
    });

    test('issue #118932: dedent on End Module', () {
      // When End Module is typed right after Module (no nested blocks), it dedents correctly

      withEditor(
        ['Module Test', '    Private x As Integer', '    End Modul'].join('\n'),
        _visualBasic,
        (editor) {
          editor.selection = const Selection(3, 14, 3, 14);
          editor.viewModel.type('e', kKeyboardSource);
          expect(
            editor.value,
            [
              'Module Test',
              '    Private x As Integer',
              'End Module',
            ].join('\n'),
          );
        },
      );
    });

    test('issue #118932: indent after Function declaration', () {
      withEditor(['Module Test', '    '].join('\n'), _visualBasic, (editor) {
        editor.selection = const Selection(2, 5, 2, 5);
        editor.viewModel.type(
          'Function Add(a As Integer, b As Integer) As Integer',
        );
        editor.viewModel.type('\n', kKeyboardSource);
        expect(
          editor.value,
          [
            'Module Test',
            '    Function Add(a As Integer, b As Integer) As Integer',
            '        ',
          ].join('\n'),
        );
      });
    });

    test('issue #118932: dedent on End Function', () {
      withEditor(
        [
          'Module Test',
          '    Function Add(a, b)',
          '        Return a + b',
          '        End Functio',
        ].join('\n'),
        _visualBasic,
        (editor) {
          editor.selection = const Selection(4, 20, 4, 20);
          editor.viewModel.type('n', kKeyboardSource);
          expect(
            editor.value,
            [
              'Module Test',
              '    Function Add(a, b)',
              '        Return a + b',
              '    End Function',
            ].join('\n'),
          );
        },
      );
    });

    test('issue #118932: indent after If Then', () {
      withEditor(['Sub Test()', '    '].join('\n'), _visualBasic, (editor) {
        editor.selection = const Selection(2, 5, 2, 5);
        editor.viewModel.type('If x > 0 Then');
        editor.viewModel.type('\n', kKeyboardSource);
        expect(
          editor.value,
          ['Sub Test()', '    If x > 0 Then', '        '].join('\n'),
        );
      });
    });

    test('issue #118932: indent after ElseIf Then', () {
      withEditor(
        [
          'Sub Test()',
          '    If x > 0 Then',
          '        DoSomething()',
          '    ElseIf x < 0 Then',
        ].join('\n'),
        _visualBasic,
        (editor) {
          editor.selection = const Selection(4, 22, 4, 22);
          editor.viewModel.type('\n', kKeyboardSource);
          expect(
            editor.value,
            [
              'Sub Test()',
              '    If x > 0 Then',
              '        DoSomething()',
              '    ElseIf x < 0 Then',
              '        ',
            ].join('\n'),
          );
        },
      );
    });

    test('issue #118932: dedent and indent on Else', () {
      withEditor(
        [
          'Sub Test()',
          '    If x > 0 Then',
          '        DoSomething()',
          '        Els',
        ].join('\n'),
        _visualBasic,
        (editor) {
          editor.selection = const Selection(4, 12, 4, 12);
          editor.viewModel.type('e', kKeyboardSource);
          expect(
            editor.value,
            [
              'Sub Test()',
              '    If x > 0 Then',
              '        DoSomething()',
              '    Else',
            ].join('\n'),
          );
        },
      );
    });

    test('issue #118932: indent after While', () {
      withEditor(['Sub Test()', '    '].join('\n'), _visualBasic, (editor) {
        editor.selection = const Selection(2, 5, 2, 5);
        editor.viewModel.type('While x > 0');
        editor.viewModel.type('\n', kKeyboardSource);
        expect(
          editor.value,
          ['Sub Test()', '    While x > 0', '        '].join('\n'),
        );
      });
    });

    test('issue #118932: dedent on End While', () {
      withEditor(
        [
          'Sub Test()',
          '    While x > 0',
          '        x = x - 1',
          '        End Whil',
        ].join('\n'),
        _visualBasic,
        (editor) {
          editor.selection = const Selection(4, 17, 4, 17);
          editor.viewModel.type('e', kKeyboardSource);
          expect(
            editor.value,
            [
              'Sub Test()',
              '    While x > 0',
              '        x = x - 1',
              '    End While',
            ].join('\n'),
          );
        },
      );
    });

    test('issue #118932: indent after For', () {
      withEditor(['Sub Test()', '    '].join('\n'), _visualBasic, (editor) {
        editor.selection = const Selection(2, 5, 2, 5);
        editor.viewModel.type('For i = 1 To 10');
        editor.viewModel.type('\n', kKeyboardSource);
        expect(
          editor.value,
          ['Sub Test()', '    For i = 1 To 10', '        '].join('\n'),
        );
      });
    });

    test('issue #118932: dedent on Next', () {
      withEditor(
        [
          'Sub Test()',
          '    For i = 1 To 10',
          '        DoSomething(i)',
          '        Nex',
        ].join('\n'),
        _visualBasic,
        (editor) {
          editor.selection = const Selection(4, 12, 4, 12);
          editor.viewModel.type('t', kKeyboardSource);
          expect(
            editor.value,
            [
              'Sub Test()',
              '    For i = 1 To 10',
              '        DoSomething(i)',
              '    Next',
            ].join('\n'),
          );
        },
      );
    });

    test('issue #118932: indent after Do', () {
      withEditor(['Sub Test()', '    '].join('\n'), _visualBasic, (editor) {
        editor.selection = const Selection(2, 5, 2, 5);
        editor.viewModel.type('Do');
        editor.viewModel.type('\n', kKeyboardSource);
        expect(editor.value, ['Sub Test()', '    Do', '        '].join('\n'));
      });
    });

    test('issue #118932: dedent on Loop', () {
      withEditor(
        ['Sub Test()', '    Do', '        x = x + 1', '        Loo'].join('\n'),
        _visualBasic,
        (editor) {
          editor.selection = const Selection(4, 12, 4, 12);
          editor.viewModel.type('p', kKeyboardSource);
          expect(
            editor.value,
            [
              'Sub Test()',
              '    Do',
              '        x = x + 1',
              '    Loop',
            ].join('\n'),
          );
        },
      );
    });

    test('issue #118932: indent after Select Case', () {
      withEditor(['Sub Test()', '    '].join('\n'), _visualBasic, (editor) {
        editor.selection = const Selection(2, 5, 2, 5);
        editor.viewModel.type('Select Case x');
        editor.viewModel.type('\n', kKeyboardSource);
        expect(
          editor.value,
          ['Sub Test()', '    Select Case x', '        '].join('\n'),
        );
      });
    });

    test('issue #118932: dedent on End Select', () {
      // When End Select is typed, it dedents to match Select Case level

      withEditor(
        ['Sub Test()', '    Select Case x', '        End Selec'].join('\n'),
        _visualBasic,
        (editor) {
          editor.selection = const Selection(3, 18, 3, 18);
          editor.viewModel.type('t', kKeyboardSource);
          expect(
            editor.value,
            ['Sub Test()', '    Select Case x', '    End Select'].join('\n'),
          );
        },
      );
    });

    test('issue #118932: indent after Try', () {
      withEditor(['Sub Test()', '    '].join('\n'), _visualBasic, (editor) {
        editor.selection = const Selection(2, 5, 2, 5);
        editor.viewModel.type('Try');
        editor.viewModel.type('\n', kKeyboardSource);
        expect(editor.value, ['Sub Test()', '    Try', '        '].join('\n'));
      });
    });

    test('issue #118932: dedent and indent on Catch', () {
      withEditor(
        [
          'Sub Test()',
          '    Try',
          '        DoSomething()',
          '        Catc',
        ].join('\n'),
        _visualBasic,
        (editor) {
          editor.selection = const Selection(4, 13, 4, 13);
          editor.viewModel.type('h', kKeyboardSource);
          expect(
            editor.value,
            [
              'Sub Test()',
              '    Try',
              '        DoSomething()',
              '    Catch',
            ].join('\n'),
          );
        },
      );
    });

    test('issue #118932: dedent and indent on Finally', () {
      withEditor(
        [
          'Sub Test()',
          '    Try',
          '        DoSomething()',
          '    Catch',
          '        HandleError()',
          '        Finall',
        ].join('\n'),
        _visualBasic,
        (editor) {
          editor.selection = const Selection(6, 15, 6, 15);
          editor.viewModel.type('y', kKeyboardSource);
          expect(
            editor.value,
            [
              'Sub Test()',
              '    Try',
              '        DoSomething()',
              '    Catch',
              '        HandleError()',
              '    Finally',
            ].join('\n'),
          );
        },
      );
    });

    test('issue #118932: dedent on End Try', () {
      withEditor(
        [
          'Sub Test()',
          '    Try',
          '        DoSomething()',
          '    Catch',
          '        HandleError()',
          '    Finally',
          '        Cleanup()',
          '        End Tr',
        ].join('\n'),
        _visualBasic,
        (editor) {
          editor.selection = const Selection(8, 15, 8, 15);
          editor.viewModel.type('y', kKeyboardSource);
          expect(
            editor.value,
            [
              'Sub Test()',
              '    Try',
              '        DoSomething()',
              '    Catch',
              '        HandleError()',
              '    Finally',
              '        Cleanup()',
              '    End Try',
            ].join('\n'),
          );
        },
      );
    });

    test('issue #118932: indent after Class', () {
      withEditor('', _visualBasic, (editor) {
        editor.viewModel.type('Class MyClass');
        editor.viewModel.type('\n', kKeyboardSource);
        expect(editor.value, ['Class MyClass', '    '].join('\n'));
      });
    });

    test('issue #118932: dedent on End Class', () {
      withEditor(
        [
          'Class MyClass',
          '    Private x As Integer',
          '    End Clas',
        ].join('\n'),
        _visualBasic,
        (editor) {
          editor.selection = const Selection(3, 14, 3, 14);
          editor.viewModel.type('s', kKeyboardSource);
          expect(
            editor.value,
            [
              'Class MyClass',
              '    Private x As Integer',
              'End Class',
            ].join('\n'),
          );
        },
      );
    });

    test('issue #118932: full program indentation flow', () {
      // Verify the complete flow as described in the verification comment
      // Note: Auto-indent only triggers on typing the last character that completes a keyword
      // and only decreases by one indentation level per keyword completion

      withEditor('', _visualBasic, (editor) {
        // Type Module Test and press Enter
        editor.viewModel.type('Module Test');
        editor.viewModel.type('\n', kKeyboardSource);
        expect(
          editor.value,
          ['Module Test', '    '].join('\n'),
          reason: 'After Module Test',
        );

        // Type Sub Main() and press Enter
        editor.viewModel.type('Sub Main()');
        editor.viewModel.type('\n', kKeyboardSource);
        expect(
          editor.value,
          ['Module Test', '    Sub Main()', '        '].join('\n'),
          reason: 'After Sub Main()',
        );

        // Type Console.WriteLine and press Enter
        editor.viewModel.type('Console.WriteLine("Hello, World!")');
        editor.viewModel.type('\n', kKeyboardSource);
        expect(
          editor.value,
          [
            'Module Test',
            '    Sub Main()',
            '        Console.WriteLine("Hello, World!")',
            '        ',
          ].join('\n'),
          reason: 'After Console.WriteLine',
        );

        // Type End Su then 'b' to complete End Sub (auto-indent triggers on last char)
        editor.viewModel.type('End Su');
        editor.viewModel.type('b', kKeyboardSource);
        expect(
          editor.value,
          [
            'Module Test',
            '    Sub Main()',
            '        Console.WriteLine("Hello, World!")',
            '    End Sub',
          ].join('\n'),
          reason: 'After End Sub',
        );

        // Press Enter - should maintain same indent level after End Sub
        editor.viewModel.type('\n', kKeyboardSource);
        expect(
          editor.value,
          [
            'Module Test',
            '    Sub Main()',
            '        Console.WriteLine("Hello, World!")',
            '    End Sub',
            '    ',
          ].join('\n'),
          reason: 'After Enter after End Sub',
        );
      });
    });
  });
}
