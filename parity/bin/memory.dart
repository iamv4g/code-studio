/// Measures the memory that a text model takes in the port and in upstream.
///
/// Usage: dart run parity/bin/memory.dart
///
/// Runs `parity/benchmark/memory.ts` in Node, and `memory.dart` on the VM and
/// compiled to JavaScript in Node, in a process of its own for each file. Prints
/// a table with the megabytes in use after a full collection, without those that
/// were in use before the file was opened.
///
/// Ends with 1 when a large file takes more on the VM than `port/gates.json`
/// allows, and warns when it takes more on the web than it did.
///
/// The numbers hardly depend on what else the machine does. The program on the
/// VM is not compiled ahead of time, because only then the VM can be asked.
/// Needs `upstream/` and `npm ci --prefix parity`.
library;

import 'dart:convert';
import 'dart:io';

import 'package:code_studio_parity/benchmarks.dart';
import 'package:code_studio_parity/memory_limits.dart';

const _short = 'Adds the values up for the line';

/// The number of lines, the text of the comments, and how many of these files
/// are open at once: one small file alone is too little to measure.
const _files = {
  '100 files of 1 line': ('1', _short, '100'),
  '10 files of 100 lines': ('100', _short, '10'),
  '1000 lines': ('1000', _short, '1'),
  '100000 lines, 3 MB': ('100000', _short, '1'),
  '100000 lines with Vietnamese': (
    '100000',
    'Tính tổng các giá trị ở dòng',
    '1',
  ),
  '250000 lines, 10 MB': (
    '250000',
    '$_short and says why it does so in some more words than that',
    '1',
  ),
};

/// From this size on, two runs differ too little to pass a limit by chance.
const _linesOfLargeFile = 100000;

/// The file whose decorations have a row of their own: beside the text and the
/// tokens they are too small to move the row of the whole file past its limit.
const _fileOfDecorations = '100000 lines, 3 MB';
const _decorationsAlone = 'the decorations alone';

Future<void> main() async {
  final gates = jsonDecode(File('port/gates.json').readAsStringSync());
  final limits = MemoryLimits.fromJson(
    (gates as Map<String, Object?>)['memory']! as Map<String, Object?>,
  );
  const source = 'parity/benchmark/memory';
  const target = 'parity/build/benchmark/memory';
  Directory('parity/build/benchmark').createSync(recursive: true);
  await [
    bundle('$source.ts', '$target.mjs'),
    compileForNode('$source.dart', target),
    runProgram('dart', [
      'compile',
      'kernel',
      '-o',
      '$target.dill',
      '$source.dart',
    ]),
  ].wait;

  const programs = [
    ('node', ['--expose-gc', '$target.mjs']),
    ('dart', ['$target.dill']),
    ('node', ['--expose-gc', '$target.cjs']),
  ];
  stdout
    ..writeln('| MB | Upstream, Node | Port, VM | Port, web | VM | Web |')
    ..writeln('|---|---:|---:|---:|---:|---:|');
  // Two files side by side: more would be too much for a small machine.
  final results = <(String, List<Map<String, String>>)>[
    for (var i = 0; i < _files.length; i += 2)
      ...await [
        for (final MapEntry(key: file, value: (lines, comment, models))
            in _files.entries.skip(i).take(2))
          [
            for (final (executable, arguments) in programs)
              runProgram(executable, [
                ...arguments,
                lines,
                comment,
                models,
              ]).then(parseRows),
          ].wait.then((sides) => (file, sides)),
      ].wait,
  ];
  final onVm = <String, double>{};
  final onWeb = <String, double>{};
  for (final (file, [upstream, vm, web]) in results) {
    final isLarge = int.parse(_files[file]!.$1) >= _linesOfLargeFile;
    for (final MapEntry(key: row, value: expected) in upstream.entries) {
      final values = [expected, vm[row], web[row]];
      if (row.startsWith('check ')) {
        // Without all tokens the rows would not be what they are called.
        final wanted = row == 'check models with all tokens'
            ? _files[file]!.$3
            : expected;
        if (values.any((value) => value != wanted)) {
          stderr.writeln('$file: $row is $values, not $wanted');
          exitCode = 1;
        }
        continue;
      }
      final bytes = [for (final value in values) int.parse(value!)];
      if (isLarge && row != 'closed') {
        onVm['$file: $row'] = bytes[1] / bytes.first;
        onWeb['$file: $row'] = bytes[2] / bytes.first;
      }
      // What is left of a closed file is too little for a ratio.
      _writeRow('$file: $row', bytes, withShares: row != 'closed');
    }
    if (file == _fileOfDecorations) {
      final bytes = [
        for (final side in [upstream, vm, web])
          int.parse(side['decorations']!) -
              int.parse(side['without them again']!),
      ];
      onWeb['$file: $_decorationsAlone'] = bytes[2] / bytes.first;
      _writeRow('$file: $_decorationsAlone', bytes);
    }
  }

  final (:failures, :warnings) = limits.check(vm: onVm, web: onWeb);
  // GitHub shows such a line on the page of the pull request.
  final onGitHub = Platform.environment['GITHUB_ACTIONS'] == 'true';
  for (final warning in warnings) {
    stdout.writeln('${onGitHub ? '::warning::' : 'Warning: '}$warning');
  }
  if (failures.isEmpty) return;
  stderr.writeln('More memory than port/gates.json allows, or not measured:');
  failures.forEach(stderr.writeln);
  exitCode = 1;
}

/// Writes the megabytes of upstream, the VM and the web, and what the last two
/// take as a share of the first.
void _writeRow(String name, List<int> bytes, {bool withShares = true}) {
  final cells = [
    for (final value in bytes)
      (value / 1000000).toStringAsFixed(bytes.first < 10000000 ? 2 : 1),
    for (final value in bytes.skip(1))
      withShares ? (value / bytes.first).toStringAsFixed(2) : '',
  ];
  stdout.writeln('| $name | ${cells.join(' | ')} |');
}
