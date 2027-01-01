import 'dart:math';

import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/model/expression_cost.dart';
import 'package:donaco/src/editor/common/model/search_budget.dart';
import 'package:donaco/src/editor/common/model/text_model.dart';
import 'package:donaco/src/editor/common/model/text_model_search.dart';
import 'package:test/test.dart';

import '../test_text_model.dart';

void main() {
  /// The steps in 60 characters, null if they have no bound.
  double? steps(String pattern) => ExpressionCost.of(pattern)?.stepsIn(60);

  // 60, 60 * 61 / 2, 60 * 61 * 62 / 6 and so on
  const one = 60.0;
  const two = 1830.0;
  const three = 37820.0;
  const four = 595665.0;

  test('what can double its steps with each character has no bound', () {
    for (final pattern in [
      '(a+)+b',
      r'(\w+\s?)*$',
      '(a|a)*b',
      '(a|ab)*',
      '(a|[ab])*b',
      '(|a)*b',
      '(a?)*b',
      '(a?){2,}b',
      '((a{1,2})b?)+',
      'x(?:y(a*)*z|w)',
      '(?=(a+)+b)',
      r'(a)(\1+)+b',
      '(a?){101}b',
      '((((a*){100}){100}){100}){100}b',
      '${'a*' * 101}b',
      '(a?){0,99999999999999999999}b',
      // Also where it does not count in the end.
      '((${'a*' * 101}){1}){0}',
      '(?:a|a)*b',
    ]) {
      expect(steps(pattern), isNull, reason: pattern);
    }
  });

  test('up to the hundredth power there is a bound', () {
    for (final pattern in ['${'a*' * 100}b', '(a?){100}b', '(a*b?){100}']) {
      expect(steps(pattern), isNotNull, reason: pattern.substring(0, 9));
    }
  });

  test('the steps are those of the worst text', () {
    for (final (pattern, expected) in [
      ...[('', one), ('foo', one), (r'^\bfoo\B$', one), ('[^a+*(]b', one)],
      // Nothing comes behind for which these would have to go back.
      ...[('fo+', one), ('fo*?', one), ('a.*|b.*', one), ('a.*|ab.*', 2 * one)],
      ...[('fo{2,}', two), ('(fo+)', two), ('(?:fo+)x|b', 2 * two)],
      ...[('.*x', two), ('.*?x', two), ('foo.*bar.*baz', three)],
      (r'\w+\s*=\s*\w+\(', 60.0 * 61 * 62 * 63 * 64 / 120),
      // One way only, although something repeats.
      ...[('(ab)*c', two), ('(foo|bar)+x', two), ('([0-9a-f]{2})+x', 3 * two)],
      ...[('(?:(?!foo).)*x', two), ('(?:(?!a.*b).)*x', three)],
      ...[('(k|K)*', null), ('(foo|)*', null), (r'(\*|\+)*x', two)],
      // Each of these has several ways.
      ...[('a?b', 2 * one), ('(a|b|c)', one), ('(a|ab|c)', 3 * one)],
      ...[('a{3}', 4 * one), ('a{0,3}b', 4 * one), ('(a?){3}', 27 * one)],
      ('a{0}(b|b){0}', one),
      ('(a+){2}b', 2 * 2 * three),
      // What it does not understand as a part of its own.
      ...[(r'\u{61}*x', two), (r'\u0061*x', two), (r'\x61*x', two)],
      ...[(r'\p{L}*x', two), (r'\cJ*x', two), (r'\0*x', two)],
      (r'[\]]*x[b]', two),
      ('(a+|b)c', 2 * two),
      ...[(r'[\]*]*x', two), (r'(?<a>b)*x', two), ('(?i-s:b)*x', two)],
      // It compares as much as the group has matched.
      ...[(r'(a)\1', two), (r'(?<n>a)\k<n>b', two), (r'(a)\1*b', three)],
      ...[(r'(?<n>a)\k<n>*b', three), (r'(?<n>a)\k<n>{0}b', one)],
      ...[(r'(a)\12b', two), ('(?<=a.*)b', two), ('(?<!a)b', one)],
    ]) {
      expect(steps(pattern), expected, reason: pattern);
    }
    expect(steps('.*.*.*x'), four);
    expect(steps('fo{1,99999999999999999999}x'), greaterThan(1e20));
    expect(steps('fo{9223372036854775807}x'), greaterThan(1e18));
    // Of 32 characters, all of which can be looked at from each place
    expect(steps('a' * 32), 2 * one);
  });

  test('knows how often a character is there', () {
    double inText(String pattern, String text, {bool matchCase = true}) =>
        ExpressionCost.of(pattern)!.stepsInText(text, matchCase: matchCase);
    final text = 'foo bar ${'-' * 92}';
    expect(inText('zoo.*bar.*baz', text), 0);
    // From the one f to the end, and from the one b once more.
    expect(inText('f.*b.*x', text), 200);
    expect(inText('F.*B.*x', text), 0);
    expect(inText('F.*B.*x', text, matchCase: false), 200);
    expect(inText('f.*[b].*x', text), 100 + 100 * 100);
    expect(inText('.*x', text), 10000);
    expect(inText('^.*x', text), 100);
    expect(inText('f?.*x|a', text), ExpressionCost.of('f?.*x|a')!.stepsIn(100));
    expect(inText(r'\d.*x', text), 10000);
    // Only ASCII counts.
    expect(inText('\x7f.*x', text), 0);
    expect(inText('\x80.*x', text), 10000);
    // Behind the f all that one of these parts can take
    expect(inText('fa?', text), 2);
    expect(inText('f(a+b)x', text), 100);
    expect(inText('fo{2,}', text), 200);
    expect(inText('f([ab]{2})+x', text), 300);
    // The sign for Kelvin is a k, too.
    expect(inText('k.*x', '\u212a--', matchCase: false), 3);
  });

  group('A search in time', () {
    const params = SearchParams.new;
    List<String>? find(
      TextModel model,
      String pattern, {
      List<Range>? ranges,
      Duration timeLimit = const Duration(minutes: 1),
    }) => TextModelSearch(model)
        .findMatchesInTime(
          params(
            pattern,
            isRegex: true,
            matchCase: false,
            wordSeparators: null,
          ),
          ranges ?? [model.fullModelRange],
          captureMatches: false,
          limitResultCount: 100,
          timeLimit: timeLimit,
        )
        ?.map((match) => '${match.range}')
        .toList();

    TextModel create(String text) {
      final model = createTextModel(text);
      addTearDown(model.dispose);
      return model;
    }

    test('finds the same as another', () {
      final random = Random(20261231);
      const pieces = ['a', 'b', 'foo', '.', r'\w', ' ', r'\s', '[^a]', '(a|b)'];
      const repeats = ['', '', '*', '+?', '?', '{1,2}'];
      const texts = ['a', 'b', 'foo', ' ', 'x'];
      T one<T>(List<T> list) => list[random.nextInt(list.length)];
      var known = 0;
      for (var round = 0; round < 40; round++) {
        final model = create(
          [
            for (var i = one([3, 700]); i > 0; i--)
              [
                // Some are too long for one part.
                for (var j = random.nextInt(one([5, 5, 5, 5, 300])); j > 0; j--)
                  one(texts),
              ].join(),
          ].join('\n'),
        );
        for (var i = 0; i < 10; i++) {
          final pattern = [
            for (var j = 1 + random.nextInt(4); j > 0; j--)
              one(pieces) + one(repeats),
          ].join();
          final last = model.lineCount ~/ 2;
          final ranges = one([
            [model.fullModelRange],
            [Range(1, 1, last, 1), Range(last, 1, last, 1)],
          ]);
          final found = find(model, pattern, ranges: ranges);
          if (found == null) continue;
          known++;
          expect(found, [
            for (final range in ranges)
              for (final match in TextModelSearch(model).findMatches(
                SearchParams(
                  pattern,
                  isRegex: true,
                  matchCase: false,
                  wordSeparators: null,
                ),
                range,
                captureMatches: false,
                limitResultCount: 100,
              ))
                '${match.range}',
          ], reason: pattern);
        }
      }
      expect(known, greaterThan(200));
    });

    test('is refused if a line or the text is too long for it', () {
      final short = create('${'a' * 100}\n' * 3);
      expect(find(short, 'b.*b.*b'), isEmpty);
      expect(find(short, '(a+)+b'), isNull);
      expect(find(short, '('), isEmpty);
      final long = create('${'a' * 9000}\nb');
      final veryLong = create('b${'a' * 100000}');
      expect(find(veryLong, 'b.*x'), isNull);
      expect(find(veryLong, 'x'), isEmpty);
      expect(find(veryLong, '${'a' * 400}x'), isNull);
      expect(find(long, '.*x'), isNull);
      expect(find(long, 'b.*x'), isEmpty);
      expect(find(long, '^.*x'), isEmpty);
      expect(find(long, 'b'), ['[2,1 -> 2,2]']);
      // What goes over lines is one text for it.
      expect(find(short, r'.*x\n'), isEmpty);
      expect(find(long, r'.*x\n'), isNull);
      expect(find(long, r'a\nb'), ['[1,9000 -> 2,2]']);
    });

    test('from a place on counts more of a text that goes over lines', () {
      final model = create('a' * 9000);
      for (final (pattern, isOver) in [('z.*x', false), (r'z.*x\n', true)]) {
        final budget = SearchBudget.of(
          pattern,
          matchCase: true,
          limit: const Duration(minutes: 1),
        )!;
        final found = TextModelSearch(model).findMatchesFrom(
          params(pattern, isRegex: true, matchCase: true, wordSeparators: null),
          model.fullModelRange,
          const Position(1, 1),
          captureMatches: false,
          budget: budget,
        );
        expect(found, isEmpty);
        expect(budget.isOver, isOver, reason: pattern);
      }
    });

    test('from a place on finds all while there is time', () {
      final model = create('ab\nab\nab');
      for (final (pattern, count) in [('a.', 2), (r'b\na', 1)]) {
        final found = TextModelSearch(model).findMatchesFrom(
          params(pattern, isRegex: true, matchCase: true, wordSeparators: null),
          model.fullModelRange,
          const Position(2, 1),
          captureMatches: false,
          budget: SearchBudget.of(
            pattern,
            matchCase: true,
            limit: const Duration(minutes: 1),
          ),
        );
        expect(found, hasLength(count), reason: pattern);
      }
    });

    test('ends when the time is over', () {
      // The clock of a browser can still stand.
      const time = Duration(microseconds: -1);
      final model = create('ab\n' * 5000);
      // In many lines at once, in each line, and over lines
      for (final pattern in ['a.*c', '(?=a)b', r'b\na.*c']) {
        expect(find(model, pattern, timeLimit: time), isNull, reason: pattern);
      }
    });
  });
}
