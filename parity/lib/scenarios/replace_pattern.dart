import 'package:donaco/src/base/common/search.dart';
import 'package:donaco/src/editor/contrib/find/browser/replace_pattern.dart';

import '../scenario.dart';

/// Covers what a match is replaced with: groups, signs and the case of the match.
class ReplacePatternScenario extends Scenario {
  const ReplacePatternScenario();

  static const _words = [
    ...['a', 'B', 'foo', 'Bar', 'HTML', 'fooBar', '-', '_', '-', '_', ' ', '1'],
    ...[
      '',
      'đ',
      'Ế',
      'ß',
      'İ',
      '😀',
      '中',
      'Σ',
      'σ',
      'ς',
      '𐐀',
      '𐐨',
      '𐐁',
      '𐐩',
    ],
  ];

  static const _signs = [
    ...[r'$', r'\', r'$0', r'$&', r'$1', r'$2', r'$3', r'$10', r'$12', r'$25'],
    ...[r'$$', r'\\', r'\n', r'\t', r'\x', '\n', r'$01', r'$x', r'$123'],
    ...[r'\u', r'\U', r'\l', r'\L', r'\u', r'\l'],
  ];

  @override
  String get name => 'replacePattern';

  @override
  Object? generate(Rng rng) {
    T pick<T>(List<T> list) => list[rng.below(list.length)];
    String words(int max) =>
        [for (var i = rng.below(max); i > 0; i--) pick(_words)].join();
    final hasSigns = rng.below(3) > 0;
    return {
      'replacement': [
        for (var i = rng.below(8); i > 0; i--)
          pick(hasSigns && rng.below(2) == 0 ? _signs : _words),
      ].join(),
      'matches': rng.below(20) == 0
          ? null
          : [
              words(6),
              for (var i = rng.below(rng.below(3) == 0 ? 14 : 4); i > 0; i--)
                rng.below(5) == 0 ? null : words(4),
            ],
      'preserveCase': rng.below(2) == 0,
    };
  }

  @override
  Object? run(Object? input) {
    input as Map<String, Object?>;
    final replacement = input['replacement']! as String;
    final matches = (input['matches'] as List<Object?>?)?.cast<String?>();
    final preserveCase = input['preserveCase']! as bool;
    final parsed = parseReplaceString(replacement);
    final plain = ReplacePattern.fromStaticValue(replacement);
    return [
      parsed.hasReplacementPatterns,
      parsed.buildReplaceString(matches, preserveCase: preserveCase),
      plain.hasReplacementPatterns,
      plain.buildReplaceString(matches, preserveCase: preserveCase),
      buildReplaceStringWithCasePreserved(matches?.first, replacement),
    ];
  }
}
