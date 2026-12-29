import 'package:dextmate/src/encoded_token_attributes.dart';
import 'package:dextmate/src/grammar/grammar.dart';
import 'package:dextmate/src/grammar/line_state.dart';
import 'package:dextmate/src/grammar/scope.dart';
import 'package:dextmate/src/grammar/scope_attributes.dart';
import 'package:dextmate/src/grammar/state_difference.dart';
import 'package:dextmate/src/grammar/token_encoder.dart';
import 'package:dextmate/src/raw_grammar.dart';
import 'package:dextmate/src/theme.dart';
import 'package:test/test.dart';

import 'grammar_repository.dart';

TokenTheme _theme(Map<String, Map<String, Object?>> settings) =>
    TokenTheme.parse(
      RawTheme({
        'settings': [
          for (final MapEntry(:key, :value) in settings.entries)
            {'scope': key, 'settings': value},
        ],
      }),
    );

Scope _scope(String names) => Scope.root('source', const []).push(names);

/// A block from `(` to `)`, and the letters `a` and `b`.
Grammar _grammar([String scopeName = 'source']) {
  final raw = RawGrammar({
    'scopeName': scopeName,
    'patterns': [
      {'include': '#all'},
    ],
    'repository': {
      'all': {
        'patterns': [
          {
            'begin': r'\(',
            'end': r'\)',
            'name': 'block',
            'contentName': 'inner part',
            'patterns': [
              {'include': '#all'},
            ],
          },
          {'match': 'a', 'name': 'a'},
          {'match': 'b', 'name': 'b'},
        ],
      },
    },
  });
  return Grammar(raw, GrammarRepository([raw]));
}

