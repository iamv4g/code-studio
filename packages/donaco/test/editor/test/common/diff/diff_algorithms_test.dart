import 'dart:typed_data';

import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/diff/default_lines_diff_computer/algorithms/diff_algorithm.dart';
import 'package:donaco/src/editor/common/diff/default_lines_diff_computer/algorithms/dynamic_programming_diffing.dart';
import 'package:donaco/src/editor/common/diff/default_lines_diff_computer/algorithms/myers_diff_algorithm.dart';
import 'package:donaco/src/editor/common/diff/default_lines_diff_computer/line_sequence.dart';
import 'package:donaco/src/editor/common/diff/default_lines_diff_computer/utils.dart';
import 'package:test/test.dart';

// All of it is our own. The scenario diffAlgorithms compares with upstream.
void main() {
  LineSequence letters(String text) =>
      LineSequence(Int32List.fromList(text.codeUnits), text.split(''));

  for (final (name, compute) in <(String, _Algorithm)>[
    ('dynamic programming', computeDynamicProgrammingDiff),
    ('myers', computeMyersDiff),
  ]) {
    group(name, () {
      test('gives the parts that differ', () {
        final result = compute(letters('abcdef'), letters('xbcyzf'));
        expect(result.diffs.join(' '), '[0, 1) <-> [0, 1) [3, 5) <-> [3, 5)');
        expect(result.hitTimeout, false);
        expect(compute(letters('abc'), letters('abc')).diffs, isEmpty);
      });

      test('gives one part when a sequence is empty', () {
        // No time is needed for it.
        final result = compute(letters('ab'), letters(''), timeout: _Rounds(0));
        expect(result.diffs.single.toString(), '[0, 2) <-> [0, 0)');
        expect(result.hitTimeout, false);
      });

      test('gives up when the time is over, also in the middle', () {
        final timeout = _Rounds(2);
        final result = compute(
          letters('abcdefgh'),
          letters('stuvwxyz'),
          timeout: timeout,
        );
        expect(result.diffs.single.toString(), '[0, 8) <-> [0, 8)');
        expect(result.hitTimeout, true);
        expect(timeout.rounds, -1);
      });
    });
  }

  test('trims the characters that trim of JavaScript removes', () {
    expect(
      [
        for (var charCode = 0; charCode < 0x10000; charCode++)
          if (isTrimmed(charCode)) charCode,
      ],
      [
        ...[0x09, 0x0A, 0x0B, 0x0C, 0x0D, 0x20, 0xA0, 0x1680],
        for (var charCode = 0x2000; charCode <= 0x200A; charCode++) charCode,
        ...[0x2028, 0x2029, 0x202F, 0x205F, 0x3000, 0xFEFF],
      ],
    );
  });

  test('exact scores decide by one unit, also when their sum is large', () {
    // The run of equal letters gives 4950 * 2^45, which is more than 2^53.
    const unit = 0x200000000000;
    final same = 'x' * 100;
    String diff(Map<String, double> more) => computeExactDynamicProgrammingDiff(
      letters('${same}1ab'),
      letters('${same}2ba'),
      unit: unit,
      equalityScore: (offset1, _) =>
          unit / 64 + (more['${same}1ab'[offset1]] ?? 0),
    ).diffs.join(' ');
    const first = '[100, 101) <-> [100, 102) [102, 103) <-> [103, 103)';
    const second = '[100, 102) <-> [100, 101) [103, 103) <-> [102, 103)';
    expect(diff({'a': 1}), first);
    expect(diff({'b': 1}), second);
    expect(diff({}), first);
  });

  test('exact scores need no time for an empty sequence, and give up', () {
    double score(int _, int _) => 1;
    DiffAlgorithmResult compute(String first, String second, _Rounds timeout) =>
        computeExactDynamicProgrammingDiff(
          letters(first),
          letters(second),
          unit: 1,
          equalityScore: score,
          timeout: timeout,
        );
    for (final (first, second) in [('ab', ''), ('', 'ab')]) {
      expect(compute(first, second, _Rounds(0)).hitTimeout, false);
    }
    final result = compute('abcdefgh', 'stuvwxyz', _Rounds(2));
    expect(result.diffs.single.toString(), '[0, 8) <-> [0, 8)');
    expect(result.hitTimeout, true);
  });

  test('myers finds what is equal after many edits', () {
    // Upstream finds nothing here: it reads after the end of an array that did
    // not grow yet, see port/notes/diff.md.
    expect(
      computeMyersDiff(letters('4314541120'), letters('0')).diffs.join(' '),
      '[0, 9) <-> [0, 0)',
    );
  });

  test('myers finds its way when the arrays have to grow', () {
    // They have room for 16 edits at first, and double.
    for (final length in [8, 9, 16, 17, 40]) {
      final first = letters('x${'a' * length}y${'a' * length}');
      final second = letters('${'b' * length}y${'b' * length}z');
      expect(
        computeMyersDiff(first, second).diffs.join(' '),
        '[0, ${length + 1}) <-> [0, $length) '
        '[${length + 2}, ${2 * length + 2}) <-> '
        '[${length + 1}, ${2 * length + 2})',
      );
    }
  });

  test('myers finds its way back through several blocks of edits', () {
    // It keeps the steps of the first 4096 edits, and then of 1024 at a time.
    LineSequence sequence(int changed) => LineSequence(
      Int32List.fromList([
        for (var i = 0; i < 3300; i++) ...[i, changed + i],
      ]),
      const [],
    );
    expect(
      computeMyersDiff(sequence(10000), sequence(20000)).diffs.join(' '),
      [for (var i = 1; i < 6600; i += 2) '[$i, ${i + 1}) <-> [$i, ${i + 1})']
          .join(' '),
    );
  });

  test('myers has room for a row that ends with the last word of the list', () {
    // The list has 64 words at first. The row of 63 edits needs the last one,
    // with all of its bits.
    LineSequence numbers(int first, int length) => LineSequence(
      Int32List.fromList([for (var i = 0; i < length; i++) first + i]),
      const [],
    );
    expect(
      computeMyersDiff(numbers(0, 2), numbers(100, 62)).diffs.join(' '),
      '[0, 2) <-> [0, 62)',
    );
  });

  test('myers finds a shortest way for all short sequences', () {
    final sequences = [
      for (var length = 1; length <= 6; length++)
        for (var bits = 0; bits < 1 << length; bits++)
          LineSequence(
            Int32List.fromList([
              for (var i = 0; i < length; i++) bits >> i & 1,
            ]),
            const [],
          ),
    ];
    for (final first in sequences) {
      for (final second in sequences) {
        _expectShortest(first, second);
      }
    }
  });

  test('myers finds a shortest way back through blocks far from its start', () {
    // More than 5120 edits each. The diagonals of the ways, and how many of
    // them end below the grid, are different in each.
    var seed = 1;
    int below(int limit) => (seed = seed * 48271 % 2147483647) % limit;
    for (final (length1, length2) in [
      (4000, 3000),
      (3000, 4000),
      (6000, 400),
      (400, 6000),
    ]) {
      LineSequence random(int length) => LineSequence(
        Int32List.fromList([for (var i = 0; i < length; i++) below(40)]),
        const [],
      );
      _expectShortest(random(length1), random(length2));
    }
  });

  test('pairs of offsets are equal by their values', () {
    // Not const, which would make them identical.
    final offsets = [1, 2];
    final pair = OffsetPair(offsets[0], offsets[1]);
    expect(pair, const OffsetPair(1, 2));
    expect(pair.hashCode, const OffsetPair(1, 2).hashCode);
    expect(pair == const OffsetPair(1, 3), false);
    expect(pair == const OffsetPair(2, 2), false);
  });

  group('DateTimeout', () {
    test('ends after its time and does not begin again', () {
      final stopwatch = _TestStopwatch();
      final timeout = DateTimeout(
        const Duration(milliseconds: 5),
        stopwatch: stopwatch,
      );
      expect(stopwatch.isRunning, true);
      expect(timeout.isValid, true);
      stopwatch.elapsed = const Duration(microseconds: 4999);
      expect(timeout.isValid, true);
      stopwatch.elapsed = const Duration(milliseconds: 5);
      expect(timeout.isValid, false);
      stopwatch.elapsed = Duration.zero;
      expect(timeout.isValid, false);
    });

    test('has a clock of its own', () {
      expect(DateTimeout(const Duration(hours: 1)).isValid, true);
    });

    test('needs some time', () {
      expect(
        () => DateTimeout(Duration.zero),
        throwsA(
          isA<BugIndicatingError>().having(
            (error) => error.message,
            'message',
            'timeout must be positive',
          ),
        ),
      );
    });
  });
}

