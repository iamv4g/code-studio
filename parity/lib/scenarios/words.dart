import 'package:donaco/src/editor/common/core/word_character_classifier.dart';
import 'package:donaco/src/editor/common/core/word_helper.dart';

import '../scenario.dart';

/// Covers `wordHelper.ts` and `wordCharacterClassifier.ts`.
class WordsScenario extends Scenario {
  const WordsScenario();

  static const _parts = [
    ...['a', 'b1', 'foo', ' ', '  ', '\t', '.', '-', '1.5', '-1.5e3', '_'],
    ...['(', ')', r'\', '/', '"', "'", '`', r'$', '😀', 'é', '漢字', '\u00a0'],
  ];

  /// With their flags: ignore case, multiline and unicode. None matches an
  /// empty text: upstream does not end then.
  static const _definitions = [
    (null, false, false, false),
    (r'\w+', false, false, false),
    ('[a-f]+', true, false, false),
    (r'\S+', false, false, false),
    (r'^\w+', false, true, false),
    (r'(foo|\d+)\s?', false, false, false),
    (r'[^\s\w]|\p{L}+', false, false, true),
    // What these find depends on where the search starts.
    (r'\w{2}', false, false, false),
    (r'"[^"]*"|\S{2}', false, false, false),
  ];

  static const _separators = [
    kUsualWordSeparators,
    '',
    ' .',
    'ab\u6f22',
    '\t-😀',
  ];

  @override
  String get name => 'words';

  @override
  Object? generate(Rng rng) {
    final text = [
      for (var i = rng.below(rng.below(4) == 0 ? 40 : 10); i > 0; i--)
        _parts[rng.below(_parts.length)],
    ].join();
    // Mostly in the text
    int offset() =>
        rng.below(5) == 0 ? rng.below(50) - 2 : rng.below(text.length + 1);
    return {
      'text': text,
      'column': 1 + offset(),
      'textOffset': rng.below(4) == 0 ? rng.below(20) : 0,
      'definition': rng.below(_definitions.length),
      'maxLen': rng.below(3) == 0 ? 2 * (1 + rng.below(20)) : 1000,
      'windowSize': 1 + rng.below(20),
      'separators': rng.below(_separators.length),
      'locales': rng.below(3) == 0 ? <String>[] : ['ja'],
      'offset': offset(),
      'charCode': rng.below(2) == 0 ? rng.below(0x80) : rng.below(0x10000),
    };
  }

  /// Stands for `Intl.Segmenter`, which Dart does not have. Upstream's side
  /// has the same.
  static Iterable<WordSegment> _segment(String line) => [
    for (final match in RegExp(r'\w+|\W+').allMatches(line))
      WordSegment(
        segment: match[0]!,
        index: match.start,
        isWordLike: RegExp(r'^\w').hasMatch(match[0]!),
      ),
  ];

  @override
  Object? run(Object? input) {
    input as Map<String, Object?>;
    int number(String key) => input[key]! as int;
    final text = input['text']! as String;
    final (source, ignoreCase, multiLine, unicode) =
        _definitions[number('definition')];
    final word = getWordAtText(
      number('column'),
      source == null
          ? kDefaultWordRegExp
          : RegExp(
              source,
              caseSensitive: !ignoreCase,
              multiLine: multiLine,
              unicode: unicode,
            ),
      text,
      number('textOffset'),
      config: GetWordAtTextConfig(
        maxLen: number('maxLen'),
        windowSize: number('windowSize'),
        timeBudget: 1000000,
      ),
    );
    final standard = getWordAtText(
      number('column'),
      kDefaultWordRegExp,
      text,
      0,
      // As the default, but without a limit for a slow machine
      config: const GetWordAtTextConfig(timeBudget: 1000000),
    );
    List<Object?>? describe(WordAtPosition? word) =>
        word == null ? null : [word.word, word.startColumn, word.endColumn];

    WordCharacterClassifier.createSegmenter = (_) => _segment;
    final classifier = WordCharacterClassifier(
      _separators[number('separators')],
      (input['locales']! as List<Object?>).cast(),
    );
    final offset = number('offset');
    List<Object?>? segment(WordSegment? segment) =>
        segment == null ? null : [segment.segment, segment.index];
    return [
      describe(word),
      describe(standard),
      [for (final charCode in text.codeUnits) classifier.get(charCode).index],
      classifier.get(number('charCode')).index,
      segment(classifier.findPrevIntlWordBeforeOrAtOffset(text, offset)),
      segment(classifier.findNextIntlWordAtOrAfterOffset(text, offset)),
      classifier.intlSegmenterLocales,
      kUsualWordSeparators,
    ];
  }
}
