/// The files with inputs and results: one batch in each line.
///
/// A line is a JSON object with one scenario and up to [batchSize] of its
/// inputs, or their results. The results of a whole run do not fit in one
/// string of JavaScript, which holds about 512 MB.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'scenario.dart';

/// Small enough that `tools/mutate.dart` tries the first batch of each scenario
/// before the tests.
const batchSize = 1000;

/// Generates [count] inputs for each scenario, from its own sequence.
Iterable<Map<String, Object?>> generateBatches(
  List<(Scenario, Rng)> scenarios,
  int count,
) sync* {
  for (final (scenario, rng) in scenarios) {
    for (var start = 0; start < count; start += batchSize) {
      yield {
        scenario.name: [
          for (var i = start; i < count && i < start + batchSize; i++)
            scenario.generate(rng),
        ],
      };
    }
  }
}

/// Writes one line for each of [batches].
void writeBatches(String path, Iterable<Map<String, Object?>> batches) {
  final file = File(path).openSync(mode: FileMode.write);
  try {
    for (final batch in batches) {
      file.writeStringSync('${jsonEncode(batch)}\n');
    }
  } finally {
    file.closeSync();
  }
}

/// Reads the files at [paths] side by side, one batch of each at a time.
///
/// Throws a [FormatException] when one file ends before another.
Stream<List<Map<String, Object?>>> readBatches(List<String> paths) =>
    readLines(paths).map(
      (lines) => [
        for (final line in lines) jsonDecode(line) as Map<String, Object?>,
      ],
    );

/// As [readBatches], with the text of each batch.
Stream<List<String>> readLines(List<String> paths) async* {
  final files = [
    for (final path in paths)
      StreamIterator(
        File(path)
            .openRead()
            .transform(utf8.decoder)
            .transform(const LineSplitter()),
      ),
  ];
  try {
    while (true) {
      final found = [for (final file in files) await file.moveNext()];
      if (!found.contains(true)) return;
      if (found.contains(false)) {
        throw FormatException('Different numbers of batches in $paths');
      }
      yield [for (final file in files) file.current];
    }
  } finally {
    for (final file in files) {
      await file.cancel();
    }
  }
}
