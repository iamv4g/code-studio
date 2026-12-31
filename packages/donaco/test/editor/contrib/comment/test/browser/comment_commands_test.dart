import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/browser/key_binding.dart';
import 'package:donaco/src/editor/common/encoded_token_attributes.dart';
import 'package:donaco/src/editor/contrib/comment/browser/comment.dart';
import 'package:test/test.dart';

import '../../../../../platform/theme/test/common/test_theme_service.dart';
import '../../../../test/browser/test_clipboard.dart';
import '../../../../test/browser/test_code_editor.dart';
import '../../../../test/common/core/test_language_id_codec.dart';
import '../../../../test/common/test_font_info.dart';
import '../../../../test/common/test_tokenization_support.dart';

class _Font() extends FontMeasurements {
  this : super((_, _) => const []);

  @override
  FontInfo readFontInfo(BareFontInfo font) => createTestFontInfo();
}

const _kCss = LanguageConfiguration(
  comments: CommentRule(blockComment: (open: '/*', close: '*/')),
);

const _kJavaScript = LanguageConfiguration(
  comments: CommentRule(
    lineComment: LineCommentConfig(comment: '//'),
    blockComment: (open: '/*', close: '*/'),
  ),
);

/// What each command makes of a second line with the cursor in column 3, in a language
/// with only block comments.
const _kResults = {
  'editor.action.blockComment': (' b', ' b/*  */', Position(2, 6)),
  'editor.action.commentLine': (' b', ' /* b */', Position(2, 6)),
  'editor.action.addCommentLine': (' b', ' /* b */', Position(2, 6)),
  'editor.action.removeCommentLine': (' /* b */', ' b', Position(2, 2)),
};

/// The command of each key, and its keys on Linux if they are others.
const _kKeys = <(KeyPress, String, {KeyPress? linux})>[
  (
    KeyPress(.keyA, shift: true, alt: true),
    'editor.action.blockComment',
    linux: KeyPress(.keyA, ctrlCmd: true, shift: true),
  ),
  (KeyPress(.slash, ctrlCmd: true), 'editor.action.commentLine', linux: null),
  (
    KeyPress(.keyK, ctrlCmd: true, then: KeyPress(.keyC, ctrlCmd: true)),
    'editor.action.addCommentLine',
    linux: null,
  ),
  (
    KeyPress(.keyK, ctrlCmd: true, then: KeyPress(.keyU, ctrlCmd: true)),
    'editor.action.removeCommentLine',
    linux: null,
  ),
];