typedef _Algorithm = DiffAlgorithmResult Function(
  ISequence sequence1,
  ISequence sequence2, {
  ITimeout timeout,
});

/// Is valid for a number of questions.
class _Rounds(var int rounds) implements ITimeout {
  @override
  bool get isValid => rounds-- > 0;
}

class _TestStopwatch implements Stopwatch {
  @override
  Duration elapsed = Duration.zero;

  @override
  bool isRunning = false;

  @override
  void start() => isRunning = true;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Expects a diff of Myers that leads from [first] to [second] with as few edits
/// as possible.
void _expectShortest(LineSequence first, LineSequence second) {
  final elements1 = first.elements;
  final elements2 = second.elements;
  final equalParts = SequenceDiff.invert(
    computeMyersDiff(first, second).diffs,
    elements1.length,
  );
  var equalCount = 0;
  for (final SequenceDiff(:seq1Range, :seq2Range) in equalParts) {
    expect(seq1Range.length, seq2Range.length);
    for (var i = 0; i < seq1Range.length; i++) {
      if (elements1[seq1Range.start + i] != elements2[seq2Range.start + i]) {
        fail('$equalParts are not equal in $elements1 and $elements2');
      }
    }
    equalCount += seq1Range.length;
  }
  expect(equalCount, _longestCommonLength(elements1, elements2));
}

/// The length of the longest common subsequence, by the simplest algorithm.
int _longestCommonLength(List<int> first, List<int> second) {
  var row = Int32List(second.length + 1);
  for (final element in first) {
    final next = Int32List(second.length + 1);
    for (var i = 0; i < second.length; i++) {
      next[i + 1] = element == second[i]
          ? row[i] + 1
          : row[i + 1] > next[i]
          ? row[i + 1]
          : next[i];
    }
    row = next;
  }
  return row.last;
}
