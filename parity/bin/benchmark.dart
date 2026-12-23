/// Measures the port and upstream with the same work.
///
/// Usage: dart run parity/bin/benchmark.dart NAME
///
/// NAME is a program in `parity/benchmark/` that exists as NAME.dart and
/// NAME.ts. Both call `measure` with the same names, or print a name, a tab and
/// a number themselves. Runs upstream in Node, and the port compiled ahead of
/// time and to JavaScript in Node, one after the other, and prints a table.
/// Needs `upstream/` and `npm ci --prefix parity`. It is not a gate: the numbers
/// depend on the machine and on what else it does.
library;

import 'dart:convert';
import 'dart:io';

Future<void> main(List<String> arguments) async {
  final [name] = arguments;
  final source = 'parity/benchmark/$name';
  final build = Directory('parity/build/benchmark')
    ..createSync(recursive: true);
  final target = '${build.path}/$name';

  await _run('parity/node_modules/.bin/esbuild', [
    '$source.ts',
    '--bundle',
    '--platform=node',
    '--format=esm',
    '--log-level=warning',
    '--tsconfig-raw={"compilerOptions":{"experimentalDecorators":true,'
        '"useDefineForClassFields":false}}',
    '--outfile=$target.mjs',
  ]);
  await _run('dart', ['compile', 'exe', '-o', '$target.exe', '$source.dart']);
  // As a release build of Flutter does it
  await _run('dart', [
    'compile',
    'js',
    '-O4',
    '-o',
    '$target.js',
    '$source.dart',
  ]);
  File(
    '$target.cjs',
  ).writeAsStringSync('globalThis.self = globalThis; require("./$name.js");');

  final columns = [
    _parse(await _run('node', ['$target.mjs'])),
    _parse(await _run('$target.exe', [])),
    _parse(await _run('node', ['$target.cjs'])),
  ];
  stdout
    ..writeln('| | Upstream, Node | Port, AOT | Port, web |')
    ..writeln('|---|---:|---:|---:|');
  for (final operation in columns.first.keys) {
    final cells = columns.map((column) => column[operation]);
    stdout.writeln('| $operation | ${cells.join(' | ')} |');
  }
}

Map<String, String> _parse(String output) => {
  for (final line in const LineSplitter().convert(output))
    if (line.split('\t') case [final operation, final time]) operation: time,
};

Future<String> _run(String executable, List<String> arguments) async {
  final result = await Process.run(executable, arguments);
  if (result.exitCode != 0) {
    stderr.writeln('$executable failed:\n${result.stdout}${result.stderr}');
    exit(2);
  }
  return result.stdout as String;
}
