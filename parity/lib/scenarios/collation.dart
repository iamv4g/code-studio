import 'package:donaco/src/base/common/collation.dart';

import '../scenario.dart';

/// Sorts texts of all scripts but Han.
///
/// Han is left out because ICU has two orders of it: Node has that by radicals, and
/// VS Code, like all of Chromium, that of the code points. `collation_test.dart` has
/// texts with Han as VS Code sorts them. For everything else both are the same.
class CollationScenario extends Scenario {
  const CollationScenario();

  /// Without the characters of Han and those that stand for some of them.
  static const _ranges = [
    ...[(0x20, 0x7f), (0x20, 0x7f), (0, 0x2dff), (0xa0, 0x24f)],
    ...[(0x300, 0x36f), (0x370, 0x52f), (0x590, 0x77f), (0x900, 0xdff)],
    ...[(0xe00, 0xfff), (0x1100, 0x11ff), (0x1e00, 0x1fff), (0x2000, 0x2dff)],
    ...[(0x3040, 0x318f), (0xa000, 0xabff), (0xac00, 0xd7ff)],
    ...[(0xfb00, 0xffff), (0x10000, 0x16fdf), (0x17000, 0x1b2ff)],
    ...[(0x1b300, 0x1f1ff), (0x1f300, 0x1ffff), (0xe0000, 0xe01ff)],
  ];
  static const _words = [
    ...['a', 'A', 'b', 'e\u0301', 'é', 'E', 'ế', 'Ệ', 'đ', 'ơ', 'ư', 'ß', 'ss'],
    ...['l', 'l·', 'L', 'æ', 'ı', 'İ', '_', '-', ' ', '\t', '1', '10', '²'],
    ...['น', 'เ', 'แ', 'ก', 'ไ', 'า', 'ເ', 'ກ', '한', '글', 'ㅎ', '😀', 'я', 'й'],
    ...['か', 'が', 'ガ', 'カ', 'ー', 'ｶ', 'ﾞ', 'א', 'ا', 'أ', 'и', '\u0306'],
    ...['ʼ', '\u0000', '\u00ad', '\u200b', '\ud800', '\udc00', '\uffff'],
  ];
  static const _marks = [
    ...['\u0300', '\u0301', '\u0302', '\u0303', '\u0306', '\u0308', '\u0309'],
    ...['\u031b', '\u0323', '\u0327', '\u0328', '\u0338', '\u0345', '\u0591'],
    ...['\u05b0', '\u064b', '\u0651', '\u0654', '\u093c', '\u094d', '\u0e38'],
    ...['\u0e48', '\u0f71', '\u0f72', '\u0f80', '\u3099', '\u0334', '\u0344'],
    // Tibetan vowels of two parts, and two marks that count together.
    ...['\u0f73', '\u0f81', '\u1df0', '\u1dca', '\u{1611f}'],
  ];
  static const _letters = [
    ...['e', 'ê', 'ệ', 'ẹ', 'ế', 'a', 'ơ', 'ư', 'и', 'й', 'ا', 'أ', 'α', 'ᾳ'],
    ...['ầ', '가', 'か', 'ก', 'x', '\u0fb2', 'เ', 'ຫ', 'ນ'],
    // Letters that come apart into others, and some that only stand for others.
    ...[
      '\u0ddd',
      '\u{1611e}',
      '\u{16123}',
      '\u{1112e}',
      '\ufc5e',
      '\ufba4',
      '㌄',
    ],
  ];

  @override
  String get name => 'collation';

  @override
  Object? generate(Rng rng) {
    final kind = rng.below(3);
    final texts = <String>[];
    for (var i = 2 + rng.below(6); i > 0; i--) {
      final text = [
        // Often the start of the one before it.
        if (texts.isNotEmpty && rng.below(2) == 0)
          texts.last.substring(0, rng.below(texts.last.length + 1)),
        for (var j = rng.below(4); j >= 0; j--)
          ...switch (kind) {
            0 => [_character(rng)],
            1 => [_words[rng.below(_words.length)]],
            _ => [
              _letters[rng.below(_letters.length)],
              for (var k = rng.below(4); k > 0; k--)
                _marks[rng.below(_marks.length)],
            ],
          },
      ].join();
      texts.add(text);
    }
    return texts;
  }

  @override
  Object? leaveOut(Object? input, Set<int> characters) => characters.isEmpty
      ? input
      : [
          for (final text in input! as List<Object?>)
            String.fromCharCodes(
              (text! as String).runes.map((x) => lastBefore(characters, x)),
            ),
        ];

  static String _character(Rng rng) {
    final (first, last) = _ranges[rng.below(_ranges.length)];
    return String.fromCharCode(first + rng.below(last - first + 1));
  }

  @override
  Object? run(Object? input) {
    final compare = Collation().compare;
    final texts = (input! as List<Object?>).cast<String>();
    // Equal ones stay in their order, which List.sort does not promise.
    final order = [for (var i = 0; i < texts.length; i++) i]
      ..sort((a, b) {
        final result = compare(texts[a], texts[b]);
        return result == 0 ? a - b : result;
      });
    final sorted = [for (final i in order) texts[i]];
    return [
      sorted,
      [
        for (var i = 0; i < sorted.length; i++)
          i > 0 && compare(sorted[i - 1], sorted[i]) == 0,
      ],
    ];
  }
}
