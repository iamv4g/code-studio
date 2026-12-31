// Upstream: src/vs/editor/contrib/indentation/test/browser/indentation.test.ts

import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/encoded_token_attributes.dart';
import 'package:donaco/src/editor/contrib/indentation/browser/auto_indent_on_paste.dart';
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
    brackets: const [(open: r'${', close: '}'), ..._kBrackets],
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

/// Upstream's tests of the indentation of what is pasted, without those that it skips.
/// The others are in `auto_indent_on_paste_commands_test.dart`.
void main() {
  void withEditor(String text, void Function(TestCodeEditor editor) callback) =>
      withTestCodeEditor(
        text,
        callback,
        options: EditorOptions(autoIndent: .full),
        languageId: _typeScript.id,
        configuration: _typeScript.configuration,
      );

  /// Gives the lines that are tokenized from now on [lines], one after the other.
  void registerTokens(List<List<(int start, StandardTokenType type)>> lines) {
    // The number that the codec of the model has for its only language.
    final languageId = TestLanguageIdCodec()
        .encodeLanguageId(_typeScript.id)
        .value;
    final rest = lines.iterator;
    final registration = tokenizationRegistry.register(
      _typeScript.id,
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

  void paste(TestCodeEditor editor, String text) => editor.viewModel.paste(
    text,
    pasteOnNewLine: true,
    source: kKeyboardSource,
  );

  group('Auto Indent On Paste - TypeScript/JavaScript', () {
    test(
      'issue #119225: Do not add extra leading space when pasting JSDoc',
      () {
        withEditor('', (editor) {
          final pasteText = [
            '/**',
            ' * JSDoc',
            ' */',
            'function a() {}',
          ].join('\n');
          registerTokens([
            [(0, .comment), (3, .comment)],
            [(0, .comment), (2, .comment), (8, .comment)],
            [(0, .comment), (1, .comment), (3, .other)],
            [
              (0, .other),
              (8, .other),
              (9, .other),
              (10, .other),
              (11, .other),
              (12, .other),
              (13, .other),
              (14, .other),
              (15, .other),
            ],
          ]);
          paste(editor, pasteText);
          indentPastedText(
            editor,
            const Range(1, 1, 4, 16),
            withinString: true,
          );
          expect(editor.value, pasteText);
        });
      },
    );

    test('issue #167299: Blank line removes indent', () {
      withEditor('', (editor) {
        // no need for tokenization because there are no comments
        final pasteText = [
          '',
          'export type IncludeReference =',
          '\t| BaseReference',
          '\t| SelfReference',
          '\t| RelativeReference;',
          '',
          'export const enum IncludeReferenceKind {',
          '\tBase,',
          '\tSelf,',
          '\tRelativeReference,',
          '}',
        ].join('\n');
        paste(editor, pasteText);
        indentPastedText(editor, const Range(1, 1, 11, 2), withinString: true);
        expect(editor.value, pasteText);
      });
    });

    test(
      'issue #29803: do not indent when pasting text with only one line',
      () {
        withEditor(
          ['const linkHandler = new Class(a, b, c,', '    d)'].join('\n'),
          (editor) {
            editor.selection = const Selection(2, 6, 2, 6);
            paste(editor, ', null');
            indentPastedText(
              editor,
              const Range(2, 6, 2, 11),
              withinString: true,
            );
            expect(
              editor.value,
              [
                'const linkHandler = new Class(a, b, c,',
                '    d, null)',
              ].join('\n'),
            );
          },
        );
      },
    );

    test('issue #29753: incorrect indentation after comment', () {
      withEditor(
        [
          'class A {',
          '    /**',
          '     * used only for debug purposes.',
          '     */',
          '    private _codeInfo: KeyMapping[];',
          '}',
        ].join('\n'),
        (editor) {
          editor.selection = const Selection(5, 24, 5, 34);
          paste(editor, 'IMacLinuxKeyMapping');
          indentPastedText(
            editor,
            const Range(5, 24, 5, 43),
            withinString: true,
          );
          expect(
            editor.value,
            [
              'class A {',
              '    /**',
              '     * used only for debug purposes.',
              '     */',
              '    private _codeInfo: IMacLinuxKeyMapping[];',
              '}',
            ].join('\n'),
          );
        },
      );
    });

    test('issue #29753: incorrect indentation of header comment', () {
      withEditor('', (editor) {
        final text = [
          '/*----------------',
          ' *  Copyright (c) ',
          ' *  Licensed under ...',
          ' *-----------------*/',
        ].join('\n');
        paste(editor, text);
        indentPastedText(editor, const Range(1, 1, 4, 22), withinString: true);
        expect(editor.value, text);
      });
    });

    test('issue #209859: do not do change indentation when pasted inside of a string', () {
      final initialText = [
        'const foo = "some text',
        '         which is strangely',
        '    indented"',
      ].join('\n');
      withEditor(initialText, (editor) {
        registerTokens([
          [(0, .other), (12, .string)],
          [(0, .string)],
          [(0, .string)],
        ]);
        editor.selection = const Selection(2, 10, 2, 15);
        paste(editor, 'which');
        indentPastedText(editor, const Range(2, 1, 2, 28), withinString: true);
        expect(editor.value, initialText);
      });
    });
  });
}
