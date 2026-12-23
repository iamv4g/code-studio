import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/model/text_model_search.dart';
import 'package:test/test.dart';

void main() {
  final wordSeparators = WordCharacterClassifier(
    kUsualWordSeparators,
    const [],
  );

  group('Searcher', () {
    List<(int, int)> matches(
      RegExp regExp,
      String text, {
      int start = 0,
      bool wholeWords = false,
    }) => [
      // More would be a loop without an end.
      for (final match in Searcher(
        wholeWords ? wordSeparators : null,
        regExp,
      ).matchesIn(text, start).take(20))
        (match.start, match.end),
    ];

    test('finds one match after the other', () {
      expect(matches(RegExp('a+'), 'a aa baaa'), [(0, 1), (2, 4), (6, 9)]);
      expect(matches(RegExp('a+'), 'a aa baaa', start: 3), [(3, 4), (6, 9)]);
      expect(matches(RegExp('c'), 'a aa baaa'), isEmpty);
      expect(matches(RegExp('a'), 'a', start: 2), isEmpty);
    });

    test('goes on after an empty match', () {
      expect(matches(RegExp(r'\d*'), 'a1b'), [(0, 0), (1, 2), (2, 2), (3, 3)]);
    });

    test('steps over surrogate pairs after an empty match', () {
      expect(matches(RegExp('', unicode: true), 'a😀b'), [
        (0, 0),
        (1, 1),
        (3, 3),
        (4, 4),
      ]);
      expect(matches(RegExp(''), 'a😀b'), [(0, 0), (1, 1), (3, 3), (4, 4)]);
    });

    test('steps over exactly the characters beyond U+FFFF', () {
      final empty = RegExp('', unicode: true);
      expect(matches(empty, '\uffffa'), [(0, 0), (1, 1), (2, 2)]);
      expect(matches(empty, '\u{10000}a'), [(0, 0), (2, 2), (3, 3)]);
    });

    test('finds an empty match in an empty text without a reset', () {
      expect(Searcher(null, RegExp('')).next('')?.start, 0);
    });

    test('ends after a match at the end of the text', () {
      expect(matches(RegExp(r'a*$'), 'baa'), [(1, 3)]);
      expect(matches(RegExp(r'$'), 'ab'), [(2, 2)]);
      expect(matches(RegExp(''), ''), [(0, 0)]);
    });

    test('finds only whole words with word separators', () {
      const text = 'foo food (foo) afoo foo';
      expect(matches(RegExp('foo'), text, wholeWords: true), [
        (0, 3),
        (10, 13),
        (20, 23),
      ]);
      expect(matches(RegExp('foo'), text), hasLength(5));
    });

    test('starts again after the last match, or after a reset', () {
      final searcher = Searcher(null, RegExp('a'));
      expect(searcher.next('aba')?.start, 0);
      expect(searcher.next('aba')?.start, 2);
      expect(searcher.next('aba'), isNull);
      searcher.reset(1);
      expect(searcher.next('aba')?.start, 2);
      searcher.reset(0);
      expect(searcher.next('abab')?.start, 0);
      expect(searcher.next('abab')?.start, 2);
      expect(searcher.next('abab'), isNull);
      expect(searcher.next('abab')?.start, 0);
    });

    test('knows whether the pattern looks behind', () {
      bool looksBehind(String pattern) =>
          Searcher(null, RegExp(pattern)).looksBehind;
      expect(looksBehind('(?<=a)b'), isTrue);
      expect(looksBehind('(?<!a)b'), isTrue);
      expect(looksBehind('(?<name>a)(?=b)(?!c)'), isFalse);
    });
  });

  group('isValidMatch', () {
    bool isValid(String text, int start, int length) =>
        isValidMatch(wordSeparators, text, start, length);

    test('needs a border on both sides', () {
      expect(isValid('foo', 0, 3), isTrue);
      expect(isValid('foo', 0, 2), isFalse);
      expect(isValid('foo', 1, 2), isFalse);
      expect(isValid(' foo.', 1, 3), isTrue);
    });

    test('takes a line ending as a border', () {
      for (final eol in ['\n', '\r']) {
        expect(isValid('a${eol}foo${eol}b', 2, 3), isTrue);
      }
    });

    test('takes a separator inside of the match as a border', () {
      expect(isValid('a.foo.b', 1, 5), isTrue);
      expect(isValid('a.foob', 1, 4), isFalse);
      expect(isValid('afoo.b', 1, 4), isFalse);
    });

    test('takes an empty match only next to a separator or an end', () {
      expect(isValid('ab', 1, 0), isFalse);
      expect(isValid('a.', 1, 0), isFalse);
      expect(isValid('..', 1, 0), isTrue);
      expect(isValid('', 0, 0), isTrue);
    });
  });

  group('createFindMatch', () {
    final match = RegExp('(a)|(b)').firstMatch('b')!;
    const range = Range(1, 1, 1, 2);

    test('has the groups if they are asked for', () {
      final result = createFindMatch(range, match, captureMatches: true);
      expect(result.range, range);
      expect(result.matches, ['b', null, 'b']);
      expect(
        createFindMatch(range, match, captureMatches: false).matches,
        isNull,
      );
    });
  });
}