void main() {
  EncodedTokenAttributes attributesOf(TokenEncoder encoder, String names) =>
      encoder.attributesOf(_scope(names)).attributes;

  test('another theme takes the lines as they are', () {
    final line = _grammar().tokenizeLine('a b', null);
    List<String?> colorsOf(TokenTheme theme, TokenEncoder encoder) {
      final tokens = encoder.encode(line).tokens;
      return [
        for (var i = 1; i < tokens.length; i += 2)
          theme.colorMap[EncodedTokenAttributes(tokens[i]).foreground],
      ];
    }

    final one = _theme({
      'a': {'foreground': '#000001'},
    });
    final other = _theme({
      'b': {'foreground': '#000002'},
    });
    const language = GrammarConfiguration();
    final ofOne = TokenEncoder(one, language);
    final ofOther = TokenEncoder(other, language);
    for (var i = 0; i < 2; i++) {
      expect(colorsOf(one, ofOne), ['#000001', '#000000']);
      expect(colorsOf(other, ofOther), ['#000000', '#000002']);
    }
  });

  test('works out what a scope has only once', () {
    final encoder = TokenEncoder(_theme({}), const GrammarConfiguration());
    final scope = _scope('a b');
    final attributes = encoder.attributesOf(scope);
    expect(encoder.attributesOf(scope), same(attributes));
    expect(scope.parent!.attributes, isNotNull);
  });

  test('a name says the language and the type of what is within it', () {
    final encoder = TokenEncoder(
      _theme({}),
      const GrammarConfiguration(
        languageId: 1,
        embeddedLanguages: {'a': 2, 'a.b': 3, 'none': 0},
      ),
    );
    int languageOf(String names) => attributesOf(encoder, names).languageId;
    expect(languageOf('x'), 1);
    expect(languageOf('a x'), 2);
    expect(languageOf('a.b.c x'), 3);
    expect(languageOf('ab'), 1);
    expect(languageOf('a none'), 2);

    StandardTokenType typeOf(String names) =>
        attributesOf(encoder, names).tokenType;
    expect(typeOf('x'), StandardTokenType.other);
    expect(typeOf('comment.line x'), StandardTokenType.comment);
    expect(typeOf('x.string-y'), StandardTokenType.string);
    expect(typeOf('strings'), StandardTokenType.other);
    expect(typeOf('source.regex'), StandardTokenType.regEx);
    expect(typeOf('string meta.embedded.x'), StandardTokenType.other);
  });

  test('without anything of the language nothing is said of it', () {
    final attributes = attributesOf(
      TokenEncoder(_theme({}), const GrammarConfiguration()),
      'a',
    );
    expect(attributes.languageId, 0);
    expect(attributes.tokenType, StandardTokenType.other);
    expect(attributes.containsBalancedBrackets, isFalse);
  });

  test('a name that begins with a dot is of the scope without a name', () {
    final encoder = TokenEncoder(
      _theme({}),
      const GrammarConfiguration(embeddedLanguages: {'': 2}),
    );
    expect(attributesOf(encoder, '.a').languageId, 2);
    expect(attributesOf(encoder, 'a').languageId, 0);
  });

  test('the theme can want something right around a scope', () {
    final theme = _theme({
      'x a': {'foreground': '#000001'},
      'y > a': {'foreground': '#000002'},
    });
    final encoder = TokenEncoder(theme, const GrammarConfiguration());
    String? colorOf(String names) =>
        theme.colorMap[attributesOf(encoder, names).foreground];
    expect(colorOf('x z a'), '#000001');
    expect(colorOf('y a'), '#000002');
    expect(colorOf('y z a'), '#000000');
  });

  test('what a selector says of a token does not go on inward', () {
    final encoder = TokenEncoder(
      _theme({}),
      const GrammarConfiguration(
        tokenTypes: {'a b - c': .string, 'b.x': .regEx},
      ),
    );
    StandardTokenType typeOf(String names) =>
        attributesOf(encoder, names).tokenType;
    expect(typeOf('a'), StandardTokenType.other);
    expect(typeOf('b a'), StandardTokenType.other);
    expect(typeOf('a x b y'), StandardTokenType.string);
    expect(typeOf('a b c'), StandardTokenType.other);
    expect(typeOf('a b.x'), StandardTokenType.regEx);
  });

  test('knows in which tokens brackets belong together', () {
    bool hasBrackets(
      String names, {
      List<String> balanced = const [],
      List<String> unbalanced = const [],
    }) => attributesOf(
      TokenEncoder(
        _theme({}),
        GrammarConfiguration(
          balancedBracketSelectors: balanced,
          unbalancedBracketSelectors: unbalanced,
        ),
      ),
      names,
    ).containsBalancedBrackets;

    expect(hasBrackets('a'), isFalse);
    expect(hasBrackets('a', balanced: ['*']), isTrue);
    expect(hasBrackets('a b', balanced: ['a']), isTrue);
    expect(hasBrackets('b', balanced: ['a']), isFalse);
    expect(hasBrackets('a b', balanced: ['*'], unbalanced: ['b']), isFalse);
    expect(hasBrackets('a b', balanced: ['a'], unbalanced: ['a b']), isFalse);
  });

  test('tokens that look the same are one, but not beside Hebrew', () {
    final encoder = TokenEncoder(_theme({}), const GrammarConfiguration());
    List<int> startsOf(String text) {
      final tokens = encoder.encode(_grammar().tokenizeLine(text, null)).tokens;
      return [for (var i = 0; i < tokens.length; i += 2) tokens[i]];
    }

    expect(startsOf(''), [0]);
    expect(startsOf('a b'), [0]);
    expect(startsOf('a א'), [0, 1]);
  });

  test('fonts go no further than the line', () {
    final encoder = TokenEncoder(
      _theme({
        '': {'fontSize': 2},
        'b': {'fontFamily': 'Mono'},
      }),
      const GrammarConfiguration(),
    );
    List<FontRange> fontsOf(String text) =>
        encoder.encode(_grammar().tokenizeLine(text, null)).fonts;
    expect(fontsOf(''), isEmpty);
    expect(fontsOf('a b'), [
      (start: 0, end: 2, font: const FontAttributes(null, 2, null)),
      (start: 2, end: 3, font: const FontAttributes('Mono', 2, null)),
    ]);
  });

  test('any number of scopes can be within each other', () {
    final encoder = TokenEncoder(
      _theme({
        'x a': {'foreground': '#000001'},
        'x > a': {'foreground': '#000002'},
        'y > a': {'foreground': '#000003'},
      }),
      const GrammarConfiguration(balancedBracketSelectors: ['x a a']),
    );
    var scope = _scope('x');
    for (var i = 0; i < 100000; i++) {
      scope = scope.push('a');
    }
    final attributes = encoder.attributesOf(scope).attributes;
    expect(attributes.foreground, isNonZero);
    expect(attributes.containsBalancedBrackets, isTrue);
  });

  test('there can be any number of names', () {
    final encoder = TokenEncoder(
      _theme({
        'n1': {'fontStyle': 'bold'},
      }),
      const GrammarConfiguration(),
    );
    for (var i = 0; i < 12000; i++) {
      expect(
        attributesOf(encoder, 'n$i').fontStyle,
        i == 1 ? FontStyle.bold : FontStyle.none,
      );
    }
    expect(attributesOf(encoder, 'n1').fontStyle, FontStyle.bold);
  });

  group('the difference of two states', () {
    LineState stateAfter(Grammar grammar, String text, [LineState? state]) =>
        grammar.tokenizeLine(text, state).state;

    test('leads from one to the other', () {
      final grammar = _grammar();
      final start = stateAfter(grammar, '');
      final states = [
        start,
        for (final text in ['(', '((', '(((', '()']) stateAfter(grammar, text),
        stateAfter(grammar, '(', stateAfter(grammar, '(')),
      ];
      for (final from in states) {
        for (final to in states) {
          final result = StateDifference.between(from, to).applyTo(from);
          expect(result.equals(to), isTrue);
          expect(result.contentScope.names, to.contentScope.names);
          expect(result.scope.names, to.scope.names);
        }
      }
      expect(states[2].contentScope.names, [
        'source',
        'block',
        'inner',
        'part',
        'block',
        'inner',
        'part',
      ]);
    });

    test('is the same object if nothing has changed', () {
      final state = stateAfter(_grammar(), '(');
      expect(StateDifference.between(state, state).applyTo(state), same(state));
    });

    test('there is none between two grammars', () {
      expect(
        () => StateDifference.between(
          stateAfter(_grammar(), '('),
          stateAfter(_grammar('other'), '('),
        ),
        throwsArgumentError,
      );
    });
  });
}
