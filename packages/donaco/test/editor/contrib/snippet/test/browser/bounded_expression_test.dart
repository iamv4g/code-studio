import 'dart:math';

import 'package:donaco/src/editor/contrib/snippet/browser/bounded_expression.dart';
import 'package:test/test.dart';

void main() {
  ({int steps, ExpressionMatch? match})? find(
    RegExp expression,
    String text, {
    int limit = 100000,
    int start = 0,
    bool isSticky = false,
  }) =>
      BoundedExpression.of(expression)!
          .find(text, start, limit: limit, isSticky: isSticky);

  /// Whether it finds the same as the [RegExp], and the same in each group.
  void check(
    String source,
    String text, {
    bool unicode = false,
    bool caseSensitive = true,
    bool multiLine = false,
    bool dotAll = false,
    int start = 0,
  }) {
    final RegExp expression;
    try {
      expression = RegExp(
        source,
        unicode: unicode,
        caseSensitive: caseSensitive,
        multiLine: multiLine,
        dotAll: dotAll,
      );
    } on FormatException {
      return;
    }
    final match = expression.allMatches(text, start).firstOrNull;
    final reason = '$expression in "$text" from $start';
    final found = find(expression, text, start: start);
    expect(found, isNotNull, reason: reason);
    final places = found!.match;
    expect(
      places == null
          ? null
          : [
              places[0],
              places[1],
              for (var i = 0; i < places.length; i += 2)
                places[i] < 0 || places[i + 1] < 0
                    ? null
                    : text.substring(places[i], places[i + 1]),
            ],
      match == null
          ? null
          : [
              match.start,
              match.end,
              for (var i = 0; i <= match.groupCount; i++) match[i],
            ],
      reason: reason,
    );
  }

  test('finds what the expression finds', () {
    const texts = [
      '',
      'a',
      'foo-bar_Baz 12',
      'aXbXc\naab',
      'ab\r\n😀b',
      'aaab',
    ];
    for (final text in texts) {
      for (final source in [
        ...['', 'b', 'a|b', '^', r'$', r'\b', r'\Bo', '.', r'(.)\1', 'a{2}b'],
        ...[
          'a{1,2}',
          'a{2,}',
          'a{1,2}?b',
          'o+?',
          '(o)+-',
          '(a|ab)(c|X)',
          '[^a]',
        ],
        ...[
          '[a-z]+',
          r'[\]a]',
          r'\d\s*',
          '(?=b)',
          '(?!a)b',
          '(?<=a)b',
          '(?<!a)b',
        ],
        ...[
          r'(?<=(\w)(\w))_',
          r'(?<x>a)\k<x>',
          r'\x61\u0062',
          r'\w+$',
          '(a*)*b',
        ],
        ...['(?:a|b)*?X', '(?:(a)|b)*', r'(?<=a+)b', r'(?<=^.*)X', '(a?)*?b'],
        ...[r'(?<=\1(a))b', r'(?:(?=(a+))a)+\1', '(?:){3}', r'(?<=a|\n)b'],
      ]) {
        for (final caseSensitive in [true, false]) {
          for (final multiLine in [true, false]) {
            for (final unicode in [true, false]) {
              for (var start = 0; start <= text.length; start += 3) {
                check(
                  source,
                  text,
                  unicode: unicode,
                  caseSensitive: caseSensitive,
                  multiLine: multiLine,
                  dotAll: multiLine,
                  start: start,
                );
              }
            }
          }
        }
      }
    }
  });

  test('reads what has a meaning only without the flag u, or only with it', () {
    for (final (source, text) in [
      ('a{', 'xa{'),
      ('{}]', '{}]'),
      (r'\A|_', 'x_A'),
      (r'\k<a>', 'k<a>'),
      (r'\p{L}', 'p{L}a'),
      (r'\P{L}+', 'ab12'),
      (r'\u{2}', 'uub'),
      (r'\u{62}', 'uub'),
      (r'\1', 'a\x01'),
      (r'\12', 'a\n'),
      (r'\0', 'a\x00'),
      (r'\c1', r'a\c1'),
      (r'\cJ', 'a\n'),
      (r'\u12', 'u12'),
      (r'\x1', 'x1'),
      (r'\uD83D\uDE00', 'a😀'),
      (r'\uDE00', 'a😀'),
      ('😀+', 'a😀😀'),
      ('😀{2}', '😀😀'),
      ('[😀]', 'a😀'),
      (r'(?<=😀)b', '😀b'),
      (r'(?<=.)b', '😀b'),
      (r'(?<=^.)b', '😀b'),
    ]) {
      check(source, text);
      check(source, text, unicode: true);
    }
  });

  test('finds what random expressions find', () {
    final random = Random(7);
    T pick<T>(List<T> list) => list[random.nextInt(list.length)];
    String make(int depth) {
      final parts = [
        for (var i = random.nextInt(3); i >= 0; i--)
          switch (random.nextInt(depth == 0 ? 6 : 12)) {
            < 4 => pick(['a', 'b', 'a', '.', '[ab]', '[^a]', r'\w', 'B']),
            4 => pick(['^', r'$', r'\b', r'\B']),
            5 => pick([r'\1', r'\2', 'c']),
            < 9 => '(${make(depth - 1)})',
            9 => '(?:${make(depth - 1)}|${make(depth - 1)})',
            10 => '(?${pick(['=', '!'])}${make(depth - 1)})',
            _ => '(?<${pick(['=', '!'])}${make(depth - 1)})',
          },
      ];
      final result = StringBuffer();
      for (final part in parts) {
        result.write(part);
        final repeats = !part.startsWith(
          RegExp(r'\(\?<|\(\?[=!]|\^|\$|\\[bB]'),
        );
        if (repeats && random.nextInt(3) == 0) {
          result.write(
            pick(['*', '+', '?', '*?', '+?', '??', '{2}', '{1,2}', '{0,2}?']),
          );
        }
      }
      return result.toString();
    }

    for (var i = 0; i < 4000; i++) {
      check(
        make(2),
        [for (var n = random.nextInt(7); n > 0; n--) pick('abBc \n'.split(''))]
            .join(),
        caseSensitive: random.nextBool(),
        multiLine: random.nextBool(),
        unicode: random.nextBool(),
      );
    }
  });

  test('flags for a part', () {
    for (final (source, text) in [
      ('(?i:A)b', 'AB ab'),
      ('(?i:A)B', 'Ab aB'),
      ('(?-i:a)b', 'AB aB'),
      ('(?s:.)b', '\nb'),
      ('(?m:^)b.', 'a\nbc'),
      ('(?i-s:A(?-i:b).)c', 'aB c ab\nc abcc'),
      ('((?i:a))b|c', 'AB Ac'),
    ]) {
      check(source, text);
      check(source, text, caseSensitive: false, dotAll: true);
    }
  });

  test('letters that are the same but for their case', () {
    // Some are the same only with the flag u.
    for (final pair in [
      '\u212ak',
      'kK',
      '\u212b\u00e5',
      '\u2126\u03c9',
      'ßẞ',
    ]) {
      for (final unicode in [true, false]) {
        check(r'(.)\1', pair, caseSensitive: false, unicode: unicode);
        check(r'(?<=\1(.))$', pair, caseSensitive: false, unicode: unicode);
      }
    }
    check(r'(.+)\1', '𐐀a𐐨A', caseSensitive: false, unicode: true);
    check(r'(.+)\1', 'a𐐀A𐐨', caseSensitive: false, unicode: true);
  });

  test('characters of two halves', () {
    for (final source in [
      ...['[😀]+', '.*', '(?<=.*)a', '(?<=(.+?))a', '(?<=(.+))a', 'x?', '😀'],
      ...['(?<=(😀*)b*)', '.+?a', '^(.{1,2})', '[^a]', '\ud800', '.*a', '.*b'],
    ]) {
      for (final text in [
        ...[
          '😁😀😀',
          '😀😀a',
          'a😀',
          '😀',
          'b\ud800',
          '\ud800',
          '\udc00\ud800a',
        ],
        ...['a😀b😀', '\u0080'],
      ]) {
        check(source, text, unicode: true);
        check(source, text);
      }
    }
    for (final source in ['\u0080', '[\u007f-\u0081]', r'(\u0080)\1']) {
      check(source, '\u007f\u0080\u0080');
    }
  });

  test('a name with escapes', () {
    for (final source in [
      r'(?<\u0061>x)\k<a>',
      r'(?<a>x)\k<\u0061>',
      r'(?<\u{61}>x)\k<\u0061>',
      r'(?<\ud835\udc9c>x)\k<𝒜>',
    ]) {
      for (final unicode in [true, false]) {
        check(source, 'yxxx', unicode: unicode);
      }
    }
  });

  test('a reference ends with a character', () {
    const high = '\ud83d';
    const low = '\ude00';
    for (final source in [r'(.)\1', r'(?<=\1(.))x', r'(.+)\1', r'(.)\1x']) {
      for (final text in [
        ...['$high$high$low', '$high$low${low}x', '$low$low$high${low}x'],
        ...['$high${high}x', '$low${low}x', '😀😀x', 'a😀a$high'],
      ]) {
        check(source, text, unicode: true);
        check(source, text);
        check(source, text, unicode: true, caseSensitive: false);
      }
    }
  });

  test('as often as it may', () {
    for (final source in [
      ...['^a{2}?b', '^a{1,3}?b', '^a{0,3}?b', '^a{1,3}b', '^a{2}b', '^a{2,}b'],
      ...['(?<=^a*?)b', '(?<=^a{0,2}?)b', '^(a{2}){1,2}?b', r'(a\1)+', '^a{2'],
    ]) {
      for (final text in ['b', 'ab', 'aab', 'aaab', 'aaaab', 'aaaaaab']) {
        check(source, text);
      }
    }
  });

  test('only what begins at the start with `isSticky`', () {
    expect(find(RegExp('b'), 'ab', isSticky: true)!.match, isNull);
    expect(find(RegExp('b'), 'ab', start: 1, isSticky: true)!.match, [1, 2]);
  });

  test('gives up when there are too many ways', () {
    final text = '${'a' * 40}!';
    expect(find(RegExp('(a+)+b'), text), isNull);
    expect(find(RegExp(r'(a|a)*b'), text), isNull);
    expect(find(RegExp('a+?b'), 'a' * 1000), isNull);
    expect(find(RegExp(r'(a*)\1b'), 'a' * 1000), isNull);
    expect(find(RegExp('a+b'), text)!.steps, inInclusiveRange(800, 4000));
    expect(find(RegExp('a+'), text, limit: 90), isNotNull);
    expect(find(RegExp('a+'), text, limit: 30), isNull);
    expect(find(RegExp('(?:){9999999}a'), 'a'), isNull);
  });

  test('counts the groups that a round forgets', () {
    final groups = '()' * 3000;
    final found = find(RegExp('(?:a|z$groups)*y'), 'a' * 20, limit: 1 << 24)!;
    expect(found.steps, greaterThan(200 * 3000));
  });

  test('the steps', () {
    int steps(String source, String text) => find(RegExp(source), text)!.steps;
    // Two for the places of the whole match and one for its end.
    expect(steps('a', 'a'), 4);
    expect(steps('b', 'a'), 6);
    expect(steps('a{3}', 'aaa'), 7);
    expect(steps('a*', 'aaa'), 8);
    expect(steps('(x)?(?:a()()){2}', 'aa'), 35);
    // A round forgets its two groups, and not those before it. To fill their slots is
    // one more.
    expect(
      steps('(x)?(x)?(?:a()()){2}', 'aa') -
          steps('(x)?(x)?(?:a(?:)(?:)){2}', 'aa'),
      13,
    );
    expect(find(RegExp('a'), 'a', limit: 4), isNotNull);
    expect(find(RegExp('a'), 'a', limit: 3), isNull);
  });

  test('takes no more memory than it may', () {
    for (final (source, sign) in [('(?:ab)*', 'ab'), ('(?:a|b)*?c', 'a')]) {
      final expression = RegExp(source);
      expect(
        find(expression, '${sign * (1 << 19)}c', limit: 0x10000000000),
        isNotNull,
      );
      expect(
        find(expression, '${sign * (3 << 19)}c', limit: 0x10000000000),
        isNull,
      );
    }
  });

  test('a text that is long is not too deep', () {
    for (final source in ['(?:ab)*', r'^((?:.|\n)*)$', r'^((\w+\s*)*)$']) {
      final text = 'ab' * 20000;
      final found = find(RegExp(source), text, limit: 1 << 24)!;
      expect(found.match!.take(2), [0, text.length]);
    }
    expect(find(RegExp('a' * 2000), 'a' * 2000, limit: 5000)!.match, [0, 2000]);
  });
}
