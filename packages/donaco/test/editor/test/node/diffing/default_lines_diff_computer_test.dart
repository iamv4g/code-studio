// Upstream: src/vs/editor/test/node/diffing/defaultLinesDiffComputer.test.ts
import 'dart:convert';

import 'package:donaco/donaco.dart';
import 'package:donaco/src/base/common/js_number.dart';
import 'package:donaco/src/editor/common/diff/default_lines_diff_computer/algorithms/diff_algorithm.dart';
import 'package:donaco/src/editor/common/diff/default_lines_diff_computer/algorithms/myers_diff_algorithm.dart';
import 'package:donaco/src/editor/common/diff/default_lines_diff_computer/default_lines_diff_computer.dart';
import 'package:donaco/src/editor/common/diff/default_lines_diff_computer/lines_slice_char_sequence.dart';
import 'package:donaco/src/editor/common/diff/package_lines_diff_computer.dart';
import 'package:donaco/src/editor/common/diff/verify_lines_diff.dart';
import 'package:test/test.dart';

void main() {
  group('DefaultLinesDiffComputer raw changes', () {
    test('captures short matches without changing display ranges', () {
      const computer = DefaultLinesDiffComputer();
      const options = LinesDiffComputerOptions(
        ignoreTrimWhitespace: false,
        computeMoves: false,
      );
      final before = ['a a a a'], after = ['b b b b'];
      final (:diff, :rawChanges) = computer.computeDiffWithRawChanges(
        before,
        after,
        options,
      );
      expect(
        _format(diff),
        _format(computer.computeDiff(before, after, options)),
      );
      expect(rawChanges.map((change) => '$change'), [
        for (final offset in [0, 2, 4, 6])
          '${RangeMapping(Range(1, offset + 1, 1, offset + 2), Range(1, offset + 1, 1, offset + 2))}',
      ]);
    });

    test('preserves the timeout signal for raw character changes', () {
      final original = ArrayText(['a a a a']);
      final modified = ArrayText(['b b b b']);
      final result = _expired.computeDiffWithRawChanges(
        original.lines,
        modified.lines,
        _kLimited,
      );
      final edit = TextEdit([
        for (final change in result.rawChanges) change.toTextEdit(modified),
      ]);
      expect(result.diff.hitTimeout, true);
      expect(edit.apply(original), 'b b b b');
    });

    for (final (before, after) in [
      ('same', 'same'),
      ('', 'new\nfile\n'),
      ('old\nfile\n', ''),
      ('a\nb\nc', '\ta\nb\n\tc'),
      ('first\n\nlast', 'FIRST\n\nLAST'),
      ('a a\nunchanged\nz z', 'b b\nunchanged\ny y'),
      ('\u{1f600}a\u{1f600}a', '\u{1f600}b\u{1f600}b'),
      ('one\ntwo\nthree\nfour', 'three\nfour\none\ntwo'),
    ]) {
      test(
        'raw changes reconstruct ${jsonEncode(before)} to ${jsonEncode(after)}',
        () {
          const computer = DefaultLinesDiffComputer();
          const options = LinesDiffComputerOptions(
            ignoreTrimWhitespace: false,
            computeMoves: true,
            extendToSubwords: true,
          );
          final original = ArrayText(before.split('\n'));
          final modified = ArrayText(after.split('\n'));
          final result = computer.computeDiffWithRawChanges(
            original.lines,
            modified.lines,
            options,
          );
          final edit = TextEdit([
            for (final change in result.rawChanges) change.toTextEdit(modified),
          ]);
          expect(
            _format(result.diff),
            _format(
              computer.computeDiff(
                before.split('\n'),
                after.split('\n'),
                options,
              ),
            ),
          );
          expect(edit.apply(original), after);
        },
      );
    }

    test('move detection does not throw when a move starts in the first line of only one side', () {
      const original = [
        '\t\t\t\t// ignore',
        '\t\t\t}',
        '\t}',
        '\t\tthis._recommendations = [];',
        '\t\tthis._ignoredRecommendations = [];',
        '\t\t\t\t\t}',
      ];
      const modified = [
        '\t\tthis._recommendations = [];',
        '\t\tthis._ignoredRecommendations = [];',
        '',
        '\t\t\t\t// ignore',
        '\t\t\t}',
        '\t\t}',
      ];
      final diff = const DefaultLinesDiffComputer().computeDiff(
        original,
        modified,
        const LinesDiffComputerOptions(
          ignoreTrimWhitespace: false,
          computeMoves: true,
        ),
      );
      expect(diff.moves, isEmpty);
    });
  });

  group('myers', () {
    test('1', () {
      final [s1, s2] = [
        for (final line in ['hello world', 'hallo welt'])
          LinesSliceCharSequence(
            [line],
            const Range(1, 1, 1, kMaxSafeInteger),
            considerWhitespaceChanges: true,
          ),
      ];

      computeMyersDiff(s1, s2);
    });
  });

  group('lineRangeMapping', () {
    test('Simple', () {
      expect(
        const RangeMapping(Range(2, 1, 3, 1), Range(2, 1, 2, 1))
            .toLineRangeMapping(
              ArrayText(['const abc = "helloworld".split("");', '', '']),
              ArrayText(['const asciiLower = "helloworld".split("");', '']),
            )
            .toString(),
        '{[2,3)->[2,2)}',
      );
    });

    test('Empty Lines', () {
      expect(
        const RangeMapping(Range(2, 1, 2, 1), Range(2, 1, 4, 1))
            .toLineRangeMapping(
              ArrayText(['', '']),
              ArrayText(['', '', '', '']),
            )
            .toString(),
        '{[2,2)->[2,4)}',
      );
    });
  });

  group('LinesSliceCharSequence', () {
    const lines = [
      'line1: foo',
      'line2: fizzbuzz',
      'line3: barr',
      'line4: hello world',
      'line5: bazz',
    ];
    final sequence = LinesSliceCharSequence(
      lines,
      const Range(2, 1, 5, 1),
      considerWhitespaceChanges: true,
    );

    test('translateOffset', () {
      expect(
        [
          for (var offset = 0; offset < sequence.elements.length; offset++)
            '${sequence.translateOffset(offset)}',
        ],
        // The lines end with a line feed each.
        [
          for (final (i, length) in [16, 12, 19].indexed)
            for (var column = 1; column <= length; column++)
              '(${i + 2},$column)',
        ],
      );
    });

    test('extendToFullLines', () {
      String textOf(OffsetRange range) => String.fromCharCodes(
        sequence.elements,
        range.start,
        range.endExclusive,
      );
      expect(
        textOf(sequence.extendToFullLines(OffsetRange(20, 25))),
        'line3: barr\n',
      );
      expect(
        textOf(sequence.extendToFullLines(OffsetRange(20, 45))),
        'line3: barr\nline4: hello world\n',
      );
    });

    // Our own.
    test('a word has letters and digits', () {
      for (final inside in ['a', 'z', 'A', 'Z', '0', '9']) {
        final sequence = _characters('-$inside-');
        expect('${sequence.findWordContaining(1)}', '[1, 2)', reason: inside);
      }
      for (final outside in ['`', '{', '@', '[', '/', ':']) {
        final sequence = _characters('-$outside-');
        expect(sequence.findWordContaining(1), null, reason: outside);
      }
    });

    test('a sub-word begins at each letter from A to Z', () {
      for (final upper in ['A', 'Z']) {
        final sequence = _characters('ab${upper}c');
        expect('${sequence.findSubWordContaining(0)}', '[0, 2)', reason: upper);
        expect('${sequence.findSubWordContaining(3)}', '[2, 4)', reason: upper);
      }
    });

    test('a capital letter belongs to the sub-word that it begins', () {
      final sequence = LinesSliceCharSequence(
        ['fooBar XY1'],
        const Range(1, 1, 1, 11),
        considerWhitespaceChanges: true,
      );
      expect(
        [
          for (var i = 0; i < 11; i++)
            sequence.findSubWordContaining(i)?.toString(),
        ],
        [
          for (var i = 0; i < 3; i++) '[0, 3)',
          for (var i = 0; i < 3; i++) '[3, 6)',
          null,
          '[7, 8)',
          for (var i = 0; i < 2; i++) '[8, 10)',
          null,
        ],
      );
    });
  });

  // Our own. Upstream loses the B in `advanced`, see port/notes/diff.md.
  test('a diff that extends to sub-words keeps their capital letter', () {
    const original = ['fooBar )'];
    const modified = ['fooB= ar )'];
    for (final computer in const <ILinesDiffComputer>[
      DefaultLinesDiffComputer(),
      PackageLinesDiffComputer(),
    ]) {
      final diff = computer.computeDiff(
        original,
        modified,
        const LinesDiffComputerOptions(
          ignoreTrimWhitespace: false,
          computeMoves: false,
          extendToSubwords: true,
        ),
      );
      expect(_format(diff), ['{[1,2)->[1,2)} {[1,4 -> 1,7]->[1,4 -> 1,9]}']);
      expect(
        verifyLinesDiff(diff, original, modified, ignoreTrimWhitespace: false),
        LinesDiffValidity.valid,
      );
    }
  });

  // Our own. The scenarios defaultLinesDiff and packageLinesDiff compare whole
  // diffs with upstream.
  test('a line between two deletions is not replaced by itself', () {
    // VS Code 1.151.1 marks the line `  );` as deleted and inserted, see
    // port/notes/diff.md.
    const original = r'''
    stages: stages,
    dependencies: dependencies,
    testsMatched: tests.matched,
    testsTotal: tests.total,
    openInterfaces: [
      for (final row in readInterfaceRows())
        if (row.decision == InterfaceDecision.open) row,
    ],
  );
}

List<InterfaceRow> readInterfaceRows() =>
    parseInterfaceRows(File('port/ledger/interfaces.tsv').readAsStringSync());

InterfaceUses readInterfaceUses() => parseInterfaceUses(
  jsonDecode(File('port/ledger/interfaces.json').readAsStringSync())
      as Map<String, Object?>,
);

/// The types that the packages declare, by file.
Map<String, Map<String, DartKind>> readPackageDeclarations() => {
  for (final file in dartFiles('packages'))
    if (file.path.contains('/lib/'))
      file.path: readDeclarations(file.readAsStringSync()),
};

Map<String, List<String>> _readExcused(''';
    final lines = original.split('\n');
    final modified = [
      ...lines.sublist(1, 4),
      ...lines.sublist(8, 10),
      '',
      lines.last,
    ];
    for (final computer in const <ILinesDiffComputer>[
      DefaultLinesDiffComputer(),
      PackageLinesDiffComputer(),
    ]) {
      final diff = computer.computeDiff(
        lines,
        modified,
        const LinesDiffComputerOptions(
          ignoreTrimWhitespace: true,
          computeMoves: false,
        ),
      );
      expect(
        [
          for (final change in diff.changes)
            '${change.original}->${change.modified}',
        ],
        ['[1,2)->[1,1)', '[5,9)->[4,4)', '[11,26)->[6,6)'],
      );
    }
  });

  test('two long insertions around a short text are one change', () {
    // `advanced` of upstream gives two changes that overlap.
    final original = ['\t(;)'];
    final modified = ['\t${'.' * 101}(;)${'-' * 101}'];
    for (final computer in const <ILinesDiffComputer>[
      DefaultLinesDiffComputer(),
      PackageLinesDiffComputer(),
    ]) {
      final diff = computer.computeDiff(original, modified, _kUnlimited);
      expect(_format(diff), ['{[1,2)->[1,2)} {[1,1 -> 1,5]->[1,1 -> 1,207]}']);
      expect(
        verifyLinesDiff(diff, original, modified, ignoreTrimWhitespace: false),
        LinesDiffValidity.valid,
      );
    }
  });

  test('the default diff adds the scores of lines without rounding', () {
    // Two ways are equally good. Rounded, one of them gets the higher score.
    const original = [' x ', 'a', 'b', 'a'];
    const modified = ['a', 'fooBarb', 'b', ' x ', 'a'];
    List<String> changes(ILinesDiffComputer computer) => [
      for (final change
          in computer.computeDiff(original, modified, _kUnlimited).changes)
        '${change.original}->${change.modified}',
    ];
    expect(changes(const DefaultLinesDiffComputer()), [
      '[1,2)->[1,1)',
      '[3,3)->[2,3)',
      '[4,4)->[4,5)',
    ]);
    expect(changes(const PackageLinesDiffComputer()), [
      '[1,1)->[1,4)',
      '[3,5)->[6,6)',
    ]);
  });

  // As upstream. The comparison comes to such a text only now and then.
  test('the default diff reports that its last change ends in other lines', () {
    int errorsOf(DefaultLinesDiffComputer computer) {
      var errors = 0;
      final previous = errorHandler.unexpectedErrorHandler;
      errorHandler.unexpectedErrorHandler = (_, _) => errors++;
      try {
        final diff = computer.computeDiff(
          ['a', ' ', ''],
          ['a', ''],
          _kUnlimited,
        );
        expect('${diff.changes.single}', '{[2,3)->[2,3)}');
      } finally {
        errorHandler.unexpectedErrorHandler = previous;
      }
      return errors;
    }

    expect(errorsOf(const DefaultLinesDiffComputer()), 1);
    expect(errorsOf(const DefaultLinesDiffComputer(dontAssertLines: true)), 0);
  });

  test('whitespace after the first character is not at the end of a line', () {
    final diff = const PackageLinesDiffComputer().computeDiff(
      ['a b'],
      ['a  b'],
      const LinesDiffComputerOptions(
        ignoreTrimWhitespace: true,
        computeMoves: false,
      ),
    );
    expect(_format(diff), ['{[1,2)->[1,2)} {[1,2 -> 1,2]->[1,2 -> 1,3]}']);
  });

  test('a change is in the texts when all its positions are', () {
    const original = ['ab', 'c'];
    const modified = ['d', 'ef', 'g'];
    bool isValid(LineRange lines1, LineRange lines2, Range r1, Range r2) =>
        isInTexts(
          DetailedLineRangeMapping(lines1, lines2, [RangeMapping(r1, r2)]),
          original,
          modified,
        );
    final all1 = LineRange(1, 3), all2 = LineRange(1, 4);
    const chars1 = Range(1, 1, 2, 2), chars2 = Range(1, 1, 3, 2);
    expect(isValid(all1, all2, chars1, chars2), true);
    expect(isValid(LineRange(0, 3), all2, chars1, chars2), false);
    expect(isValid(LineRange(1, 4), all2, chars1, chars2), false);
    expect(isValid(all1, LineRange(0, 4), chars1, chars2), false);
    expect(isValid(all1, LineRange(1, 5), chars1, chars2), false);
    for (final wrong in const [
      Range(0, 1, 2, 2),
      Range(1, 0, 2, 2),
      Range(1, 4, 2, 2),
      Range(1, 1, 2, 3),
      Range(1, 1, 3, 1),
    ]) {
      expect(isValid(all1, all2, wrong, chars2), false, reason: '$wrong');
    }
    for (final wrong in const [
      Range(0, 1, 3, 2),
      Range(1, 0, 3, 2),
      Range(1, 3, 3, 2),
      Range(1, 1, 3, 3),
      Range(1, 1, 4, 1),
    ]) {
      expect(isValid(all1, all2, chars1, wrong), false, reason: '$wrong');
    }
  });

  test('an insertion between lines that are far inside stays where it is', () {
    String line(int indentation, String text) => ' ' * indentation + text;
    for (final (before, inserted, change) in [
      // The place before the first `a` has the score -1, then 0 and 1. That of
      // the other one is always lower.
      (500, 501, '{[3,3)->[3,5)}'),
      (500, 500, '{[2,2)->[2,4)}'),
      (499, 501, '{[2,2)->[2,4)}'),
    ]) {
      final first = [line(before, 'before'), line(500, 'a')];
      final last = line(600, 'after');
      for (final computer in const <ILinesDiffComputer>[
        DefaultLinesDiffComputer(),
        PackageLinesDiffComputer(),
      ]) {
        final diff = computer.computeDiff(
          [...first, last],
          [...first, line(inserted, 'b'), line(500, 'a'), last],
          _kUnlimited,
        );
        expect('${diff.changes.single}', change);
      }
    }
  });

  test('a line that only differs in whitespace is nearly as good', () {
    // With 0.98 in place of 0.99 for it, another way would win.
    final diff = const PackageLinesDiffComputer().computeDiff(
      ['abcdef', 'abc', 'a', ' a', ' abc'],
      [' a', 'abc', 'b', 'a'],
      _kUnlimited,
    );
    expect(diff.changes.map((change) => '$change'), [
      '{[1,4)->[1,1)}',
      '{[5,6)->[2,5)}',
    ]);
  });

  test('two texts without any line are equal', () {
    final diff = const DefaultLinesDiffComputer().computeDiff(
      [],
      [],
      _kUnlimited,
    );
    expect(diff.changes, isEmpty);
  });

  test('the other algorithm compares the lines from 1700 lines on', () {
    // The scores prefer the long line, and the shortest way the two short ones.
    List<String> changes(int count) {
      final same = [for (var i = 0; i < (count - 6) ~/ 2; i++) 'same $i'];
      final long = 'a long line ${'x' * 300}';
      final original = [...same, long, 'a', 'b'];
      final modified = [...same, 'a', 'b', long, if (count.isOdd) 'odd'];
      return [
        for (final change
            in const DefaultLinesDiffComputer()
                .computeDiff(original, modified, _kUnlimited)
                .changes)
          '${change.original.length}->${change.modified.length}',
      ];
    }

    expect(changes(1699), ['0->2', '2->1']);
    expect(changes(1700), ['1->0', '0->1']);
  });

  group('limits for the characters of a change', () {
    String changes(String original, String modified) =>
        const DefaultLinesDiffComputer()
            .computeDiff([original], [modified], _kUnlimited)
            .changes
            .single
            .innerChanges!
            .join(' ');

    test('the other algorithm compares 500 characters', () {
      String diff(int equal) =>
          changes('${'=' * equal}a )foo ', '${'=' * equal}; (b a ');
      expect(diff(242), '{[1,243 -> 1,250]->[1,243 -> 1,250]}');
      expect(diff(243), '{[1,244 -> 1,250]->[1,244 -> 1,250]}');
    });

    test('an insertion moves 99 characters back at most', () {
      String diff(int equal) =>
          changes(').${'=' * equal}\u3000.', ').${'=' * (equal + 2)}\u3000.');
      expect(diff(99), '{[1,3 -> 1,3]->[1,3 -> 1,5]}');
      expect(diff(100), '{[1,4 -> 1,4]->[1,4 -> 1,6]}');
    });

    test('at most 500 unchanged characters are a short text', () {
      String diff(int length) {
        final text = 'abcd'.padRight(length);
        return changes(text, '${'=' * 130}$text${'-' * 130}');
      }

      expect(diff(500), '{[1,1 -> 1,501]->[1,1 -> 1,761]}');
      expect(
        diff(501),
        '{[1,1 -> 1,1]->[1,1 -> 1,131]} {[1,502 -> 1,502]->[1,632 -> 1,762]}',
      );
    });
  });

  group('moved lines', () {
    // Lines with an inserted and a deleted block, for the search of moves.
    List<String> moves(List<String> original, List<String> modified) => [
      for (final move
          in const DefaultLinesDiffComputer()
              .computeDiff(
                original,
                modified,
                const LinesDiffComputerOptions(
                  ignoreTrimWhitespace: false,
                  computeMoves: true,
                ),
              )
              .moves)
        '${move.lineRangeMapping}',
    ];
    final between = [for (var i = 0; i < 30; i++) 'unique line $i'];
    const block = [
      'the first line of a block',
      'the second line of a block',
      'the third line of a block',
    ];

    test('are those of the first of two equal insertions', () {
      final result = moves(
        [...block, ...between],
        [...between.take(15), ...block, ...between.skip(15), ...block],
      );
      expect(result, ['{[1,4)->[16,19)}']);
    });

    test('are those that were found when the time is over', () {
      const other = ['another first line', 'another second line', 'the third'];
      const last = 'the last line of the block';
      final original = [...block, last, ...between, ...other, last, 'end'];
      final modified = [
        ...['new', ...other, '$last!', 'new', ...between, 'new'],
        ...[...block, '$last!', 'end'],
      ];
      final results = <String>{};
      for (var calls = 0; ; calls++) {
        final diff =
            DefaultLinesDiffComputer(
              createTimeout: (_) => _Expired(after: calls),
            ).computeDiff(
              original,
              modified,
              const LinesDiffComputerOptions(
                ignoreTrimWhitespace: false,
                computeMoves: true,
                maxComputationTime: Duration(seconds: 5),
              ),
            );
        results.add(
          [for (final move in diff.moves) '${move.lineRangeMapping}'].join(' '),
        );
        if (!diff.hitTimeout) break;
      }
      expect(results.toList(), [
        '',
        '{[35,38)->[2,5)}',
        '{[1,4)->[38,41)} {[35,38)->[2,5)}',
        '{[1,5)->[38,42)} {[35,38)->[2,5)}',
        '{[1,5)->[38,42)} {[35,39)->[2,6)}',
      ]);
    });

    test('go on over a similar line only up to 300 characters', () {
      String line(int length, String end) => 'x' * (length - 5) + end * 5;
      for (final (length1, length2) in [
        (300, 300),
        (300, 301),
        (301, 300),
        (301, 301),
      ]) {
        final result = moves(
          [...block, line(length1, '.'), ...between, 'end'],
          ['new', ...between, 'other', ...block, line(length2, ','), 'end'],
        );
        expect(result, [
          length1 == 301 && length2 == 301
              ? '{[1,4)->[33,36)}'
              : '{[1,5)->[33,37)}',
        ], reason: '$length1 and $length2');
      }
    });

    test('count the characters of the second of two lines as long', () {
      const spaces = 'abcdefg w x y z';
      const letters = 'abcdefg12345678';
      List<String> movesOf(String line1, String line2) => moves(
        [...block, line1, ...between, 'end'],
        ['new', ...between, 'other', ...block, line2, 'end'],
      );
      expect(movesOf(spaces, letters), ['{[1,4)->[33,36)}']);
      expect(movesOf(letters, spaces), ['{[1,5)->[33,37)}']);
    });

    // The lines after the block are the same in both texts, and similar lines
    // follow the other block. The move goes on up to the end of them.
    const after = [
      'unchanged line one',
      'unchanged line two',
      'unchanged line three',
      'unchanged line four',
    ];
    final similar = [for (final line in after) '$line!'];

    test('can end where the change begins that has their other side', () {
      final first = [...block, ...after, 'end'];
      final second = [...after, ...block, ...similar, 'end'];
      expect(moves(first, second), ['{[1,8)->[5,12)}']);
      expect(moves(second, first), ['{[5,12)->[1,8)}']);
    });

    test('do not contain the empty line at the end', () {
      final diff = const PackageLinesDiffComputer().computeDiff(
        [...block, ...after, ''],
        [...after, ...block, ...similar],
        const LinesDiffComputerOptions(
          ignoreTrimWhitespace: false,
          computeMoves: true,
        ),
      );
      expect('${diff.moves.single.lineRangeMapping}', '{[1,8)->[5,12)}');
    });
  });

  group('a diff whose time is over', () {
    const original = ['a', 'b c', 'd', 'e'];
    const modified = ['a', 'b x', 'd', 'e'];

    test('replaces the whole text and says so', () {
      final diff = _expired.computeDiff(original, modified, _kLimited);
      expect(diff.hitTimeout, true);
      expect(_format(diff), ['{[1,5)->[1,5)} {[1,1 -> 4,2]->[1,1 -> 4,2]}']);
    });

    test('is still right wherever the time ends', () {
      // A moved block, words that are changed in part, and a long new line.
      final original = [
        for (var i = 0; i < 12; i++) 'line $i calls fooBar($i, value);',
        'the last one',
      ];
      final modified = [
        ...original.sublist(6, 10),
        'const longer = "${'some new text ' * 12}";',
        for (final line in original.sublist(0, 6))
          line.replaceFirst('fooBar', 'fooBazBar'),
        ...original.sublist(10),
      ];
      const options = LinesDiffComputerOptions(
        ignoreTrimWhitespace: false,
        computeMoves: true,
        extendToSubwords: true,
        maxComputationTime: Duration(seconds: 5),
      );
      var calls = 0;
      for (var hitTimeout = true; hitTimeout; calls++) {
        final diff = DefaultLinesDiffComputer(
          createTimeout: (_) => _Expired(after: calls),
        ).computeDiff(original, modified, options);
        expect(
          verifyLinesDiff(
            diff,
            original,
            modified,
            ignoreTrimWhitespace: false,
          ),
          LinesDiffValidity.valid,
          reason: 'after $calls calls',
        );
        hitTimeout = diff.hitTimeout;
      }
      expect(calls, greaterThan(20));
    });

    test('is the same for the default diff', () {
      final diff = PackageLinesDiffComputer(createTimeout: (_) => _Expired())
          .computeDiff(original, modified, _kLimited);
      expect(diff.hitTimeout, true);
      expect(_format(diff), ['{[1,5)->[1,5)} {[1,1 -> 4,2]->[1,1 -> 4,2]}']);
    });
  });
}

LinesSliceCharSequence _characters(String line) => LinesSliceCharSequence(
  [line],
  Range(1, 1, 1, line.length + 1),
  considerWhitespaceChanges: true,
);

final _expired = DefaultLinesDiffComputer(createTimeout: (_) => _Expired());

const _kUnlimited = LinesDiffComputerOptions(
  ignoreTrimWhitespace: false,
  computeMoves: false,
);

const _kLimited = LinesDiffComputerOptions(
  ignoreTrimWhitespace: false,
  computeMoves: false,
  maxComputationTime: Duration(seconds: 5),
);

/// Is valid only when it is asked for the first [after] times.
class _Expired({var int after = 0}) implements ITimeout {
  @override
  bool get isValid => after-- > 0;
}

List<String> _format(LinesDiff diff) => [
  for (final change in diff.changes)
    '$change ${change.innerChanges!.join(' ')}',
  for (final move in diff.moves) '$move',
];
