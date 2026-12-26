/// Measures the memory that a text model takes in the port and in upstream.
///
/// Usage: dart run parity/bin/memory.dart
///
/// Runs `parity/benchmark/memory.ts` in Node, and `memory.dart` on the VM and
/// compiled to JavaScript in Node, in a process of its own for each file. Prints
/// a table with the megabytes in use after a full collection, without those that
/// were in use before the file was opened.
///
/// The numbers hardly depend on what else the machine does. The program on the
/// VM is not compiled ahead of time, because only then the VM can be asked.
/// Needs `upstream/` and `npm ci --prefix parity`.
library;

import 'dart:io';

import 'package:code_studio_parity/benchmarks.dart';

const _short = 'Adds the values up for the line';

/// The number of lines and the text of the comments.
const _files = {
  '1000 lines': ('1000', _short),
  '100000 lines, 3 MB': ('100000', _short),
  '100000 lines with Vietnamese': ('100000', 'Tính tổng các giá trị ở dòng'),
  '250000 lines, 10 MB': (
    '250000',
    '$_short and says why it does so in some more words than that',
  ),
};

Future<void> main() async {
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
  for (final MapEntry(key: file, value: (lines, comment)) in _files.entries) {
    final [upstream, vm, web] = await [
      for (final (executable, arguments) in programs)
        runProgram(executable, [...arguments, lines, comment]).then(parseRows),
    ].wait;
    for (final MapEntry(key: row, value: expected) in upstream.entries) {
      final values = [expected, vm[row], web[row]];
      if (row.startsWith('check ')) {
        if (values.any((value) => value != expected)) {
          stderr.writeln('$file: $row differs: $values');
          exitCode = 1;
        }
        continue;
      }
      final bytes = [for (final value in values) int.parse(value!)];
      final cells = [
        for (final value in bytes) (value / 1000000).toStringAsFixed(1),
        // What is left of a closed file is too little for a ratio.
        for (final value in bytes.skip(1))
          row == 'closed' ? '' : (value / bytes.first).toStringAsFixed(2),
      ];
      stdout.writeln('| $file: $row | ${cells.join(' | ')} |');
    }
  }
}
