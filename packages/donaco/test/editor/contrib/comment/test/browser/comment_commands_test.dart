import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/browser/key_binding.dart';
import 'package:donaco/src/editor/common/encoded_token_attributes.dart';
import 'package:test/test.dart';

import '../../../../../platform/theme/test/common/test_theme_service.dart';
import '../../../../test/browser/test_clipboard.dart';
import '../../../../test/browser/test_code_editor.dart';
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

/// What each command makes of `' a'`, `' b'` with the cursor at the end.
const _kResults = {
  'editor.action.blockComment': (' a\n b/*  */', Position(2, 6)),
};

/// The command of each key, and its keys on Linux if they are others.
const _kKeys = <(KeyPress, String, {KeyPress? linux})>[
  (
    KeyPress(.keyA, shift: true, alt: true),
    'editor.action.blockComment',
    linux: KeyPress(.keyA, ctrlCmd: true, shift: true),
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
      final (text, position) = _kResults[command.id]!;
      withTestCodeEditor(' a\n b', configuration: _kCss, (editor) {
        editor.position = const Position(2, 3);
        type(editor);
        expect(command.executeJson(editor).status, CommandStatus.ran);
        expect(editor.value.replaceFirst('x', ''), text, reason: command.id);
        expect(editor.position, position, reason: command.id);
        expect(editor.executed, [command.id]);
        final result = editor.value;
        type(editor);
        editor.model.undo();
        expect(editor.value, result, reason: command.id);
        editor.model.undo();
        expect(editor.value, ' ax\n b', reason: command.id);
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
}
