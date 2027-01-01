import 'package:donaco/src/base/common/filters.dart';
import 'package:donaco/src/base/common/letter_case.dart';

import '../scenario.dart';

/// Covers `fuzzyScore` and its companions of `filters.ts`, with their scores and the places
/// that are shown.
///
/// Most patterns are made from their word, so that about half of them fit.
class FuzzyScoreScenario extends Scenario {
  const FuzzyScoreScenario();

  @override
  String get name => 'fuzzyScore';

  static const _parts = [
    'get',
    'Set',
    'model',
    'Model',
    'HTML',
    'a',
    'b',
    'A',
    'B',
    'ab',
    'aB',
    'fjfj', //
    '_',
    '-',
    '.',
    ' ',
    '\t',
    '/',
    r'\',
    "'",
    '"',
    ':',
    r'$',
    '<',
    '>',
    '(',
    ')',
    '[',
    ']',
    '{',
    '}',
    '1',
    '9',
    'é',
    'É',
    'İ',
    'ß',
    'Σ',
    '✨',
    '😀',
    '\ud83d',
    '\ude00',
    '\u212a', ',', '漢',
  ];

  static String _word(Rng rng) => [
    for (var i = rng.below(rng.below(40) == 0 ? 120 : 7); i >= 0; i--)
      // The letters come more often than the signs.
      _parts[rng.below(rng.below(3) == 0 ? _parts.length : 18)],
  ].join();

  static String _pattern(Rng rng, String word) {
    final result = StringBuffer();
    final keep = 1 + rng.below(8);
    for (var i = 0; i < word.length; i++) {
      if (rng.below(keep) != 0) continue;
      final character = word[i];
      result.write(switch (rng.below(8)) {
        0 => character.toUpperCase(),
        1 => character.toLowerCase(),
        _ => character,
      });
    }
    if (rng.below(6) == 0) result.write(_parts[rng.below(_parts.length)]);
    final text = '$result';
    // As somebody who types too fast
    final swap = rng.below(8);
    return rng.below(4) == 0 && swap + 1 < text.length
        ? text.replaceRange(swap, swap + 2, text[swap + 1] + text[swap])
        : text;
  }

  @override
  Object? generate(Rng rng) {
    final word = _word(rng);
    final pattern = _pattern(rng, word);
    return {
      'pattern': pattern,
      'patternStart': rng.below(4) == 0 ? rng.below(4) : 0,
      'words': [
        word,
        _word(rng),
        '${_word(rng)}$pattern${_word(rng)}',
        pattern,
      ],
      'wordStart': rng.below(6) == 0 ? rng.below(4) : 0,
      'firstMatchCanBeWeak': rng.below(2) == 0,
      'boostFullMatch': rng.below(4) > 0,
    };
  }

  @override
  Object? run(Object? input) {
    input as Map<String, Object?>;
    final wordStart = input['wordStart']! as int;
    final pattern = FuzzyPattern(
      input['pattern']! as String,
      start: input['patternStart']! as int,
      firstMatchCanBeWeak: input['firstMatchCanBeWeak']! as bool,
      boostFullMatch: input['boostFullMatch']! as bool,
    );
    List<Object?>? describe(FuzzyMatch? match) => match == null
        ? null
        : [
            match.score,
            match.positions,
            [
              for (final (:start, :end) in match.ranges) [start, end],
            ],
          ];
    return [
      for (final word in (input['words']! as List<Object?>).cast<String>())
        if (toLowerCase(word) case final low)
          [
            pattern.scoreOf(word, low, wordStart: wordStart),
            describe(pattern.matchIn(word, low, wordStart: wordStart)),
            pattern.gracefulScoreOf(word, low, wordStart: wordStart),
            describe(pattern.gracefulMatchIn(word, low, wordStart: wordStart)),
            describe(pattern.anyMatchIn(word, low, wordStart: wordStart)),
          ],
    ];
  }
}