/// The commands, and what they do in another way than VS Code; `port/notes/cursor.md`
/// says what that does. The other tests here are upstream's.
void main() {
  test('every command is there once', () {
    expect([
      for (final command in CommentCommands.all) command.id,
    ], unorderedEquals(_kResults.keys));
  });

  test('an app has the commands and their keys without asking for them', () {
    final services = EditorServices(
      fontMeasurements: _Font(),
      themes: TestThemeService(),
      scheduleAtNextAnimationFrame: (_) => Disposable.none,
      clipboard: TestClipboard(),
    );
    addTearDown(services.dispose);
    final commands = services.commands;
    for (final command in CommentCommands.all) {
      expect(commands[command.id], same(command));
    }
    expect(
      EditorServices.defaultKeyBindings,
      containsAll(CommentCommands.keyBindings),
    );
  });

  test('every command is a step of its own to undo', () {
    void type(TestCodeEditor editor) => editor.model.pushEditOperations(null, [
      const SingleEditOperation(range: Range(1, 3, 1, 3), text: 'x'),
    ], null);
    for (final command in CommentCommands.all) {
      final (line, text, position) = _kResults[command.id]!;
      withTestCodeEditor(' a\n$line', configuration: _kCss, (editor) {
        editor.position = const Position(2, 3);
        type(editor);
        expect(command.executeJson(editor).status, CommandStatus.ran);
        expect(
          editor.value.replaceFirst('x', ''),
          ' a\n$text',
          reason: command.id,
        );
        expect(editor.position, position, reason: command.id);
        expect(editor.executed, [command.id]);
        final result = editor.value;
        type(editor);
        editor.model.undo();
        expect(editor.value, result, reason: command.id);
        editor.model.undo();
        expect(editor.value, ' ax\n$line', reason: command.id);
      });
    }
  });

  test('no command runs in a read-only editor', () {
    withTestCodeEditor(
      'a b',
      options: EditorOptions(readOnly: true),
      configuration: _kCss,
      (editor) {
        for (final command in CommentCommands.all) {
          expect(command.canRun(editor), isFalse, reason: command.id);
        }
      },
    );
  });

  test('every key', () {
    final previous = operatingSystem;
    addTearDown(() => operatingSystem = previous);
    expect(CommentCommands.keyBindings, hasLength(_kKeys.length));
    withTestCodeEditor('', (editor) {
      for (final system in OperatingSystem.values) {
        operatingSystem = system;
        for (final (key, id, :linux) in _kKeys) {
          final own = system == .linux ? linux : null;
          final binding = findKeyBinding(
            CommentCommands.keyBindings,
            own ?? key,
            editor,
          );
          expect(binding?.command.id, id, reason: '$system');
          expect(binding?.weight, 100);
          expect(binding?.keysOn(system), [own ?? key], reason: '$system');
          if (own != null) {
            expect(
              findKeyBinding(CommentCommands.keyBindings, key, editor),
              isNull,
            );
          }
        }
      }
    });
  });

  group('block comments', () {
    void expectToggled(
      String text,
      List<Selection> selections,
      String expected,
      List<Selection> expectedSelections, {
      CharacterPair tokens = (open: '/*', close: '*/'),
      EditorOptions? options,
    }) => withTestCodeEditor(
      text,
      options: options,
      configuration: LanguageConfiguration(
        comments: CommentRule(blockComment: tokens),
      ),
      (editor) {
        editor.selections = selections;
        CommentCommands.toggleBlockComment.execute(editor);
        expect(editor.value, expected);
        expect(editor.selections, expectedSelections);
      },
    );

    test('a comment with one space goes away, and nothing beside it', () {
      for (final text in ['/**/', '/* */', '/*  */']) {
        expectToggled(
          'abc${text}d',
          const [Selection(1, 6, 1, 6)],
          'abcd',
          const [Selection(1, 4, 1, 4)],
        );
      }
      expectToggled(
        'a/*   */b',
        const [Selection(1, 5, 1, 5)],
        'a b',
        const [Selection(1, 2, 1, 3)],
      );
    });

    test('a token that is a space, as in ini files', () {
      const tokens = (open: '#', close: ' ');
      expectToggled(
        '# foo bar',
        const [Selection(1, 1, 1, 1)],
        'foo bar',
        const [Selection(1, 1, 1, 1)],
        tokens: tokens,
      );
      expectToggled(
        'key: # note',
        const [Selection(1, 7, 1, 7)],
        'key: note',
        const [Selection(1, 6, 1, 6)],
        tokens: tokens,
      );
      expectToggled(
        'a/*  */b',
        const [Selection(1, 5, 1, 5)],
        'ab',
        const [Selection(1, 2, 1, 2)],
        tokens: (open: '/* ', close: ' */'),
      );
    });

    test('two tokens that share a character are no comment', () {
      expectToggled(
        'abc/*/d',
        const [Selection(1, 6, 1, 6)],
        'abc/*/*  *//d',
        const [Selection(1, 9, 1, 9)],
      );
      expectToggled(
        '<!-->',
        const [Selection(1, 1, 1, 1)],
        '<!--  --><!-->',
        const [Selection(1, 6, 1, 6)],
        tokens: (open: '<!--', close: '-->'),
      );
    });

    test('the same token at both ends', () {
      const tokens = (open: '"""', close: '"""');
      expectToggled(
        '""" hello """',
        const [Selection(1, 6, 1, 6)],
        'hello',
        const [Selection(1, 1, 1, 6)],
        tokens: tokens,
      );
      // Near one of the two it counts as both, as upstream.
      expectToggled(
        '""" hello """',
        const [Selection(1, 9, 1, 9)],
        '""" hell"""  """o """',
        const [Selection(1, 13, 1, 13)],
        tokens: tokens,
      );
      // One alone begins no comment and ends none.
      expectToggled(
        'a """',
        const [Selection(1, 6, 1, 6)],
        'a """"""  """',
        const [Selection(1, 10, 1, 10)],
        tokens: tokens,
      );
    });

    test('at several cursors', () {
      expectToggled(
        'one\ntwo',
        const [Selection(2, 1, 2, 4), Selection(1, 4, 1, 1)],
        '/* one */\n/* two */',
        const [Selection(2, 4, 2, 7), Selection(1, 4, 1, 7)],
      );
      // Two in one comment have the same text of it afterwards.
      expectToggled(
        '/* one */',
        const [Selection(1, 5, 1, 5), Selection(1, 6, 1, 6)],
        'one',
        const [Selection(1, 1, 1, 4)],
      );
    });

    test('without spaces by the option', () {
      final options = EditorOptions(
        comments: const EditorCommentsOptions(insertSpace: false),
      );
      expectToggled(
        'one',
        const [Selection(1, 1, 1, 4)],
        '/*one*/',
        const [Selection(1, 3, 1, 6)],
        options: options,
      );
      expectToggled(
        '/* */',
        const [Selection(1, 3, 1, 3)],
        ' ',
        const [Selection(1, 1, 1, 2)],
        options: options,
      );
    });

    test('nothing happens in a language without them', () {
      for (final tokens in const [
        null,
        (open: '', close: '*/'),
        (open: '/*', close: ''),
      ]) {
        withTestCodeEditor(
          'one',
          configuration: LanguageConfiguration(
            comments: CommentRule(blockComment: tokens),
          ),
          (editor) {
            CommentCommands.toggleBlockComment.execute(editor);
            expect(editor.value, 'one');
          },
        );
      }
    });

    test('the language where a selection begins has the tokens', () {
      final outer = LanguageId.plainText.value;
      // Without comments
      final other = LanguageId.nullLanguage.value;
      final registration = tokenizationRegistry.register(
        kPlaintextLanguageId,
        TestTokenizationSupport(
          (line, state) => (
            tokens: [
              0,
              outer,
              if (line.indexOf('<') case final start && > 0) ...[start, other],
            ],
            endState: state,
          ),
        ),
      );
      addTearDown(registration.dispose);
      for (final (selection, expected) in const [
        (Selection(1, 1, 1, 5), '/* a <x */\nb <y'),
        (Selection(1, 3, 1, 5), 'a <x\nb <y'),
        // Its tokens are not there yet, and it is not worth the time to make
        // those of the line before too.
        (Selection(2, 3, 2, 5), 'a <x\nb /* <y */'),
      ]) {
        withTestCodeEditor('a <x\nb <y', configuration: _kCss, (editor) {
          editor.selections = [selection];
          CommentCommands.toggleBlockComment.execute(editor);
          expect(editor.value, expected);
        });
      }
    });
  });

  group('line comments', () {
    void expectChanged(
      String text,
      List<Selection> selections,
      String expected,
      List<Selection> expectedSelections, {
      LineCommentEditorCommand command = CommentCommands.toggleLineComment,
      LanguageConfiguration configuration = _kJavaScript,
      EditorOptions? options,
    }) => withTestCodeEditor(
      text,
      options: options,
      configuration: configuration,
      (editor) {
        editor.selections = selections;
        command.execute(editor);
        expect(editor.value, expected);
        expect(editor.selections, expectedSelections);
      },
    );

    group('a line changes once, for the selection that was made first', () {
      test('of two that meet in it', () {
        const lower = Selection(3, 2, 5, 2);
        const upper = Selection(1, 1, 3, 2);
        const movedLower = Selection(3, 5, 5, 5);
        const movedUpper = Selection(1, 4, 3, 5);
        for (final selections in const [
          [lower, upper],
          [upper, lower],
        ]) {
          expectChanged(
            'a\nb\nc\nd\ne',
            selections,
            '// a\n// b\n// c\n// d\n// e',
            const [movedUpper, movedLower],
          );
        }
      });

      test('and is asked with the lines of that one', () {
        // Line 2 is a comment already: with line 1 it gets another one, and with
        // line 3 it loses its own.
        const upper = Selection(1, 1, 2, 5);
        const lower = Selection(2, 5, 3, 5);
        for (final (selections, expected) in const [
          ([upper, lower], '// a\n// // b\nc'),
          ([lower, upper], '// a\nb\nc'),
        ]) {
          withTestCodeEditor('a\n// b\n// c', configuration: _kJavaScript, (
            editor,
          ) {
            editor.selections = selections;
            CommentCommands.toggleLineComment.execute(editor);
            expect(editor.value, expected);
          });
        }
      });

      test('also if it is made from below, or lies between two others', () {
        const texts = ['a', 'b', 'c', 'd', 'e'];
        final all = [for (final text in texts) '// $text'].join('\n');
        const selections = [
          Selection(4, 1, 2, 2),
          Selection(5, 2, 4, 1),
          Selection(2, 2, 1, 1),
        ];
        for (final order in const [
          [0, 1, 2],
          [1, 0, 2],
          [2, 1, 0],
        ]) {
          expectChanged(
            texts.join('\n'),
            [for (final i in order) selections[i]],
            all,
            const [
              Selection(2, 5, 1, 4),
              Selection(4, 1, 2, 5),
              Selection(5, 5, 4, 4),
            ],
          );
        }
      });

      test('also of three cursors', () {
        expectChanged(
          'one\ntwo',
          const [
            Selection(1, 1, 1, 1),
            Selection(2, 1, 2, 1),
            Selection(2, 3, 2, 3),
          ],
          '// one\n// two',
          const [
            Selection(1, 4, 1, 4),
            Selection(2, 4, 2, 4),
            Selection(2, 6, 2, 6),
          ],
        );
      });

      test('and the first line that is left says the language', () {
        // As CSS with a script: the lines with `let` have line comments.
        final registration = tokenizationRegistry.register(
          kPlaintextLanguageId,
          TestTokenizationSupport(
            (line, state) => (
              tokens: [
                0,
                (line.startsWith('let')
                        ? LanguageId.nullLanguage
                        : LanguageId.plainText)
                    .value,
              ],
              endState: state,
            ),
          ),
        );
        addTearDown(registration.dispose);
        withTestCodeEditor('x\ny\nlet a;', configuration: _kCss, (editor) {
          final inner = editor.configurations.register(
            TestLanguageIdCodec().decodeLanguageId(.nullLanguage),
            _kJavaScript,
          );
          addTearDown(inner.dispose);
          editor.model.tokenization.forceTokenization(3);
          editor.selections = const [
            Selection(1, 1, 2, 2),
            Selection(2, 2, 3, 2),
          ];
          CommentCommands.toggleLineComment.execute(editor);
          expect(editor.value, '/* x\ny */\n// let a;');
        });
      });

      test('but not for one that only ends before it', () {
        // Line 3 is of the second selection, although the first one goes to it.
        expectChanged(
          'a\nb\nc\nd\ne',
          const [Selection(1, 1, 3, 1), Selection(3, 1, 5, 2)],
          '// a\n// b\n// c\n// d\n// e',
          const [Selection(1, 4, 3, 1), Selection(3, 4, 5, 5)],
        );
        expectChanged(
          'a\nb',
          const [Selection(1, 1, 2, 1), Selection(2, 2, 2, 2)],
          '// a\n// b',
          const [Selection(1, 4, 2, 1), Selection(2, 5, 2, 5)],
        );
      });

      test('with block comments too', () {
        expectChanged(
          'a\nb\nc\nd\ne',
          const [Selection(1, 1, 3, 2), Selection(3, 2, 5, 2)],
          '/* a\nb\nc */\n/* d\ne */',
          const [Selection(1, 4, 3, 2), Selection(3, 5, 5, 2)],
          configuration: _kCss,
        );
      });
    });

    group('each selection keeps its text', () {
      test('if there is nothing to do for it', () {
        expectChanged(
          '// aaaa\nb\nc',
          const [Selection(1, 1, 1, 5), Selection(1, 6, 3, 2)],
          'aaaa\nb\nc',
          const [Selection(1, 1, 1, 2), Selection(1, 3, 3, 2)],
          command: CommentCommands.removeLineComment,
        );
      });

      test('also with more than a thousand', () {
        const count = 1100;
        expectChanged(
          List.filled(count, 'ab').join('\n'),
          [for (var i = 1; i <= count; i++) Selection(i, 2, i, 2)],
          List.filled(count, '// ab').join('\n'),
          [for (var i = 1; i <= count; i++) Selection(i, 5, i, 5)],
        );
      });

      test('over a thousand lines', () {
        const count = 1000;
        expectChanged(
          List.filled(count, 'ab').join('\n'),
          const [Selection(1, 2, count, 2)],
          List.filled(count, '// ab').join('\n'),
          const [Selection(1, 5, count, 5)],
        );
      });

      test('and stays if it was made before one above it', () {
        expectChanged(
          '// a\nb\nc',
          const [Selection(3, 1, 3, 1), Selection(1, 5, 1, 5)],
          'a\nb\nc',
          const [Selection(1, 2, 1, 2), Selection(3, 1, 3, 1)],
          command: CommentCommands.removeLineComment,
        );
      });

      test('up to the end of a line without text', () {
        const text = '    \n    \nx';
        const expected = '    // \n    // \nx';
        for (final (selection, moved) in const [
          (Selection(1, 1, 2, 5), Selection(1, 1, 2, 8)),
          (Selection(2, 5, 1, 1), Selection(2, 5, 1, 1)),
        ]) {
          expectChanged(text, [selection], expected, [moved]);
        }
      });

      test('and its direction, with only a line break', () {
        for (final (selection, moved) in const [
          (Selection(1, 3, 2, 1), Selection(1, 6, 2, 1)),
          (Selection(2, 1, 1, 3), Selection(2, 1, 1, 6)),
        ]) {
          expectChanged('ab\nc', [selection], '// ab\nc', [moved]);
        }
      });
    });

    test('a language without them gets block comments', () {
      void expectToggled(
        String text,
        Selection selection,
        String expected,
        Selection expectedSelection, [
        LanguageConfiguration configuration = _kCss,
      ]) => expectChanged(
        text,
        [selection],
        expected,
        [expectedSelection],
        configuration: configuration,
      );

      // Between two comments the first one goes away, and the other stays whole.
      expectToggled(
        '/* a *//* b */',
        const Selection(1, 8, 1, 8),
        'a/* b */',
        const Selection(1, 2, 1, 2),
      );
      expectToggled(
        '/* a */ x: y; /* b */',
        const Selection(1, 11, 1, 11),
        'a x: y; /* b */',
        const Selection(1, 5, 1, 5),
      );
      // The two tokens at the ends are of different comments.
      expectToggled(
        '/* a */\nx\n/* b */',
        const Selection(1, 1, 3, 8),
        '/* /* a */\nx\n/* b */ */',
        const Selection(1, 4, 3, 8),
      );
      expectToggled(
        '/* a */ x /* b */',
        const Selection(1, 1, 1, 18),
        '/* /* a */ x /* b */ */',
        const Selection(1, 4, 1, 21),
      );
      // A comment around whole ones goes away again.
      expectToggled(
        '/* /* a */\nx\n/* b */ */',
        const Selection(1, 4, 3, 8),
        '/* a */\nx\n/* b */',
        const Selection(1, 1, 3, 8),
      );
      // With the last token alone in its line
      expectChanged(
        '/* /* a */\nx\n*/',
        const [Selection(1, 4, 3, 3)],
        '/* a */\nx\n',
        const [Selection(1, 1, 3, 1)],
        configuration: _kCss,
      );
      expectToggled(
        ' /* /* a */ x: y; /* b */ */',
        const Selection(1, 16, 1, 16),
        ' /* a */ x: y; /* b */',
        const Selection(1, 13, 1, 13),
      );
      // The same token at both ends
      expectToggled(
        '""" a """ x """ b """',
        const Selection(1, 1, 1, 22),
        '""" """ a """ x """ b """ """',
        const Selection(1, 5, 1, 26),
        const LanguageConfiguration(
          comments: CommentRule(blockComment: (open: '"""', close: '"""')),
        ),
      );
      // The last line has a whole one.
      expectToggled(
        'x\n/**/ b',
        const Selection(1, 1, 2, 4),
        'x\n b',
        const Selection(1, 1, 2, 1),
      );
      // Tokens that share a character, and those that do not.
      expectToggled(
        'a/*/b',
        const Selection(1, 1, 1, 1),
        '/* a/*/b */',
        const Selection(1, 4, 1, 4),
      );
      expectToggled(
        'a/* */b',
        const Selection(1, 4, 1, 4),
        'ab',
        const Selection(1, 2, 1, 2),
      );
      expectToggled(
        '/*/ a */',
        const Selection(1, 6, 1, 6),
        '/ a',
        const Selection(1, 4, 1, 4),
      );
      expectToggled(
        '/* a\nb */*c*//*',
        const Selection(1, 1, 2, 8),
        'a\nb */*c/*',
        const Selection(1, 1, 2, 7),
      );
      // The cursor is inside of an empty comment, wherever it was.
      for (final column in const [1, 3, 5]) {
        expectToggled(
          '    ',
          Selection(1, column, 1, column),
          '    /*  */',
          const Selection(1, 8, 1, 8),
        );
      }
    });

    test('there the one to add only adds', () {
      void expectAdded(
        String text,
        List<Selection> selections, [
        String? expected,
        List<Selection>? expectedSelections,
      ]) => expectChanged(
        text,
        selections,
        expected ?? text,
        expectedSelections ?? selections,
        command: CommentCommands.addLineComment,
        configuration: _kCss,
      );

      // Nothing happens where all text is in comments, also with others inside.
      for (final (text, selection) in const [
        ('  /* a */ ', Selection(1, 7, 1, 7)),
        ('/* a */', Selection(1, 1, 1, 8)),
        ('/* a\nb */', Selection(1, 2, 2, 3)),
        ('\n/* a */\n ', Selection(1, 1, 3, 2)),
        ('/* a */\n\n/* b\nc */', Selection(1, 1, 4, 5)),
        ('/* a */ /* b */', Selection(1, 2, 1, 2)),
        ('/* a/*b */', Selection(1, 2, 1, 2)),
        ('/* /* a */\nx\n/* b */ */', Selection(1, 4, 3, 8)),
        // As in JavaScript, where a line without text gets none
        ('a\n  \nb', Selection(2, 2, 2, 2)),
      ]) {
        expectAdded(text, [selection]);
      }
      // The text between two comments is in none.
      expectAdded(
        '/* a\nb */\nx\n/* c\nd */',
        const [Selection(1, 1, 5, 5)],
        '/* /* a\nb */\nx\n/* c\nd */ */',
        const [Selection(1, 4, 5, 5)],
      );
      // Of some lines only one is a comment.
      expectAdded(
        '/* a */\nb',
        const [Selection(1, 1, 2, 2)],
        '/* /* a */\nb */',
        const [Selection(1, 4, 2, 2)],
      );
      // As in JavaScript, where a line with a comment behind its text gets one too.
      expectAdded(
        'a /* b */',
        const [Selection(1, 6, 1, 6)],
        '/* a /* b */ */',
        const [Selection(1, 9, 1, 9)],
      );
      expectAdded(
        '/* a */\nb',
        const [Selection(2, 2, 2, 2), Selection(1, 5, 1, 5)],
        '/* a */\n/* b */',
        const [Selection(1, 5, 1, 5), Selection(2, 5, 2, 5)],
      );
    });

    test('there the one to remove only removes', () {
      void expectRemoved(
        String text,
        List<Selection> selections, [
        String? expected,
        List<Selection>? expectedSelections,
      ]) => expectChanged(
        text,
        selections,
        expected ?? text,
        expectedSelections ?? selections,
        command: CommentCommands.removeLineComment,
        configuration: _kCss,
      );

      for (final (text, selection) in const [
        ('ab', Selection(1, 2, 1, 2)),
        ('    ', Selection(1, 2, 1, 2)),
        ('a\nb', Selection(1, 1, 2, 2)),
        // Each has text beside it, as a note behind the code.
        ('x /* a */', Selection(1, 6, 1, 6)),
        ('/* a */ x', Selection(1, 4, 1, 4)),
        ('/* a */ x /* b */', Selection(1, 1, 1, 18)),
        ('p > */* a\n/* b */', Selection(1, 1, 2, 8)),
        ('a\nx /* b */\nc /* d */', Selection(1, 1, 3, 8)),
        // It begins before the selection, or goes on behind it.
        ('/* a\nb */', Selection(2, 1, 2, 5)),
        ('a\n/* b\nc */', Selection(1, 1, 2, 5)),
      ]) {
        expectRemoved(text, [selection]);
      }
      // One around all lines, also with others inside
      expectRemoved(
        '/* a\nb */',
        const [Selection(1, 4, 2, 2)],
        'a\nb',
        const [Selection(1, 1, 2, 2)],
      );
      expectRemoved(
        'p\n/* /* a */\nx\n/* b */ */\nq',
        const [Selection(1, 1, 5, 2)],
        'p\n/* a */\nx\n/* b */\nq',
        const [Selection(1, 1, 5, 2)],
      );
      expectRemoved(
        '/* /* a */b */',
        const [Selection(1, 11, 1, 11)],
        '/* a */b',
        const [Selection(1, 8, 1, 8)],
      );
      // As CSS reads it, a comment ends at the first token to end one.
      expectRemoved(
        '/* /* a */ */\n/* b/*c */\n/* d */\n/*/*/\n/*/*/ */',
        const [Selection(1, 1, 5, 9)],
        '/* a */\nb/*c\nd\n/\n/*/*/ */',
        const [Selection(1, 1, 5, 9)],
      );
      expectRemoved(
        '/* a\n/* b */\n/* c',
        const [Selection(1, 1, 3, 5)],
        'a\n/* b\n/* c',
        const [Selection(1, 1, 3, 5)],
      );
      // Beside another comment, but not beside text
      expectRemoved(
        ' /* a */ /* b\nc *//* d */\n/* e */ x /* f\ng */ /* h */',
        const [Selection(1, 1, 4, 14)],
        ' a b\ncd\n/* e */ x /* f\ng */ h',
        const [Selection(1, 1, 4, 7)],
      );
      // Each that has lines of its own, as in JavaScript
      expectRemoved(
        '/* a */\nx\n  /* b */ \n/* c\n\nd */\ny',
        const [Selection(1, 4, 7, 2)],
        'a\nx\n  b \nc\n\nd\ny',
        const [Selection(1, 1, 7, 2)],
      );
      expectRemoved(
        '/* a\nb */\nx\n/* c\nd */',
        const [Selection(1, 1, 5, 5)],
        'a\nb\nx\nc\nd',
        const [Selection(1, 1, 5, 2)],
      );
      expectRemoved(
        '/* a */\nb\n/* c */',
        const [
          Selection(3, 5, 3, 5),
          Selection(2, 2, 2, 2),
          Selection(1, 5, 1, 5),
        ],
        'a\nb\nc',
        const [
          Selection(1, 2, 1, 2),
          Selection(2, 2, 2, 2),
          Selection(3, 2, 3, 2),
        ],
      );
      // The same token at both ends
      expectChanged(
        '""" a """\nb\n""" c """',
        const [Selection(1, 1, 3, 10)],
        'a\nb\nc',
        const [Selection(1, 1, 3, 2)],
        command: CommentCommands.removeLineComment,
        configuration: const LanguageConfiguration(
          comments: CommentRule(blockComment: (open: '"""', close: '"""')),
        ),
      );
    });

    test('there the one to add sees a comment that begins above', () {
      const metadata = 1 << 8;
      expect(
        const TokenMetadata(metadata).tokenType,
        StandardTokenType.comment,
      );
      final registration = tokenizationRegistry.register(
        kPlaintextLanguageId,
        TestTokenizationSupport(
          (line, state) => (
            tokens: [
              0,
              LanguageId.plainText.value,
              // Without the white space before it
              if (line.indexOf('b') case final start && >= 0) ...[
                start,
                LanguageId.plainText.value | metadata,
              ],
            ],
            endState: state,
          ),
        ),
      );
      addTearDown(registration.dispose);
      for (final (text, line, isTokenized, expected) in const [
        ('/* a\n  b\nc */', 2, true, '/* a\n  b\nc */'),
        // Its tokens are not there, or say that only a part of it is a comment.
        ('/* a\n  b\nc */', 2, false, '/* a\n  /* b */\nc */'),
        ('x\na b', 2, true, 'x\n/* a b */'),
      ]) {
        withTestCodeEditor(text, configuration: _kCss, (editor) {
          if (isTokenized) editor.model.tokenization.forceTokenization(line);
          editor.position = Position(line, 1);
          CommentCommands.addLineComment.execute(editor);
          expect(editor.value, expected);
        });
      }
    });

    test('there the option says whether a line without text gets one', () {
      expectChanged(
        'a\n\nb',
        const [Selection(2, 1, 2, 1)],
        'a\n/*  */\nb',
        const [Selection(2, 4, 2, 4)],
        command: CommentCommands.addLineComment,
        configuration: _kCss,
        options: EditorOptions(
          comments: const EditorCommentsOptions(ignoreEmptyLines: false),
        ),
      );
    });

    test('the end of a line stays in its block comment', () {
      expectChanged(
        ' ab',
        const [Selection(1, 4, 1, 4)],
        ' /* ab */',
        const [Selection(1, 7, 1, 7)],
        configuration: _kCss,
      );
      expectChanged(
        ' ab\ncd',
        const [Selection(1, 3, 2, 3)],
        ' /* ab\ncd */',
        const [Selection(1, 6, 2, 3)],
        configuration: _kCss,
      );
    });

    test('nothing goes away from a line without a comment', () {
      // The token of such a language is in the first column.
      const configuration = LanguageConfiguration(
        comments: CommentRule(
          lineComment: LineCommentConfig(comment: '#', noIndent: true),
        ),
      );
      expectChanged(
        '# a\n    \n  b',
        const [Selection(1, 1, 3, 4)],
        'a\n    \n  b',
        const [Selection(1, 1, 3, 4)],
        command: CommentCommands.removeLineComment,
        configuration: configuration,
        options: EditorOptions(
          comments: const EditorCommentsOptions(ignoreEmptyLines: false),
        ),
      );
    });

    test('a token of letters in upper and in lower case', () {
      const configuration = LanguageConfiguration(
        comments: CommentRule(lineComment: LineCommentConfig(comment: '@Zz')),
      );
      for (final (text, expected) in const [
        ('@zZ a', 'a'),
        ('@ZZ a', 'a'),
        // Not a letter, but as far from one as the two cases are
        ('`Zz a', '@Zz `Zz a'),
      ]) {
        withTestCodeEditor(text, configuration: configuration, (editor) {
          CommentCommands.toggleLineComment.execute(editor);
          expect(editor.value, expected);
        });
      }
    });

    test('shows the cursors afterwards', () {
      withTestCodeEditor('a', configuration: _kJavaScript, (editor) {
        CommentCommands.toggleLineComment.execute(editor);
        expect(editor.viewModel.revealed, [
          ('all', kProgramSource, horizontally: true, minimally: false),
        ]);
      });
    });

    test('to add and to remove', () {
      const text = 'a\n// b';
      const selection = Selection(1, 1, 2, 5);
      expectChanged(
        text,
        const [selection],
        '// a\n// // b',
        const [Selection(1, 4, 2, 8)],
        command: CommentCommands.addLineComment,
      );
      expectChanged(
        text,
        const [selection],
        'a\nb',
        const [Selection(1, 1, 2, 2)],
        command: CommentCommands.removeLineComment,
      );
    });

    test('by the options', () {
      expectChanged(
        'a\n\nb',
        const [Selection(1, 1, 3, 2)],
        '//a\n//\n//b',
        const [Selection(1, 3, 3, 4)],
        options: EditorOptions(
          comments: const EditorCommentsOptions(
            insertSpace: false,
            ignoreEmptyLines: false,
          ),
        ),
      );
    });

    test('no change is no step to undo, and moves no cursor', () {
      for (final configuration in const [
        LanguageConfiguration(),
        _kJavaScript,
      ]) {
        withTestCodeEditor('a', configuration: configuration, (editor) {
          editor.position = const Position(1, 2);
          CommentCommands.removeLineComment.execute(editor);
          expect(editor.value, 'a');
          expect(editor.model.canUndo, isFalse);
          expect(editor.position, const Position(1, 2));
        });
      }
    });

    test('the first line of a selection has the token for all of them', () {
      final outer = LanguageId.plainText.value;
      final other = LanguageId.nullLanguage.value;
      // As a script in HTML
      final registration = tokenizationRegistry.register(
        kPlaintextLanguageId,
        TestTokenizationSupport(
          (line, state) => (
            tokens: [0, line.contains('b;') ? other : outer],
            endState: state,
          ),
        ),
      );
      addTearDown(registration.dispose);
      const text = '<script>\nlet a;\n    let b;\n</script>';
      for (final noIndent in const [false, true]) {
        for (final (selection, expected) in [
          (
            const Selection(3, 1, 4, 2),
            '<script>\nlet a;\n//     let b;\n// </script>',
          ),
          (
            const Selection(1, 1, 3, 2),
            '<!-- <script>\nlet a;\n    let b; -->\n</script>',
          ),
          (
            const Selection(3, 4, 3, 4),
            noIndent
                ? '<script>\nlet a;\n//     let b;\n</script>'
                : '<script>\nlet a;\n    // let b;\n</script>',
          ),
        ]) {
          withTestCodeEditor(
            text,
            configuration: const LanguageConfiguration(
              comments: CommentRule(blockComment: (open: '<!--', close: '-->')),
            ),
            (editor) {
              final inner = editor.configurations.register(
                TestLanguageIdCodec().decodeLanguageId(.nullLanguage),
                LanguageConfiguration(
                  comments: CommentRule(
                    lineComment: LineCommentConfig(
                      comment: '//',
                      noIndent: noIndent,
                    ),
                  ),
                ),
              );
              addTearDown(inner.dispose);
              editor.model.tokenization.forceTokenization(4);
              editor.selections = [selection];
              CommentCommands.toggleLineComment.execute(editor);
              expect(editor.value, expected);
            },
          );
        }
      }
    });
  });
}
