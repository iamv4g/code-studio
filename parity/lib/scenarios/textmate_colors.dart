import 'package:dextmate/src/encoded_token_attributes.dart';
import 'package:dextmate/src/grammar/grammar.dart';
import 'package:dextmate/src/grammar/line_state.dart';
import 'package:dextmate/src/grammar/state_difference.dart';
import 'package:dextmate/src/grammar/token_encoder.dart';
import 'package:dextmate/src/raw_grammar.dart';
import 'package:dextmate/src/theme.dart';

import '../scenario.dart';
import 'textmate.dart';
import 'textmate_known_difference.dart';

typedef _Json = Map<String, Object?>;

T _pick<T>(Rng rng, List<T> list) => list[rng.below(list.length)];

/// Compares the numbers and the fonts of the tokens of lines, for a theme and
/// what an editor says of the language. The grammars and lines are those of
/// [TextmateLinesScenario], with other names.
///
/// The fonts of upstream can go beyond the line and back, so that the other side
/// takes them only as far as its tokens go.
class TextmateColorsScenario extends Scenario {
  const TextmateColorsScenario();

  @override
  String get name => 'textmateColors';

  @override
  Object? generate(Rng rng) {
    final {
      'grammars': grammars as List<Object?>,
      'injected': injected,
      'lines': lines as List<Object?>,
    } = TextmateLinesScenario.generateAll(
      rng,
    );
    final input = {
      'grammars': [for (final grammar in grammars) _renamed(rng, grammar)],
      'injected': injected,
      'lines': [
        for (final line in lines.cast<String>())
          rng.below(5) == 0 ? line.replaceAll('b', 'א') : line,
      ],
      'theme': {
        'settings': [
          if (rng.below(3) > 0) {'settings': _style(rng)},
          for (var i = rng.below(10); i > 0; i--)
            {'scope': _themeScope(rng), 'settings': _style(rng)},
        ],
      },
      'languageId': rng.below(3),
      'embeddedLanguages': {
        for (var i = rng.below(4); i > 0; i--) _pick(rng, _kinds): rng.below(4),
      },
      'tokenTypes': {
        for (var i = rng.below(3); i > 0; i--) _selector(rng): rng.below(4),
      },
      'balanced': [
        if (rng.below(2) == 0) '*',
        for (var i = rng.below(3); i > 0; i--) _selector(rng),
      ],
      'unbalanced': [for (var i = rng.below(3); i > 0; i--) _selector(rng)],
    };
    takeOutKnownDifference(input);
    return input;
  }

  @override
  Object? run(Object? input) {
    final {
      'grammars': grammars as List<Object?>,
      'injected': injected as List<Object?>,
      'lines': lines as List<Object?>,
      'theme': theme as _Json,
      'languageId': languageId as int,
      'embeddedLanguages': embeddedLanguages as _Json,
      'tokenTypes': tokenTypes as _Json,
      'balanced': balanced as List<Object?>,
      'unbalanced': unbalanced as List<Object?>,
    } = input! as _Json;
    final repository = TextmateRepository([
      for (final grammar in grammars.cast<_Json>()) RawGrammar(grammar),
    ], injected.cast());
    final grammar = Grammar(repository.grammars.first, repository);
    final encoder = TokenEncoder(
      TokenTheme.parse(RawTheme(theme)),
      GrammarConfiguration(
        languageId: languageId,
        embeddedLanguages: embeddedLanguages.cast(),
        tokenTypes: {
          for (final MapEntry(:key, :value) in tokenTypes.entries)
            key: StandardTokenType.values[value! as int],
        },
        balancedBracketSelectors: balanced.cast(),
        unbalancedBracketSelectors: unbalanced.cast(),
      ),
    );
    final result = <Object?>[];
    LineState? state;
    for (final line in lines.cast<String>()) {
      final found = grammar.tokenizeLine(line, state);
      if (found.isGivenUp) return 'gave up';
      final EncodedLine(:tokens, :fonts) = encoder.encode(found);
      result.add([
        [...tokens],
        [
          for (final (:start, :end, :font) in fonts)
            [start, end, font.family, font.size, font.lineHeight],
        ],
      ]);
      state = state == null
          ? found.state
          : StateDifference.between(state, found.state).applyTo(state);
    }
    return result;
  }
}

/// [json] with other names for some scopes.
Object? _renamed(Rng rng, Object? json) => switch (json) {
  final List<Object?> list => [for (final item in list) _renamed(rng, item)],
  final _Json map => {
    for (final MapEntry(:key, :value) in map.entries)
      key: (key == 'name' || key == 'contentName') && value is String
          ? rng.below(2) == 0
                ? [
                    for (var i = 1 + rng.below(8) ~/ 7; i > 0; i--)
                      _pick(rng, _names),
                  ].join(' ')
                : value
          : _renamed(rng, value),
  },
  _ => json,
};

const _names = [
  ...['comment', 'comment.n', 'string', 'string.n.a', 'n.regex', 'n.a.string'],
  ...[
    'meta.embedded',
    'meta.embedded.n',
    'stringy',
    'n-string',
    'n.a.b',
    'n.a',
  ],
];

/// What names can be a kind of.
const _kinds = [
  ...['s0', 'n', 'n.a', 'n.b', 'x', 'c', 'v', 'comment', 'string', 'string.n'],
  ...['meta', 'meta.embedded', 'n-string', 'n.regex'],
];

String _themeScope(Rng rng) => [
  for (var i = _pick(rng, const [0, 0, 0, 1, 1, 2, 3]); i > 0; i--) ...[
    _pick(rng, _kinds),
    if (rng.below(6) == 0) '>',
  ],
  _pick(rng, _kinds),
].join(' ');

/// Such as `n x - (comment | string)`.
String _selector(Rng rng) => [
  for (var i = 1 + rng.below(5) ~/ 4; i > 0; i--)
    [
      _kindsWithin(rng),
      if (rng.below(4) == 0) '- ${_kindsWithin(rng)}',
      if (rng.below(6) == 0) '(${_kindsWithin(rng)} | ${_kindsWithin(rng)})',
      if (rng.below(6) == 0) '- (${_kindsWithin(rng)}, ${_kindsWithin(rng)})',
    ].join(' '),
].join(', ');

String _kindsWithin(Rng rng) =>
    [for (var i = 1 + rng.below(4) ~/ 2; i > 0; i--) _pick(rng, _kinds)]
        .join(' ');

_Json _style(Rng rng) => {
  if (rng.below(2) == 0)
    'fontStyle': _pick(rng, const ['', 'italic', 'bold underline']),
  if (rng.below(2) == 0)
    'foreground': _pick(rng, const ['#111111', '#222222', '#333333']),
  if (rng.below(5) == 0) 'background': _pick(rng, const ['#111111', '#444444']),
  if (rng.below(6) == 0) 'fontFamily': _pick(rng, const ['', 'F', 'G']),
  if (rng.below(6) == 0) 'fontSize': _pick(rng, const [0, 1.5, 2]),
  if (rng.below(6) == 0) 'lineHeight': _pick(rng, const [0, 1.5]),
};
