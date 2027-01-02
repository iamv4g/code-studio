import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/encoded_token_attributes.dart';
import 'package:donaco/src/editor/contrib/indentation/common/indentation.dart';
import 'package:test/test.dart';

import '../../../../test/common/core/test_language_id_codec.dart';
import '../../../../test/common/modes/supports/indentation_rules.dart';
import '../../../../test/common/modes/test_language_configuration_service.dart';
import '../../../../test/common/test_text_model.dart';
import '../../../../test/common/test_tokenization_support.dart';

const _kLanguageId = 'ts-test';

/// What goes on in the next line.
enum _State implements IState {
  code(.other, null),
  comment(.comment, '*/'),
  string(.string, '`');

  const new(this.type, this.end);

  final StandardTokenType type;
  final String? end;

  @override
  IState clone() => this;

  @override
  bool equals(IState other) => this == other;
}

/// Knows comments of one and of several lines, and strings of several lines. The
/// white space before a comment of one line belongs to it, as in the grammars of
/// VS Code.
({List<int> tokens, IState endState}) _tokenize(
  String line,
  _State state,
  int languageId,
) {
  final tokens = <int>[];
  void add(int start, StandardTokenType type) =>
      tokens.addAll([start, languageId | type.index << kTokenTypeOffset]);
  if (state == .code && line.trimLeft().startsWith('//')) {
    add(0, .comment);
    return (tokens: tokens, endState: state);
  }
  add(0, state.type);
  for (var i = 0; i < line.length;) {
    if (state.end case final end?) {
      if (line.startsWith(end, i)) {
        i += end.length;
        state = .code;
        if (i < line.length) add(i, .other);
      } else {
        i++;
      }
    } else if (line.startsWith('/*', i) || line[i] == '`') {
      state = line[i] == '`' ? .string : .comment;
      if (i == 0) tokens.clear();
      add(i, state.type);
      i += state == .string ? 1 : 2;
    } else {
      i++;
    }
  }
  return (tokens: tokens, endState: state);
}

