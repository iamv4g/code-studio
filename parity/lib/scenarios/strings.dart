import 'package:donaco/src/base/common/strings.dart';

import '../scenario.dart';

/// Covers the functions of `strings.ts` that do not look at whole characters.
class StringsScenario extends Scenario {
  const StringsScenario();

  /// Few of a kind, so that two texts often agree in parts. Without letters
  /// whose lower case differs between Dart and JavaScript, see
  /// `port/notes/base.md`.
  static const _pieces = [
    ...['a', 'A', 'b', 'B', 'a', 'A', 'z', 'Z', 'ä', 'Ä', '0', '9', r'\'],
    ...[' ', '\t', ' ', '\r', '\n', '\u2028', '\ufeff', '\u0085', '\xa0'],
    ...[
      '<',
      '>',
      '&',
      '"',
      "'",
      '{0}',
      '{1}',
      '{2}',
      '{x}',
      '{10}',
      '@',
      '[',
      '`',
    ],
    ...[
      '{00}',
      '{99999999999999999999999}',
      '\x7f',
      '\x80',
      '\x1f',
      '~',
      '😀',
      'א',
    ],
  ];
  static const _patterns = [
    ...['a', 'b', ' ', '^', r'$', r'^$', r'^\s*$', 'a*', '(a|b)', r'\s', '.'],
    ...['[ab]', 'a+', r'\b', '{', 'ä', '😀', '-', '#', '(?=a)', r'\u{61}'],
  ];

  static const _surrogateBounds = [
    ...[0xd7ff, 0xd800, 0xdbff, 0xdc00, 0xdfff, 0xe000],
  ];

  static String _text(Rng rng, int max) =>
      [for (var i = rng.below(max); i > 0; i--) _piece(rng)].join();

  static String _piece(Rng rng) =>
      _pieces[rng.below(rng.below(3) == 0 ? _pieces.length : 6)];

  @override
  String get name => 'strings';

  @override
  Object? generate(Rng rng) {
    final a = _text(rng, 7);
    final b = switch (rng.below(4)) {
      0 => a.toUpperCase(),
      1 => a + _text(rng, 3),
      2 => _text(rng, 3) + a,
      _ => _text(rng, 7),
    };
    List<int> part(String text) {
      final start = rng.below(text.length + 1);
      return [start, start + rng.below(text.length - start + 1)];
    }

    final whitespace = [
      for (var i = rng.below(4); i > 0; i--) const [' ', '\t'][rng.below(2)],
    ].join();
    return {
      'a': a,
      'b': b,
      'parts': [...part(a), ...part(b)],
      'needle': _text(rng, 3),
      'indented': whitespace + _text(rng, 3) + whitespace,
      'range': [rng.below(9) - 1, rng.below(9) - 1],
      'code': switch (rng.below(4)) {
        0 => rng.below(0x10000),
        1 => _surrogateBounds[rng.below(_surrogateBounds.length)],
        _ => rng.below(260) - 130,
      },
      'args': [
        for (var i = rng.below(10) == 0 ? 11 : rng.below(3); i > 0; i--)
          _text(rng, 3),
      ],
      'pattern': [
        for (var i = rng.below(4); i > 0; i--)
          _patterns[rng.below(_patterns.length)],
      ].join(),
      'options': [for (var i = 0; i < 5; i++) rng.below(2) == 0],
    };
  }

  @override
  Object? run(Object? input) {
    input as Map<String, Object?>;
    String text(String key) => input[key]! as String;
    final a = text('a');
    final b = text('b');
    final needle = text('needle');
    final indented = text('indented');
    final [aStart, aEnd, bStart, bEnd] = (input['parts']! as List<Object?>)
        .cast<int>();
    final [start, end] = (input['range']! as List<Object?>).cast<int>();
    final code = input['code']! as int;
    return [
      isFalsyOrWhitespace(a),
      isFalsyOrWhitespace(indented),
      format(a + b, input['args']! as List<Object?>),
      htmlAttributeEncodeValue(a),
      escape(a),
      RegExp.escape(a),
      trim(a, needle),
      ltrim(b, needle),
      rtrim(b, needle),
      trim(indented),
      splitLines(a),
      firstNonWhitespaceIndex(indented),
      lastNonWhitespaceIndex(indented),
      lastNonWhitespaceIndex(indented, start),
      getLeadingWhitespace(indented),
      getLeadingWhitespace(indented, start, end),
      a.compareTo(b),
      compareIgnoreCase(a, b),
      compareSubstringIgnoreCase(
        a,
        b,
        aStart: aStart,
        aEnd: aEnd,
        bStart: bStart,
        bEnd: bEnd,
      ),
      equalsIgnoreCase(a, b),
      equals(a, b),
      equals(a, b, ignoreCase: true),
      equals(null, b, ignoreCase: true),
      equals(null, null),
      startsWithIgnoreCase(b, a),
      endsWithIgnoreCase(b, a),
      commonPrefixLength(a, b),
      commonSuffixLength(a, b),
      isAsciiDigit(code),
      isLowerAsciiLetter(code),
      isUpperAsciiLetter(code),
      isHighSurrogate(code),
      isLowSurrogate(code),
      singleLetterHash(code),
      kNoBreakWhitespace,
      isBasicAscii(a),
      containsUnusualLineTerminators(a),
      startsWithUtf8Bom(a),
      containsUppercaseCharacter(a),
      containsUppercaseCharacter(a, ignoreEscapedChars: true),
      _runRegExp(
        text('pattern'),
        (input['options']! as List<Object?>).cast(),
        a,
      ),
    ];
  }

  static Object? _runRegExp(String pattern, List<bool> options, String text) {
    final [isRegex, matchCase, wholeWord, multiline, unicode] = options;
    try {
      final regExp = createRegExp(
        pattern,
        isRegex: isRegex,
        matchCase: matchCase,
        wholeWord: wholeWord,
        multiline: multiline,
        unicode: unicode,
      );
      return [
        regExp.pattern,
        regExpLeadsToEndlessLoop(regExp),
        _matches(regExp, text),
      ];
    } on Object {
      return 'invalid';
    }
  }

  /// The start and the end of every match.
  ///
  /// Steps over empty matches itself, as JavaScript's `matchAll` does, because
  /// `allMatches` may not end on the web, see `port/notes/base.md`.
  static List<List<int>> _matches(RegExp regExp, String text) {
    final result = <List<int>>[];
    for (var start = 0; start <= text.length;) {
      final match = regExp.allMatches(text, start).firstOrNull;
      if (match == null) {
        break;
      }
      result.add([match.start, match.end]);
      start = match.end;
      if (match.start == match.end) {
        final isPair =
            regExp.isUnicode &&
            getNextCodePoint(text, text.length, start) > 0xffff;
        start += isPair ? 2 : 1;
      }
    }
    return result;
  }
}
