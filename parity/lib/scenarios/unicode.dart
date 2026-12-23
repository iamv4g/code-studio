import 'package:donaco/src/base/common/strings.dart';
import 'package:donaco/src/editor/common/core/cursor_columns.dart';
import 'package:donaco/src/editor/common/core/misc/indentation.dart';

import '../scenario.dart';

/// Covers graphemes and the Unicode tables of `strings.ts`, `cursorColumns.ts`
/// and `indentation.ts`.
class UnicodeScenario extends Scenario {
  const UnicodeScenario();

  /// Some code points of every grapheme break type, those that
  /// `getLeftDeleteOffset` treats in a special way, and lone surrogates.
  static const _codePoints = [
    ...[0x61, 0x20, 0x09, 0x0d, 0x0a, 0x00, 0x7f, 0x0600, 0x0301, 0x0903],
    ...[0x1100, 0x1161, 0x11a8, 0xac00, 0xac01, 0x1f1e6, 0x1f1fa, 0x200d],
    ...[0xfe0f, 0x20e3, 0x1f3fb, 0x1f3ff, 0x1f600, 0x1f468, 0x2764, 0x2b50],
    ...[
      0xff21,
      0x3042,
      0xd83d,
      0xde00,
      0xe0061,
      0x0bc1,
      0xffff,
      0x10000,
      0x1f400,
    ],
  ];

  static const _locales = [
    ...['cs', 'de', 'es', 'fr', 'it', 'ja', 'ko', 'pl', 'pt-BR', 'qps-ploc'],
    ...['ru', 'tr', 'zh-hans', 'zh-hant', 'xx', '_common'],
  ];

  @override
  String get name => 'unicode';

  @override
  Object? generate(Rng rng) {
    final units = String.fromCharCodes([
      for (var i = rng.below(8); i > 0; i--)
        _codePoints[rng.below(_codePoints.length)],
    ]).codeUnits;
    final whitespace = [for (var i = rng.below(6); i > 0; i--) _space(rng)];
    return {
      'units': rng.below(3) == 0 ? [...whitespace, ...units] : units,
      'offset': rng.below(units.length + 1),
      'column': rng.below(units.length + 5) - 1,
      'visibleColumn': rng.below(20) - 3,
      'tabSize': 1 + rng.below(8),
      // Most of the entries of the tables are below 0x20000 or in plane 14.
      'block': switch (rng.below(8)) {
        0 => rng.below(0x110000 - 64),
        1 => 0xe0000 + rng.below(0x1000),
        2 => 0xfe00 + rng.below(0x200),
        _ => rng.below(0x20000),
      },
      // These take too long for each input: the table of the locales, and the
      // properties of every code point.
      'table': rng.below(20) == 0,
      'all': rng.below(4000) == 0,
      'locales': [
        for (var i = rng.below(4); i > 0; i--)
          _locales[rng.below(_locales.length)],
      ],
    };
  }

  static int _space(Rng rng) => const [0x20, 0x09][rng.below(2)];

  @override
  Object? run(Object? input) {
    input as Map<String, Object?>;
    int number(String key) => input[key]! as int;
    final text = String.fromCharCodes(
      (input['units']! as List<Object?>).cast(),
    );
    final offset = number('offset');
    final column = number('column');
    final visibleColumn = number('visibleColumn');
    final tabSize = number('tabSize');
    final forwards = GraphemeIterator(text);
    final backwards = GraphemeIterator(text, text.length);
    final (:startOffset, :endOffset) = getCharContainingOffset(text, offset);
    final ambiguous = AmbiguousCharacters.forLocales(
      (input['locales']! as List<Object?>).cast(),
    );
    return [
      [for (; !forwards.eol;) forwards.nextGraphemeLength()],
      [for (; backwards.offset > 0;) backwards.prevGraphemeLength()],
      nextCharLength(text, offset),
      prevCharLength(text, offset),
      [startOffset, endOffset],
      getLeftDeleteOffset(offset, text),
      containsRtl(text),
      ambiguous.containsAmbiguousCharacter(text),
      containsInvisibleCharacter(text),
      visibleColumnFromColumn(text, column, tabSize),
      toStatusbarColumn(text, column, tabSize),
      columnFromVisibleColumn(text, visibleColumn, tabSize),
      nextRenderTabStop(visibleColumn, tabSize),
      nextIndentTabStop(visibleColumn, tabSize),
      prevRenderTabStop(visibleColumn, tabSize),
      prevIndentTabStop(visibleColumn, tabSize),
      normalizeIndentation(
        text,
        tabSize,
        insertSpaces: offset.isEven,
      ).codeUnits,
      if (input['table']! as bool)
        _hash(0, [
          for (final x in ambiguous.confusableCodePoints) ...[
            x,
            ambiguous.getPrimaryConfusable(x)!,
          ],
        ]),
      AmbiguousCharacters.locales.elementAtOrNull(offset + tabSize - 1),
      _runBlock(number('block'), ambiguous),
      if (input['all']! as bool) _hashAll(ambiguous),
    ];
  }

  static int _hash(int start, List<int> values) =>
      values.fold(start, (hash, value) => (hash * 31 + value + 1) % 2147483647);

  /// One number for the properties of all code points.
  static int _hashAll(AmbiguousCharacters ambiguous) {
    var hash = 0;
    for (var x = 0; x < 0x110000; x++) {
      hash = _hash(hash, _properties(x, ambiguous));
    }
    return hash;
  }

  static List<int> _properties(int x, AmbiguousCharacters ambiguous) => [
    getGraphemeBreakType(x).index,
    isFullWidthCharacter(x) ? 1 : 0,
    isEmojiImprecise(x) ? 1 : 0,
    isInvisibleCharacter(x) ? 1 : 0,
    containsRtl(String.fromCharCode(x)) ? 1 : 0,
    ambiguous.isAmbiguous(x) ? 1 : 0,
    ambiguous.getPrimaryConfusable(x) ?? -1,
  ];

  /// The properties of 64 code points, written once for equal neighbors.
  static List<Object?> _runBlock(int start, AmbiguousCharacters ambiguous) {
    final result = <Object?>[];
    var last = '';
    for (var x = start; x < start + 64; x++) {
      final properties = _properties(x, ambiguous).join(',');
      if (properties != last) {
        result.add([x, properties]);
        last = properties;
      }
    }
    return result;
  }
}
