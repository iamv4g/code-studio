import 'dart:convert';

import 'package:dextmate/src/grammar/grammar.dart';
import 'package:dextmate/src/grammar/line_state.dart';
import 'package:dextmate/src/packed_grammar.dart';
import 'package:dextmate/src/raw_grammar.dart';
import 'package:dextmate/src/rule.dart';

import '../scenario.dart';
import 'textmate_known_difference.dart';

typedef _Json = Map<String, Object?>;

T _pick<T>(Rng rng, List<T> list) => list[rng.below(list.length)];

/// Compares the tokens of lines, and whether the state after a line is the one
/// before it.
///
/// The port does it twice, with the JSON and with packs of the grammars.
///
/// Left out is what `port/notes/coloring.md` names as different on purpose:
/// grammars of which all patterns are missing, rules that only include themselves,
/// injected grammars that hide names or include others, blocks with only missing
/// patterns that are reached from their own captures, and what makes upstream
/// throw, such as an injection that is a block.
class TextmateLinesScenario extends Scenario {
  const TextmateLinesScenario();

  @override
  String get name => 'textmateLines';

  @override
  Object? generate(Rng rng) {
    final input = generateAll(rng);
    takeOutKnownDifference(input);
    return input;
  }

  /// The same with the blocks that [takeOutKnownDifference] changes.
  static Map<String, Object?> generateAll(Rng rng) {
    final files = 1 + rng.below(3);
    final injected = rng.below(3) == 0 ? 1 + rng.below(2) : 0;
    final hasInnerBlocks = rng.below(4) == 0;
    return {
      'grammars': [
        for (var i = 0; i < files; i++)
          _Generator(rng, i, [
            for (var j = 0; j < files; j++) 's$j',
          ], hasInnerBlocks: hasInnerBlocks).grammar(),
        // Those include only themselves, for each has the `$base` of the one that
        // includes it.
        for (var i = 0; i < injected; i++)
          {
            ..._Generator(
              rng,
              0,
              ['i$i'],
              hidesNames: false,
              hasInnerBlocks: hasInnerBlocks,
            ).grammar(),
            'injectionSelector': _selector(rng),
          },
      ],
      'injected': [for (var i = 0; i < injected; i++) 'i$i'],
      'lines': [
        for (var i = 1 + rng.below(6); i > 0; i--)
          [for (var j = rng.below(10); j > 0; j--) _pick(rng, _letters)].join(),
      ],
    };
  }

  @override
  Object? run(Object? input) {
    final {
      'grammars': grammars as List<Object?>,
      'injected': injected as List<Object?>,
      'lines': lines as List<Object?>,
    } = input! as _Json;
    final result = _tokensOf(
      [for (final grammar in grammars.cast<_Json>()) RawGrammar(grammar)],
      ExpressionCache(),
      injected.cast(),
      lines.cast(),
    );
    final expressions = ExpressionCache();
    final packed = _tokensOf(
      [
        for (final grammar in grammars)
          PackedGrammar(packGrammar(jsonEncode(grammar)), expressions).grammar,
      ],
      expressions,
      injected.cast(),
      lines.cast(),
    );
    return jsonEncode(packed) == jsonEncode(result)
        ? result
        : {'result': result, 'with packs': packed};
  }

  Object _tokensOf(
    List<RawGrammar> grammars,
    ExpressionCache expressions,
    List<String> injected,
    List<String> lines,
  ) {
    final repository = TextmateRepository(grammars, injected);
    final grammar = Grammar(grammars.first, repository, expressions);
    final result = <Object?>[];
    LineState? state;
    for (final line in lines) {
      final found = grammar.tokenizeLine(line, state);
      if (found.isGivenUp) return 'gave up';
      result.add([
        [
          for (final token in found.tokens) [token.start, ...token.scope.names],
        ],
        state != null && found.state.equals(state),
      ]);
      state = found.state;
    }
    return result;
  }
}

/// The [grammars] of a scenario, of which the first one takes in others.
class TextmateRepository(
  final List<RawGrammar> grammars,
  final List<String> _injected,
) implements IGrammarRepository {
  @override
  bool has(String scopeName) => lookup(scopeName) != null;

  @override
  RawGrammar? lookup(String scopeName) =>
      grammars.where((grammar) => grammar.scopeName == scopeName).firstOrNull;

  @override
  List<String> injections(String scopeName) =>
      scopeName == grammars.first.scopeName ? _injected : const [];
}

const _letters = ['a', 'b', 'c', 'a', 'b', '(', ')', ' ', 'é'];

String _selector(Rng rng) => [
  for (var i = 1 + rng.below(2); i > 0; i--)
    '${_pick(rng, const ['', 'L:', 'L:', 'R:'])}'
        '${_pick(rng, const ['s0', 'n', 'n.a', 'c', 'x', 's0 n', 's0 - n'])}',
].join(', ');

