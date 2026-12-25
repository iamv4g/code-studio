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

import 'dart:convert';
import 'dart:io';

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
    _run('parity/node_modules/.bin/esbuild', [
      '$source.ts',
      '--bundle',
      '--platform=node',
      '--format=esm',
      // It finds its wasm beside itself.
      '--external:@vscode/diff',
      '--log-level=warning',
      '--tsconfig-raw={"compilerOptions":{"experimentalDecorators":true,'
          '"useDefineForClassFields":false}}',
      '--define:only=${jsonEncode(only)}',
      '--outfile=$target.mjs',
    ]),
    _run('dart', [
      'compile',
      'exe',
      '-Donly=$only',
      '-o',
      '$target.exe',
      '$source.dart',
    ]),
    // -O4 as a release build of Flutter does it
    _run('dart', [
      'compile',
      'js',
      '-O4',
      '-Donly=$only',
      '-o',
      '$target.js',
      '$source.dart',
    ]),
  ].wait;
  // The clock of Dart has steps of 1 ms where it finds no `window`.
  File('$target.cjs').writeAsStringSync(
    'globalThis.self = globalThis.window = globalThis; require("./$name.js");',
  );

  final programs = [
    ('node', ['$target.mjs']),
    ('$target.exe', <String>[]),
    ('node', ['$target.cjs']),
  ];
  // For each program the values of an operation, one from each run.
  final columns = [for (final _ in programs) <String, List<String>>{}];
  for (var run = 0; run < runs; run++) {
    for (final (i, (executable, arguments)) in programs.indexed) {
      _parse(await _run(executable, arguments)).forEach(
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

Map<String, String> _parse(String output) => {
  for (final line in const LineSplitter().convert(output))
    if (line.split('\t') case [final operation, final value]) operation: value,
};

Future<String> _run(String executable, List<String> arguments) async {
  final result = await Process.run(executable, arguments);
  if (result.exitCode != 0) {
    stderr.writeln('$executable failed:\n${result.stdout}${result.stderr}');
    exit(2);
  }
  return result.stdout as String;
}
