// Upstream: src/vs/editor/test/common/model/textModelSearch.test.ts
import 'dart:math';

import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/model/text_model.dart';
import 'package:donaco/src/editor/common/model/text_model_search.dart';
import 'package:test/test.dart';

import '../../../../base/test/common/utils.dart';
import '../test_text_model.dart';

// --------- Find
void main() {
  final wordSeparators = WordCharacterClassifier(
    kUsualWordSeparators,
    const [],
  );

  Object? describe(FindMatch? match) => match == null
      ? null
      : (match.range, match.matches?.join('|'), match.matches?.length);

  group('TextModelSearch', () {
    ensureNoDisposablesAreLeakedInTestSuite();

    void assertFindMatch(
      FindMatch? actual,
      Range expectedRange, [
      List<String>? expectedMatches,
    ]) => expect(
      describe(actual),
      describe(FindMatch(expectedRange, expectedMatches)),
    );

    void expectMatches(List<FindMatch> actual, List<FindMatch> expected) =>
        expect(actual.map(describe), expected.map(describe));

    void assertFindMatchesIn(
      ITextModel model,
      SearchParams searchParams,
      List<FindMatch> expectedMatches,
    ) {
      final search = TextModelSearch(model);
      expectMatches(
        search.findMatches(
          searchParams,
          model.fullModelRange,
          captureMatches: false,
          limitResultCount: 1000,
        ),
        expectedMatches,
      );

      // test `findNextMatch`
      var startPos = const Position(1, 1);
      var match = search.findNextMatch(
        searchParams,
        startPos,
        captureMatches: false,
      );
      expect(
        describe(match),
        describe(expectedMatches.first),
        reason: 'findNextMatch $startPos',
      );
      for (final expectedMatch in expectedMatches) {
        startPos = expectedMatch.range.startPosition;
        match = search.findNextMatch(
          searchParams,
          startPos,
          captureMatches: false,
        );
        expect(
          describe(match),
          describe(expectedMatch),
          reason: 'findNextMatch $startPos',
        );
      }

      // test `findPrevMatch`
      startPos = model.fullModelRange.endPosition;
      match = search.findPreviousMatch(
        searchParams,
        startPos,
        captureMatches: false,
      );
      expect(
        describe(match),
        describe(expectedMatches.last),
        reason: 'findPrevMatch $startPos',
      );
      for (final expectedMatch in expectedMatches) {
        startPos = expectedMatch.range.endPosition;
        match = search.findPreviousMatch(
          searchParams,
          startPos,
          captureMatches: false,
        );
        expect(
          describe(match),
          describe(expectedMatch),
          reason: 'findPrevMatch $startPos',
        );
      }
    }

    void assertFindMatches(
      String text,
      String searchString,
      bool isRegex,
      bool matchCase,
      String? wordSeparators,
      List<(int, int, int, int)> expected,
    ) {
      final expectedMatches = [
        for (final (a, b, c, d) in expected) FindMatch(Range(a, b, c, d), null),
      ];
      final searchParams = SearchParams(
        searchString,
        isRegex: isRegex,
        matchCase: matchCase,
        wordSeparators: wordSeparators,
      );

      assertFindMatchesIn(_model(text), searchParams, expectedMatches);
      assertFindMatchesIn(
        _model(text)..setEol(.crlf),
        searchParams,
        expectedMatches,
      );
    }

    const regularText = [
      'This is some foo - bar text which contains foo and bar - as in Barcelona.',
      'Now it begins a word fooBar and now it is caps Foo-isn\'t this great?',
      'And here\'s a dull line with nothing interesting in it',
      'It is also interesting if it\'s part of a word like amazingFooBar',
      'Again nothing interesting here',
    ];

    void assertParseSearchResult(
      String searchString,
      bool isRegex,
      bool matchCase,
      String? wordSeparators,
      SearchData? expected,
    ) {
      final actual = SearchParams(
        searchString,
        isRegex: isRegex,
        matchCase: matchCase,
        wordSeparators: wordSeparators,
      ).parseSearchRequest();

      if (expected == null) {
        expect(actual, isNull);
      } else {
        expect(actual!.regex.pattern, expected.regex.pattern);
        expect(actual.regex.isCaseSensitive, expected.regex.isCaseSensitive);
        expect(actual.regex.isMultiLine, expected.regex.isMultiLine);
        expect(actual.regex.isUnicode, expected.regex.isUnicode);
        expect(actual.simpleSearch, expected.simpleSearch);
        expect(
          actual.wordSeparators,
          wordSeparators == null ? isNull : isNotNull,
        );
      }
    }

    test('Simple find', () {
      assertFindMatches(regularText.join('\n'), 'foo', false, false, null, [
        (1, 14, 1, 17),
        (1, 44, 1, 47),
        (2, 22, 2, 25),
        (2, 48, 2, 51),
        (4, 59, 4, 62),
      ]);
    });

    test('Case sensitive find', () {
      assertFindMatches(regularText.join('\n'), 'foo', false, true, null, [
        (1, 14, 1, 17),
        (1, 44, 1, 47),
        (2, 22, 2, 25),
      ]);
    });

    test('Whole words find', () {
      assertFindMatches(
        regularText.join('\n'),
        'foo',
        false,
        false,
        kUsualWordSeparators,
        [(1, 14, 1, 17), (1, 44, 1, 47), (2, 48, 2, 51)],
      );
    });

    test('/^/ find', () {
      assertFindMatches(regularText.join('\n'), '^', true, false, null, [
        (1, 1, 1, 1),
        (2, 1, 2, 1),
        (3, 1, 3, 1),
        (4, 1, 4, 1),
        (5, 1, 5, 1),
      ]);
    });

    test('/\$/ find', () {
      assertFindMatches(regularText.join('\n'), '\$', true, false, null, [
        (1, 74, 1, 74),
        (2, 69, 2, 69),
        (3, 54, 3, 54),
        (4, 65, 4, 65),
        (5, 31, 5, 31),
      ]);
    });

    test('/.*/ find', () {
      assertFindMatches(regularText.join('\n'), '.*', true, false, null, [
        (1, 1, 1, 74),
        (2, 1, 2, 69),
        (3, 1, 3, 54),
        (4, 1, 4, 65),
        (5, 1, 5, 31),
      ]);
    });

    test('/^\$/ find', () {
      assertFindMatches(
        [
          'This is some foo - bar text which contains foo and bar - as in Barcelona.',
          '',
          'And here\'s a dull line with nothing interesting in it',
          '',
          'Again nothing interesting here',
        ].join('\n'),
        '^\$',
        true,
        false,
        null,
        [(2, 1, 2, 1), (4, 1, 4, 1)],
      );
    });

    test('multiline find 1', () {
      assertFindMatches(
        [
          'Just some text text',
          'Just some text text',
          'some text again',
          'again some text',
        ].join('\n'),
        'text\\n',
        true,
        false,
        null,
        [(1, 16, 2, 1), (2, 16, 3, 1)],
      );
    });

    test('multiline find 2', () {
      assertFindMatches(
        [
          'Just some text text',
          'Just some text text',
          'some text again',
          'again some text',
        ].join('\n'),
        'text\\nJust',
        true,
        false,
        null,
        [(1, 16, 2, 5)],
      );
    });

    test('multiline find 3', () {
      assertFindMatches(
        [
          'Just some text text',
          'Just some text text',
          'some text again',
          'again some text',
        ].join('\n'),
        '\\nagain',
        true,
        false,
        null,
        [(3, 16, 4, 6)],
      );
    });

    test('multiline find 4', () {
      assertFindMatches(
        [
          'Just some text text',
          'Just some text text',
          'some text again',
          'again some text',
        ].join('\n'),
        '.*\\nJust.*\\n',
        true,
        false,
        null,
        [(1, 1, 3, 1)],
      );
    });

    test('multiline find with line beginning regex', () {
      assertFindMatches(
        ['if', 'else', '', 'if', 'else'].join('\n'),
        '^if\\nelse',
        true,
        false,
        null,
        [(1, 1, 2, 5), (4, 1, 5, 5)],
      );
    });

    test('matching empty lines using boundary expression', () {
      assertFindMatches(
        ['if', '', 'else', '  ', 'if', ' ', 'else'].join('\n'),
        '^\\s*\$\\n',
        true,
        false,
        null,
        [(2, 1, 3, 1), (4, 1, 5, 1), (6, 1, 7, 1)],
      );
    });

    test('matching lines starting with A and ending with B', () {
      assertFindMatches(
        ['a if b', 'a', 'ab', 'eb'].join('\n'),
        '^a.*b\$',
        true,
        false,
        null,
        [(1, 1, 1, 7), (3, 1, 3, 3)],
      );
    });

    test('multiline find with line ending regex', () {
      assertFindMatches(
        ['if', 'else', '', 'if', 'elseif', 'else'].join('\n'),
        'if\\nelse\$',
        true,
        false,
        null,
        [(1, 1, 2, 5), (5, 5, 6, 5)],
      );
    });

    test('issue #4836 - ^.*\$', () {
      assertFindMatches(
        [
          'Just some text text',
          '',
          'some text again',
          '',
          'again some text',
        ].join('\n'),
        '^.*\$',
        true,
        false,
        null,
        [
          (1, 1, 1, 20),
          (2, 1, 2, 1),
          (3, 1, 3, 16),
          (4, 1, 4, 1),
          (5, 1, 5, 16),
        ],
      );
    });

    test('multiline find for non-regex string', () {
      assertFindMatches(
        [
          'Just some text text',
          'some text text',
          'some text again',
          'again some text',
          'but not some',
        ].join('\n'),
        'text\nsome',
        false,
        false,
        null,
        [(1, 16, 2, 5), (2, 11, 3, 5)],
      );
    });

    test(
      'issue #3623: Match whole word does not work for not latin characters',
      () {
        assertFindMatches(
          ['я', 'компилятор', 'обфускация', ':я-я'].join('\n'),
          'я',
          false,
          false,
          kUsualWordSeparators,
          [(1, 1, 1, 2), (4, 2, 4, 3), (4, 4, 4, 5)],
        );
      },
    );

    test('issue #27459: Match whole words regression', () {
      assertFindMatches(
        [
          'this._register(this._textAreaInput.onKeyDown((e: IKeyboardEvent) => {',
          '	this._viewController.emitKeyDown(e);',
          '}));',
        ].join('\n'),
        '((e: ',
        false,
        false,
        kUsualWordSeparators,
        [(1, 45, 1, 50)],
      );
    });

    test('issue #27594: Search results disappear', () {
      assertFindMatches(
        ['this.server.listen(0);'].join('\n'),
        'listen(',
        false,
        false,
        kUsualWordSeparators,
        [(1, 13, 1, 20)],
      );
    });

    test('findNextMatch without regex', () {
      final model = _model('line line one\nline two\nthree');

      final searchParams = const SearchParams(
        'line',
        isRegex: false,
        matchCase: false,
        wordSeparators: null,
      );

      var actual = TextModelSearch(model).findNextMatch(
        searchParams,
        const Position(1, 1),
        captureMatches: false,
      );
      assertFindMatch(actual, const Range(1, 1, 1, 5));

      actual = TextModelSearch(model).findNextMatch(
        searchParams,
        actual!.range.endPosition,
        captureMatches: false,
      );
      assertFindMatch(actual, const Range(1, 6, 1, 10));

      actual = TextModelSearch(model).findNextMatch(
        searchParams,
        const Position(1, 3),
        captureMatches: false,
      );
      assertFindMatch(actual, const Range(1, 6, 1, 10));

      actual = TextModelSearch(model).findNextMatch(
        searchParams,
        actual!.range.endPosition,
        captureMatches: false,
      );
      assertFindMatch(actual, const Range(2, 1, 2, 5));

      actual = TextModelSearch(model).findNextMatch(
        searchParams,
        actual!.range.endPosition,
        captureMatches: false,
      );
      assertFindMatch(actual, const Range(1, 1, 1, 5));
    });

    test('findNextMatch with beginning boundary regex', () {
      final model = _model('line one\nline two\nthree');

      final searchParams = const SearchParams(
        '^line',
        isRegex: true,
        matchCase: false,
        wordSeparators: null,
      );

      var actual = TextModelSearch(model).findNextMatch(
        searchParams,
        const Position(1, 1),
        captureMatches: false,
      );
      assertFindMatch(actual, const Range(1, 1, 1, 5));

      actual = TextModelSearch(model).findNextMatch(
        searchParams,
        actual!.range.endPosition,
        captureMatches: false,
      );
      assertFindMatch(actual, const Range(2, 1, 2, 5));

      actual = TextModelSearch(model).findNextMatch(
        searchParams,
        const Position(1, 3),
        captureMatches: false,
      );
      assertFindMatch(actual, const Range(2, 1, 2, 5));

      actual = TextModelSearch(model).findNextMatch(
        searchParams,
        actual!.range.endPosition,
        captureMatches: false,
      );
      assertFindMatch(actual, const Range(1, 1, 1, 5));
    });

    test('findNextMatch with beginning boundary regex and line has repetitive beginnings', () {
      final model = _model('line line one\nline two\nthree');

      final searchParams = const SearchParams(
        '^line',
        isRegex: true,
        matchCase: false,
        wordSeparators: null,
      );

      var actual = TextModelSearch(model).findNextMatch(
        searchParams,
        const Position(1, 1),
        captureMatches: false,
      );
      assertFindMatch(actual, const Range(1, 1, 1, 5));

      actual = TextModelSearch(model).findNextMatch(
        searchParams,
        actual!.range.endPosition,
        captureMatches: false,
      );
      assertFindMatch(actual, const Range(2, 1, 2, 5));

      actual = TextModelSearch(model).findNextMatch(
        searchParams,
        const Position(1, 3),
        captureMatches: false,
      );
      assertFindMatch(actual, const Range(2, 1, 2, 5));

      actual = TextModelSearch(model).findNextMatch(
        searchParams,
        actual!.range.endPosition,
        captureMatches: false,
      );
      assertFindMatch(actual, const Range(1, 1, 1, 5));
    });

    test('findNextMatch with beginning boundary multiline regex and line has repetitive beginnings', () {
      final model = _model('line line one\nline two\nline three\nline four');

      final searchParams = const SearchParams(
        '^line.*\\nline',
        isRegex: true,
        matchCase: false,
        wordSeparators: null,
      );

      var actual = TextModelSearch(model).findNextMatch(
        searchParams,
        const Position(1, 1),
        captureMatches: false,
      );
      assertFindMatch(actual, const Range(1, 1, 2, 5));

      actual = TextModelSearch(model).findNextMatch(
        searchParams,
        actual!.range.endPosition,
        captureMatches: false,
      );
      assertFindMatch(actual, const Range(3, 1, 4, 5));

      actual = TextModelSearch(model).findNextMatch(
        searchParams,
        const Position(2, 1),
        captureMatches: false,
      );
      assertFindMatch(actual, const Range(2, 1, 3, 5));
    });

    test('findNextMatch with ending boundary regex', () {
      final model = _model('one line line\ntwo line\nthree');

      final searchParams = const SearchParams(
        'line\$',
        isRegex: true,
        matchCase: false,
        wordSeparators: null,
      );

      var actual = TextModelSearch(model).findNextMatch(
        searchParams,
        const Position(1, 1),
        captureMatches: false,
      );
      assertFindMatch(actual, const Range(1, 10, 1, 14));

      actual = TextModelSearch(model).findNextMatch(
        searchParams,
        const Position(1, 4),
        captureMatches: false,
      );
      assertFindMatch(actual, const Range(1, 10, 1, 14));

      actual = TextModelSearch(model).findNextMatch(
        searchParams,
        actual!.range.endPosition,
        captureMatches: false,
      );
      assertFindMatch(actual, const Range(2, 5, 2, 9));

      actual = TextModelSearch(model).findNextMatch(
        searchParams,
        actual!.range.endPosition,
        captureMatches: false,
      );
      assertFindMatch(actual, const Range(1, 10, 1, 14));
    });

    test('findMatches with capturing matches', () {
      final model = _model('one line line\ntwo line\nthree');

      final searchParams = const SearchParams(
        '(l(in)e)',
        isRegex: true,
        matchCase: false,
        wordSeparators: null,
      );

      final actual = TextModelSearch(model).findMatches(
        searchParams,
        model.fullModelRange,
        captureMatches: true,
        limitResultCount: 100,
      );
      expectMatches(actual, [
        const FindMatch(Range(1, 5, 1, 9), ['line', 'line', 'in']),
        const FindMatch(Range(1, 10, 1, 14), ['line', 'line', 'in']),
        const FindMatch(Range(2, 5, 2, 9), ['line', 'line', 'in']),
      ]);
    });

    test('findMatches multiline with capturing matches', () {
      final model = _model('one line line\ntwo line\nthree');

      final searchParams = const SearchParams(
        '(l(in)e)\\n',
        isRegex: true,
        matchCase: false,
        wordSeparators: null,
      );

      final actual = TextModelSearch(model).findMatches(
        searchParams,
        model.fullModelRange,
        captureMatches: true,
        limitResultCount: 100,
      );
      expectMatches(actual, [
        const FindMatch(Range(1, 10, 2, 1), ['line\n', 'line', 'in']),
        const FindMatch(Range(2, 5, 3, 1), ['line\n', 'line', 'in']),
      ]);
    });

    test('findNextMatch with capturing matches', () {
      final model = _model('one line line\ntwo line\nthree');

      final searchParams = const SearchParams(
        '(l(in)e)',
        isRegex: true,
        matchCase: false,
        wordSeparators: null,
      );

      final actual = TextModelSearch(
        model,
      ).findNextMatch(searchParams, const Position(1, 1), captureMatches: true);
      assertFindMatch(actual, const Range(1, 5, 1, 9), ['line', 'line', 'in']);
    });

    test('findNextMatch multiline with capturing matches', () {
      final model = _model('one line line\ntwo line\nthree');

      final searchParams = const SearchParams(
        '(l(in)e)\\n',
        isRegex: true,
        matchCase: false,
        wordSeparators: null,
      );

      final actual = TextModelSearch(
        model,
      ).findNextMatch(searchParams, const Position(1, 1), captureMatches: true);
      assertFindMatch(actual, const Range(1, 10, 2, 1), [
        'line\n',
        'line',
        'in',
      ]);
    });

    test('findPreviousMatch with capturing matches', () {
      final model = _model('one line line\ntwo line\nthree');

      final searchParams = const SearchParams(
        '(l(in)e)',
        isRegex: true,
        matchCase: false,
        wordSeparators: null,
      );

      final actual = TextModelSearch(model).findPreviousMatch(
        searchParams,
        const Position(1, 1),
        captureMatches: true,
      );
      assertFindMatch(actual, const Range(2, 5, 2, 9), ['line', 'line', 'in']);
    });

    test('findPreviousMatch multiline with capturing matches', () {
      final model = _model('one line line\ntwo line\nthree');

      final searchParams = const SearchParams(
        '(l(in)e)\\n',
        isRegex: true,
        matchCase: false,
        wordSeparators: null,
      );

      final actual = TextModelSearch(model).findPreviousMatch(
        searchParams,
        const Position(1, 1),
        captureMatches: true,
      );
      assertFindMatch(actual, const Range(2, 5, 3, 1), [
        'line\n',
        'line',
        'in',
      ]);
    });

    test('\\n matches \\r\\n', () {
      final model = _model('a\r\nb\r\nc\r\nd\r\ne\r\nf\r\ng\r\nh\r\ni');

      expect(model.eol, '\r\n');

      var searchParams = const SearchParams(
        'h\\n',
        isRegex: true,
        matchCase: false,
        wordSeparators: null,
      );
      var actual = TextModelSearch(
        model,
      ).findNextMatch(searchParams, const Position(1, 1), captureMatches: true);
      actual = TextModelSearch(model).findMatches(
        searchParams,
        model.fullModelRange,
        captureMatches: true,
        limitResultCount: 1000,
      )[0];
      assertFindMatch(actual, const Range(8, 1, 9, 1), ['h\n']);

      searchParams = const SearchParams(
        'g\\nh\\n',
        isRegex: true,
        matchCase: false,
        wordSeparators: null,
      );
      actual = TextModelSearch(
        model,
      ).findNextMatch(searchParams, const Position(1, 1), captureMatches: true);
      actual = TextModelSearch(model).findMatches(
        searchParams,
        model.fullModelRange,
        captureMatches: true,
        limitResultCount: 1000,
      )[0];
      assertFindMatch(actual, const Range(7, 1, 9, 1), ['g\nh\n']);

      searchParams = const SearchParams(
        '\\ni',
        isRegex: true,
        matchCase: false,
        wordSeparators: null,
      );
      actual = TextModelSearch(
        model,
      ).findNextMatch(searchParams, const Position(1, 1), captureMatches: true);
      actual = TextModelSearch(model).findMatches(
        searchParams,
        model.fullModelRange,
        captureMatches: true,
        limitResultCount: 1000,
      )[0];
      assertFindMatch(actual, const Range(8, 2, 9, 2), ['\ni']);
    });

    test('\\r can never be found', () {
      final model = _model('a\r\nb\r\nc\r\nd\r\ne\r\nf\r\ng\r\nh\r\ni');

      expect(model.eol, '\r\n');

      final searchParams = const SearchParams(
        '\\r\\n',
        isRegex: true,
        matchCase: false,
        wordSeparators: null,
      );
      final actual = TextModelSearch(
        model,
      ).findNextMatch(searchParams, const Position(1, 1), captureMatches: true);
      expect(actual, isNull);
      expectMatches(
        TextModelSearch(model).findMatches(
          searchParams,
          model.fullModelRange,
          captureMatches: true,
          limitResultCount: 1000,
        ),
        [],
      );
    });

    test('parseSearchRequest invalid', () {
      assertParseSearchResult('', true, true, kUsualWordSeparators, null);
      assertParseSearchResult('(', true, false, null, null);
    });

    test('parseSearchRequest non regex', () {
      assertParseSearchResult(
        'foo',
        false,
        false,
        null,
        SearchData(
          RegExp(r'foo', unicode: true, caseSensitive: false),
          null,
          null,
        ),
      );
      assertParseSearchResult(
        'foo',
        false,
        false,
        kUsualWordSeparators,
        SearchData(
          RegExp(r'foo', unicode: true, caseSensitive: false),
          wordSeparators,
          null,
        ),
      );
      assertParseSearchResult(
        'foo',
        false,
        true,
        null,
        SearchData(RegExp(r'foo', unicode: true), null, 'foo'),
      );
      assertParseSearchResult(
        'foo',
        false,
        true,
        kUsualWordSeparators,
        SearchData(RegExp(r'foo', unicode: true), wordSeparators, 'foo'),
      );
      assertParseSearchResult(
        'foo\\n',
        false,
        false,
        null,
        SearchData(
          RegExp(r'foo\\n', unicode: true, caseSensitive: false),
          null,
          null,
        ),
      );
      assertParseSearchResult(
        'foo\\\\n',
        false,
        false,
        null,
        SearchData(
          RegExp(r'foo\\\\n', unicode: true, caseSensitive: false),
          null,
          null,
        ),
      );
      assertParseSearchResult(
        'foo\\r',
        false,
        false,
        null,
        SearchData(
          RegExp(r'foo\\r', unicode: true, caseSensitive: false),
          null,
          null,
        ),
      );
      assertParseSearchResult(
        'foo\\\\r',
        false,
        false,
        null,
        SearchData(
          RegExp(r'foo\\\\r', unicode: true, caseSensitive: false),
          null,
          null,
        ),
      );
    });

    test('parseSearchRequest regex', () {
      assertParseSearchResult(
        'foo',
        true,
        false,
        null,
        SearchData(
          RegExp(r'foo', unicode: true, caseSensitive: false),
          null,
          null,
        ),
      );
      assertParseSearchResult(
        'foo',
        true,
        false,
        kUsualWordSeparators,
        SearchData(
          RegExp(r'foo', unicode: true, caseSensitive: false),
          wordSeparators,
          null,
        ),
      );
      assertParseSearchResult(
        'foo',
        true,
        true,
        null,
        SearchData(RegExp(r'foo', unicode: true), null, null),
      );
      assertParseSearchResult(
        'foo',
        true,
        true,
        kUsualWordSeparators,
        SearchData(RegExp(r'foo', unicode: true), wordSeparators, null),
      );
      assertParseSearchResult(
        'foo\\n',
        true,
        false,
        null,
        SearchData(
          RegExp(
            r'foo\n',
            unicode: true,
            caseSensitive: false,
            multiLine: true,
          ),
          null,
          null,
        ),
      );
      assertParseSearchResult(
        'foo\\\\n',
        true,
        false,
        null,
        SearchData(
          RegExp(r'foo\\n', unicode: true, caseSensitive: false),
          null,
          null,
        ),
      );
      assertParseSearchResult(
        'foo\\r',
        true,
        false,
        null,
        SearchData(
          RegExp(
            r'foo\r',
            unicode: true,
            caseSensitive: false,
            multiLine: true,
          ),
          null,
          null,
        ),
      );
      assertParseSearchResult(
        'foo\\\\r',
        true,
        false,
        null,
        SearchData(
          RegExp(r'foo\\r', unicode: true, caseSensitive: false),
          null,
          null,
        ),
      );
    });

    test('issue #53415. W should match line break.', () {
      assertFindMatches(
        ['text', '180702-', '180703-180704'].join('\n'),
        '\\d{6}-\\W',
        true,
        false,
        null,
        [(2, 1, 3, 1)],
      );

      assertFindMatches(
        ['Just some text', '', 'Just'].join('\n'),
        '\\W',
        true,
        false,
        null,
        [(1, 5, 1, 6), (1, 10, 1, 11), (1, 15, 2, 1), (2, 1, 3, 1)],
      );

      // Line break doesn't affect the result as we always use \n as line break when doing search
      assertFindMatches(
        ['Just some text', '', 'Just'].join('\r\n'),
        '\\W',
        true,
        false,
        null,
        [(1, 5, 1, 6), (1, 10, 1, 11), (1, 15, 2, 1), (2, 1, 3, 1)],
      );

      assertFindMatches(
        ['Just some text', '\tJust', 'Just'].join('\n'),
        '\\W',
        true,
        false,
        null,
        [
          (1, 5, 1, 6),
          (1, 10, 1, 11),
          (1, 15, 2, 1),
          (2, 1, 2, 2),
          (2, 6, 3, 1),
        ],
      );

      // line break is seen as one non-word character
      assertFindMatches(
        ['Just  some text', '', 'Just'].join('\n'),
        '\\W{2}',
        true,
        false,
        null,
        [(1, 5, 1, 7), (1, 16, 3, 1)],
      );

      // even if it's \r\n
      assertFindMatches(
        ['Just  some text', '', 'Just'].join('\r\n'),
        '\\W{2}',
        true,
        false,
        null,
        [(1, 5, 1, 7), (1, 16, 3, 1)],
      );
    });

    test('Simple find using unicode escape sequences', () {
      assertFindMatches(
        regularText.join('\n'),
        '\\u{0066}\\u006f\\u006F',
        true,
        false,
        null,
        [
          (1, 14, 1, 17),
          (1, 44, 1, 47),
          (2, 22, 2, 25),
          (2, 48, 2, 51),
          (4, 59, 4, 62),
        ],
      );
    });

    test('isMultilineRegexSource', () {
      expect(isMultilineRegexSource('foo'), isFalse);
      expect(isMultilineRegexSource(''), isFalse);
      expect(isMultilineRegexSource('foo\\sbar'), isFalse);
      expect(isMultilineRegexSource('\\\\notnewline'), isFalse);

      expect(isMultilineRegexSource('foo\\nbar'), isTrue);
      expect(isMultilineRegexSource('foo\\nbar\\s'), isTrue);
      expect(isMultilineRegexSource('foo\\r\\n'), isTrue);
      expect(isMultilineRegexSource('\\n'), isTrue);
      expect(isMultilineRegexSource('foo\\W'), isTrue);
      expect(isMultilineRegexSource('foo\n'), isTrue);
      expect(isMultilineRegexSource('foo\r\n'), isTrue);
    });

    test('isMultilineRegexSource correctly identifies multiline patterns', () {
      final singleLinePatterns = [
        'MARK:\\s*(?<label>.*)\$',
        '^// Header\$',
        '\\s*[-=]+\\s*',
      ];

      final multiLinePatterns = [
        '^// =+\\n^// (?<label>[^\\n]+?)\\n^// =+\$',
        'header\\r\\nfooter',
        'start\\r|\\nend',
        'top\nmiddle\r\nbottom',
      ];

      for (final pattern in singleLinePatterns) {
        expect(
          isMultilineRegexSource(pattern),
          false,
          reason: 'Pattern should not be multiline: $pattern',
        );
      }

      for (final pattern in multiLinePatterns) {
        expect(
          isMultilineRegexSource(pattern),
          true,
          reason: 'Pattern should be multiline: $pattern',
        );
      }
    });

    test('issue #74715. \\d* finds empty string and stops searching.', () {
      final model = _model('10.243.30.10');

      final searchParams = const SearchParams(
        '\\d*',
        isRegex: true,
        matchCase: false,
        wordSeparators: null,
      );

      final actual = TextModelSearch(model).findMatches(
        searchParams,
        model.fullModelRange,
        captureMatches: true,
        limitResultCount: 100,
      );
      expectMatches(actual, [
        const FindMatch(Range(1, 1, 1, 3), ['10']),
        const FindMatch(Range(1, 3, 1, 3), ['']),
        const FindMatch(Range(1, 4, 1, 7), ['243']),
        const FindMatch(Range(1, 7, 1, 7), ['']),
        const FindMatch(Range(1, 8, 1, 10), ['30']),
        const FindMatch(Range(1, 10, 1, 10), ['']),
        const FindMatch(Range(1, 11, 1, 13), ['10']),
      ]);
    });

    test('issue #100134. Zero-length matches should properly step over surrogate pairs', () {
      // 1[Laptop]1 - there shoud be no matches inside of [Laptop] emoji
      assertFindMatches('1\uD83D\uDCBB1', '()', true, false, null, [
        (1, 1, 1, 1),
        (1, 2, 1, 2),
        (1, 4, 1, 4),
        (1, 5, 1, 5),
      ]);
      // 1[Hacker Cat]1 = 1[Cat Face][ZWJ][Laptop]1 - there shoud be matches between emoji and ZWJ
      // there shoud be no matches inside of [Cat Face] and [Laptop] emoji
      assertFindMatches(
        '1\uD83D\uDC31\u200D\uD83D\uDCBB1',
        '()',
        true,
        false,
        null,
        [
          (1, 1, 1, 1),
          (1, 2, 1, 2),
          (1, 4, 1, 4),
          (1, 5, 1, 5),
          (1, 7, 1, 7),
          (1, 8, 1, 8),
        ],
      );
    });
  });

  // The tests below are our own.

  group('SearchParams', () {
    String? simpleSearch(
      String text, {
      bool isRegex = false,
      bool matchCase = false,
    }) => SearchParams(
      text,
      isRegex: isRegex,
      matchCase: matchCase,
      wordSeparators: null,
    ).parseSearchRequest()!.simpleSearch;

    test(
      'searches without a pattern only where casing makes no difference',
      () {
        expect(simpleSearch('12;'), '12;');
        expect(simpleSearch('文字'), '文字');
        expect(simpleSearch('1a'), isNull);
        expect(simpleSearch('1a', matchCase: true), '1a');
        expect(simpleSearch('1\n', matchCase: true), isNull);
        expect(simpleSearch('12', isRegex: true), isNull);
        // The SDK has no upper case for these letters on the VM.
        expect(simpleSearch('ა'), isNull);
        expect(simpleSearch('\u{104b0}'), isNull);
      },
    );

    test('takes empty word separators for none', () {
      final searchData = const SearchParams(
        'a',
        isRegex: false,
        matchCase: true,
        wordSeparators: '',
      ).parseSearchRequest()!;
      expect(searchData.wordSeparators, isNull);
    });
  });

  group('isMultilineRegexSource', () {
    test('steps over the character behind a backslash', () {
      expect(isMultilineRegexSource('a\\'), isFalse);
      expect(isMultilineRegexSource(r'\\\n'), isTrue);
      expect(isMultilineRegexSource(r'\w'), isFalse);
      expect(isMultilineRegexSource('nrW'), isFalse);
    });
  });

  group('TextModelSearch with ranges and limits', () {
    const text = 'ab ab\nab\n\nab ab';

    List<String> find(
      String pattern,
      Range range, {
      int limit = 100,
      bool isRegex = true,
      String eol = '\n',
      String? wordSeparators,
    }) => [
      for (final match
          in TextModelSearch(_model(text.replaceAll('\n', eol))).findMatches(
            SearchParams(
              pattern,
              isRegex: isRegex,
              matchCase: true,
              wordSeparators: wordSeparators,
            ),
            range,
            captureMatches: false,
            limitResultCount: limit,
          ))
        '${match.range}',
    ];

    test('finds only what is in the range', () {
      for (final isRegex in [true, false]) {
        expect(find('ab', const Range(1, 2, 4, 5), isRegex: isRegex), [
          '[1,4 -> 1,6]',
          '[2,1 -> 2,3]',
          '[4,1 -> 4,3]',
        ]);
        expect(find('ab', const Range(1, 2, 1, 6), isRegex: isRegex), [
          '[1,4 -> 1,6]',
        ]);
        expect(find('ab', const Range(1, 2, 1, 5), isRegex: isRegex), isEmpty);
        expect(find('ab', const Range(2, 3, 4, 1), isRegex: isRegex), isEmpty);
      }
    });

    test('stops at the limit', () {
      const all = [
        '[1,1 -> 1,3]',
        '[1,4 -> 1,6]',
        '[2,1 -> 2,3]',
        '[4,1 -> 4,3]',
        '[4,4 -> 4,6]',
      ];
      for (var limit = 1; limit < 7; limit++) {
        for (final isRegex in [true, false]) {
          expect(
            find('ab', const Range(1, 1, 4, 6), limit: limit, isRegex: isRegex),
            all.take(limit),
          );
        }
        expect(
          find(r'ab|\n\n\n', const Range(1, 1, 4, 6), limit: limit),
          all.take(limit),
        );
      }
    });

    test('gives the text that it finds without a pattern', () {
      for (final captureMatches in [true, false]) {
        final match = TextModelSearch(_model('a 12'))
            .findMatches(
              const SearchParams(
                '12',
                isRegex: false,
                matchCase: false,
                wordSeparators: null,
              ),
              const Range(1, 1, 1, 5),
              captureMatches: captureMatches,
              limitResultCount: 9,
            )
            .single;
        expect(match.range, const Range(1, 3, 1, 5));
        expect(match.matches, captureMatches ? ['12'] : null);
      }
    });

    test('finds only whole words without a pattern', () {
      expect(
        find(
          'a',
          const Range(1, 1, 4, 6),
          isRegex: false,
          wordSeparators: kUsualWordSeparators,
        ),
        isEmpty,
      );
      expect(
        find(
          'ab',
          const Range(1, 1, 4, 6),
          isRegex: false,
          wordSeparators: kUsualWordSeparators,
        ),
        hasLength(5),
      );
    });

    test('counts the line endings of the text over several lines', () {
      for (final eol in ['\n', '\r\n']) {
        expect(find(r'b\n', const Range(1, 2, 4, 6), eol: eol), [
          '[1,5 -> 2,1]',
          '[2,2 -> 3,1]',
        ]);
        expect(find(r'\n', const Range(1, 2, 4, 6), eol: eol), [
          '[1,6 -> 2,1]',
          '[2,3 -> 3,1]',
          '[3,1 -> 4,1]',
        ]);
        expect(find(r'\nab ab', const Range(2, 1, 4, 6), eol: eol), [
          '[3,1 -> 4,6]',
        ]);
      }
    });
  });

  group('TextModelSearch from match to match', () {
    String? next(
      String text,
      String pattern,
      Position start, {
      String? wordSeparators,
    }) => TextModelSearch(_model(text))
        .findNextMatch(
          SearchParams(
            pattern,
            isRegex: true,
            matchCase: true,
            wordSeparators: wordSeparators,
          ),
          start,
          captureMatches: false,
        )
        ?.range
        .toString();

    String? previous(String text, String pattern, Position start) =>
        TextModelSearch(_model(text))
            .findPreviousMatch(
              SearchParams(
                pattern,
                isRegex: true,
                matchCase: true,
                wordSeparators: null,
              ),
              start,
              captureMatches: false,
            )
            ?.range
            .toString();

    test('looks at the line where it started once more', () {
      expect(next('b a c\nd', 'a', const Position(1, 4)), '[1,3 -> 1,4]');
      expect(previous('b a c\nd', 'a', const Position(1, 3)), '[1,3 -> 1,4]');
      expect(next('b\na c\nd', 'a', const Position(2, 2)), '[2,1 -> 2,2]');
      expect(previous('b\na c\nd', 'c', const Position(2, 3)), '[2,3 -> 2,4]');
    });

    test('goes on at the other end', () {
      expect(next('a\nb\na', 'a', const Position(3, 2)), '[1,1 -> 1,2]');
      expect(previous('a\nb\na', 'a', const Position(1, 1)), '[3,1 -> 3,2]');
      expect(next('x\na\nb', r'a\n', const Position(3, 1)), '[2,1 -> 3,1]');
      expect(next('x\na\nb', r'a\n', const Position(2, 2)), '[2,1 -> 3,1]');
      expect(previous('x\na\nb', r'a\n', const Position(2, 2)), '[2,1 -> 3,1]');
    });

    test('takes the last match before the start, not one behind it', () {
      expect(previous('a a a\na', 'a', const Position(1, 5)), '[1,3 -> 1,4]');
      expect(
        previous('a\na\na\n', r'a\n', const Position(3, 1)),
        '[2,1 -> 3,1]',
      );
    });

    test('finds nothing', () {
      for (final pattern in ['x', r'x\n', '(', '']) {
        expect(next('a\nb', pattern, const Position(2, 1)), isNull);
        expect(previous('a\nb', pattern, const Position(2, 1)), isNull);
      }
      expect(
        TextModelSearch(_model('a')).findMatches(
          const SearchParams(
            '(',
            isRegex: true,
            matchCase: true,
            wordSeparators: null,
          ),
          const Range(1, 1, 1, 2),
          captureMatches: false,
          limitResultCount: 9,
        ),
        isEmpty,
      );
    });

    test('finds only whole words', () {
      expect(
        next(
          'ab a',
          'a',
          const Position(1, 1),
          wordSeparators: kUsualWordSeparators,
        ),
        '[1,4 -> 1,5]',
      );
    });

    test('goes back over several lines only in the first 9990 matches', () {
      final text = 'a\n' * 9991;
      expect(
        previous(text, r'a\n', const Position(9992, 1)),
        '[9990,1 -> 9991,1]',
      );
      expect(
        previous(text, r'a\n', const Position(9990, 1)),
        '[9989,1 -> 9990,1]',
      );
    });
  });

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

    test('knows whether the pattern is a plain text', () {
      bool isPlainText(String pattern) =>
          Searcher(null, RegExp(pattern)).isPlainText;
      const text = r'a/b\^$.*+?()[]{}|-"é😀 ';
      expect(isPlainText(RegExp.escape(text)), isTrue);
      expect(isPlainText('a'), isTrue);
      for (final pattern in [
        ...['', '^a', r'a$', 'a.', 'a*', 'a+', 'a?', '(a)', '[a]', 'a|b'],
        ...['a{1}', 'a}', 'a]', r'\ba', r'a\b', r'\d', r'\n', 'a\nb', '\r'],
        'a\n',
      ]) {
        expect(isPlainText(pattern), isFalse, reason: pattern);
      }
    });

    group('finds a single character as the expression does,', () {
      // Every code unit but the halves of pairs, then some of those
      final text =
          '${String.fromCharCodes([for (var unit = 0; unit < 0xd800; unit++) unit, for (var unit = 0xe000; unit < 0x10000; unit++) unit])}\u{1f600}k\ud83d s\ude00 \ud83d\u{1f600}\ude00';

      void check(String character, {required bool caseSensitive}) {
        final regex = RegExp(
          RegExp.escape(character),
          caseSensitive: caseSensitive,
          unicode: true,
        );
        expect(
          [
            for (final match in Searcher(null, regex).matchesIn(text))
              (match.start, match.end, match.groupCount, match[0]),
          ],
          [
            for (final match in regex.allMatches(text))
              (match.start, match.end, match.groupCount, match[0]),
          ],
          reason: '$character of ${character.codeUnits}, $caseSensitive',
        );
      }

      test('each of ASCII', () {
        for (var unit = 0; unit < 0x80; unit++) {
          for (final caseSensitive in [true, false]) {
            check(String.fromCharCode(unit), caseSensitive: caseSensitive);
          }
        }
      });

      test('each letter of the blocks of Latin with Vietnamese', () {
        for (final (first, end) in [(0xa0, 0x250), (0x1e90, 0x1f10)]) {
          for (var unit = first; unit < end; unit++) {
            check(String.fromCharCode(unit), caseSensitive: false);
          }
        }
      });

      test('others with and without case, and halves of a pair', () {
        const characters =
            'éĐđạỚß\u212a\u017fσςΣµμåÅİıǅ中ั\u00a0\ufeff\u{1f600}';
        for (final caseSensitive in [true, false]) {
          for (final rune in characters.runes) {
            check(String.fromCharCode(rune), caseSensitive: caseSensitive);
          }
          check('\ud83d', caseSensitive: caseSensitive);
          check('\ude00', caseSensitive: caseSensitive);
        }
      });

      test('and two characters, or a letter without the flag u, too', () {
        for (final (pattern, unicode) in [
          ('ab', true),
          (r'\.a', true),
          ('k', false),
          ('s', false),
        ]) {
          final regex = RegExp(pattern, caseSensitive: false, unicode: unicode);
          expect(matches(regex, 'b ab . .a K \u212a S \u017f'), [
            for (final match in regex.allMatches('b ab . .a K \u212a S \u017f'))
              (match.start, match.end),
          ], reason: pattern);
        }
      });

      test('also after the last match without a reset', () {
        List<int?> starts(String pattern, String text) {
          final searcher = Searcher(null, RegExp(pattern, unicode: true));
          return [for (var i = 0; i < 6; i++) searcher.next(text)?.start];
        }

        // Upstream starts again, but not after a match at the end of the text.
        expect(starts('a', 'a-a-'), [0, 2, null, 0, 2, null]);
        expect(starts('a', 'a-a'), [0, 2, null, null, null, null]);
        for (final text in ['a-a-', 'a-a', 'a-', 'a', '-', '']) {
          // A group is the same for the search, but not a single character.
          expect(starts('a', text), starts('(?:a)', text), reason: text);
        }
      });

      test('also with FirstOfCharacters, which the web uses', () {
        final random = Random(1);
        String randomText() => [
          for (var i = random.nextInt(12); i > 0; i--) ...[
            'aAbB-đ'[random.nextInt(6)],
            // A long text is searched part by part.
            if (random.nextInt(40) == 0) '-' * random.nextInt(9000),
          ],
        ].join();
        for (final characters in [
          ['a'],
          ['a', 'A'],
          ['b', 'x', 'A'],
          ['đ', 'Đ'],
          ['x'],
        ]) {
          final search = FirstOfCharacters(characters);
          var text = randomText();
          var start = 0;
          for (var i = 0; i < 3000; i++) {
            final expected = [
              for (var at = start; at < text.length; at++)
                if (characters.contains(text[at])) at,
            ].firstOrNull;
            final reason = '$characters in $text from $start';
            expect(search.firstIndexIn(text, start), expected, reason: reason);
            switch (random.nextInt(8)) {
              case 0:
                text = randomText();
                start = 0;
              case 1:
                // Another text, while the place stays
                text = randomText();
              case 2:
                // Back, or behind the end
                start = random.nextInt(text.length + 3);
              default:
                start = expected == null ? 0 : expected + 1;
            }
          }
        }
      });

      test('ends once, also when it is asked again', () {
        for (final pattern in ['a', 'ab']) {
          final iterator = Searcher(
            null,
            RegExp(pattern, unicode: true),
          ).matchesIn('ab-ab').iterator;
          expect(
            [for (var i = 0; i < 5; i++) iterator.moveNext()],
            [true, true, false, false, false],
          );
        }
      });

      test('also from a place on, and only as a whole word', () {
        final regex = RegExp('a', caseSensitive: false, unicode: true);
        expect(matches(regex, 'a-A-a', start: 1), [(2, 3), (4, 5)]);
        expect(matches(regex, 'a', start: 2), isEmpty);
        expect(matches(regex, 'aaA'), [(0, 1), (1, 2), (2, 3)]);
        expect(matches(regex, 'a aa A-ba a', wholeWords: true), [
          (0, 1),
          (5, 6),
          (10, 11),
        ]);
        final vietnamese = RegExp('đ', caseSensitive: false, unicode: true);
        expect(matches(vietnamese, 'đi đ Đ-đo Đ', wholeWords: true), [
          (3, 4),
          (5, 6),
          (10, 11),
        ]);
      });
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

  test('a long text is found until it is too long for a RegExp', () {
    for (final (length, isFound) in [(20000, true), (100000, false)]) {
      final text = 'ab' * (length ~/ 2);
      final model = createTextModel('x${text.toUpperCase()}');
      for (final isRegex in [true, false]) {
        final matches = model.findMatches(
          text,
          isRegex: isRegex,
          matchCase: false,
          wordSeparators: null,
          captureMatches: false,
        );
        expect(
          [for (final match in matches) match.range],
          [if (isFound) Range(1, 2, 1, length + 2)],
        );
      }
      model.dispose();
    }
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

TextModel _model(String text) {
  final model = createTextModel(text);
  addTearDown(model.dispose);
  return model;
}
