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

final _expired = DefaultLinesDiffComputer(createTimeout: (_) => _Expired());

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
