import 'dart:typed_data';

import 'package:donaco/donaco.dart';
import 'package:donaco/src/base/common/diff/diff.dart';
import 'package:donaco/src/base/common/diff/diff_change.dart';
import 'package:donaco/src/editor/common/diff/default_lines_diff_computer/algorithms/diff_algorithm.dart';
import 'package:donaco/src/editor/common/diff/default_lines_diff_computer/algorithms/dynamic_programming_diffing.dart';
import 'package:donaco/src/editor/common/diff/default_lines_diff_computer/algorithms/myers_diff_algorithm.dart';
import 'package:donaco/src/editor/common/diff/default_lines_diff_computer/line_sequence.dart';
import 'package:donaco/src/editor/common/diff/default_lines_diff_computer/utils.dart';

import 'measure.dart';

/// The same work as in `diff_algorithms.ts`: the algorithms alone, with numbers
/// for lines or characters. `diff.dart` measures whole texts.
void main() {
  _measure('100 of 100000 changed', _numbers(100000, 50000), 1);
  _measure('100 of 5000 changed', _numbers(5000, 2500), 20);
  _measure('1000 of 5000 changed', _numbers(5000, 2500), 200);
  _measure('3000 characters, 600 changed', _numbers(3000, 40), 200);
  _measure('100 characters, 10 changed', _numbers(100, 40), 100);
  _measureOther(
    '4000 characters, all different',
    _numbers(4000, 40),
    _numbers(4001, 41),
  );
  _measureDynamic('800 lines, 40 changed', _numbers(800, 400), 50);
  _measureDynamic('200 characters, 20 changed', _numbers(200, 40), 100);
  _measureDynamic('20 characters, 2 changed', _numbers(20, 40), 100);

  final lines = [
    for (final number in _numbers(400, 40))
      '  final value$number = compute($number); // Tính tổng số lượng dòng',
  ];
  final source = DetailedLineRangeMapping(
    LineRange(1, 2),
    LineRange(1, 2),
    null,
  );
  final fragments = [
    for (var i = 1; i < 400; i += 4)
      LineRangeFragment(LineRange(i, i + 4), lines, source),
  ];
  measure('fragments: compare 100 with 100', 10000, (_) {
    var similar = 0;
    for (final a in fragments) {
      for (final b in fragments) {
        if (a.computeSimilarity(b) > 0.9) similar++;
      }
    }
    keep(similar);
  });

  _measureLcs('100 of 100000 changed', _numbers(100000, 50000), 1);
  _measureLcs('1000 of 5000 changed', _numbers(5000, 2500), 200);
  _measureLcs('3000 characters, 600 changed', _numbers(3000, 40), 200);
  _measureLcs('100 characters, 10 changed', _numbers(100, 40), 100);
  _measureLcs('4000 characters, 4000 changed', _numbers(4000, 40), 1000);
  final text = lines.take(20).join('\n');
  final changed = text.replaceAll('số', 'các số').replaceAll('compute', 'sum');
  List<DiffChange> compute() => stringDiff(text, changed, pretty: true);
  check('lcs: 20 lines of text', '${compute().length} ${compute().last}');
  measure('lcs: 20 lines of text', 100, (_) => keep(compute().length));
}

void _measureLcs(String name, List<int> numbers, int changesPerThousand) {
  final a = DiffSequence(Int32List.fromList(numbers));
  final b = DiffSequence(
    Int32List.fromList(_change(numbers, changesPerThousand)),
  );
  List<DiffChange> compute() => LcsDiff(a, b).computeDiff(pretty: true).changes;
  check('lcs: $name', '${compute().length} ${compute().last}');
  measure('lcs: $name', 1, (_) => keep(compute().length));
}

void _measure(String name, List<int> numbers, int changesPerThousand) =>
    _measureOther(name, numbers, _change(numbers, changesPerThousand));

void _measureOther(String name, List<int> first, List<int> second) {
  final (a, b) = (_sequence(first), _sequence(second));
  check('myers: $name', _describe(computeMyersDiff(a, b)));
  measure('myers: $name', 1, (_) => keep(computeMyersDiff(a, b).diffs.length));
}

void _measureDynamic(String name, List<int> numbers, int changesPerThousand) {
  final a = _sequence(numbers);
  final b = _sequence(_change(numbers, changesPerThousand));
  DiffAlgorithmResult compute() => computeDynamicProgrammingDiff(
    a,
    b,
    equalityScore: (offset1, offset2) => offset1.isEven ? 0.99 : 1.5,
  );
  check('dynamic: $name', _describe(compute()));
  measure('dynamic: $name', 1, (_) => keep(compute().diffs.length));
}

String _describe(DiffAlgorithmResult result) =>
    '${result.diffs.length} ${result.diffs.first} ${result.diffs.last}';

LineSequence _sequence(List<int> numbers) =>
    LineSequence(Int32List.fromList(numbers), const []);

var _seed = 1;
int _below(int max) => (_seed = _seed * 48271 % 2147483647) % max;

List<int> _numbers(int length, int max) => [
  for (var i = 0; i < length; i++) _below(max),
];

List<int> _change(List<int> numbers, int perThousand) => [
  for (final number in numbers)
    ...switch (_below(1000) < perThousand ? _below(3) : 3) {
      0 => const [],
      1 => [number, _below(100000)],
      2 => [_below(100000)],
      _ => [number],
    },
];
