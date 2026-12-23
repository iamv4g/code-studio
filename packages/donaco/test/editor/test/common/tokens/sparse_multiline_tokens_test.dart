import 'dart:async';
import 'dart:typed_data';

import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/model.dart';
import 'package:donaco/src/editor/common/tokens/common.dart';
import 'package:donaco/src/editor/common/tokens/sparse_multiline_tokens.dart';
import 'package:test/test.dart';

import '../../../../base/test/common/utils.dart';

typedef _Edit = (Range, String);

void main() {
  SparseMultilineTokens create(int startLineNumber, List<int> tokens) =>
      SparseMultilineTokens(startLineNumber, .fromList(tokens));

  // The tests of upstream's src/vs/editor/test/common/model/tokensStore.test.ts
  // that only move tokens. Upstream makes the edits in a text model. The other
  // tests of that file need the text model or the SparseTokensStore.
  group('TokensStore', () {
    ensureNoDisposablesAreLeakedInTestSuite();

    ({String text, SparseMultilineTokens tokens}) parseTokensState(
      List<String> state,
    ) {
      final text = <String>[];
      final tokens = <int>[];
      var baseLine = 1;
      for (final (i, line) in state.indexed) {
        final lineText = StringBuffer();
        for (final (j, part) in line.split('|').indexed) {
          if (j.isOdd) {
            if (tokens.isEmpty) {
              baseLine = i + 1;
            }
            tokens.addAll([
              i + 1 - baseLine,
              lineText.length,
              lineText.length + part.length,
              1,
            ]);
          }
          lineText.write(part);
        }
        text.add(lineText.toString());
      }
      return (text: text.join('\n'), tokens: create(baseLine, tokens));
    }

    List<String> extractState(String text, SparseMultilineTokens tokens) => [
      for (final (i, line) in text.split('\n').indexed)
        if (tokens.getLineTokens(i + 1) case final lineTokens?)
          [
            for (var j = 0; j < lineTokens.count; j++) ...[
              line.substring(
                j == 0 ? 0 : lineTokens.getEndCharacter(j - 1),
                lineTokens.getStartCharacter(j),
              ),
              '|',
              line.substring(
                lineTokens.getStartCharacter(j),
                lineTokens.getEndCharacter(j),
              ),
              '|',
            ],
            line.substring(lineTokens.getEndCharacter(lineTokens.count - 1)),
          ].join()
        else
          line,
    ];

    void testTokensAdjustment(
      List<String> rawInitialState,
      List<_Edit> edits,
      List<String> rawFinalState,
    ) {
      final (:text, :tokens) = parseTokensState(rawInitialState);
      // The last edit first, as the text model does
      for (final (range, text) in edits.reversed) {
        tokens.applyEdit(range, text);
      }
      final edit = TextEdit([
        for (final (range, text) in edits) TextReplacement(range, text),
      ]);
      expect(extractState(edit.applyToString(text), tokens), rawFinalState);
    }

    test('issue #86303 - color shifting between different tokens', () {
      testTokensAdjustment(
        [
          "import { |URI| } from 'vs/base/common/uri';",
          "const foo = |URI|.parse('hey');",
        ],
        [(const Range(2, 9, 2, 10), '')],
        [
          "import { |URI| } from 'vs/base/common/uri';",
          "const fo = |URI|.parse('hey');",
        ],
      );
    });

    test('deleting a newline', () {
      testTokensAdjustment(
        [
          "import { |URI| } from 'vs/base/common/uri';",
          "const foo = |URI|.parse('hey');",
        ],
        [(const Range(1, 42, 2, 1), '')],
        [
          "import { |URI| } from 'vs/base/common/uri';const foo = |URI|.parse('hey');",
        ],
      );
    });

    test('inserting a newline', () {
      testTokensAdjustment(
        [
          "import { |URI| } from 'vs/base/common/uri';const foo = |URI|.parse('hey');",
        ],
        [(const Range(1, 42, 1, 42), '\n')],
        [
          "import { |URI| } from 'vs/base/common/uri';",
          "const foo = |URI|.parse('hey');",
        ],
      );
    });

    test('deleting a newline 2', () {
      testTokensAdjustment(
        [
          'import { ',
          "    |URI| } from 'vs/base/common/uri';const foo = |URI|.parse('hey');",
        ],
        [(const Range(1, 10, 2, 5), '')],
        [
          "import { |URI| } from 'vs/base/common/uri';const foo = |URI|.parse('hey');",
        ],
      );
    });

    test('issue #179268: a complex edit', () {
      testTokensAdjustment(
        [
          "|export| |'interior_material_selector.dart'|;",
          "|export| |'mileage_selector.dart'|;",
          "|export| |'owners_selector.dart'|;",
          "|export| |'price_selector.dart'|;",
          "|export| |'seat_count_selector.dart'|;",
          "|export| |'year_selector.dart'|;",
          "|export| |'winter_options_selector.dart'|;|export| |'camera_selector.dart'|;",
        ],
        [
          (const Range(1, 9, 1, 9), "camera_selector.dart';\nexport '"),
          (const Range(6, 9, 7, 9), ''),
          (const Range(7, 39, 7, 39), '\n'),
          (const Range(7, 47, 7, 48), 'ye'),
          (const Range(7, 49, 7, 51), ''),
          (const Range(7, 52, 7, 53), ''),
        ],
        [
          "|export| |'|camera_selector.dart';",
          "export 'interior_material_selector.dart';",
          "|export| |'mileage_selector.dart'|;",
          "|export| |'owners_selector.dart'|;",
          "|export| |'price_selector.dart'|;",
          "|export| |'seat_count_selector.dart'|;",
          "|export| |'||winter_options_selector.dart'|;",
          "|export| |'year_selector.dart'|;",
        ],
      );
    });

    test('piece with startLineNumber 0 and endLineNumber -1 after encompassing '
        'deletion', () {
      final piece = create(5, [
        0, 0, 5, 1, // line 5, chars 0-5
        5, 0, 5, 2, // line 10, chars 0-5
      ]);

      expect(piece.startLineNumber, 5);
      expect(piece.endLineNumber, 10);
      expect(piece.isEmpty, false);

      piece.acceptEdit(
        const Range(1, 1, 20, 1),
        eolCount: 0,
        firstLineLength: 0,
        lastLineLength: 0,
        firstCharCode: 0,
      );

      expect(piece.isEmpty, true);
      expect(piece.startLineNumber, 0);
      expect(piece.endLineNumber, -1);
      expect(piece.range, isNull);
      expect(piece.getLineTokens(0), isNull);
    });
  });

  group('SparseMultilineTokens', () {
    /// Line 5 has two tokens, line 7 and line 8 one each.
    SparseMultilineTokens tokens() =>
        create(5, [0, 2, 4, 1, 0, 6, 9, 2, 2, 0, 3, 3, 3, 5, 6, 4]);

    void expectEdit(Range range, String text, int start, String expected) {
      final edited = tokens()..applyEdit(range, text);
      expect(edited.toString(), expected);
      expect(edited.startLineNumber, start);
    }

    test('reads', () {
      expect(tokens().toString(), '[(5,2-4),(5,6-9),(7,0-3),(8,5-6)]');
      expect(tokens().startLineNumber, 5);
      expect(tokens().endLineNumber, 8);
      expect(tokens().isEmpty, isFalse);
      expect(tokens().range, const Range(5, 3, 8, 7));
      expect(
        [
          for (var line = 4; line < 10; line++)
            switch (tokens().getLineTokens(line)) {
              null => null,
              final line => [
                for (var i = 0; i < line.count; i++)
                  (
                    line.getStartCharacter(i),
                    line.getEndCharacter(i),
                    line.getMetadata(i).value,
                  ),
              ],
            },
        ],
        [
          null,
          [(2, 4, 1), (6, 9, 2)],
          null,
          [(0, 3, 3)],
          [(5, 6, 4)],
          null,
        ],
      );
    });

    test('finds all tokens of any line', () {
      for (var count = 1; count < 7; count++) {
        for (var bits = 0; bits < 1 << count; bits++) {
          var line = 0;
          final lines = [
            for (var i = 0; i < count; i++) line += i == 0 ? 0 : bits >> i & 1,
          ];
          final tokens = create(1, [
            for (final (i, line) in lines.indexed) ...[line, i, i + 1, i],
          ]);
          for (final line in lines) {
            final found = tokens.getLineTokens(line + 1)!;
            expect([
              for (var i = 0; i < found.count; i++) lines[found.getMetadata(i)],
            ], lines.where((other) => other == line));
          }
        }
      }
    });

    test('removeTokens', () {
      SparseMultilineTokens remove(Range range) =>
          tokens()..removeTokens(range);

      // A token that only touches the range goes too.
      final first = remove(const Range(5, 5, 5, 7));
      expect(first.toString(), '[(7,0-3),(8,5-6)]');
      expect(first.startLineNumber, 7);
      expect(first.endLineNumber, 8);
      expect(remove(const Range(5, 6, 5, 6)).toString(), tokens().toString());
      expect(
        remove(const Range(5, 11, 8, 5)).toString(),
        '[(5,2-4),(5,6-9),(8,5-6)]',
      );
      final last = remove(const Range(7, 1, 9, 1));
      expect(last.toString(), '[(5,2-4),(5,6-9)]');
      expect(last.endLineNumber, 5);
      final all = remove(const Range(1, 1, 9, 1));
      expect(all.isEmpty, isTrue);
    });

    test('split', () {
      final (:before, :after) = tokens().split(const Range(5, 6, 7, 1));
      expect(before.toString(), '[(5,2-4)]');
      expect(after.toString(), '[(8,5-6)]');
      expect(after.startLineNumber, 8);

      final around = tokens().split(const Range(6, 1, 6, 5));
      expect(around.before.toString(), '[(5,2-4),(5,6-9)]');
      expect(around.after.toString(), '[(7,0-3),(8,5-6)]');
      expect(around.after.startLineNumber, 7);

      final none = tokens().split(const Range(9, 1, 9, 5));
      expect(none.before.toString(), tokens().toString());
      expect(none.after.isEmpty, isTrue);
    });

    test('edits before and after the tokens', () {
      const same = '[(5,2-4),(5,6-9),(7,0-3),(8,5-6)]';
      expectEdit(
        const Range(1, 1, 3, 1),
        '',
        3,
        '[(3,2-4),(3,6-9),(5,0-3),(6,5-6)]',
      );
      expectEdit(
        const Range(1, 1, 1, 1),
        'a\n\n',
        7,
        '[(7,2-4),(7,6-9),(9,0-3),(10,5-6)]',
      );
      expectEdit(const Range(4, 1, 4, 3), 'a', 5, same);
      expectEdit(const Range(9, 1, 10, 3), 'a\n', 5, same);
      expectEdit(const Range(5, 1, 5, 1), '', 5, same);
    });

    test('deletions that start before the tokens', () {
      // The rest of line 5 moves after the first 3 characters of line 4.
      expectEdit(
        const Range(4, 4, 5, 2),
        '',
        4,
        '[(4,4-6),(4,8-11),(6,0-3),(7,5-6)]',
      );
      expectEdit(const Range(4, 4, 7, 2), '', 4, '[(4,0-2),(5,5-6)]');
    });

    test('deletions around one token', () {
      SparseMultilineTokens token() => create(1, [0, 4, 8, 1, 1, 4, 8, 1]);
      String delete(int start, int end, [int endLine = 1]) =>
          (token()..applyEdit(Range(1, start + 1, endLine, end + 1), ''))
              .toString();

      expect(delete(8, 9), '[(1,4-8),(2,4-8)]'); // 1a
      expect(delete(6, 9), '[(1,4-6),(2,4-8)]'); // 1b
      expect(delete(6, 8), '[(1,4-6),(2,4-8)]'); // 1c
      expect(delete(5, 7), '[(1,4-6),(2,4-8)]'); // 1d
      expect(delete(4, 9), '[(2,4-8)]'); // 2a
      expect(delete(4, 8), '[(2,4-8)]'); // 2b
      expect(delete(4, 6), '[(1,4-6),(2,4-8)]'); // 2c
      expect(delete(2, 9), '[(2,4-8)]'); // 3a
      expect(delete(2, 8), '[(2,4-8)]'); // 3b
      expect(delete(2, 6), '[(1,2-4),(2,4-8)]'); // 3c
      expect(delete(1, 3), '[(1,2-6),(2,4-8)]'); // 4
      // Up to the second line
      expect(delete(6, 3, 2), '[(1,4-6),(1,7-11)]');
      expect(delete(4, 6, 2), '[(1,4-6)]');
      expect(delete(2, 4, 2), '[(1,2-6)]');
      expect(delete(2, 8, 2), '[]');
    });

    test('insertions around one token', () {
      SparseMultilineTokens token() => create(1, [0, 4, 8, 1, 1, 4, 8, 1]);
      String insert(int character, String text) =>
          (token()..applyEdit(Range(1, character + 1, 1, character + 1), text))
              .toString();

      expect(insert(9, 'a'), '[(1,4-8),(2,4-8)]'); // 1
      expect(insert(8, 'a'), '[(1,4-9),(2,4-8)]'); // 2
      expect(insert(8, 'ab'), '[(1,4-8),(2,4-8)]');
      expect(insert(6, 'ab'), '[(1,4-10),(2,4-8)]'); // 3
      expect(insert(6, 'ab\nc'), '[(1,4-6),(3,4-8)]');
      expect(insert(4, 'a'), '[(1,4-8),(2,4-8)]'); // 4
      expect(insert(4, ' '), '[(1,5-9),(2,4-8)]');
      expect(insert(2, 'ab'), '[(1,6-10),(2,4-8)]'); // 5
      expect(insert(2, 'ab\nc'), '[(2,3-7),(3,4-8)]');
      expect(insert(2, '\n\n'), '[(3,2-6),(4,4-8)]');
    });

    test('only one letter or digit makes a token grow', () {
      for (var charCode = 0; charCode < 128; charCode++) {
        final character = String.fromCharCode(charCode);
        final tokens = create(1, [0, 0, 3, 1])
          ..applyEdit(const Range(1, 4, 1, 4), character);
        expect(
          tokens.range!.endColumn,
          RegExp('[0-9A-Za-z]').hasMatch(character) ? 5 : 4,
          reason: '$charCode',
        );
      }
    });

    test('edits change the list', () {
      final list = Uint32List.fromList([0, 2, 4, 1]);
      SparseMultilineTokens(1, list).applyEdit(const Range(1, 1, 1, 1), ' ');
      expect(list, [0, 3, 5, 1]);
    });

    test('the range starts in the first line, also without tokens there', () {
      final tokens = create(5, [0, 2, 4, 1, 2, 7, 9, 3])
        ..applyEdit(const Range(5, 3, 5, 5), '');
      expect(tokens.getLineTokens(5), isNull);
      expect(tokens.range, const Range(5, 8, 7, 10));
    });

    test('reportIfInvalid', () {
      final limiter = SparseMultilineTokens.rateLimiter;
      addTearDown(() => SparseMultilineTokens.rateLimiter = limiter);

      List<String> report(SparseMultilineTokens tokens) {
        final messages = <String>[];
        runZoned(
          () => tokens.reportIfInvalid(_Model()),
          zoneSpecification: ZoneSpecification(
            print: (_, _, _, line) => messages.add(line),
          ),
        );
        return messages;
      }

      expect(limiter.timesPerSecond, closeTo(1 / 6, 1e-9));
      SparseMultilineTokens.rateLimiter = RateLimiter(double.infinity);
      const prefix = 'Invalid Semantic Tokens Data From Extension:';
      expect(report(create(1, [0, 0, 3, 1, 1, 0, 3, 1])), isEmpty);
      expect(report(create(0, [0, 0, 1, 1, 1, 0, 1, 1])), [
        '$prefix lineNumber < 1',
      ]);
      expect(report(create(2, [0, 0, 1, 1, 1, 0, 1, 1])), [
        '$prefix lineNumber > model.lineCount',
      ]);
      expect(report(create(1, [0, 0, 4, 1])), [
        '$prefix end character > model.getLineLength(lineNumber)',
      ]);

      SparseMultilineTokens.rateLimiter = RateLimiter(10 / 60);
      expect(report(create(1, [0, 0, 4, 1, 0, 5, 6, 1])), hasLength(1));
    });
  });
}

/// A model with 2 lines of 3 characters.
class _Model implements ITextModel {
  @override
  int get lineCount => 2;

  @override
  int getLineLength(int lineNumber) => 3;

  @override
  Never noSuchMethod(Invocation invocation) => throw UnimplementedError();
}