/// Reindenting, whose commands are in `indentation_commands_test.dart`. Upstream has no
/// test for it.
void main() {
  /// What becomes of [text]. Without [selections] all of it is reindented. The text is as
  /// before when [onEdits] is called.
  String reindent(
    String text, {
    List<Selection>? selections,
    int tabSize = 4,
    int? indentSize,
    bool insertSpaces = true,
    bool hasTokens = true,
    IndentationRule? rules,
    void Function(ITextModel model)? onEdits,
  }) {
    final configurations = TestLanguageConfigurationService();
    addTearDown(configurations.dispose);
    configurations.register(
      _kLanguageId,
      LanguageConfiguration(
        brackets: const [(open: '{', close: '}'), (open: '(', close: ')')],
        indentationRules: rules ?? javascriptIndentationRules,
      ),
    );
    final codec = TestLanguageIdCodec();
    final languageId = codec.encodeLanguageId(_kLanguageId).value;
    final registration = hasTokens
        ? tokenizationRegistry.register(
            _kLanguageId,
            TestTokenizationSupport(
              (line, state) => _tokenize(line, state as _State, languageId),
              initialState: _State.code,
            ),
          )
        : Disposable.none;
    final model = createTextModel(
      text,
      languageId: _kLanguageId,
      languageConfigurationService: configurations,
      languageIdCodec: codec,
    );
    try {
      model.updateOptions(
        tabSize: tabSize,
        indentSize: .new(indentSize ?? tabSize),
        insertSpaces: insertSpaces,
      );
      final edits = selections == null
          ? reindentLines(model, configurations)
          : reindentSelectedLines(model, configurations, selections);
      onEdits?.call(model);
      model.pushEditOperations(null, edits, null);
      return model.getValue();
    } finally {
      model.dispose();
      registration.dispose();
    }
  }

  Selection line(int number) => Selection(number, 1, number, 1);

  group('all lines', () {
    test('follow the rules', () {
      expect(
        reindent('''
class A {
f(a) {
if (a)
      b();
c(() => {
d;
});
}
  }
'''),
        '''
class A {
    f(a) {
        if (a)
            b();
        c(() => {
            d;
        });
    }
}
''',
      );
    });

    test('follow the first one, which stays', () {
      expect(reindent('    a\nb {\nc\n}'), '    a\n    b {\n        c\n    }');
      // The end of a comment is not the first one that counts.
      expect(reindent('   */\n  a\nb', hasTokens: false), '   */\n  a\n  b');
      expect(reindent('  a'), '  a');
      expect(reindent(''), '');
    });

    test('do not follow white space that nobody sees', () {
      expect(reindent('        \nfoo\n  bar'), '        \nfoo\nbar');
      expect(
        reindent('        \n  foo', selections: [line(2)]),
        '        \nfoo',
      );
    });

    test('with tabs', () {
      expect(
        reindent('{\n    {\n        a', insertSpaces: false),
        '{\n\t{\n\t\ta',
      );
      expect(
        reindent('{\n{', insertSpaces: false, tabSize: 8, indentSize: 4),
        '{\n\t{',
      );
    });

    test('with a brace on a line of its own', () {
      for (final between in ['', '    // why\n', '    /* why */\n', '\n']) {
        final text = 'if (x)\n$between{\n    a();\n}\nb();';
        expect(reindent(text), text);
      }
      expect(
        reindent('f {\nfor (;;)\n    {\na;\n}\n}'),
        'f {\n    for (;;)\n    {\n        a;\n    }\n}',
      );
      // Below the nearest one
      expect(
        reindent('for (;;)\n    if (x)\n            {'),
        'for (;;)\n    if (x)\n    {',
      );
      // The brace can also be on the line of one that indents only the next line.
      expect(reindent('if (x)\n{ (y) =>\nz'), 'if (x)\n{ (y) =>\n    z');
      // As in VS Code, a comment in the first line indents the next one.
      expect(reindent('// x =>\n{\n}'), '// x =>\n    {\n}');
      // Not a brace of the text of a comment
      expect(
        reindent('if (x)\n    /*\n{ */\n    a'),
        'if (x)\n    /*\n{ */\n    a',
      );
    });

    test('with a brace in the column of a line with wider tabs', () {
      // The brace itself indents nothing by these rules.
      final rules = IndentationRule(
        decreaseIndentPattern: RegExp(r'^\s*end\b'),
        increaseIndentPattern: RegExp(r'\bbegin\s*$'),
        indentNextLinePattern: RegExp(r'=>\s*$'),
      );
      for (final (text, expected, insertSpaces, rules) in [
        (
          '\t\tif (x)\n{\na\n}',
          '\t\tif (x)\n        {\n          a\n        }',
          true,
          null,
        ),
        // It stays as it is if it has the same tabs.
        ('\t\tif (x)\n\t\t{\na', '\t\tif (x)\n\t\t{\n          a', true, null),
        ('\t   if (x)\n{', '\t   if (x)\n\t   {', false, null),
        (
          '\t\tx =>\n{ y =>\nz',
          '\t\tx =>\n        { y =>\n          z',
          true,
          rules,
        ),
      ]) {
        expect(
          reindent(
            text,
            indentSize: 2,
            insertSpaces: insertSpaces,
            rules: rules,
          ),
          expected,
        );
      }
    });

    test('below the end of a do without a semicolon and a blank line', () {
      // The rules cannot tell the `while` from one whose statement is to come.
      for (final text in [
        'f {\n    do {\n        a()\n    } while (x)\n\n    b\n}',
        'f {\n    do {\n        a()\n    }\n    while (x)\n\n    b\n}',
        'f {\n    do { a() } while (x)\n\n    b\n}',
        'f {\n    do {\n        a()\n    }\n    while (x)\n\n}',
      ]) {
        expect(reindent(text), text);
        final last = '\n'.allMatches(text).length + 1;
        for (var i = 3; i <= last; i++) {
          expect(reindent(text, selections: [line(i)]), text);
        }
      }
      // So one that comes after a blank line is not indented, as in VS Code.
      expect(reindent('if (x)\n\n    a();'), 'if (x)\n\na();');
      // A comment can stand before the statement of an else.
      const statement = 'if (x) {\n} else if (y)\n    // why\n    a();\nb();';
      expect(reindent(statement), statement);
    });

    test('below an else, by the rules that VS Code ships', () {
      final rules = IndentationRule(
        decreaseIndentPattern: RegExp(r'^\s*[\}\]\)].*$'),
        increaseIndentPattern: RegExp(r'^.*(\{[^}]*|\([^)]*|\[[^\]]*)$'),
        indentNextLinePattern: RegExp(
          r'^((.*=>\s*)|((.*[^\w]+|\s*)((if|while|for)\s*\(.*\)\s*|else\s*)))$',
        ),
      );
      for (final text in [
        'if (x)\n    a();\nelse\n    b();\nc();',
        'if (x)\n    a();\nelse\n    // why\n    b();\nc();',
        'if (x)\n{\n    a();\n}\nelse\n{\n    b();\n}\nc();',
        'if (x) {\n    a();\n} else\n    b();\nc();',
      ]) {
        expect(reindent(text, rules: rules), text);
        final wrong = text.replaceAll(RegExp('^ +', multiLine: true), '');
        expect(reindent(wrong, rules: rules), text);
        final last = '\n'.allMatches(text).length + 1;
        for (var i = 2; i <= last; i++) {
          expect(reindent(text, rules: rules, selections: [line(i)]), text);
        }
      }
    });

    test('that have no text stay as they are', () {
      expect(
        reindent('{\na\n\nb\n  \n\t\nc\n}'),
        '{\n    a\n\n    b\n  \n\t\n    c\n}',
      );
    });

    test('stay in a language without rules', () {
      final configurations = TestLanguageConfigurationService();
      addTearDown(configurations.dispose);
      final model = createTextModel('{\na');
      addTearDown(model.dispose);
      expect(reindentLines(model, configurations), isEmpty);
      expect(reindentSelectedLines(model, configurations, [line(2)]), isEmpty);
    });
  });

  group('a string', () {
    test('stays as it is', () {
      expect(
        reindent('{\nx = `\n  one\n\ntwo\n`;\ny\n}'),
        '{\n    x = `\n  one\n\ntwo\n`;\n    y\n}',
      );
      // It only begins here.
      expect(reindent('{\n`one`\n}'), '{\n    `one`\n}');
    });

    test('stays also in a long line, whose tokens nobody has asked for', () {
      final long = '  ${'x' * 2100}';
      expect(reindent('{\nx = `\n$long\n`;\n}'), '{\n    x = `\n$long\n`;\n}');
    });
  });

  group('a comment of several lines', () {
    test('keeps its form', () {
      const text = '/**\n * x\n */\nclass A {\n    /**\n     * y\n     */\n}';
      expect(reindent(text), text);
    });

    test('moves with its first line', () {
      expect(
        reindent('{\n/**\n * x\n *   y\n */\na\n}'),
        '{\n    /**\n     * x\n     *   y\n     */\n    a\n}',
      );
      expect(
        reindent('a\n    /**\n     * x\n    y\n     */'),
        'a\n/**\n * x\ny\n */',
      );
    });

    test('keeps its form where there is less room than its first line has', () {
      expect(
        reindent(
          'a\n            /*\n    foo {\n        bar\n\n    }\n             */',
        ),
        'a\n/*\nfoo {\n    bar\n\n}\n         */',
      );
      expect(
        reindent('a\n            /*\n        foo\n\n    bar\n     */'),
        'a\n/*\n    foo\n\nbar\n */',
      );
      expect(reindent('a\n    /*\nb\n  c\n*/'), 'a\n/*\nb\n  c\n*/');
      // Also if only some of its lines are selected.
      expect(
        reindent(
          'a\n    /*\n  b\nc',
          selections: const [Selection(2, 1, 3, 2)],
        ),
        'a\n/*\n  b\nc',
      );
    });

    test('is read only as far as it can change how far it moves', () {
      for (final (text, last) in const [
        // It is right already.
        ('{\n    /*\n     * a\n     * b\n     */\n}', 2),
        // Its second line has no room, whatever the others have.
        ('a\n    /*\nb\n c\n*/\nd', 3),
      ]) {
        reindent(
          text,
          selections: [line(2)],
          onEdits: (model) => expect(
            [
              for (var line = 1; line <= model.lineCount; line++)
                if (model.tokenization.hasAccurateTokensForLine(line)) line,
            ],
            [for (var line = 1; line <= last; line++) line],
            reason: text,
          ),
        );
      }
    });

    test('needs no star, and has lines without text', () {
      expect(
        reindent('{\n/*\n  one\n\n    two {\n*/\na\n}'),
        '{\n    /*\n      one\n\n        two {\n    */\n    a\n}',
      );
    });

    test('can begin behind code', () {
      expect(
        reindent('{\na; /* one\n      two */\nb\n}'),
        '{\n    a; /* one\n          two */\n    b\n}',
      );
      // One ends and the next begins.
      expect(
        reindent('{\n/* one\n two */ a; /* three\n four */\n}'),
        '{\n    /* one\n     two */ a; /* three\n     four */\n}',
      );
    });

    test('can have code behind its end', () {
      expect(
        reindent('{\n/* one\n */ f {\na\n}\n}'),
        '{\n    /* one\n     */ f {\n        a\n    }\n}',
      );
    });

    test('moves by columns if it has tabs', () {
      expect(
        reindent('{\n/*\n\t * x\n */\n}', insertSpaces: false),
        '{\n\t/*\n\t\t * x\n\t */\n}',
      );
      // Nothing changes without a move.
      expect(reindent('a\n/*\n  \t * x\n */'), 'a\n/*\n  \t * x\n */');
      expect(
        reindent('{\n/*\n x', insertSpaces: false, tabSize: 8, indentSize: 4),
        '{\n\t/*\n\t x',
      );
    });

    test('is not several comments of one line each', () {
      expect(
        reindent('{\n// one\n  // two\n// three\n}'),
        '{\n    // one\n    // two\n    // three\n}',
      );
    });

    test('behind a string that stays, stays too', () {
      expect(
        reindent('{\nx = `\n` /* one\n two */\n}'),
        '{\n    x = `\n` /* one\n two */\n}',
      );
    });

    test('is not known without tokens', () {
      expect(reindent('/**\n * x\n */', hasTokens: false), '/**\n* x\n*/');
    });
  });

  group('selected lines', () {
    void expectSelected(
      String text,
      List<Selection> selections,
      String expected,
    ) => expect(reindent(text, selections: selections), expected);

    test('only', () {
      expectSelected('{\na\nb\nc', [line(3)], '{\na\nb\nc');
      expectSelected('{\n  a\nb\nc', [line(2)], '{\n    a\nb\nc');
      expectSelected('{\n    a\nb\nc', [line(3)], '{\n    a\n    b\nc');
      expectSelected('  a\nb', [line(1)], '  a\nb');
      expectSelected('  a\nb', const [Selection(1, 1, 2, 2)], '  a\n  b');
    });

    test('not the last one if the selection ends at its start', () {
      const text = '{\na\nb';
      expectSelected(text, const [Selection(2, 1, 3, 1)], '{\n    a\nb');
      expectSelected(text, const [Selection(3, 1, 2, 1)], '{\n    a\nb');
      expectSelected(text, const [Selection(2, 1, 3, 2)], '{\n    a\n    b');
    });

    test('follow a line that moves, also if others are between', () {
      expectSelected('{\nif (x)\n    a\nb\n}', [
        line(2),
        line(4),
      ], '{\n    if (x)\n    a\n    b\n}');
      expectSelected('{\nfor (;;)\nif (x)\n    a\nb\nc\nd\n}', [
        line(2),
        line(3),
        line(5),
        line(7),
      ], '{\n    for (;;)\n        if (x)\n    a\n    b\nc\nd\n}');
    });

    test('once with two cursors in a line', () {
      for (final indentation in ['', '  ']) {
        expectSelected('if (a) {\n${indentation}b();\nc();\n}', const [
          Selection(2, 1, 2, 1),
          Selection(2, 4, 2, 4),
        ], 'if (a) {\n    b();\nc();\n}');
      }
    });

    test('follow from each other', () {
      expectSelected(
        '{\n{\na\n}\n}',
        // Not in the order of the text
        const [Selection(3, 1, 3, 2), Selection(2, 1, 2, 2)],
        '{\n    {\n        a\n}\n}',
      );
      expectSelected('{\n{\n\na\n}\n}', [
        line(2),
        line(4),
      ], '{\n    {\n\n        a\n}\n}');
      // One within the other
      expectSelected('{\n{\na\nb\n}', const [
        Selection(2, 1, 4, 2),
        Selection(3, 1, 3, 2),
      ], '{\n    {\n        a\n        b\n}');
    });

    test('below a blank line', () {
      for (final blank in ['', '  ', '\n\n']) {
        expectSelected('f {\n    a();\n$blank\n b();\n}', [
          line(4 + '\n'.allMatches(blank).length),
        ], 'f {\n    a();\n$blank\n    b();\n}');
      }
      expectSelected('\n\n  a', [line(3)], '\n\na');
    });

    test('below the statement of an if', () {
      expectSelected('if (x)\n    a();\nb();', [
        line(3),
      ], 'if (x)\n    a();\nb();');
      expectSelected(
        '  for (;;)\n    if (x)\n\n      a();\n      b();\nc();',
        const [Selection(5, 1, 6, 2)],
        '  for (;;)\n    if (x)\n\n      a();\n  b();\n  c();',
      );
      expectSelected('if (x)\na();', [line(2)], 'if (x)\n    a();');
      // A block has its own lines.
      expectSelected('if (x)\n    a({\nb\n    });\nc', [
        line(3),
      ], 'if (x)\n    a({\n        b\n    });\nc');
      expectSelected('if (x)\n        }\nc', [
        line(3),
      ], 'if (x)\n        }\n        c');
    });

    test('below lines that each indent the next one', () {
      // The line above counts as it is, also if it is not where it should be.
      expectSelected('if (x)\nif (y)\na\nb', [
        line(3),
      ], 'if (x)\nif (y)\n    a\nb');
      expectSelected('  if (x)\n     if (y)\na\nb', const [
        Selection(3, 1, 4, 2),
      ], '  if (x)\n     if (y)\n        a\n  b');
    });

    test('below lines that are not where they should be', () {
      expectSelected('    if (x)\nif (y)\n  {\n  }', [
        line(3),
      ], '    if (x)\nif (y)\n{\n  }');
    });

    test('below the end of a block that indents the next line', () {
      expectSelected('a =>\n  } =>\n    b\nc', [
        line(4),
      ], 'a =>\n  } =>\n    b\n  c');
    });

    test('many below lines that each indent the next one', () {
      const count = 40000;
      final text = 'if (x)\n' * count;
      final watch = Stopwatch()..start();
      final result = reindent(
        text,
        selections: [for (var i = 2; i <= count; i += 2) line(i)],
      );
      expect(watch.elapsed, lessThan(const Duration(seconds: 20)));
      expect(result == 'if (x)\n    if (x)\n' * (count ~/ 2), isTrue);
    });

    test('below a comment that is between an if and its statement', () {
      for (final comment in ['// why', '/* why\n       now */']) {
        for (final head in ['if (x)', 'const f = () =>']) {
          final text = '$head\n    $comment\n    foo();\nbar();';
          final line = 3 + '\n'.allMatches(comment).length;
          expectSelected(text, [Selection(line, 1, line + 1, 2)], text);
          expect(reindent(text), text);
        }
      }
      const text =
          'for (;;)\n    if (x)\n        // why\n        foo();\nbar();';
      expectSelected(text, const [Selection(4, 1, 5, 2)], text);
      // What is in the comment says nothing about the next line.
      expect(reindent('a\n// c =>\nd'), 'a\n// c =>\nd');
    });

    test('below a comment with another indentation than the code', () {
      expectSelected('a\n    // why\n  b', [line(3)], 'a\n    // why\nb');
    });

    test('below a line that is ignored', () {
      expect(
        reindent('{\n    a\n   */\nb', selections: [line(4)], hasTokens: false),
        '{\n    a\n   */\n    b',
      );
    });

    test('below an if and a line that is ignored', () {
      expect(
        reindent('if (x)\n   */\nfoo', hasTokens: false),
        'if (x)\n    */\n    foo',
      );
    });

    test('below a line that indents more than the next one', () {
      expectSelected('f({ x =>\n  b\nc', [line(3)], 'f({ x =>\n  b\n  c');
    });

    test('below a comment', () {
      expectSelected('class A {\n    /**\n     * x\n     */\n  f() {}\n}', [
        line(5),
      ], 'class A {\n    /**\n     * x\n     */\n    f() {}\n}');
      expectSelected('  /*\n one\n      */\na', [
        line(4),
      ], '  /*\n one\n      */\n  a');
    });

    test('below a string', () {
      expectSelected('{\n    x = `\n  one\n`;\ny\n}', [
        line(5),
      ], '{\n    x = `\n  one\n`;\n    y\n}');
    });

    test('of a comment that begins above', () {
      const text = '{\n/*\n  * x\n      y\n*/\n}';
      expectSelected(text, const [Selection(3, 1, 5, 2)], text);
      expectSelected(text, const [
        Selection(2, 1, 3, 2),
      ], '{\n    /*\n      * x\n      y\n*/\n}');
    });

    test('of a comment, with others above it', () {
      expectSelected('{\n/*\n a\n b\n c\n*/\n}', [
        line(2),
        line(4),
      ], '{\n    /*\n a\n     b\n c\n*/\n}');
      // What the first block has moved is not the comment of the second one.
      expectSelected('{\na\n\nb /*\n c */', [
        line(2),
        line(5),
      ], '{\n    a\n\nb /*\n c */');
    });

    test('many below the same comment take the time of one', () {
      const count = 20000;
      final text = '/*\n${'* x\n' * count}*/\na';
      final watch = Stopwatch()..start();
      expectSelected(text, [for (var i = 2; i < count; i += 2) line(i)], text);
      expect(watch.elapsed, lessThan(const Duration(seconds: 20)));
    });
  });
}
