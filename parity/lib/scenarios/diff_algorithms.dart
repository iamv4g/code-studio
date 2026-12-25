import 'dart:math' as math;
import 'dart:typed_data';

import 'package:donaco/donaco.dart';
import 'package:donaco/src/base/common/js_number.dart';
import 'package:donaco/src/editor/common/diff/default_lines_diff_computer/algorithms/diff_algorithm.dart';
import 'package:donaco/src/editor/common/diff/default_lines_diff_computer/algorithms/dynamic_programming_diffing.dart';
import 'package:donaco/src/editor/common/diff/default_lines_diff_computer/algorithms/myers_diff_algorithm.dart';
import 'package:donaco/src/editor/common/diff/default_lines_diff_computer/line_sequence.dart';
import 'package:donaco/src/editor/common/diff/default_lines_diff_computer/utils.dart';

import '../scenario.dart';

/// Covers the two algorithms of `defaultLinesDiffComputer` with the types that
/// they work on, `lineSequence.ts` and `utils.ts`.
class DiffAlgorithmsScenario extends Scenario {
  const DiffAlgorithmsScenario();

  @override
  String get name => 'diffAlgorithms';

  @override
  Object? generate(Rng rng) {
    final letters = 2 + rng.below(5);
    String line() => [
      ['', '', ' ', '\t', '  ', ' \t '][rng.below(6)],
      for (var i = rng.below(3); i > 0; i--) 'abcđệ\n'[rng.below(letters - 1)],
      ['', '', ' '][rng.below(3)],
    ].join();
    // Sometimes long, so that the arrays of the algorithm have to grow.
    final size = rng.below(6) == 0 ? 60 : 12;
    final first = [for (var i = rng.below(size); i > 0; i--) line()];
    // Mostly close to the first, else different.
    final second = rng.below(4) == 0
        ? [for (var i = rng.below(size); i > 0; i--) line()]
        : [
            for (final other in first)
              ...switch (rng.below(8)) {
                0 => const <String>[],
                1 => [line()],
                2 => [other, line()],
                3 => ['$other '],
                _ => [other],
              },
          ];
    List<int> diff() {
      final start1 = rng.below(10);
      final start2 = rng.below(10);
      return [start1, start1 + rng.below(6), start2, start2 + rng.below(6)];
    }

    return {
      'first': first,
      'second': second,
      'weights': [for (var i = 0; i < 4; i++) 1 + rng.below(4)],
      'timesOut': rng.below(20) == 0,
      'diffs': [diff(), diff()],
      'offset': rng.below(4),
      'range': [rng.below(4), 4 + rng.below(4)],
    };
  }

  @override
  Object? run(Object? input) {
    input as Map<String, Object?>;
    List<String> lines(String key) => (input[key]! as List<Object?>).cast();
    final first = lines('first');
    final second = lines('second');
    final weights = (input['weights']! as List<Object?>).cast<int>();
    final timeout = input['timesOut']! as bool
        ? const _NoTime()
        : const InfiniteTimeout();
    final hashes = <String, int>{};
    LineSequence sequence(List<String> lines) => LineSequence(
      Int32List.fromList([
        for (final line in lines)
          hashes.putIfAbsent(line.trim(), () => hashes.length),
      ]),
      lines,
    );
    final sequence1 = sequence(first);
    final sequence2 = sequence(second);

    final myers = computeMyersDiff(sequence1, sequence2, timeout: timeout);
    final offset = input['offset']! as int;
    final [diff1, diff2] = [
      for (final diff in input['diffs']! as List<Object?>)
        if ((diff! as List<Object?>).cast<int>() case [
          final a,
          final b,
          final c,
          final d,
        ])
          SequenceDiff(OffsetRange(a, b), OffsetRange(c, d)),
    ];
    final [start, end] = (input['range']! as List<Object?>).cast<int>();
    return [
      _result(myers),
      _result(
        computeDynamicProgrammingDiff(sequence1, sequence2, timeout: timeout),
      ),
      _result(
        computeDynamicProgrammingDiff(
          sequence1,
          sequence2,
          timeout: timeout,
          equalityScore: (offset1, offset2) => first[offset1] == second[offset2]
              ? first[offset1].isEmpty
                    ? 0.1
                    : weights[first[offset1].length % 4] / 4
              : 0.99,
        ),
      ),
      SequenceDiff.invert(myers.diffs, first.length).join(' '),
      for (var i = 0; i <= first.length; i++) sequence1.getBoundaryScore(i),
      for (var i = 0; i < math.min(first.length, second.length); i++)
        sequence1.isStronglyEqual(i, first.length - 1 - i),
      for (var count = 0; count < 8; count++)
        sequence1.hasMoreThan(
          count,
          OffsetRange(start, math.max(start, math.min(end, first.length))),
        ),
      '$diff1',
      '${diff1.swap()}',
      '${diff1.join(diff2)}',
      '${diff1.intersect(diff2)}',
      for (final offset in [offset, -offset]) ...[
        '${diff1.delta(offset)}',
        attempt(() => '${diff1.deltaStart(offset)}'),
        attempt(() => '${diff1.deltaEnd(offset)}'),
        '${diff1.starts.delta(offset)}',
      ],
      identical(diff1.delta(offset), diff1),
      identical(diff1.deltaStart(0), diff1),
      identical(diff1.deltaEnd(0), diff1),
      '${diff1.endExclusives}',
      diff1.starts == diff2.starts,
      '${OffsetPair.zero} ${OffsetPair.max}',
      if (first.isNotEmpty && second.isNotEmpty)
        () {
          final range1 = LineRange(1, first.length + 1);
          final range2 = LineRange(second.length ~/ 2 + 1, second.length + 1);
          final source = DetailedLineRangeMapping(range1, range2, null);
          final fragment = LineRangeFragment(range1, first, source);
          final other = LineRangeFragment(range2, second, source);
          return [
            // Text, because a double without a fraction is an integer on the web.
            for (final (a, b) in [(fragment, other), (other, fragment)])
              formatJsNumber(a.computeSimilarity(b)),
            '${fragment.range}',
            identical(fragment.source, source),
          ];
        }(),
      [
        for (final unit in [32, 9, 10, 160]) isSpace(unit),
      ],
    ];
  }

  static Object _result(DiffAlgorithmResult result) => [
    result.diffs.join(' '),
    result.hitTimeout,
  ];
}

class const _NoTime() implements ITimeout {
  @override
  bool get isValid => false;
}