/// Makes the grammar with the number [_index] of the [_scopes].
class _Generator(
  final Rng rng,
  final int _index,
  final List<String> _scopes, {

  /// Whether rules can have a `repository`.
  final bool _hidesNames = true,

  /// Whether a capture can be a block. There is no end with something of its start
  /// then, for which upstream throws behind such a block.
  required final bool _hasInnerBlocks,
}) {
  static const _rules = 5;

  _Json grammar() => {
    'scopeName': _scopes[_index],
    'patterns': [
      ..._patterns(3, after: -1),
      {'match': 'c', 'name': 'c'},
    ],
    'repository': {for (var i = 0; i < _rules; i++) 'r$i': _rule(3, after: i)},
    if (rng.below(4) == 0)
      'injections': {
        for (var i = 1 + rng.below(2); i > 0; i--)
          _selector(rng): {'patterns': _patterns(1, after: -1)},
      },
  };

  /// A rule that begins with an include, or stands for its patterns, includes only
  /// rules behind [after]. So none is only itself.
  List<Object?> _patterns(int depth, {required int? after}) => [
    for (var i = 1 + rng.below(3); i > 0; i--)
      rng.below(3) == 0 ? _include(after) : _rule(depth, after: after),
  ];

  _Json _include(int? after) {
    if (after != null) {
      final others = _index + 1 < _scopes.length && rng.below(4) == 0;
      if (others) {
        final scope = _scopes[_index + 1];
        return {'include': rng.below(2) == 0 ? scope : '$scope#r0'};
      }
      return {'include': _ruleOrMissing(after + 1 + rng.below(_rules - after))};
    }
    return {
      'include': switch (rng.below(8)) {
        0 || 1 => r'$self',
        2 => r'$base',
        3 => _pick(rng, _scopes),
        4 => '${_pick(rng, _scopes)}#r${rng.below(_rules)}',
        _ => _ruleOrMissing(rng.below(_rules + 1)),
      },
    };
  }

  /// The rule with this [number], or what is not there: a rule, or a whole grammar.
  String _ruleOrMissing(int number) => number < _rules
      ? '#r$number'
      : _pick(rng, const ['#r$_rules', 'gone', 'gone#r0']);

  _Json _rule(int depth, {required int? after}) {
    final kind = depth == 0 ? 0 : rng.below(12);
    if (kind == 11) {
      return {
        'patterns': _patterns(depth - 1, after: after),
        if (_hidesNames && after != null && rng.below(2) == 0)
          'repository': {'r${_rules - 1}': _rule(0, after: _rules - 1)},
      };
    }
    final name = rng.below(4) > 0
        ? {'name': _pick(rng, _names)}
        : const <String, Object?>{};
    if (kind < 5) {
      return {
        'match': _pick(rng, _expressions),
        ...name,
        ..._captures('captures', depth),
      };
    }
    return {
      'begin': _pick(rng, _expressions),
      if (kind < 9)
        'end': _pick(rng, _ends.where(_isPossible).toList())
      else
        'while': _pick(rng, _whiles.where(_isPossible).toList()),
      ...name,
      if (rng.below(3) == 0) 'contentName': _pick(rng, _names),
      ..._captures('beginCaptures', depth),
      ..._captures(kind < 9 ? 'endCaptures' : 'whileCaptures', depth),
      ..._captures('captures', depth),
      if (rng.below(4) == 0)
        'applyEndPatternLast': _pick(rng, const [1, 0, true, false]),
      if (rng.below(4) > 0) 'patterns': _patterns(depth - 1, after: null),
    };
  }

  bool _isPossible(String end) => !_hasInnerBlocks || !end.contains(_reference);

  static final _reference = RegExp(r'\\\d');

  _Json _captures(String key, int depth) => {
    if (rng.below(4) == 0)
      key: {
        for (var i = 0; i < 4; i++)
          if (rng.below(2) == 0)
            '$i': {
              if (rng.below(4) > 0) 'name': _pick(rng, _names),
              if (depth > 0 && rng.below(4) == 0) ...{
                if (rng.below(2) == 0) 'contentName': _pick(rng, _names),
                'patterns': _patterns(depth - 1, after: null),
                // The part of the match is then within this block from its start on.
                if (_hasInnerBlocks && rng.below(2) == 0) ...{
                  'begin': 'a',
                  'end': _pick(rng, const ['a', '(?=b)', 'b|c', '', r'$']),
                },
              },
            },
      },
  };

  static const _names = [
    ...['n', 'n.a', 'n.b', 'x', 'n x', r'v.$1', r'v.${1:/upcase}.e'],
    ...[r'$2', r'v.$0', r'v.$9'],
  ];

  static const _expressions = [
    ...['a', 'b', 'c', 'ab', r'\(', r'\)', r'\s+', '[ab]+', 'a(b)?', '(a)(b)?'],
    ...[r'(a+)(\()?', r'(\()(.*)(\))', '((a)b)c?', '(.)(.*)', r'(b)(.*)$'],
    ...['(?=a)', '(?=(b+))', '', '(?<=a)b', r'\Ga', r'\Aa', r'\n', r'b\n'],
    ...[r'a.*\n', '^', r'$', r'^\s*(a)', r'(\w)(?=(\w))', r'\G', 'é', r'a\z'],
    // Groups behind the match.
    ...['(a)(?=.(b))', '(a)(?=.(.*)(c))'],
  ];

  static const _ends = [
    ...['a', 'b', r'\)', r'$', r'\n', '(?=b)', '', r'\1', r'(\1)(b)?', r'\2\)'],
    ...['(a)|(b)', '(?!a)', r'(?!\G)', r'\Gb', '^', r'c|$', r'(\w)\n?'],
  ];

  static const _whiles = [
    ...['a', '^a', r'^(\s*)(a)', r'(^|\G)b', r'\1', r'(^|\G)(\1)', '', 'b|c'],
    ...[r'\Ga', '(?=b)', r'\n', r'^(?!\n)'],
  ];
}
