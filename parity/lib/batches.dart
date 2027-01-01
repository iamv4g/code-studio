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

/// What stands before the name of a scenario when `bin/replay.dart` begins with a
/// batch of it.
const kScenarioBegins = 'begins: ';

/// Generates [count] inputs for each scenario, from its own sequence, and returns
/// those of [part].
///
/// It also generates the others, because an input takes as many numbers of the
/// sequence as it needs. So all parts together have the inputs of the whole run.
///
/// The inputs have other characters for [leftOut], where those would matter.
Iterable<Map<String, Object?>> generateBatches(
  List<(Scenario, Rng)> scenarios,
  int count, {
  Part part = const Part.whole(),
  Set<int> leftOut = const {},
}) sync* {
  for (final (scenario, rng) in scenarios) {
    for (var start = 0; start < count; start += batchSize) {
      final inputs = [
        for (var i = start; i < count && i < start + batchSize; i++)
          scenario.leaveOut(scenario.generate(rng), leftOut),
      ];
      if (part.has(start ~/ batchSize)) yield {scenario.name: inputs};
    }
  }
}

/// One of several parts of a run, which CI compares side by side.
///
/// Each part has every scenario and takes every so many-th batch of it, so that
/// all parts take the same time, whichever scenarios are the slow ones.
class const Part._(final int number, final int count) {
  const Part.whole() : this._(1, 1);

  /// Reads `2/4`, the second of four parts.
  factory Part.parse(String text) {
    final [number, count] = [
      for (final part in text.split('/')) int.parse(part),
    ];
    if (number < 1 || number > count) {
      throw FormatException('There is no such part', text);
    }
    return Part._(number, count);
  }

  /// Whether the batch at [index] of a scenario is in this part.
  bool has(int index) => index % count == number - 1;

  /// Those of [all] that are in this part, each with its index there.
  List<(int, T)> of<T>(List<T> all) => [
    for (final (index, it) in all.indexed)
      if (has(index)) (index, it),
  ];

  @override
  String toString() => '$number/$count';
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
