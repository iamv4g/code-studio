import 'dart:math';

import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/model/line_expression_search.dart';
import 'package:donaco/src/editor/common/model/search_budget.dart';
import 'package:donaco/src/editor/common/model/text_model_search.dart';
import 'package:test/test.dart';

import '../test_text_model.dart';

void main() {
  test('an expression cannot leave the line any more', () {
    for (final (pattern, expected) in const [
      (r'comp\w+\(', r'comp\w+\('),
      (r'^\s*a$', r'^(?:(?![\n\r])\s)*a$'),
      (r'\D', r'(?:(?![\n\r])\D)'),
      ('[a-z_]+[^;]?', r'[a-z_]+(?:(?![\n\r])[^;])?'),
      (r'[\s\]x]', r'(?:(?![\n\r])[\s\]x])'),
      ('[\t-z]', '(?:(?![\\n\\r])[\t-z])'),
      (r'\p{L}\P{Lu}', r'(?:(?![\n\r])\p{L})(?:(?![\n\r])\P{Lu})'),
      (r'(?:a|b)(?<n>.)\k<n>\1', r'(?:a|b)(?<n>.)\k<n>\1'),
      (r'a\.b\t[]', r'a\.b\t[]'),
      // These see what is around, or what they mean is not plain.
      ('(?=a)', null),
      ('(?!a)', null),
      ('(?<=a)', null),
      ('(?<!a)', null),
      ('(?i:a)', null),
      (r'\x0a', null),
      (r'\u000a', null),
      (r'\cJ', null),
      (r'\0', null),
      (r'\W', null),
      (r'[^a]{2}$', null),
      (r'[a-z]$', r'[a-z]$'),
      ('b\r', null),
      ('b\n', null),
    ]) {
      expect(withoutLineBreaks(pattern), expected, reason: pattern);
      if (expected != null) RegExp(expected, multiLine: true, unicode: true);
    }
  });

  test('overlooks the same before the end of a line as upstream', () {
    final lines = List.filled(600, 'b😀');
    for (final eol in ['\n', '\r\n']) {
      final model = createTextModel(lines.join(eol));
      addTearDown(model.dispose);
      for (final pattern in [r'[^a]{2}$', r'\D{2}$']) {
        // Newer engines find the first one, too.
        final isThere = RegExp(pattern, unicode: true).hasMatch(lines.first);
        expect(
          model.findMatches(
            pattern,
            isRegex: true,
            matchCase: true,
            wordSeparators: null,
            captureMatches: false,
          ),
          hasLength(isThere ? 600 : 0),
          reason: pattern,
        );
      }
    }
  });

  test('goes through a long text in several parts', () {
    final long = '${'x' * 70000}ab';
    for (final (text, lines) in [
      ('ab\n$long\nab', [1, 2, 3]),
      ('ab\n$long', [1, 2]),
      ('ab\n' * 50000, [for (var line = 1; line <= 50000; line++) line]),
    ]) {
      final model = createTextModel(text);
      addTearDown(model.dispose);
      final found = model.findMatches(
        'a.',
        isRegex: true,
        matchCase: true,
        wordSeparators: null,
        captureMatches: false,
        limitResultCount: 100000,
      );
      expect([for (final match in found) match.range.startLineNumber], lines);
      // It has found them itself, and did not leave the lines to the slow way.
      final atOnce = LineExpressionSearch.of(
        model,
        RegExp('a.', unicode: true),
        lineCount: model.lineCount,
      )!.find(model.fullModelRange, null, captureMatches: false, limit: 100000);
      expect(atOnce, hasLength(lines.length));
      expect(
        {
          for (final match in found)
            if (match.range.startLineNumber != 2) match.range.startColumn,
        },
        {1},
      );
    }
  });

  test('a scope behind two halves of characters begins where it is said', () {
    // validateRange takes the place behind any first half for the middle of a character.
    // It moves the start by one half for the search, and would do so again for the text.
    final model = createTextModel('a\ud83d\ud83d\nb');
    addTearDown(model.dispose);
    const scope = Range(1, 4, 2, 2);
    final moved = model.validateRange(scope);
    expect(moved, const Range(1, 3, 2, 2));
    expect(model.validateRange(moved), const Range(1, 2, 2, 2));
    final found = model.findMatches(
      '.',
      searchScope: [scope],
      isRegex: true,
      matchCase: true,
      wordSeparators: null,
      captureMatches: false,
    );
    expect(
      [for (final FindMatch(:range) in found) range],
      const [Range(1, 3, 1, 4), Range(2, 1, 2, 2)],
    );
  });

  test('a search from a place on finds the same in each part of a line', () {
    final model = createTextModel('a\ud83d\ud83d😀b\n\ud83d\ud83d😀');
    addTearDown(model.dispose);
    const params = SearchParams(
      '.',
      isRegex: true,
      matchCase: true,
      wordSeparators: null,
    );
    final search = TextModelSearch(model);
    for (var start = 1; start <= model.getLineMaxColumn(1); start++) {
      for (var end = 1; end <= model.getLineMaxColumn(2); end++) {
        final scope = Range(1, start, 2, end);
        List<String> said(Iterable<FindMatch> found) => [
          for (final FindMatch(:range, :matches) in found) '$range $matches',
        ];
        expect(
          said(
            search.findMatchesFrom(
              params,
              scope,
              scope.startPosition,
              captureMatches: true,
            ),
          ),
          said(
            search.findMatches(
              params,
              scope,
              captureMatches: true,
              limitResultCount: 100,
            ),
          ),
          reason: '$scope',
        );
      }
    }
  });

  test('leaves what cannot match a line break as it is', () {
    expect(withoutLineBreaks('[ a]b'), '[ a]b');
    // These are no expressions.
    expect(withoutLineBreaks(r'\pL'), isNull);
    expect(withoutLineBreaks('[a'), isNull);
  });

  test('ends with its budget', () {
    final model = createTextModel('ab\n' * 10);
    addTearDown(model.dispose);
    for (final (limit, count) in [
      (const Duration(minutes: 1), 10),
      (const Duration(microseconds: -1), null),
    ]) {
      final found =
          LineExpressionSearch.of(
            model,
            RegExp('a.', unicode: true),
            lineCount: model.lineCount,
          )!.find(
            model.fullModelRange,
            null,
            captureMatches: false,
            limit: 100,
            budget: SearchBudget.of('a.', matchCase: true, limit: limit),
          );
      expect(found?.length, count);
    }
  });

  group('A search in many lines', () {
    const pieces = [
      ...['a', 'b', 'c', 'A', ' ', '_', '1', 'é', '😀', '.', '^', r'$', '|'],
      ...[r'\s', r'\S', r'\D', r'\d', r'\w', r'\b', r'\B', '[^a]', '[ab]'],
      ...[r'[^\s]', r'[\s1]', '(a)', '(b|c)', r'\1', '(?:a b)', r'\p{L}'],
      ...[r'\P{L}', '(?=b)', '(?!b)', '(?<=a)', '(?<!a)', r'\t', '[^]', '[]'],
    ];
    const repeats = ['', '', '', '*', '+', '?', '*?', '+?', '{2}', '{0,2}'];
    const texts = [
      'a',
      'b',
      'c',
      'A',
      ' ',
      '_',
      '1',
      'é',
      '😀',
      '\t',
      '\u2028',
    ];

    test('finds the same as one in each line', () {
      final random = Random(20261231);
      T one<T>(List<T> list) => list[random.nextInt(list.length)];
      var used = 0;
      for (var round = 0; round < 60; round++) {
        const lineCount = LineExpressionSearch.minLineCount + 40;
        final eol = one(['\n', '\r\n']);
        final longest = one([3, 8, 200]);
        // With these the edges of a line are in the middle of it for the flag m.
        final letters = [...texts, if (round.isEven) '\u2028'];
        final model = createTextModel(
          [
            for (var i = 0; i < lineCount; i++)
              [
                for (var j = random.nextInt(longest + 1); j > 0; j--)
                  one(letters),
              ].join(),
          ].join(eol),
        );
        for (var i = 0; i < 12; i++) {
          final pattern = [
            for (var j = 1 + random.nextInt(4); j > 0; j--)
              '${one(pieces)}${one(repeats)}',
          ].join();
          final matchCase = random.nextBool();
          final separators = one([null, null, ' _']);
          final captureMatches = random.nextBool();
          final limit = one([1 << 30, 1 << 30, 1 + random.nextInt(300)]);
          final RegExp regex;
          try {
            regex = RegExp(pattern, caseSensitive: matchCase, unicode: true);
          } on FormatException {
            continue;
          }
          // It can begin and end in the middle of a character.
          final range = Range(
            1,
            1 + random.nextInt(model.getLineMaxColumn(1)),
            lineCount,
            1 + random.nextInt(model.getLineMaxColumn(lineCount)),
          );
          final wordSeparators = separators == null
              ? null
              : WordCharacterClassifier.forSeparators(separators, const []);
          final search = LineExpressionSearch.of(
            model,
            regex,
            lineCount: lineCount,
          );
          if (search?.find(
                range,
                wordSeparators,
                captureMatches: false,
                limit: limit,
              ) !=
              null) {
            used++;
          }

          final searcher = Searcher(wordSeparators, regex);
          final expected = [
            for (var line = 1; line <= lineCount; line++)
              if ((
                    start: line == 1 ? range.startColumn : 1,
                    end: line == lineCount
                        ? range.endColumn
                        : model.getLineMaxColumn(line),
                  )
                  case (:final start, :final end))
                for (final match in searcher.matchesIn(
                  model.getLineContent(line).substring(start - 1, end - 1),
                ))
                  (
                    Range(line, start + match.start, line, start + match.end),
                    captureMatches
                        ? [for (var i = 0; i <= match.groupCount; i++) match[i]]
                        : null,
                  ),
          ].take(limit);
          expect(
            [
              for (final FindMatch(:range, :matches)
                  in TextModelSearch(model).findMatches(
                    SearchParams(
                      pattern,
                      isRegex: true,
                      matchCase: matchCase,
                      wordSeparators: separators,
                    ),
                    range,
                    captureMatches: captureMatches,
                    limitResultCount: limit,
                  ))
                '$range $matches',
            ],
            [for (final (range, matches) in expected) '$range $matches'],
            reason: '$pattern, case $matchCase, words "$separators"',
          );
        }
        model.dispose();
      }
      expect(used, greaterThan(100));
    });
  });
}
