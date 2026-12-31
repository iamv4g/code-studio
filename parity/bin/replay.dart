/// Compares the port on the VM with stored upstream results.
///
/// `tools/mutate.dart` uses it to try many versions of the port quickly. It
/// stops at the first difference and prints the name of its scenario.
///
/// Usage: dart parity/bin/replay.dart CASES.jsonl RESULTS.jsonl
///     [--first=SCENARIO] [--only=SCENARIO,SCENARIO...]
///
/// Before each batch it writes the name of the scenario to stderr, so that the tool
/// knows in which one a fault hangs.
///
/// With `--first` it reads everything first and tries this scenario before the
/// others. With `--only` it leaves out all other scenarios.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:code_studio_parity/batches.dart';
import 'package:code_studio_parity/compare.dart';
import 'package:code_studio_parity/scenarios.dart';

/// The port logs some mistakes of an extension. They would stand before the name.
Future<void> main(List<String> arguments) => runZoned(
  () => _replay(arguments),
  zoneSpecification: ZoneSpecification(print: (_, _, _, _) {}),
);

Future<void> _replay(List<String> arguments) async {
  final [cases, results, ...options] = arguments;
  String? first;
  Set<String>? only;
  for (final option in options) {
    switch (option.split('=')) {
      case ['--first', final name]:
        first = name;
      case ['--only', final names]:
        only = names.split(',').toSet();
      default:
        throw ArgumentError('Unknown option $option');
    }
  }
  final batches = readLines([cases, results])
      .where((batch) => only == null || only.contains(_scenarioOf(batch)));
  if (first == null) {
    await for (final batch in batches) {
      await _check(batch);
    }
    return;
  }
  final all = await batches.toList();
  for (final isFirst in [true, false]) {
    for (final batch in all) {
      if ((_scenarioOf(batch) == first) == isFirst) await _check(batch);
    }
  }
}

/// A line starts with the name of its scenario: `{"range":[`.
String _scenarioOf(List<String> batch) =>
    batch.first.substring(2, batch.first.indexOf('":'));

/// Ends the program at a difference.
Future<void> _check(List<String> batch) async {
  stderr.writeln('$kScenarioBegins${_scenarioOf(batch)}');
  // At once: a loop would hold it back.
  await stderr.flush();
  final cases = jsonDecode(batch.first) as Map<String, Object?>;
  final mismatches = compareTexts(cases, batch.last, jsonEncode(runAll(cases)));
  if (mismatches.isEmpty) return;
  stdout.write(mismatches.first.scenario);
  await stdout.flush();
  exit(1);
}
