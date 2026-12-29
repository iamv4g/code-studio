import 'package:dextmate/src/regex/expression.dart';
import 'package:dextmate/src/regex/scanner.dart';
import 'package:dextmate/src/utils.dart';
import 'package:test/test.dart';

String? _nameOf(String? name, String pattern, String text) {
  final line = ScannedLine()..start(text);
  final match = Scanner([Expression(pattern)]).find(line, 0)!;
  return RuleName(name).of(text, match);
}

void main() {
  group('RuleName', () {
    test('stays as it is without a group in it', () {
      expect(_nameOf(null, 'a', 'a'), isNull);
      expect(_nameOf(r'a.$x ${1} b', '(a)', 'a'), r'a.$x ${1} b');
    });

    test('has parts of the match', () {
      expect(_nameOf(r'x.$1.$2', '(a+)(b)', 'aab'), 'x.aa.b');
      expect(_nameOf(r'$0', 'a.', 'xab'), 'ab');
      expect(_nameOf(r'${1:/upcase}.${1:/downcase}', '(.+)', 'aB'), 'AB.ab');
      expect(_nameOf(r'${1:/other}', '(a)', 'a'), r'${1:/other}');
    });

    test('a group without a match is empty, and one that is none stays', () {
      expect(_nameOf(r'x.$1', '(a)?b', 'b'), 'x.');
      expect(_nameOf(r'x.$2', '(a)', 'a'), r'x.$2');
      expect(
        _nameOf(r'$99999999999999999999999', '(a)', 'a'),
        r'$99999999999999999999999',
      );
    });

    test('dots at the start are left out', () {
      expect(_nameOf(r'x.$1', '(.*)', '..a.b.'), 'x.a.b.');
      expect(_nameOf(r'$1', '(.*)', '...'), '');
    });
  });

  test('escapeRegExpCharacters', () {
    const signs = r'\|([{}]).?*+^$';
    expect(
      escapeRegExpCharacters(signs),
      signs.split('').map((sign) => '\\$sign').join(),
    );
    expect(escapeRegExpCharacters('a-b /#\n'), 'a-b /#\n');
  });

  test(
    'knows letters written from right to left, beside those that are not',
    () {
      for (final text in [
        ...['\u05be', 'a\u05be', '\u08c9', '\u200f', '\ufb1d', '\ufefc'],
        ...['\u{10800}', '\u{10c00}', '\u{1e800}', 'a\u{1ee00}b'],
      ]) {
        expect(containsRtl(text), true, reason: text);
      }
      for (final text in [
        ...[
          '',
          'a',
          '\u05bd',
          '\u05bf',
          '\u08ca',
          '\u200e',
          '\ufb1c',
          '\ufefd',
        ],
        ...['Tiếng Việt', '漢字', '\ud802', '\ud83b', '\udc00', '\uffff'],
      ]) {
        expect(containsRtl(text), false, reason: text);
      }
    },
  );

  test('a scope is of a kind when its parts begin with those of the kind', () {
    expect(isKindOf('string.quoted', 'string'), isTrue);
    expect(isKindOf('string', 'string'), isTrue);
    expect(isKindOf('strings', 'string'), isFalse);
    expect(isKindOf('string', 'string.quoted'), isFalse);
  });
}
