import 'package:avide_textmate/avide_textmate.dart';
import 'package:donaco/donaco.dart';
import 'package:donaco/tokenizer.dart';
import 'package:test/test.dart';

import 'editor.dart';

void main() {
  late ITokenizationSupport support;

  /// The languages that were asked for.
  late List<String> asked;

  Future<void> create({TextMateTheme? theme, int maxLineLength = 20000}) async {
    final services = createServices();
    asked = [];
    final listener = services.languages.onDidRequestBasicLanguageFeatures
        .listen(asked.add);
    addTearDown(listener.dispose);
    final coloring = TextMateColoring(
      languages: services.languages,
      readGrammar: (scopeName) async => kGrammars[scopeName],
      theme: theme ?? dark,
      maxLineLength: maxLineLength,
    )..add(kToyLanguage);
    addTearDown(coloring.dispose);
    support = (await tokenizationRegistry.getOrCreate('toy'))!;
  }

  EncodedTokenizationResult tokenize(String line, [IState? state]) => support
      .tokenizeEncoded(line, state ?? support.getInitialState(), hasEol: true);

  test('a line that ends as it began gives the same state', () async {
    await create();
    final open = tokenize('/*').endState;
    expect(tokenize('x', open).endState, same(open));
    expect(tokenize('*/ /*', open).endState, same(open));
    expect(tokenize('*/', open).endState, isNot(same(open)));
    expect(open.clone(), same(open));
  });

  test('knows equal states', () async {
    await create();
    final first = support.getInitialState();
    final [open, sameOpen, string, closed] = [
      for (final line in ['/*', 'if /*', '"', 'if']) tokenize(line).endState,
    ];
    expect(open, isNot(same(sameOpen)));
    expect(open.equals(sameOpen), isTrue);
    expect(open.equals(string), isFalse);
    expect(open.equals(closed), isFalse);
    expect(first.equals(support.getInitialState()), isTrue);
    // `\A` matches only in the first line.
    expect(first.equals(closed), isFalse);
    expect(closed.equals(first), isFalse);
    expect(closed.equals(_OtherState()), isFalse);
  });

  test('asks for each language within another one once', () async {
    await create();
    final inside = tokenize('<calc>').endState;
    tokenize('if x "a" # b');
    expect(asked, isEmpty);
    // The only token of its line.
    tokenize('1', inside);
    expect(asked, ['calc']);
    tokenize('<calc>1</calc>');
    expect(asked, ['calc']);
  });

  test('a line that is too long is one token and changes no state', () async {
    await create(maxLineLength: 5);
    final open = tokenize('/*').endState;
    expect(tokenize('*/if', open).tokens, hasLength(4));
    final EncodedTokenizationResult(:tokens, :endState) = tokenize(
      '*/ if',
      open,
    );
    expect(tokens, hasLength(2));
    expect(endState, same(open));
  });

  test('gives the fonts of a theme', () async {
    await create(
      theme: themeOf([
        {
          'scope': 'keyword',
          'settings': {'fontFamily': 'Serif', 'fontSize': 2, 'lineHeight': 1.5},
        },
        {
          'scope': 'string',
          'settings': {'fontSize': 0.5},
        },
      ]),
    );
    expect(
      [
        for (final FontToken(
              :startIndex,
              :endIndex,
              :fontFamily,
              :fontSizeMultiplier,
              :lineHeightMultiplier,
            )
            in tokenize('x if "a"').fontInfo)
          (
            startIndex,
            endIndex,
            fontFamily,
            fontSizeMultiplier,
            lineHeightMultiplier,
          ),
      ],
      [(2, 4, 'Serif', 2.0, 1.5), (5, 8, null, 0.5, null)],
    );
  });

  test('has no tokens with names, and leaves the background alone', () async {
    await create();
    expect(
      () => support.tokenize('if', support.getInitialState(), hasEol: true),
      throwsUnsupportedError,
    );
    expect(support.backgroundTokenizerShouldOnlyVerifyTokens, isFalse);
  });
}

class _OtherState implements IState {
  @override
  IState clone() => this;

  @override
  bool equals(IState other) => false;
}
