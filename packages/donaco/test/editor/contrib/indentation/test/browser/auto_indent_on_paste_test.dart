import 'package:donaco/donaco.dart';
import 'package:test/test.dart';

import '../../../../../base/test/common/utils.dart';
import '../../../../../platform/theme/test/common/test_theme_service.dart';
import '../../../../test/browser/test_clipboard.dart';
import '../../../../test/common/modes/supports/indentation_rules.dart';
import '../../../../test/common/test_font_info.dart';
import '../../../../test/common/test_tokenization_support.dart';

class _Font() extends FontMeasurements {
  this : super((_, _) => const []);

  @override
  FontInfo readFontInfo(BareFontInfo font) => createTestFontInfo();
}

/// Whether a string goes on in the next line.
class const _State({required final bool isString}) implements IState {
  @override
  IState clone() => this;

  @override
  bool equals(IState other) => other is _State && other.isString == isString;
}

const _kLanguage = 'pasteLanguage';

/// The option `autoIndentOnPaste` in an editor, and what it does in another way than in
/// VS Code; `port/notes/cursor.md` says what that does. Upstream's tests are in
/// `auto_indent_on_paste_upstream_test.dart`.
void main() {
  ensureNoErrorsAreReportedInTestSuite();

  CodeEditor create(
    String text, {
    bool isOn = true,
    bool? withinString,
    EditorAutoIndentStrategy? autoIndent,
    bool insertSpaces = true,
  }) {
    final font = _Font();
    final themes = TestThemeService();
    final services = EditorServices(
      fontMeasurements: font,
      themes: themes,
      scheduleAtNextAnimationFrame: (_) => Disposable.none,
      clipboard: TestClipboard(),
    );
    final registrations = [
      services.languages.registerLanguage(
        const LanguageExtensionPoint(id: _kLanguage),
      ),
      services.languageConfigurations.register(
        _kLanguage,
        LanguageConfiguration(
          brackets: const [(open: '{', close: '}')],
          indentationRules: javascriptIndentationRules,
        ),
      ),
      // "`" is for a string that can have several lines.
      tokenizationRegistry.register(
        _kLanguage,
        TestTokenizationSupport((line, state) {
          var isString = (state as _State).isString;
          final tokens = <int>[];
          for (var i = 0; i < line.length || i == 0; i++) {
            final isMark = i < line.length && line[i] == '`';
            final metadata =
                services.languages.languageIdCodec
                    .encodeLanguageId(_kLanguage)
                    .value |
                (isString || isMark ? 2 : 0) << 8;
            if (tokens.isEmpty || tokens.last != metadata) {
              tokens.addAll([i, metadata]);
            }
            if (isMark) isString = !isString;
          }
          return (tokens: tokens, endState: _State(isString: isString));
        }, initialState: const _State(isString: false)),
      ),
    ];
    final model = services.createText(text, language: _kLanguage)
      ..updateOptions(tabSize: 4, insertSpaces: insertSpaces);
    final editor = CodeEditor(
      services,
      text: model,
      options: EditorOptions(
        autoIndentOnPaste: isOn,
        autoIndentOnPasteWithinString: withinString,
        autoIndent: autoIndent,
      ),
    );
    addTearDown(() {
      editor.dispose();
      model.dispose();
      for (final registration in registrations) {
        registration.dispose();
      }
      services.dispose();
      themes.dispose();
      font.dispose();
    });
    return editor;
  }

  void expectPaste(
    CodeEditor editor,
    Selection selection,
    String text,
    String expected, {
    Selection? at,
  }) {
    // As those of a text that a user sees
    editor.text.tokenization.forceTokenization(editor.text.lineCount);
    editor
      ..selection = selection
      ..paste(text, pasteOnNewLine: false);
    expect(editor.text.getValue(), expected);
    if (at != null) expect(editor.selection, at);
  }

  const start = Selection(2, 1, 2, 1);

  test('gives what is pasted the indentation of its place', () {
    expectPaste(
      create('f {\n\n}'),
      start,
      'x();\nif (y) {\n    z();\n}',
      'f {\n    x();\n    if (y) {\n        z();\n    }\n}',
      at: const Selection(5, 6, 5, 6),
    );
    // To the left too, and as the options of the text want it
    expectPaste(
      create('f {\n\n}', insertSpaces: false),
      start,
      '        x();\n        y();',
      'f {\n\tx();\n\ty();\n}',
    );
  });

  test('does nothing while the option is off, or while less is indented', () {
    expectPaste(create('f {\n\n}', isOn: false), start, 'x', 'f {\nx\n}');
    expectPaste(
      create('f {\n\n}', autoIndent: .advanced),
      start,
      'x',
      'f {\nx\n}',
    );
  });

  test('the options count from when they change', () {
    final editor = create('f {\n\n}', isOn: false);
    void change({bool isOn = true, EditorAutoIndentStrategy? autoIndent}) =>
        editor.updateOptions(
          EditorOptions(autoIndentOnPaste: isOn, autoIndent: autoIndent),
        );
    void expectIndents(bool indents) {
      final indentation = indents ? '    ' : '';
      expectPaste(editor, start, 'x', 'f {\n${indentation}x\n}');
      while (editor.text.getValue() != 'f {\n\n}') {
        editor.text.undo();
      }
    }

    change();
    expectIndents(true);
    change(autoIndent: .brackets);
    expectIndents(false);
    change(autoIndent: .full);
    expectIndents(true);
    change(isOn: false);
    expectIndents(false);
  });

  test('goes on with another text', () {
    final editor = create('');
    final other = editor.services.createText('f {\n\n}', language: _kLanguage);
    addTearDown(other.dispose);
    other.updateOptions(tabSize: 4, insertSpaces: true);
    editor.setText(other);
    expectPaste(editor, start, 'x', 'f {\n    x\n}');
  });

  test('is a step of its own to undo', () {
    final editor = create('f {\n\n}');
    expectPaste(editor, start, 'x();', 'f {\n    x();\n}');
    editor.text.undo();
    expect(editor.text.getValue(), 'f {\nx();\n}');
    editor.text.undo();
    expect(editor.text.getValue(), 'f {\n\n}');
    editor.text
      ..redo()
      ..redo();
    expect(editor.text.getValue(), 'f {\n    x();\n}');
  });

  test('text that is right already makes no step to undo', () {
    final editor = create('f {\n\n}');
    expectPaste(editor, start, '    x();', 'f {\n    x();\n}');
    editor.text.undo();
    expect(editor.text.getValue(), 'f {\n\n}');
  });

  test('the line behind whole lines stays where it is', () {
    expectPaste(
      create('f {\n    a();\n}'),
      start,
      'x();\ny();\n',
      'f {\n    x();\n    y();\n    a();\n}',
      at: const Selection(4, 1, 4, 1),
    );
  });

  test(
    'a line that goes above that of the cursor is indented, not that one',
    () {
      for (final column in [1, 3, 7]) {
        final editor = create('f {\n  a();\n}');
        editor.text.tokenization.forceTokenization(3);
        editor
          ..position = Position(2, column)
          ..paste('x();\n', pasteOnNewLine: true);
        expect(editor.text.getValue(), 'f {\n    x();\n  a();\n}');
        expect(editor.position, Position(3, column));
      }
    },
  );

  test('the rest of a line that whole lines split goes with them', () {
    expectPaste(
      create('f {\n    b();\n}'),
      const Selection(2, 5, 2, 5),
      'if (x) {\n    a();\n}\n',
      'f {\n    if (x) {\n        a();\n    }\n    b();\n}',
      at: const Selection(5, 5, 5, 5),
    );
    // Also one that was split behind code
    expectPaste(
      create('f {\n    a(); b();\n}'),
      const Selection(2, 10, 2, 10),
      'c();\n',
      'f {\n    a(); c();\n    b();\n}',
    );
  });

  test('lines below a first one that is right and says nothing stay', () {
    // As in VS Code: they can be the rest of a long statement.
    expectPaste(
      create('f {\n    \n}'),
      const Selection(2, 5, 2, 5),
      'a = b\n        + c;',
      'f {\n    a = b\n        + c;\n}',
    );
  });

  test('lines without text stay as they are', () {
    expectPaste(
      create('f {\n\n}'),
      start,
      'x();\n\ny();\n  \nz();',
      'f {\n    x();\n\n    y();\n  \n    z();\n}',
    );
    // Also before the first one with text
    expectPaste(create('f {\n\n}'), start, '\nx();', 'f {\n\n    x();\n}');
  });

  test('text behind other text moves the lines below it only', () {
    expectPaste(
      create('f {\n    a();\n}'),
      const Selection(2, 9, 2, 9),
      ' b();',
      'f {\n    a(); b();\n}',
    );
    expectPaste(
      create('f {\n    a();\n}'),
      const Selection(2, 9, 2, 9),
      ' if (b) {\nc();\n}',
      'f {\n    a(); if (b) {\n        c();\n        }\n}',
    );
  });

  test('the cursor stays beside what it is at', () {
    // Behind the indentation, which grows or shrinks
    expectPaste(
      create('f {\nx();\n}'),
      start,
      '    g {\n  ',
      'f {\n    g {\n        x();\n}',
      at: const Selection(3, 9, 3, 9),
    );
    expectPaste(
      create('f {\nx();\n}'),
      start,
      '    g {\n            ',
      'f {\n    g {\n        x();\n}',
      at: const Selection(3, 9, 3, 9),
    );
    // In the middle of it, where it keeps its column, and behind text
    expectPaste(
      create('f {\n  x();\n}'),
      start,
      '    g {\n  ',
      'f {\n    g {\n        x();\n}',
      at: const Selection(3, 3, 3, 3),
    );
    expectPaste(
      create('f {\nx();\n}'),
      start,
      '    g {\n  a',
      'f {\n    g {\n        ax();\n}',
      at: const Selection(3, 10, 3, 10),
    );
    // Before it
    expectPaste(
      create('f {\n  x();\n}'),
      start,
      '    g {\n',
      'f {\n    g {\n  x();\n}',
      at: const Selection(3, 1, 3, 1),
    );
  });

  test('only white space stays as it is', () {
    expectPaste(create('f {\n\n}'), start, '  ', 'f {\n  \n}');
    expectPaste(create('f {\n\n}'), start, ' \n  \n', 'f {\n \n  \n\n}');
    // Also a no-break space, in whatever line
    expectPaste(
      create('f {\n    a(); b();\n}'),
      const Selection(2, 10, 2, 10),
      ' \n\u00a0\n',
      'f {\n    a();  \n\u00a0\nb();\n}',
    );
  });

  test('nothing moves with several cursors', () {
    final editor = create('f {\n\n\n}')
      ..selections = const [Selection(2, 1, 2, 1), Selection(3, 1, 3, 1)]
      ..paste('x', pasteOnNewLine: false);
    expect(editor.text.getValue(), 'f {\nx\nx\n}');
  });

  test('in a string only if the option for it is on', () {
    const text = 'f {\n    x(`\n\n`);\n}';
    const inString = Selection(3, 1, 3, 1);
    const pasted = 'y\nz';
    const same = 'f {\n    x(`\ny\nz\n`);\n}';
    expectPaste(create(text, withinString: false), inString, pasted, same);
    expectPaste(
      create(text),
      inString,
      pasted,
      'f {\n    x(`\n    y\n    z\n`);\n}',
    );
    // One that only ends in a string, or begins in one
    expectPaste(
      create('f {\n\n}', withinString: false),
      start,
      'x(`',
      'f {\nx(`\n}',
    );
    expectPaste(
      create('f {\nx(`\n}', withinString: false),
      const Selection(3, 1, 3, 1),
      'a`);\nb();',
      'f {\nx(`\na`);\nb();}',
    );
  });

  test('a line whose tokens are far away waits for no rule', () {
    final editor = create('f {\n\n}')
      ..selection = start
      ..paste('x', pasteOnNewLine: false);
    expect(editor.text.getValue(), 'f {\nx\n}');
  });
}
