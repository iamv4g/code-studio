/// Measures the port and upstream with the same work.
///
/// Usage: dart run parity/bin/benchmark.dart NAME [RUNS [ONLY]]
///
/// NAME is a program in `parity/benchmark/` that exists as NAME.dart and
/// NAME.ts. Both call `measure` with the same names, or print a name, a tab and
/// a number themselves. A line of `check` must be the same on both sides. With
/// ONLY it measures only the operations with this text in their names.
///
/// Runs upstream in Node, the port compiled ahead of time and the port compiled
/// to JavaScript in Node, one after the other and RUNS times in turn (3 without
/// it), so that a change of the load of the machine meets all three. Prints a
/// table with the median and the smallest and largest number of the runs.
/// Needs `upstream/` and `npm ci --prefix parity`. It is not a gate: the numbers
/// depend on the machine and on what else it does.
library;

import 'dart:io';

import 'package:code_studio_parity/benchmarks.dart';

Future<void> main(List<String> arguments) async {
  final (name, runs, only) = switch (arguments) {
    [final name] => (name, 3, ''),
    [final name, final runs] => (name, int.parse(runs), ''),
    [final name, final runs, final only] => (name, int.parse(runs), only),
    _ => throw ArgumentError('Usage: benchmark.dart NAME [RUNS [ONLY]]'),
  };
  final source = 'parity/benchmark/$name';
  final build = Directory('parity/build/benchmark')
    ..createSync(recursive: true);
  final target = '${build.path}/$name';

  await [
    bundle('$source.ts', '$target.mjs', only: only),
    runProgram('dart', [
      'compile',
      'exe',
      defineOnly(only),
      '-o',
      '$target.exe',
      '$source.dart',
    ]),
    compileForNode('$source.dart', target, only: only),
  ].wait;

  final programs = [
    ('node', ['$target.mjs']),
    ('$target.exe', <String>[]),
    ('node', ['$target.cjs']),
  ];
  // For each program the values of an operation, one from each run.
  final columns = [for (final _ in programs) <String, List<String>>{}];
  for (var run = 0; run < runs; run++) {
    for (final (i, (executable, arguments)) in programs.indexed) {
      parseRows(await runProgram(executable, arguments)).forEach(
        (operation, value) => (columns[i][operation] ??= []).add(value),
      );
    }
  }

  stdout
    ..writeln('| | Upstream, Node | Port, AOT | Port, web | AOT | Web |')
    ..writeln('|---|---:|---:|---:|---:|---:|');
  for (final MapEntry(key: operation, value: upstream)
      in columns.first.entries) {
    final values = [for (final column in columns) column[operation] ?? []];
    if (operation.startsWith('check ')) {
      if ({for (final value in values) ...value}.length != 1 ||
          values.any((value) => value.length != upstream.length)) {
        stderr.writeln('$operation differs: ${values.join(' ')}');
        exitCode = 1;
      }
      continue;
    }
    final numbers = [
      for (final value in values) value.map(double.parse).toList()..sort(),
    ];
    final medians = [for (final sorted in numbers) sorted[sorted.length ~/ 2]];
    final cells = [
      for (final (i, sorted) in numbers.indexed)
        '${medians[i]} (${sorted.first}–${sorted.last})',
      for (final median in medians.skip(1))
        (median / medians.first).toStringAsFixed(2),
    ];
    stdout.writeln('| $operation | ${cells.join(' | ')} |');
  }
}
