// Upstream: src/vs/editor/test/common/modes/supports/richEditBrackets.test.ts

import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/languages/supports/rich_edit_brackets.dart';
import 'package:test/test.dart';

import '../../../../../base/test/common/utils.dart';

void main() {
  group('richEditBrackets', () {
    ensureNoDisposablesAreLeakedInTestSuite();

    Range? findPrev(String pattern, String line, int start, int end) =>
        findPrevBracketInRange(
          RegExp(pattern, caseSensitive: false),
          1,
          line,
          start,
          end,
        );

    Range? findNext(String pattern, String line, int start, int end) =>
        findNextBracketInRange(
          RegExp(pattern, caseSensitive: false),
          1,
          line,
          start,
          end,
        );

    test('findPrevBracketInToken one char 1', () {
      final result = findPrev(r'(\{)|(\})', '{', 0, 1);
      expect(result!.startColumn, 1);
      expect(result.endColumn, 2);
    });

    test('findPrevBracketInToken one char 2', () {
      final result = findPrev(r'(\{)|(\})', '{{', 0, 1);
      expect(result!.startColumn, 1);
      expect(result.endColumn, 2);
    });

    test('findPrevBracketInToken one char 3', () {
      final result = findPrev(r'(\{)|(\})', '{hello world!', 0, 13);
      expect(result!.startColumn, 1);
      expect(result.endColumn, 2);
    });

    test('findPrevBracketInToken more chars 1', () {
      final result = findPrev(r'(olleh)', 'hello world!', 0, 12);
      expect(result!.startColumn, 1);
      expect(result.endColumn, 6);
    });

    test('findPrevBracketInToken more chars 2', () {
      final result = findPrev(r'(olleh)', 'hello world!', 0, 5);
      expect(result!.startColumn, 1);
      expect(result.endColumn, 6);
    });

    test('findPrevBracketInToken more chars 3', () {
      final result = findPrev(r'(olleh)', ' hello world!', 0, 6);
      expect(result!.startColumn, 2);
      expect(result.endColumn, 7);
    });

    test('findNextBracketInToken one char', () {
      final result = findNext(r'(\{)|(\})', '{', 0, 1);
      expect(result!.startColumn, 1);
      expect(result.endColumn, 2);
    });

    test('findNextBracketInToken more chars', () {
      final result = findNext(r'(world)', 'hello world!', 0, 12);
      expect(result!.startColumn, 7);
      expect(result.endColumn, 12);
    });

    test('findNextBracketInToken with emoty result', () {
      final result = findNext(r'(\{)|(\})', '', 0, 0);
      expect(result, isNull);
    });

    test('issue #3894: [Handlebars] Curly braces edit issues', () {
      final result = findPrev(
        r'(\-\-!<)|(>\-\-)|(\{\{)|(\}\})',
        '{{asd}}',
        0,
        2,
      );
      expect(result!.startColumn, 1);
      expect(result.endColumn, 3);
    });
  });

  group('RichEditBrackets', () {
    RichEditBrackets create(List<(String, String)> pairs) => RichEditBrackets(
      'test',
      [for (final (open, close) in pairs) (open: open, close: close)],
    );

    test('groups brackets with an equal text, in lower case', () {
      final brackets = create([
        ('IF', 'END'),
        ('{', '}'),
        ('for', 'end'),
        ('(', ')'),
        // Joins two groups
        ('<', '>'),
        ('|', '|'),
        ('>', ')'),
      ]);
      expect(
        [
          for (final bracket in brackets.brackets)
            (bracket.index, bracket.open.join(' '), bracket.close.join(' ')),
        ],
        [
          (0, 'if for', 'end end'),
          (1, '{', '}'),
          (2, '( < >', ') > )'),
          (3, '|', '|'),
        ],
      );
      expect(brackets.brackets.first.languageId, 'test');
      expect(brackets.maxBracketLength, 3);
      expect(brackets.textIsBracket['for'], brackets.brackets.first);
      expect(brackets.textIsBracket['end'], brackets.brackets.first);
      expect(brackets.textIsBracket['IF'], isNull);
      expect(brackets.textIsOpenBracket, {
        'if': true, 'for': true, 'end': false, '{': true, '}': false, //
        // The close bracket comes last.
        '(': true, '<': true, '>': false, ')': false, '|': false,
      });

      final first = brackets.brackets.first;
      expect([first.isOpen('if'), first.isOpen('end')], [true, false]);
      expect([first.isClose('if'), first.isClose('end')], [false, true]);
    });

    test('without brackets', () {
      final brackets = create([]);
      expect(brackets.brackets, isEmpty);
      expect(brackets.maxBracketLength, 0);
      expect(
        findNextBracketInRange(brackets.forwardRegex, 1, 'ab', 0, 2),
        isNull,
      );
    });

    test('the expressions know longer brackets of other groups', () {
      final brackets = create([('begin', 'end'), ('if', 'end if'), ('x', 'y')]);
      expect(
        [for (final bracket in brackets.brackets) bracket.forwardRegex.pattern],
        [
          r'(\bend if\b)|(\bbegin\b)|(\bend\b)',
          r'(\bend if\b)|(\bif\b)',
          r'(\by\b)|(\bx\b)',
        ],
      );
      expect(
        [
          for (final bracket in brackets.brackets)
            bracket.reversedRegex.pattern,
        ],
        [
          r'(\bfi dne\b)|(\bnigeb\b)|(\bdne\b)',
          r'(\bfi dne\b)|(\bfi\b)',
          r'(\by\b)|(\bx\b)',
        ],
      );
      expect(
        brackets.forwardRegex.pattern,
        r'(\bbegin\b)|(\bend\b)|(\bif\b)|(\bend if\b)|(\bx\b)|(\by\b)',
      );
      expect(create([(r'${', '}')]).reversedRegex.pattern, r'(\{\$)|(\})');
      expect(brackets.forwardRegex.isCaseSensitive, isFalse);
    });

    test('finds the last bracket before and the first after an offset', () {
      final brackets = create([('{', '}'), ('begin', 'end')]);
      const line = '{ Begin } ending end';
      Range? previous(int start, int end) =>
          findPrevBracketInRange(brackets.reversedRegex, 3, line, start, end);
      Range? next(int start, int end) =>
          findNextBracketInRange(brackets.forwardRegex, 3, line, start, end);

      expect(previous(0, 20), const Range(3, 18, 3, 21));
      expect(previous(0, 16), const Range(3, 9, 3, 10));
      expect(previous(0, 8), const Range(3, 3, 3, 8));
      expect(previous(3, 8), isNull);
      expect(previous(1, 2), isNull);
      // As upstream, the end of the range is also the end of a word.
      expect(previous(9, 13), const Range(3, 11, 3, 14));
      expect(next(0, 20), const Range(3, 1, 3, 2));
      expect(next(1, 20), const Range(3, 3, 3, 8));
      expect(next(9, 20), const Range(3, 18, 3, 21));
      expect(next(1, 2), isNull);
    });

    test('offsets after the end of a line', () {
      final brackets = create([('{', '}')]);
      expect(
        findPrevBracketInRange(brackets.reversedRegex, 1, 'a{', 0, 5),
        const Range(1, 2, 1, 3),
      );
      expect(
        findNextBracketInRange(brackets.forwardRegex, 1, 'a{', 0, 5),
        const Range(1, 2, 1, 3),
      );
    });

    test('goes on beside surrogate pairs and a byte order mark', () {
      final brackets = create([('{', '}'), ('😀', '🚀')]);
      Range? previous(String line, int start, [int? end]) =>
          findPrevBracketInRange(
            brackets.reversedRegex,
            1,
            line,
            start,
            end ?? line.length,
          );

      expect(previous('a{😁', 0), const Range(1, 2, 1, 3));
      expect(previous('a😀b', 0), const Range(1, 2, 1, 4));
      expect(previous('a{\u{feff}', 0), const Range(1, 2, 1, 3));
      // Upstream drops the mark, and so finds nothing in the first, a column
      // too much in the second and in the third the bracket before the range.
      expect(previous('a{\u{feff}', 0, 2), const Range(1, 2, 1, 3));
      expect(previous('a{\u{feff}', 1), const Range(1, 2, 1, 3));
      expect(previous('{ab\u{feff}', 1, 2), isNull);
    });

    test('finds the same in a long line as in all of it at once', () {
      final brackets = create([('{', '}'), ('if', 'end if'), ('do', 'end')]);
      for (final word in [
        '{',
        'end',
        'end if',
        'if',
        'ending',
        'xif',
        'end i',
      ]) {
        // The word is at each place of the parts that the search takes.
        for (var length = 0; length < 700; length++) {
          final line = '${' ' * length}$word${' .' * 400}';
          final match = brackets.forwardRegex.firstMatch(line);
          expect(
            findNextBracketInRange(
              brackets.forwardRegex,
              1,
              line,
              0,
              line.length,
            ),
            match == null
                ? isNull
                : Range(1, match.start + 1, 1, match.end + 1),
          );

          final mirrored = '${'. ' * 400}$word${' ' * length}';
          final found = findPrevBracketInRange(
            brackets.brackets[1].reversedRegex,
            1,
            mirrored,
            0,
            mirrored.length,
          );
          expect(
            found == null
                ? null
                : mirrored.substring(
                    found.startColumn - 1,
                    found.endColumn - 1,
                  ),
            switch (word) {
              'end if' || 'if' => word,
              _ => null,
            },
          );
          expect(found?.endColumn, found == null ? null : 801 + word.length);
        }
      }
    });

    test('goes through a long line in a time that grows with its length', () {
      final brackets = create([('{', '}')]);
      final line = '{}' * 50000;
      final stopwatch = Stopwatch()..start();
      var end = line.length;
      while (end > 0) {
        end =
            findPrevBracketInRange(
              brackets.reversedRegex,
              1,
              line,
              0,
              end,
            )!.startColumn -
            1;
      }
      var start = 0;
      while (start < line.length) {
        start =
            findNextBracketInRange(
              brackets.forwardRegex,
              1,
              line,
              start,
              line.length,
            )!.endColumn -
            1;
      }
      // It takes some hundredths of a second, and more than a minute when each
      // step reads the rest of the line.
      expect(stopwatch.elapsed, lessThan(const Duration(seconds: 5)));
    });
  });
}
