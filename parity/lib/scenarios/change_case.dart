import 'package:donaco/src/base/common/letter_case.dart';
import 'package:donaco/src/base/common/strings.dart';
import 'package:donaco/src/editor/contrib/lines_operations/browser/change_case.dart';

import '../scenario.dart';

/// Covers the seven ways to change the case of a text, with words as in code and
/// with each character that Unicode has.
class ChangeCaseScenario extends Scenario {
  const ChangeCaseScenario();

  static const _pieces = [
    ...['a', 'b', 'A', 'B', 'foo', 'Bar', 'HTML', '_', '-', ' ', '1', '.'],
    ...['_', '-', ' ', "'", '\n', '\r\n', '\t', '__', '\u2028', '\r'],
    ...['Σ', 'ς', 'ß', 'ŉ', 'ﬁ', 'İ', 'ı', 'ǅ', 'Ǆ', 'ᾳ', 'ᾼ', 'ა', 'Ა'],
    ...['đ', 'Ế', '\u0301', '\u0345', 'ⓐ', 'ª', '٣', '中', '😀', '𐐀', '𐐨'],
    // Beside a sigma: what counts as not there, with one unit and with two.
    ...['αΣ', 'Σα', '🏻', '\xa0'],
    // Halves of a pair.
    ...['\ud801', '\udc00'],
  ];

  /// How many characters are in one input of a block, and how many blocks have
  /// letters with two cases: up to U+1FFFF.
  static const _blockLength = 0x80;
  static const _blockCount = 0x20000 ~/ _blockLength;

  @override
  String get name => 'changeCase';

  @override
  Object? generate(Rng rng) => rng.below(2) == 0
      ? rng.below(_blockCount)
      : [
          for (var i = rng.below(12); i >= 0; i--)
            _pieces[rng.below(rng.below(3) == 0 ? _pieces.length : 22)],
        ].join();

  /// A block with such characters becomes a list of those to take.
  @override
  Object? leaveOut(Object? input, Set<int> characters) {
    if (input is! int) return input;
    final block = _charactersOf(input);
    return block.any(characters.contains)
        ? [for (final x in block) lastBefore(characters, x)]
        : input;
  }

  static List<int> _charactersOf(int block) => [
    for (var i = 0; i < _blockLength; i++) block * _blockLength + i,
  ];

  @override
  Object? run(Object? input) {
    if (input is int) input = _charactersOf(input);
    if (input case final List<Object?> block) {
      final text = StringBuffer();
      for (final i in block.cast<int>()) {
        // Also what a word around it does.
        if (!isSurrogate(i)) {
          text.write(
            'a${String.fromCharCode(i)}Bb ${String.fromCharCode(i)}c-'
            'aΣ${String.fromCharCode(i)}a ${String.fromCharCode(i)}Σ ',
          );
        }
      }
      input = text.toString();
    }
    final text = input! as String;
    return [
      toUpperCase(text),
      toLowerCase(text),
      toTitleCase(text),
      toSnakeCase(text),
      toCamelCase(text),
      toPascalCase(text),
      toKebabCase(text),
    ];
  }

  static bool isSurrogate(int unit) =>
      isHighSurrogate(unit) || isLowSurrogate(unit);
}
