import 'package:dextmate/src/regex/oniguruma_reader.dart';
import 'package:test/test.dart';

import 'find.dart';

// What is expected here is what the wasm of `vscode-oniguruma` does.
void main() {
  test('expressions that begin with any number of characters', () {
    expectMatches(const [
      ('.*b', 'ab\ncb', [(0, 2)]),
      ('.*x', 'ab\nxc', [(3, 4)]),
      ('.*x', 'ab', null),
      ('(?<=a).*', 'ba', null),
      ('(?<=a).*', 'bab', null),
      ('(?<=a).*', 'b\na', null),
      ('(?!a).*b', 'abb', null),
      ('(?!a).*b', 'a\nb', [(2, 3)]),
      ('(?:.*)b', 'ab', [(0, 2)]),
      ('.*?b', 'ab', [(0, 2)]),
      ('.+b', 'ab', [(0, 2)]),
      ('(?:.*|x)b', 'ab', [(0, 2)]),
      ('(?:.*|.*)b', 'ab', [(0, 2)]),
      ('(.*)b', 'ab', [(0, 2), (0, 1)]),
      (r'(?!a)(.*)b\1', 'aba', [(1, 2), (1, 1)]),
      ('(?!a)(.*)b', 'ab', null),
      ('(?!a)(.*)b', 'a\nb', [(2, 3), (2, 2)]),
      (r'(?!a)\N*b', 'abb', null),
      (r'(?!a)[^\n]*b', 'abb', [(1, 3)]),
      ('(?!a)(?>.*)b', 'abb', null),
      ('(?!a)(?:.*){2}b', 'abb', null),
      ('(?!a)(?:.*){0}b', 'abb', [(1, 2)]),
      ('(?!a)(?:.*x)?b', 'abb', [(1, 2)]),
      (r'(?!a)\g<1>b(.*){0}', 'abb', null),
      ('(?!a)(?~|x).*', 'ab', [(1, 2)]),
      ('(?!a)a?.*b', 'abb', [(1, 3)]),
      ('(?!a)(?~|c|)(?:.*)b', 'abb', [(1, 3)]),
      ('(?!a)(?:(?~|c)|)(?:.*)b', 'abb', [(1, 3)]),
      (r'(?!a)\g<x>(?<x>(?~|c|)){0}(?:.*)b', 'abb', [(1, 3), (1, 1)]),
      ('(?!a)(?:(?~|c|)){0}(?:.*)b', 'abb', null),
      ('(?!a)(?=(?~|c|))(?:.*)b', 'abb', null),
      ('(?!a)(?:|(?~|))(?:.*)b', 'abb', null),
      ('(?!a)(?:.*b)+', 'abb', null),
      ('(?!a)(?:.*b){0,2}b', 'abb', [(1, 3)]),
      ('^.*b', 'ab\ncb', [(0, 2)]),
      ('(?!a).*', 'a\n', [(2, 2)]),
      ('(?!a).*', 'a', null),
      ('(?!a).*', 'a\nb', [(2, 3)]),
    ]);
    expect(find('.*b', 'ab\ncb', start: 1), [(1, 2)], reason: '.*b');
    expect(find('.*b', 'aab', start: 1), [(1, 3)], reason: '.*b');
    expect(find('(?<=a).*', 'ab', start: 1), [(1, 2)], reason: '(?<=a).*');
    expect(find('(?:.*)b', 'acb\nb', start: 1), [(1, 3)], reason: '(?:.*)b');
    expect(find('.*?b', 'b\nab', start: 1), [(2, 4)], reason: '.*?b');
    expect(find('(?:.*|.*)b', 'ab\ncb', start: 2), [
      (3, 5),
    ], reason: '(?:.*|.*)b');
  });

  group('a group that runs itself', () {
    test('on every way never ends', () {
      for (final pattern in [
        r'(?<a>x(?:\g<a>|\g<a>))',
        r'(?<a>(?(x?)\g<a>|y))',
        r'(?<a>z(?(x)\g<a>|\g<a>))',
        r'(?<a>z(?(x\g<a>)b|\g<a>))',
        r'(?<a>(?(\g<a>)x|y))',
      ]) {
        expect(() => readOniguruma(pattern), _refused('never ending'));
      }
    });

    test('on some ways only can end', () {
      for (final (pattern, text) in [
        (r'(?<a>x(?:\g<a>|y))', 'xxy'),
        (r'(?<a>x(?~|\g<a>))', 'x'),
        (r'(?<a>(?(x)\g<a>|y))', 'xy'),
        (r'(?<a>z(?(x\g<a>)b|c))', 'zxzcb'),
      ]) {
        expect(match(pattern, text), text, reason: pattern);
      }
    });

    test('is not found behind a condition that can be empty', () {
      expect(match(r'(?<a>z(?(y?)\g<a>|y))', 'zzy'), isNull);
    });

    test('is not looked for in groups that call each other', () {
      expect(
        match(r'(?<b>y(?:\g<b>|\g<c>))(?<c>y(?:\g<b>|\g<c>))', 'yy'),
        isNull,
      );
    });

    test('is looked for on so many ways', () {
      // The second group goes into 131070 others, and as often as it says into
      // the last one.
      String calls(int last) => [
        r'\g<2>',
        r'\g<3>\g<3>' + r'\g<19>' * last,
        for (var i = 4; i <= 18; i++) '\\g<$i>\\g<$i>',
        'x',
        'y',
      ].map((body) => '($body)').join('|');
      readOniguruma(calls(2));
      expect(() => readOniguruma(calls(3)), _refused('too many calls'));
    });
  });

  group('a look behind', () {
    test('goes back over so many characters', () {
      for (final body in ['a{65535}', 'a{65535,}', '(?i:(?:ab){20000})']) {
        readOniguruma('(?<=$body)');
      }
      for (final body in ['a{65536}', 'a{65536,}', '(?:ab?){1,40000}']) {
        expect(() => readOniguruma('(?<=$body)'), _refused('look-behind'));
      }
    });

    test('cannot have the end of the text, nor a limit for what follows', () {
      expect(match(r'(?<=a$)', 'a'), '');
      for (final pattern in [
        r'(?<=a\Z)',
        r'(?<=a\z)',
        '(?<=a(?~|x))b',
        r'(?<=\g<a>)x|(?<a>b(?~|y))',
        r'(?<=\g<a>)x|(?<a>b(?:c|(?~|y)))',
      ]) {
        expect(() => readOniguruma(pattern), _refused('look-behind'));
      }
    });

    test('is not looked at behind the first call', () {
      expect(match(r'(?<=\g<a>)x|(?<a>b\g<c>)|(?<c>d(?~|y))', 'bdx'), 'bd');
      expect(match(r'(?<=\g<a>)x|(?<a>b\g<c>)|(?<c>d)', 'x'), isNull);
    });
  });

  test('a group that runs itself on every way, if something runs it', () {
    expectMatches([
      (r'(?:(a\g<1>)){0}b', 'b', [(0, 1), null]),
    ]);
    for (final pattern in [r'(a\g<1>)', r'(?:(a\g<1>)){0,1}b']) {
      expect(
        () => readOniguruma(pattern),
        throwsFormatException,
        reason: pattern,
      );
    }
  });
}

Matcher _refused(String reason) => throwsA(
  isFormatException.having((e) => e.message, 'message', contains(reason)),
);
